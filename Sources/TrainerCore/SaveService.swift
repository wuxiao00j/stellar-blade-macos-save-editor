import AppKit
import Foundation

public struct SaveService: Sendable {
    private let gameRunningCheck: @Sendable () -> Bool

    public init() {
        self.gameRunningCheck = SaveService.detectGameRunning
    }

    public init(gameRunningCheck: @escaping @Sendable () -> Bool) {
        self.gameRunningCheck = gameRunningCheck
    }

    public func findSaveURL() throws -> URL {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let root = home.appendingPathComponent(
            "Library/Application Support/com.tencent.yybmac.wine.engine/wine/drive_c/users/tencentyyb/AppData/Local/SB/Saved/SaveGames",
            isDirectory: true
        )
        guard let enumerator = FileManager.default.enumerator(
            at: root,
            includingPropertiesForKeys: [.contentModificationDateKey, .isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else { throw TrainerError.saveNotFound }
        var candidates: [(URL, Date)] = []
        for case let url as URL in enumerator where url.lastPathComponent == "StellarBladeSave00.sav" {
            let values = try? url.resourceValues(forKeys: [.contentModificationDateKey, .isRegularFileKey])
            if values?.isRegularFile == true { candidates.append((url, values?.contentModificationDate ?? .distantPast)) }
        }
        guard let newest = candidates.max(by: { $0.1 < $1.1 }) else { throw TrainerError.saveNotFound }
        return newest.0
    }

    public func loadSnapshot(from saveURL: URL? = nil) throws -> SaveSnapshot {
        let url = try saveURL ?? findSaveURL()
        let data = try Data(contentsOf: url)
        let values = try url.resourceValues(forKeys: [.contentModificationDateKey])
        let snapshot = try SaveParser(data: data).parse(
            saveURL: url,
            modifiedAt: values.contentModificationDate ?? .distantPast
        )
        guard snapshot.isCRCValid else { throw TrainerError.invalidSave("CRC32 校验失败") }
        return snapshot
    }

    public func isGameRunning() -> Bool {
        gameRunningCheck()
    }

    private static func detectGameRunning() -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/pgrep")
        process.arguments = ["-f", "SB-Win64-Shipping.exe"]
        process.standardOutput = Pipe()
        process.standardError = Pipe()
        do {
            try process.run()
            process.waitUntilExit()
            return process.terminationStatus == 0
        } catch {
            return false
        }
    }

    @discardableResult
    public func apply(_ changes: [SaveChange], to saveURL: URL) throws -> URL {
        guard !isGameRunning() else { throw TrainerError.gameIsRunning }
        let original = try Data(contentsOf: saveURL)
        let values = try saveURL.resourceValues(forKeys: [.contentModificationDateKey])
        let snapshot = try SaveParser(data: original).parse(
            saveURL: saveURL,
            modifiedAt: values.contentModificationDate ?? .distantPast
        )
        guard snapshot.isCRCValid else { throw TrainerError.invalidSave("原始 CRC32 校验失败") }
        var changed = original
        for change in changes {
            switch change {
            case .inventory(let alias, let value):
                guard let item = snapshot.inventory[alias] else { throw TrainerError.fieldMissing(alias) }
                changed.replaceLittleEndian(value, at: item.countOffset)
                if let offset = item.chargeCountOffset { changed.replaceLittleEndian(value, at: offset) }
            case .intProperty(let name, let value):
                guard let property = snapshot.intProperties[name] else { throw TrainerError.fieldMissing(name) }
                changed.replaceLittleEndian(value, at: property.valueOffset)
            }
        }
        let crc = CRC32.calculate(changed, range: 8..<(changed.count - 4))
        changed.replaceLittleEndian(crc, at: changed.count - 4)
        let backupURL = try createBackup(of: saveURL)
        try changed.write(to: saveURL, options: .atomic)

        let verified = try loadSnapshot(from: saveURL)
        for change in changes {
            switch change {
            case .inventory(let alias, let value):
                guard verified.inventory[alias]?.count == value else {
                    throw TrainerError.verificationFailed(alias)
                }
            case .intProperty(let name, let value):
                guard verified.intProperties[name]?.value == value else {
                    throw TrainerError.verificationFailed(name)
                }
            }
        }
        return backupURL
    }

    @discardableResult
    public func unlockOutfits(_ aliases: [String], to saveURL: URL) throws -> URL {
        try unlockInventoryCosmetics(
            aliases,
            to: saveURL,
            emptySelectionMessage: "所选服饰均已拥有"
        )
    }

    @discardableResult
    public func unlockAppearances(_ aliases: [String], to saveURL: URL) throws -> URL {
        try unlockInventoryCosmetics(
            aliases,
            to: saveURL,
            emptySelectionMessage: "所选外观均已拥有"
        )
    }

    @discardableResult
    public func removeInventoryItems(_ aliases: [String], from saveURL: URL) throws -> URL {
        guard !isGameRunning() else { throw TrainerError.gameIsRunning }
        let original = try Data(contentsOf: saveURL)
        let values = try saveURL.resourceValues(forKeys: [.contentModificationDateKey])
        let snapshot = try SaveParser(data: original).parse(
            saveURL: saveURL,
            modifiedAt: values.contentModificationDate ?? .distantPast
        )
        guard snapshot.isCRCValid else { throw TrainerError.invalidSave("原始 CRC32 校验失败") }
        let present = Array(Set(aliases)).filter { snapshot.inventory[$0] != nil }.sorted()
        guard !present.isEmpty else { throw TrainerError.verificationFailed("所选库存条目均不存在") }

        var changed = try SaveParser(data: original).removingInventoryItems(aliases: present)
        let crc = CRC32.calculate(changed, range: 8..<(changed.count - 4))
        changed.replaceLittleEndian(crc, at: changed.count - 4)
        let backupURL = try createBackup(of: saveURL, suffix: "before-inventory-removal")
        try changed.write(to: saveURL, options: .atomic)

        let verified = try loadSnapshot(from: saveURL)
        for alias in present where verified.inventory[alias] != nil {
            throw TrainerError.verificationFailed("未能删除 \(alias)")
        }
        guard verified.inventory.count == snapshot.inventory.count - present.count else {
            throw TrainerError.verificationFailed("删除后的库存条目数量不正确")
        }
        return backupURL
    }

    private func unlockInventoryCosmetics(
        _ aliases: [String],
        to saveURL: URL,
        emptySelectionMessage: String
    ) throws -> URL {
        guard !isGameRunning() else { throw TrainerError.gameIsRunning }
        let original = try Data(contentsOf: saveURL)
        let values = try saveURL.resourceValues(forKeys: [.contentModificationDateKey])
        let snapshot = try SaveParser(data: original).parse(
            saveURL: saveURL,
            modifiedAt: values.contentModificationDate ?? .distantPast
        )
        guard snapshot.isCRCValid else { throw TrainerError.invalidSave("原始 CRC32 校验失败") }
        let missing = Array(Set(aliases)).filter { snapshot.inventory[$0] == nil }.sorted()
        guard !missing.isEmpty else { throw TrainerError.verificationFailed(emptySelectionMessage) }
        guard let template = OutfitCatalog.all.lazy.map(\.alias).first(where: {
            snapshot.inventory[$0] != nil
        }) else { throw TrainerError.fieldMissing("可复制的服饰记录") }

        var changed = try SaveParser(data: original).addingInventoryItems(
            aliases: missing,
            templateAlias: template
        )
        let crc = CRC32.calculate(changed, range: 8..<(changed.count - 4))
        changed.replaceLittleEndian(crc, at: changed.count - 4)
        let backupURL = try createBackup(of: saveURL)
        try changed.write(to: saveURL, options: .atomic)

        let verified = try loadSnapshot(from: saveURL)
        for alias in missing where verified.inventory[alias]?.count != 1 {
            throw TrainerError.verificationFailed(alias)
        }
        return backupURL
    }

    public func listBackups(for saveURL: URL) throws -> [URL] {
        let directory = saveURL.deletingLastPathComponent().appendingPathComponent("CodexBackups", isDirectory: true)
        guard FileManager.default.fileExists(atPath: directory.path) else { return [] }
        return try FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles]
        )
        .filter { $0.pathExtension == "bak" }
        .sorted {
            let left = (try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            let right = (try? $1.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            return left > right
        }
    }

    public func deleteBackup(_ backupURL: URL, for saveURL: URL) throws {
        let directory = saveURL.deletingLastPathComponent()
            .appendingPathComponent("CodexBackups", isDirectory: true)
            .standardizedFileURL
            .resolvingSymlinksInPath()
        let candidate = backupURL.standardizedFileURL.resolvingSymlinksInPath()
        guard candidate.deletingLastPathComponent().path == directory.path,
              candidate.pathExtension == "bak" else {
            throw TrainerError.verificationFailed("只能删除当前存档的 CodexBackups 备份")
        }
        try FileManager.default.removeItem(at: candidate)
    }

    @discardableResult
    public func deleteAllBackups(for saveURL: URL) throws -> Int {
        let backups = try listBackups(for: saveURL)
        for backup in backups {
            try deleteBackup(backup, for: saveURL)
        }
        return backups.count
    }

    @discardableResult
    public func restore(_ backupURL: URL, to saveURL: URL) throws -> URL {
        guard !isGameRunning() else { throw TrainerError.gameIsRunning }
        let backupData = try Data(contentsOf: backupURL)
        _ = try SaveParser(data: backupData).parse(saveURL: backupURL, modifiedAt: Date())
        let safetyBackup = try createBackup(of: saveURL, suffix: "before-restore")
        try backupData.write(to: saveURL, options: .atomic)
        _ = try loadSnapshot(from: saveURL)
        return safetyBackup
    }

    private func createBackup(of saveURL: URL, suffix: String? = nil) throws -> URL {
        let directory = saveURL.deletingLastPathComponent().appendingPathComponent("CodexBackups", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmssZ"
        let extra = suffix.map { ".\($0)" } ?? ""
        let filename = "StellarBladeSave00.\(formatter.string(from: Date()))\(extra).sav.bak"
        let backupURL = directory.appendingPathComponent(filename)
        try FileManager.default.copyItem(at: saveURL, to: backupURL)
        return backupURL
    }
}
