import Foundation

public struct SaveParser: Sendable {
    public struct Property: Sendable {
        public let name: String
        public let kind: String
        public let size: Int
        public let sizeOffset: Int
        public let valueOffset: Int
        public let endOffset: Int
    }

    private struct InventoryLayout {
        let mapProperty: Property
        let arrayProperty: Property
        let elementStruct: Property
        let declaredCount: UInt32
        let elementRanges: [String: Range<Int>]
    }

    private let data: Data

    public init(data: Data) {
        self.data = data
    }

    public func parse(saveURL: URL, modifiedAt: Date) throws -> SaveSnapshot {
        guard data.count > 16,
              String(data: data[0..<4], encoding: .ascii) == "EVAS",
              String(data: data[8..<12], encoding: .ascii) == "GVAS"
        else { throw TrainerError.invalidSave("缺少 EVAS/GVAS 文件头") }

        let storedCRC = try uint32(at: data.count - 4)
        let calculatedCRC = CRC32.calculate(data, range: 8..<(data.count - 4))
        let inventory = try parseInventory()
        let intProperties = try ["SPLevel", "SPExp"].reduce(into: [String: ParsedIntProperty]()) {
            if let property = try parseIntProperty(named: $1) { $0[$1] = property }
        }
        return SaveSnapshot(
            saveURL: saveURL,
            modifiedAt: modifiedAt,
            inventory: Dictionary(uniqueKeysWithValues: inventory.map { ($0.alias, $0) }),
            intProperties: intProperties,
            isCRCValid: storedCRC == calculatedCRC
        )
    }

    public func parseProperty(at start: Int) throws -> Property {
        var cursor = start
        let name = try readFString(at: &cursor)
        let kind = try readFString(at: &cursor)
        let sizeOffset = cursor
        let size64 = try uint64(at: cursor)
        guard size64 <= UInt64(Int.max) else { throw TrainerError.invalidSave("属性过大") }
        let size = Int(size64)
        cursor += 8

        switch kind {
        case "ArrayProperty": _ = try readFString(at: &cursor)
        case "StructProperty":
            _ = try readFString(at: &cursor)
            cursor += 16
        case "ByteProperty", "EnumProperty": _ = try readFString(at: &cursor)
        case "MapProperty":
            _ = try readFString(at: &cursor)
            _ = try readFString(at: &cursor)
        default: break
        }
        guard cursor < data.count else { throw TrainerError.invalidSave("属性头越界") }
        let hasPropertyGUID = data[cursor] != 0
        cursor += 1
        if hasPropertyGUID { cursor += 16 }
        let end = cursor + size
        guard end <= data.count else { throw TrainerError.invalidSave("属性 \(name) 越界") }
        return Property(
            name: name,
            kind: kind,
            size: size,
            sizeOffset: sizeOffset,
            valueOffset: cursor,
            endOffset: end
        )
    }

    public func addingInventoryItems(aliases: [String], templateAlias: String) throws -> Data {
        let layout = try inventoryLayout()
        let requested = Array(Set(aliases))
            .filter { layout.elementRanges[$0] == nil }
            .sorted()
        guard !requested.isEmpty else { return data }
        guard let templateRange = layout.elementRanges[templateAlias] else {
            throw TrainerError.fieldMissing("服饰模板 \(templateAlias)")
        }

        let template = Data(data[templateRange])
        var additions = Data()
        for alias in requested {
            additions.append(try SaveParser(data: template).inventoryElement(replacingAliasWith: alias))
        }
        guard !additions.isEmpty else { return data }
        guard requested.count <= Int(UInt32.max - layout.declaredCount) else {
            throw TrainerError.invalidSave("库存条目数量溢出")
        }

        var changed = data
        let addedCount = UInt32(requested.count)
        let addedSize = UInt64(additions.count)
        changed.replaceLittleEndian(layout.declaredCount + addedCount, at: layout.arrayProperty.valueOffset)
        changed.replaceLittleEndian(UInt64(layout.arrayProperty.size) + addedSize, at: layout.arrayProperty.sizeOffset)
        changed.replaceLittleEndian(UInt64(layout.elementStruct.size) + addedSize, at: layout.elementStruct.sizeOffset)
        changed.replaceLittleEndian(UInt64(layout.mapProperty.size) + addedSize, at: layout.mapProperty.sizeOffset)
        changed.insert(contentsOf: additions, at: layout.arrayProperty.endOffset)
        return changed
    }

    public func removingInventoryItems(aliases: [String]) throws -> Data {
        let layout = try inventoryLayout()
        let ranges = Array(Set(aliases)).compactMap { layout.elementRanges[$0] }
        guard !ranges.isEmpty else { return data }
        guard ranges.count <= Int(layout.declaredCount) else {
            throw TrainerError.invalidSave("删除后的库存条目数量无效")
        }

        let removedSize = ranges.reduce(0) { $0 + $1.count }
        guard layout.arrayProperty.size >= removedSize,
              layout.elementStruct.size >= removedSize,
              layout.mapProperty.size >= removedSize
        else { throw TrainerError.invalidSave("删除的库存数据大小无效") }

        var changed = data
        changed.replaceLittleEndian(
            layout.declaredCount - UInt32(ranges.count),
            at: layout.arrayProperty.valueOffset
        )
        changed.replaceLittleEndian(
            UInt64(layout.arrayProperty.size - removedSize),
            at: layout.arrayProperty.sizeOffset
        )
        changed.replaceLittleEndian(
            UInt64(layout.elementStruct.size - removedSize),
            at: layout.elementStruct.sizeOffset
        )
        changed.replaceLittleEndian(
            UInt64(layout.mapProperty.size - removedSize),
            at: layout.mapProperty.sizeOffset
        )
        for range in ranges.sorted(by: { $0.lowerBound > $1.lowerBound }) {
            changed.removeSubrange(range)
        }
        return changed
    }

    private func parseInventory() throws -> [ParsedInventoryItem] {
        guard let mapStart = find(fstringPattern("DataMap_SBItem"), backwards: true) else {
            throw TrainerError.invalidSave("找不到 DataMap_SBItem")
        }
        let itemMap = try parseProperty(at: mapStart)
        guard itemMap.kind == "MapProperty",
              let arrayStart = find(fstringPattern("Inventory"), from: itemMap.valueOffset, to: itemMap.endOffset)
        else { throw TrainerError.invalidSave("找不到 Inventory 数组") }
        let array = try parseProperty(at: arrayStart)
        guard array.kind == "ArrayProperty" else { throw TrainerError.invalidSave("Inventory 类型错误") }
        let declaredCount = Int(try uint32(at: array.valueOffset))
        let aliasMarker = fstringPattern("ItemAlias")
        let countMarker = fstringPattern("ItemCount")
        let chargeMarker = fstringPattern("ItemChargeCount")
        var cursor = array.valueOffset + 4
        var items: [ParsedInventoryItem] = []

        while let aliasPosition = find(aliasMarker, from: cursor, to: array.endOffset) {
            let aliasProperty = try parseProperty(at: aliasPosition)
            guard aliasProperty.kind == "NameProperty" else {
                throw TrainerError.invalidSave("ItemAlias 类型错误")
            }
            var valueCursor = aliasProperty.valueOffset
            let alias = try readFString(at: &valueCursor)
            cursor = aliasProperty.endOffset
            guard alias != "None" else { continue }

            let nextAlias = find(aliasMarker, from: aliasProperty.endOffset, to: array.endOffset) ?? array.endOffset
            guard let countPosition = find(countMarker, from: aliasProperty.endOffset, to: nextAlias) else {
                throw TrainerError.invalidSave("\(alias) 缺少 ItemCount")
            }
            let countProperty = try parseProperty(at: countPosition)
            guard countProperty.kind == "UInt32Property", countProperty.size == 4 else {
                throw TrainerError.invalidSave("\(alias) 的 ItemCount 类型错误")
            }
            let count = try uint32(at: countProperty.valueOffset)
            var chargeCount: UInt32?
            var chargeOffset: Int?
            if let chargePosition = find(chargeMarker, from: countProperty.endOffset, to: nextAlias) {
                let property = try parseProperty(at: chargePosition)
                guard property.kind == "UInt32Property", property.size == 4 else {
                    throw TrainerError.invalidSave("\(alias) 的 ItemChargeCount 类型错误")
                }
                chargeCount = try uint32(at: property.valueOffset)
                chargeOffset = property.valueOffset
            }
            items.append(.init(
                alias: alias,
                count: count,
                chargeCount: chargeCount,
                countOffset: countProperty.valueOffset,
                chargeCountOffset: chargeOffset
            ))
        }
        guard items.count == declaredCount else {
            throw TrainerError.invalidSave("库存声明 \(declaredCount) 项，实际解析 \(items.count) 项")
        }
        return items
    }

    private func inventoryLayout() throws -> InventoryLayout {
        guard let mapStart = find(fstringPattern("DataMap_SBItem"), backwards: true) else {
            throw TrainerError.invalidSave("找不到 DataMap_SBItem")
        }
        let itemMap = try parseProperty(at: mapStart)
        guard itemMap.kind == "MapProperty",
              let arrayStart = find(fstringPattern("Inventory"), from: itemMap.valueOffset, to: itemMap.endOffset)
        else { throw TrainerError.invalidSave("找不到 Inventory 数组") }
        let array = try parseProperty(at: arrayStart)
        guard array.kind == "ArrayProperty" else { throw TrainerError.invalidSave("Inventory 类型错误") }
        let declaredCount = try uint32(at: array.valueOffset)
        let elementStruct = try parseProperty(at: array.valueOffset + 4)
        guard elementStruct.kind == "StructProperty", elementStruct.endOffset == array.endOffset else {
            throw TrainerError.invalidSave("Inventory 元素结构错误")
        }

        let aliasMarker = fstringPattern("ItemAlias")
        var outerStarts: [Int] = []
        var cursor = elementStruct.valueOffset
        while let position = find(aliasMarker, from: cursor, to: elementStruct.endOffset) {
            let property = try parseProperty(at: position)
            var valueCursor = property.valueOffset
            let alias = try readFString(at: &valueCursor)
            if alias == "None" { outerStarts.append(position) }
            cursor = property.endOffset
        }
        guard outerStarts.count == Int(declaredCount) else {
            throw TrainerError.invalidSave("库存元素边界与声明数量不一致")
        }

        var ranges: [String: Range<Int>] = [:]
        for index in outerStarts.indices {
            let range = outerStarts[index]..<(index + 1 < outerStarts.count ? outerStarts[index + 1] : elementStruct.endOffset)
            let element = SaveParser(data: Data(data[range]))
            let alias = try element.inventoryElementAlias()
            guard ranges[alias] == nil else { throw TrainerError.invalidSave("库存别名 \(alias) 重复") }
            ranges[alias] = range
        }
        return .init(
            mapProperty: itemMap,
            arrayProperty: array,
            elementStruct: elementStruct,
            declaredCount: declaredCount,
            elementRanges: ranges
        )
    }

    private func inventoryElementAlias() throws -> String {
        let marker = fstringPattern("ItemAlias")
        var cursor = 0
        while let position = find(marker, from: cursor, to: data.count) {
            let property = try parseProperty(at: position)
            var valueCursor = property.valueOffset
            let alias = try readFString(at: &valueCursor)
            if alias != "None" { return alias }
            cursor = property.endOffset
        }
        throw TrainerError.invalidSave("服饰模板缺少 ItemAlias")
    }

    private func inventoryElement(replacingAliasWith alias: String) throws -> Data {
        guard !alias.isEmpty, alias.utf8.count < 256 else {
            throw TrainerError.invalidSave("服饰别名无效")
        }
        guard let instanceStart = find(fstringPattern("ItemInstance")) else {
            throw TrainerError.invalidSave("服饰模板缺少 ItemInstance")
        }
        let instance = try parseProperty(at: instanceStart)
        guard instance.kind == "StructProperty" else {
            throw TrainerError.invalidSave("服饰模板 ItemInstance 类型错误")
        }

        let marker = fstringPattern("ItemAlias")
        var cursor = instance.valueOffset
        var aliasProperty: Property?
        while let position = find(marker, from: cursor, to: instance.endOffset) {
            let property = try parseProperty(at: position)
            var valueCursor = property.valueOffset
            if try readFString(at: &valueCursor) != "None" {
                aliasProperty = property
                break
            }
            cursor = property.endOffset
        }
        guard let aliasProperty else { throw TrainerError.invalidSave("服饰模板缺少实际别名") }

        var changed = data
        let newValue = fstringPattern(alias)
        let delta = newValue.count - aliasProperty.size
        changed.replaceLittleEndian(UInt64(newValue.count), at: aliasProperty.sizeOffset)
        changed.replaceLittleEndian(UInt64(Int64(instance.size) + Int64(delta)), at: instance.sizeOffset)
        changed.replaceSubrange(aliasProperty.valueOffset..<aliasProperty.endOffset, with: newValue)

        for name in ["SavedGuid", "PocketGuid"] {
            let parser = SaveParser(data: changed)
            guard let position = parser.find(parser.fstringPattern(name)),
                  let property = try? parser.parseProperty(at: position),
                  property.kind == "StructProperty", property.size == 16
            else { throw TrainerError.invalidSave("服饰模板缺少 \(name)") }
            changed.replaceSubrange(property.valueOffset..<property.endOffset, with: Self.randomGUIDData())
        }
        return changed
    }

    private static func randomGUIDData() -> Data {
        var value = UUID().uuid
        return withUnsafeBytes(of: &value) { Data($0) }
    }

    private func parseIntProperty(named name: String) throws -> ParsedIntProperty? {
        let marker = fstringPattern(name)
        var positions: [Int] = []
        var cursor = 0
        while let position = find(marker, from: cursor, to: data.count) {
            positions.append(position)
            cursor = position + 1
        }
        guard !positions.isEmpty else { return nil }
        guard positions.count == 1 else { throw TrainerError.invalidSave("\(name) 重复出现") }
        let property = try parseProperty(at: positions[0])
        guard property.kind == "IntProperty", property.size == 4 else {
            throw TrainerError.invalidSave("\(name) 类型错误")
        }
        return .init(name: name, value: try int32(at: property.valueOffset), valueOffset: property.valueOffset)
    }

    private func readFString(at cursor: inout Int) throws -> String {
        let length = Int(try int32(at: cursor))
        cursor += 4
        guard length > 0, cursor + length <= data.count, data[cursor + length - 1] == 0 else {
            throw TrainerError.invalidSave("FString 越界")
        }
        let value = data[cursor..<(cursor + length - 1)]
        cursor += length
        guard let string = String(data: value, encoding: .utf8) else {
            throw TrainerError.invalidSave("FString 不是 UTF-8")
        }
        return string
    }

    private func find(_ pattern: Data, from: Int = 0, to: Int? = nil, backwards: Bool = false) -> Int? {
        let end = min(to ?? data.count, data.count)
        guard from >= 0, from <= end, pattern.count <= end - from else { return nil }
        let options: Data.SearchOptions = backwards ? .backwards : []
        return data.range(of: pattern, options: options, in: from..<end)?.lowerBound
    }

    private func fstringPattern(_ value: String) -> Data {
        var result = Data()
        let raw = Array(value.utf8) + [0]
        result.appendLittleEndian(Int32(raw.count))
        result.append(contentsOf: raw)
        return result
    }

    private func uint32(at offset: Int) throws -> UInt32 {
        guard offset >= 0, offset + 4 <= data.count else { throw TrainerError.invalidSave("UInt32 越界") }
        return UInt32(data[offset])
            | UInt32(data[offset + 1]) << 8
            | UInt32(data[offset + 2]) << 16
            | UInt32(data[offset + 3]) << 24
    }

    private func int32(at offset: Int) throws -> Int32 {
        Int32(bitPattern: try uint32(at: offset))
    }

    private func uint64(at offset: Int) throws -> UInt64 {
        guard offset >= 0, offset + 8 <= data.count else { throw TrainerError.invalidSave("UInt64 越界") }
        return (0..<8).reduce(UInt64(0)) { $0 | UInt64(data[offset + $1]) << UInt64($1 * 8) }
    }
}

public enum CRC32 {
    private static let table: [UInt32] = (0..<256).map { index in
        var value = UInt32(index)
        for _ in 0..<8 {
            value = (value & 1) == 1 ? (value >> 1) ^ 0xEDB8_8320 : value >> 1
        }
        return value
    }

    public static func calculate(_ data: Data, range: Range<Int>) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        for byte in data[range] {
            let index = Int((crc ^ UInt32(byte)) & 0xFF)
            crc = table[index] ^ (crc >> 8)
        }
        return crc ^ 0xFFFF_FFFF
    }
}

extension Data {
    mutating func appendLittleEndian<T: FixedWidthInteger>(_ value: T) {
        var littleEndian = value.littleEndian
        Swift.withUnsafeBytes(of: &littleEndian) { append(contentsOf: $0) }
    }

    mutating func replaceLittleEndian<T: FixedWidthInteger>(_ value: T, at offset: Int) {
        var littleEndian = value.littleEndian
        Swift.withUnsafeBytes(of: &littleEndian) { bytes in
            replaceSubrange(offset..<(offset + MemoryLayout<T>.size), with: bytes)
        }
    }
}
