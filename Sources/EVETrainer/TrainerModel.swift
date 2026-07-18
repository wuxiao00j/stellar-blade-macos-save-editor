import Foundation
import Observation
import TrainerCore

struct EditableTrainerItem: Identifiable {
    let definition: TrainerDefinition
    var currentValue: Int64?
    var targetValue: String
    var isSelected: Bool

    var id: String { definition.id }
}

@MainActor
@Observable
final class TrainerModel {
    private let service: SaveService
    private let locationStore: SaveLocationStore

    var snapshot: SaveSnapshot?
    var items: [EditableTrainerItem]
    var selectedOutfitAliases: Set<String> = []
    var outfitSearch = ""
    var selectedAppearanceAliases: Set<String> = []
    var appearanceSearch = ""
    var backups: [URL] = []
    var isGameRunning = false
    var isBusy = false
    var statusMessage = "等待读取存档"
    var errorMessage: String?
    var lastBackupURL: URL?
    var isChoosingSave = false

    init(
        service: SaveService = SaveService(),
        locationStore: SaveLocationStore = SaveLocationStore()
    ) {
        self.service = service
        self.locationStore = locationStore
        self.items = TrainerDefinition.builtIn.map {
            EditableTrainerItem(
                definition: $0,
                currentValue: nil,
                targetValue: String($0.suggestedValue),
                isSelected: false
            )
        }
    }

    var selectedCount: Int { items.count(where: \.isSelected) }

    var ownedOutfitAliases: Set<String> {
        guard let snapshot else { return [] }
        return Set(OutfitCatalog.all.lazy.map(\.alias).filter { snapshot.inventory[$0] != nil })
    }

    var filteredOutfits: [OutfitDefinition] {
        let query = outfitSearch.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return OutfitCatalog.all }
        return OutfitCatalog.all.filter {
            $0.name.localizedCaseInsensitiveContains(query)
                || $0.alias.localizedCaseInsensitiveContains(query)
                || $0.collection.localizedCaseInsensitiveContains(query)
        }
    }

    var pendingOutfitCount: Int {
        selectedOutfitAliases.subtracting(ownedOutfitAliases).count
    }

    var ownedAppearanceAliases: Set<String> {
        guard let snapshot else { return [] }
        return Set(AppearanceCatalog.all.lazy.map(\.alias).filter { snapshot.inventory[$0] != nil })
    }

    var filteredAppearances: [AppearanceDefinition] {
        let query = appearanceSearch.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return AppearanceCatalog.all }
        return AppearanceCatalog.all.filter {
            $0.name.localizedCaseInsensitiveContains(query)
                || $0.alias.localizedCaseInsensitiveContains(query)
                || $0.category.rawValue.localizedCaseInsensitiveContains(query)
        }
    }

    var pendingAppearanceCount: Int {
        selectedAppearanceAliases.subtracting(ownedAppearanceAliases).count
    }

    var detectedDLCShopCosmeticAliases: [String] {
        guard let snapshot else { return [] }
        return DLCShopCosmetics.aliases.filter { snapshot.inventory[$0] != nil }
    }

    func items(in category: TrainerCategory) -> [EditableTrainerItem] {
        items.filter { $0.definition.category == category }
    }

    func index(for id: String) -> Int? {
        items.firstIndex { $0.id == id }
    }

    func reload() async {
        guard let saveURL = locationStore.resolvedURL() else {
            snapshot = nil
            statusMessage = "请选择游戏存档"
            errorMessage = nil
            isChoosingSave = true
            return
        }
        await load(saveURL)
    }

    private func load(_ saveURL: URL) async {
        isBusy = true
        errorMessage = nil
        let accessing = saveURL.startAccessingSecurityScopedResource()
        defer {
            if accessing { saveURL.stopAccessingSecurityScopedResource() }
            isBusy = false
        }
        do {
            let result = try await Task.detached { [service] in
                let snapshot = try service.loadSnapshot(from: saveURL)
                let running = service.isGameRunning()
                let backups = try service.listBackups(for: snapshot.saveURL)
                return (snapshot, running, backups)
            }.value
            snapshot = result.0
            selectedOutfitAliases = ownedOutfitAliases
            selectedAppearanceAliases = ownedAppearanceAliases
            isGameRunning = result.1
            backups = result.2
            for index in items.indices {
                let current = result.0.value(for: items[index].definition.field)
                items[index].currentValue = current
                if let current {
                    items[index].targetValue = items[index].definition.field.isIncrementing
                        ? String(items[index].definition.suggestedValue)
                        : String(current)
                }
                items[index].isSelected = false
            }
            statusMessage = "已读取 \(result.0.inventory.count) 项库存"
        } catch {
            errorMessage = error.localizedDescription
            statusMessage = "读取失败"
        }
    }

    func selectSaveURL(_ url: URL) async {
        guard url.lastPathComponent == "StellarBladeSave00.sav" else {
            errorMessage = "请选择 StellarBladeSave00.sav"
            statusMessage = "存档选择无效"
            return
        }
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        do {
            _ = try await Task.detached { [service] in
                try service.loadSnapshot(from: url)
            }.value
            try locationStore.remember(url)
            isChoosingSave = false
            await load(url)
        } catch {
            errorMessage = error.localizedDescription
            statusMessage = "存档选择无效"
        }
    }

    func selectAutomaticallyDetectedSave() async {
        do {
            let url = try await Task.detached { [service] in try service.findSaveURL() }.value
            await selectSaveURL(url)
        } catch {
            errorMessage = "自动查找失败，请手动选择 StellarBladeSave00.sav"
            isChoosingSave = true
        }
    }

    func resetSaveLocation() {
        locationStore.clear()
        snapshot = nil
        backups = []
        selectedOutfitAliases = []
        selectedAppearanceAliases = []
        statusMessage = "请重新选择游戏存档"
        isChoosingSave = true
    }

    func setOutfit(_ alias: String, selected: Bool) {
        if ownedOutfitAliases.contains(alias) { return }
        if selected {
            selectedOutfitAliases.insert(alias)
        } else {
            selectedOutfitAliases.remove(alias)
        }
    }

    func selectAllMissingOutfits() {
        selectedOutfitAliases.formUnion(OutfitCatalog.all.map(\.alias))
    }

    func clearPendingOutfits() {
        selectedOutfitAliases = ownedOutfitAliases
    }

    func unlockSelectedOutfits() async {
        guard let snapshot else { return }
        let aliases = Array(selectedOutfitAliases.subtracting(ownedOutfitAliases))
        guard !aliases.isEmpty else {
            errorMessage = "请先勾选至少一件未拥有的服饰"
            return
        }
        errorMessage = nil
        isBusy = true
        do {
            lastBackupURL = try await Task.detached { [service] in
                try service.unlockOutfits(aliases, to: snapshot.saveURL)
            }.value
            statusMessage = "已解锁 \(aliases.count) 件服饰，并自动备份"
            await reload()
        } catch {
            errorMessage = error.localizedDescription
        }
        isBusy = false
    }

    func setAppearance(_ alias: String, selected: Bool) {
        if ownedAppearanceAliases.contains(alias) { return }
        if selected {
            selectedAppearanceAliases.insert(alias)
        } else {
            selectedAppearanceAliases.remove(alias)
        }
    }

    func selectAllMissingAppearances(in category: AppearanceCategory? = nil) {
        let aliases = AppearanceCatalog.all.lazy
            .filter { category == nil || $0.category == category }
            .map(\.alias)
        selectedAppearanceAliases.formUnion(aliases)
    }

    func clearPendingAppearances() {
        selectedAppearanceAliases = ownedAppearanceAliases
    }

    func unlockSelectedAppearances() async {
        guard let snapshot else { return }
        let aliases = Array(selectedAppearanceAliases.subtracting(ownedAppearanceAliases))
        guard !aliases.isEmpty else {
            errorMessage = "请先勾选至少一个未拥有的外观"
            return
        }
        errorMessage = nil
        isBusy = true
        do {
            lastBackupURL = try await Task.detached { [service] in
                try service.unlockAppearances(aliases, to: snapshot.saveURL)
            }.value
            statusMessage = "已解锁 \(aliases.count) 个外观，并自动备份"
            await reload()
        } catch {
            errorMessage = error.localizedDescription
        }
        isBusy = false
    }

    func repairDLCShop() async {
        guard let snapshot else { return }
        let aliases = detectedDLCShopCosmeticAliases
        guard !aliases.isEmpty else {
            errorMessage = "当前存档中没有需要清除的 DLC 商店外观"
            return
        }
        errorMessage = nil
        isBusy = true
        do {
            lastBackupURL = try await Task.detached { [service] in
                try service.removeInventoryItems(aliases, from: snapshot.saveURL)
            }.value
            statusMessage = "已清除 \(aliases.count) 个 DLC 外观库存记录，请进游戏商店正常购买"
            await reload()
        } catch {
            errorMessage = error.localizedDescription
        }
        isBusy = false
    }

    func chooseSuggestedValues(in category: TrainerCategory) {
        for index in items.indices where items[index].definition.category == category {
            guard items[index].currentValue != nil else { continue }
            items[index].targetValue = String(items[index].definition.suggestedValue)
            items[index].isSelected = true
        }
    }

    func applySelected() async {
        guard let snapshot else { return }
        errorMessage = nil
        var changes: [SaveChange] = []
        do {
            for item in items where item.isSelected {
                guard item.currentValue != nil else { throw TrainerError.fieldMissing(item.definition.subtitle) }
                guard let value = Int64(item.targetValue), value >= 0 else {
                    throw TrainerError.verificationFailed("\(item.definition.title) 的目标值无效")
                }
                switch item.definition.field {
                case .inventory(let alias):
                    guard value <= Int64(UInt32.max) else {
                        throw TrainerError.verificationFailed("\(item.definition.title) 超过 UInt32 范围")
                    }
                    changes.append(.inventory(alias: alias, value: UInt32(value)))
                case .intProperty(let name):
                    guard value <= Int64(Int32.max) else {
                        throw TrainerError.verificationFailed("\(item.definition.title) 超过 Int32 范围")
                    }
                    changes.append(.intProperty(name: name, value: Int32(value)))
                case .incrementingIntProperty(let name):
                    guard let current = item.currentValue,
                          value <= Int64(Int32.max) - current else {
                        throw TrainerError.verificationFailed("\(item.definition.title) 超过 Int32 范围")
                    }
                    changes.append(.intProperty(name: name, value: Int32(current + value)))
                }
            }
            guard !changes.isEmpty else {
                errorMessage = "请先勾选至少一个项目"
                return
            }
            isBusy = true
            let backup = try await Task.detached { [service] in
                try service.apply(changes, to: snapshot.saveURL)
            }.value
            lastBackupURL = backup
            statusMessage = "修改成功，已自动备份"
            await reload()
        } catch {
            errorMessage = error.localizedDescription
        }
        isBusy = false
    }

    func restore(_ backupURL: URL) async {
        guard let saveURL = snapshot?.saveURL else { return }
        errorMessage = nil
        isBusy = true
        do {
            lastBackupURL = try await Task.detached { [service] in
                try service.restore(backupURL, to: saveURL)
            }.value
            statusMessage = "备份恢复成功"
            await reload()
        } catch {
            errorMessage = error.localizedDescription
        }
        isBusy = false
    }

    func deleteBackup(_ backupURL: URL) async {
        guard let saveURL = snapshot?.saveURL else { return }
        errorMessage = nil
        isBusy = true
        do {
            let updated = try await Task.detached { [service] in
                try service.deleteBackup(backupURL, for: saveURL)
                return try service.listBackups(for: saveURL)
            }.value
            backups = updated
            statusMessage = "已删除 1 份备份"
        } catch {
            errorMessage = error.localizedDescription
        }
        isBusy = false
    }

    func deleteAllBackups() async {
        guard let saveURL = snapshot?.saveURL else { return }
        errorMessage = nil
        isBusy = true
        do {
            let deletedCount = try await Task.detached { [service] in
                try service.deleteAllBackups(for: saveURL)
            }.value
            backups = []
            statusMessage = "已删除 \(deletedCount) 份备份"
        } catch {
            errorMessage = error.localizedDescription
        }
        isBusy = false
    }
}
