import Foundation
import Testing
@testable import TrainerCore

struct SaveParserTests {
    private func liveSaveURL() throws -> URL {
        try SaveService().findSaveURL()
    }

    @Test func parsesCurrentSaveAndValidatesCRC() throws {
        let snapshot = try SaveService().loadSnapshot(from: liveSaveURL())
        #expect(snapshot.isCRCValid)
        #expect(snapshot.inventory.count > 80)
        #expect(snapshot.inventory["BodyCore"] != nil)
        #expect(snapshot.inventory["ETC_Item_VendingMachineCoin"] != nil)
        #expect(snapshot.inventory["Money_Nier"] != nil)
        #expect(snapshot.inventory["Money_Nikke"] != nil)
        #expect(snapshot.intProperties["SPLevel"] != nil)
    }

    @Test func editsTemporaryCopyAndCreatesBackup() throws {
        let source = try liveSaveURL()
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let copy = directory.appendingPathComponent("StellarBladeSave00.sav")
        try FileManager.default.copyItem(at: source, to: copy)

        let service = SaveService(gameRunningCheck: { false })
        let before = try service.loadSnapshot(from: copy)
        let oldValue = try #require(before.inventory["ETC_Item_VendingMachineCoin"]?.count)
        let target = oldValue == UInt32.max ? oldValue - 1 : oldValue + 1
        let backup = try service.apply(
            [.inventory(alias: "ETC_Item_VendingMachineCoin", value: target)],
            to: copy
        )
        let after = try service.loadSnapshot(from: copy)
        #expect(after.inventory["ETC_Item_VendingMachineCoin"]?.count == target)
        #expect(after.inventory["ETC_Item_VendingMachineCoin"]?.chargeCount == target)
        #expect(FileManager.default.fileExists(atPath: backup.path))
    }

    @Test func editsSkillExperienceOnTemporaryCopy() throws {
        let source = try liveSaveURL()
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let copy = directory.appendingPathComponent("StellarBladeSave00.sav")
        try FileManager.default.copyItem(at: source, to: copy)

        let service = SaveService(gameRunningCheck: { false })
        let before = try service.loadSnapshot(from: copy)
        let originalLevel = try #require(before.intProperties["SPLevel"]?.value)
        let current = try #require(before.intProperties["SPExp"]?.value)
        let target: Int32 = current == 99_000 ? 98_999 : 99_000
        _ = try service.apply([.intProperty(name: "SPExp", value: target)], to: copy)
        let after = try service.loadSnapshot(from: copy)
        #expect(after.intProperties["SPExp"]?.value == target)
        #expect(after.intProperties["SPLevel"]?.value == originalLevel)
        #expect(after.isCRCValid)
    }

    @Test func deletesIndividualAndAllBackupsWithoutTouchingSave() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let saveURL = directory.appendingPathComponent("StellarBladeSave00.sav")
        try Data("current save".utf8).write(to: saveURL)
        let backupDirectory = directory.appendingPathComponent("CodexBackups", isDirectory: true)
        try FileManager.default.createDirectory(at: backupDirectory, withIntermediateDirectories: true)
        let first = backupDirectory.appendingPathComponent("StellarBladeSave00.first.sav.bak")
        let second = backupDirectory.appendingPathComponent("StellarBladeSave00.second.sav.bak")
        let unrelated = backupDirectory.appendingPathComponent("keep.txt")
        try Data("first".utf8).write(to: first)
        try Data("second".utf8).write(to: second)
        try Data("keep".utf8).write(to: unrelated)

        let service = SaveService(gameRunningCheck: { false })
        #expect(try service.listBackups(for: saveURL).count == 2)
        try service.deleteBackup(first, for: saveURL)
        #expect(!FileManager.default.fileExists(atPath: first.path))
        #expect(try service.listBackups(for: saveURL).count == 1)
        #expect(try service.deleteAllBackups(for: saveURL) == 1)
        #expect(try service.listBackups(for: saveURL).isEmpty)
        #expect(FileManager.default.fileExists(atPath: unrelated.path))
        #expect(FileManager.default.fileExists(atPath: saveURL.path))
    }

    @Test func editsMicroMaterialsAndDamagedWeaponCoreOnTemporaryCopy() throws {
        let definitions = Dictionary(uniqueKeysWithValues: TrainerDefinition.builtIn.map { ($0.id, $0) })
        #expect(definitions["micro-drive"]?.field == .inventory(alias: "Money_JunkIron_A"))
        #expect(definitions["micro-motor"]?.field == .inventory(alias: "Money_JunkIron_B"))
        #expect(definitions["micro-coil"]?.field == .inventory(alias: "Money_JunkIron_C"))
        #expect(definitions["damaged-weapon-core"]?.field == .inventory(alias: "WeaponCore_Damaged"))

        let source = try liveSaveURL()
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let copy = directory.appendingPathComponent("StellarBladeSave00.sav")
        try FileManager.default.copyItem(at: source, to: copy)

        let service = SaveService(gameRunningCheck: { false })
        let before = try service.loadSnapshot(from: copy)
        let aliases = ["Money_JunkIron_A", "Money_JunkIron_B", "Money_JunkIron_C", "WeaponCore_Damaged"]
        var changes: [SaveChange] = []
        var targets: [String: UInt32] = [:]
        for alias in aliases {
            let current = try #require(before.inventory[alias]?.count)
            let target = current == UInt32.max ? current - 1 : current + 1
            targets[alias] = target
            changes.append(.inventory(alias: alias, value: target))
        }

        _ = try service.apply(changes, to: copy)
        let after = try service.loadSnapshot(from: copy)
        for alias in aliases {
            #expect(after.inventory[alias]?.count == targets[alias])
            #expect(after.inventory[alias]?.chargeCount == targets[alias])
        }
        #expect(after.isCRCValid)
    }

    @Test func insertsMissingCosmeticRecordOnTemporaryCopy() throws {
        let source = try liveSaveURL()
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let copy = directory.appendingPathComponent("StellarBladeSave00.sav")
        try FileManager.default.copyItem(at: source, to: copy)

        let service = SaveService(gameRunningCheck: { false })
        let before = try service.loadSnapshot(from: copy)
        let alias = "BS_CodexParserTest"
        #expect(before.inventory[alias] == nil)
        _ = try service.unlockOutfits([alias], to: copy)
        let after = try service.loadSnapshot(from: copy)
        #expect(after.inventory.count == before.inventory.count + 1)
        #expect(after.inventory[alias]?.count == 1)
        #expect(after.isCRCValid)
    }

    @Test func removesCompleteInventoryRecordsAndPreservesOtherValues() throws {
        let source = try liveSaveURL()
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let copy = directory.appendingPathComponent("StellarBladeSave00.sav")
        try FileManager.default.copyItem(at: source, to: copy)

        let service = SaveService(gameRunningCheck: { false })
        let aliases = ["BS_CodexRemoval_A", "Hair_CodexRemoval_B", "FaceAccessory_CodexRemoval_C"]
        _ = try service.unlockOutfits(aliases, to: copy)
        let before = try service.loadSnapshot(from: copy)
        let nierCurrency = before.inventory["Money_Nier"]?.count
        let nikkeCurrency = before.inventory["Money_Nikke"]?.count
        let skillLevel = before.intProperties["SPLevel"]?.value
        let skillExperience = before.intProperties["SPExp"]?.value

        let backup = try service.removeInventoryItems(aliases, from: copy)
        let after = try service.loadSnapshot(from: copy)
        #expect(aliases.allSatisfy { after.inventory[$0] == nil })
        #expect(after.inventory.count == before.inventory.count - aliases.count)
        #expect(after.inventory["Money_Nier"]?.count == nierCurrency)
        #expect(after.inventory["Money_Nikke"]?.count == nikkeCurrency)
        #expect(after.intProperties["SPLevel"]?.value == skillLevel)
        #expect(after.intProperties["SPExp"]?.value == skillExperience)
        #expect(after.isCRCValid)
        #expect(FileManager.default.fileExists(atPath: backup.path))
    }

    @Test func dlcShopRepairListCoversOnlyShopCosmetics() {
        #expect(DLCShopCosmetics.aliases.count == 23)
        #expect(Set(DLCShopCosmetics.aliases).count == DLCShopCosmetics.aliases.count)
        #expect(!DLCShopCosmetics.aliases.contains("Money_Nier"))
        #expect(!DLCShopCosmetics.aliases.contains("Money_Nikke"))
        #expect(!DLCShopCosmetics.aliases.contains("Fish_Nikke_Glasses"))
        #expect(DLCShopCosmetics.aliases.allSatisfy { alias in
            alias.hasPrefix("BS_Nier_")
                || alias.hasPrefix("BS_Nikke_")
                || alias.hasPrefix("Hair_Nier_")
                || alias.hasPrefix("Hair_Nikke_")
                || alias == "FaceAccessory_Nier_001"
                || alias == "AdamCostume_Nier_001"
                || alias == "LilyCostume_Nier_001"
                || alias == "DroneSeal_Nier_001"
        })
    }

    @Test func outfitCatalogMatchesCurrentItemTableSizeAndUnlocksSeveralRecords() throws {
        #expect(OutfitCatalog.all.count == 116)
        #expect(Set(OutfitCatalog.all.map(\.alias)).count == OutfitCatalog.all.count)
        #expect(OutfitCatalog.all.allSatisfy { !$0.alias.hasPrefix("BS_Nier_") && !$0.alias.hasPrefix("BS_Nikke_") })

        let source = try liveSaveURL()
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let copy = directory.appendingPathComponent("StellarBladeSave00.sav")
        try FileManager.default.copyItem(at: source, to: copy)

        let service = SaveService(gameRunningCheck: { false })
        let before = try service.loadSnapshot(from: copy)
        let additions = ["BS_CodexTest_A", "BS_CodexTest_B", "BS_CodexTest_C"]
        #expect(additions.allSatisfy { before.inventory[$0] == nil })
        _ = try service.unlockOutfits(additions, to: copy)
        let after = try service.loadSnapshot(from: copy)
        #expect(after.inventory.count == before.inventory.count + additions.count)
        for alias in additions {
            #expect(after.inventory[alias]?.count == 1)
        }
        #expect(after.isCRCValid)
    }

    @Test func appearanceCatalogAndSixCategoryInsertionAreValid() throws {
        #expect(AppearanceCatalog.all.count == 78)
        #expect(Set(AppearanceCatalog.all.map(\.alias)).count == AppearanceCatalog.all.count)
        #expect(AppearanceCatalog.all.count { $0.category == .hair } == 14)
        #expect(AppearanceCatalog.all.count { $0.category == .faceAccessory } == 19)
        #expect(AppearanceCatalog.all.count { $0.category == .earring } == 24)
        #expect(AppearanceCatalog.all.count { $0.category == .adam } == 7)
        #expect(AppearanceCatalog.all.count { $0.category == .lily } == 6)
        #expect(AppearanceCatalog.all.count { $0.category == .drone } == 8)
        #expect(AppearanceCatalog.all.allSatisfy {
            !$0.alias.contains("_Nier_") && !$0.alias.hasPrefix("Hair_Nikke_")
        })

        let source = try liveSaveURL()
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let copy = directory.appendingPathComponent("StellarBladeSave00.sav")
        try FileManager.default.copyItem(at: source, to: copy)

        let service = SaveService(gameRunningCheck: { false })
        let additions = [
            "Hair_CodexTest",
            "FaceAccessory_CodexTest",
            "Earring_CodexTest",
            "AdamCostume_CodexTest",
            "LilyCostume_CodexTest",
            "DroneSeal_CodexTest",
        ]
        let before = try service.loadSnapshot(from: copy)
        #expect(additions.allSatisfy { before.inventory[$0] == nil })
        _ = try service.unlockAppearances(additions, to: copy)
        let after = try service.loadSnapshot(from: copy)
        #expect(after.inventory.count == before.inventory.count + additions.count)
        for alias in additions {
            #expect(after.inventory[alias]?.count == 1)
        }
        #expect(after.isCRCValid)
    }
}
