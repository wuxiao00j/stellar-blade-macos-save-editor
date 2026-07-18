import SwiftUI
import TrainerCore
import UniformTypeIdentifiers

enum SidebarDestination: Hashable {
    case overview
    case category(TrainerCategory)
    case outfits
    case appearances
    case backups
    case saveLocation
}

struct ContentView: View {
    @State private var model: TrainerModel
    @State private var selection: SidebarDestination? = .overview

    init(model: TrainerModel = TrainerModel()) {
        _model = State(initialValue: model)
    }

    var body: some View {
        NavigationSplitView {
            sidebar
                .navigationSplitViewColumnWidth(min: 210, ideal: 230, max: 270)
        } detail: {
            detail
                .frame(minWidth: 680, minHeight: 560)
        }
        .tint(.cyan)
        .background(Color.black.opacity(0.94))
        .task { await model.reload() }
        .fileImporter(
            isPresented: $model.isChoosingSave,
            allowedContentTypes: [UTType(filenameExtension: "sav") ?? .data],
            allowsMultipleSelection: false
        ) { result in
            guard case .success(let urls) = result, let url = urls.first else { return }
            Task { await model.selectSaveURL(url) }
        }
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                StatusPill(isRunning: model.isGameRunning)
                Button {
                    Task { await model.reload() }
                } label: {
                    Label("重新读取", systemImage: "arrow.clockwise")
                }
                .disabled(model.isBusy)
                .accessibilityIdentifier("reloadSave")
            }
        }
    }

    private var sidebar: some View {
        List(selection: $selection) {
            Section {
                Label("总览", systemImage: "gauge.with.dots.needle.67percent")
                    .tag(SidebarDestination.overview)
            }
            Section("修改项目") {
                ForEach(TrainerCategory.allCases) { category in
                    Label(category.rawValue, systemImage: category.symbol)
                        .tag(SidebarDestination.category(category))
                }
                Label("服饰解锁", systemImage: "tshirt.fill")
                    .tag(SidebarDestination.outfits)
                Label("外观解锁", systemImage: "wand.and.stars")
                    .tag(SidebarDestination.appearances)
            }
            Section("安全") {
                Label("备份与恢复", systemImage: "clock.arrow.circlepath")
                    .tag(SidebarDestination.backups)
                Label("存档位置", systemImage: "externaldrive.fill")
                    .tag(SidebarDestination.saveLocation)
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .bottom) {
            VStack(alignment: .leading, spacing: 4) {
                Text("EVE SAVE TRAINER")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.cyan)
                Text("存档模式 · CRC32 安全写入")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(.ultraThinMaterial)
        }
    }

    @ViewBuilder
    private var detail: some View {
        switch selection ?? .overview {
        case .overview:
            OverviewView(model: model)
        case .category(let category):
            CategoryEditorView(model: model, category: category)
        case .outfits:
            OutfitEditorView(model: model)
        case .appearances:
            AppearanceEditorView(model: model)
        case .backups:
            BackupView(model: model)
        case .saveLocation:
            SaveLocationView(model: model)
        }
    }
}

struct OverviewView: View {
    let model: TrainerModel
    @State private var isConfirmingDLCRepair = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                HeaderView(
                    eyebrow: "STELLAR BLADE · MAC",
                    title: "伊芙存档修改器",
                    subtitle: "关闭游戏后修改，自动备份并验证存档校验。"
                )
                if let error = model.errorMessage {
                    ErrorBanner(message: error)
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 210), spacing: 14)], spacing: 14) {
                    MetricCard(title: "游戏状态", value: model.isGameRunning ? "运行中" : "已退出", symbol: model.isGameRunning ? "exclamationmark.triangle.fill" : "checkmark.shield.fill", color: model.isGameRunning ? .orange : .green)
                    MetricCard(title: "库存条目", value: model.snapshot.map { String($0.inventory.count) } ?? "—", symbol: "shippingbox.fill", color: .cyan)
                    MetricCard(title: "CRC32", value: model.snapshot?.isCRCValid == true ? "有效" : "—", symbol: "checkmark.seal.fill", color: .mint)
                    MetricCard(title: "自动备份", value: "\(model.backups.count) 份", symbol: "clock.fill", color: .purple)
                }
                GroupBox {
                    VStack(alignment: .leading, spacing: 12) {
                        InfoRow(label: "状态", value: model.statusMessage)
                        InfoRow(label: "存档", value: model.snapshot?.saveURL.path ?? "尚未找到")
                        if let date = model.snapshot?.modifiedAt {
                            InfoRow(label: "最后修改", value: date.formatted(date: .numeric, time: .standard))
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(6)
                } label: {
                    Label("当前存档", systemImage: "externaldrive.fill")
                }
                GroupBox {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("用于修复 v0.7 或更早版本直接写入 DLC 外观后，商店显示“已拥有”但外观库没有登记的问题。此操作会保留星之泪和骨头扳手。")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                        HStack {
                            Text("检测到 \(model.detectedDLCShopCosmeticAliases.count) 个 DLC 外观库存记录")
                                .font(.callout.monospacedDigit())
                            Spacer()
                            Button("修复 DLC 商店", role: .destructive) {
                                isConfirmingDLCRepair = true
                            }
                            .disabled(
                                model.isBusy
                                    || model.isGameRunning
                                    || model.detectedDLCShopCosmeticAliases.isEmpty
                            )
                            .accessibilityIdentifier("repairDLCShop")
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(6)
                } label: {
                    Label("DLC 商店修复", systemImage: "wrench.and.screwdriver.fill")
                }
                HStack(spacing: 12) {
                    Button {
                        Task { await model.reload() }
                    } label: {
                        Label("读取最新存档", systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(model.isBusy)
                    Text("修改前必须正常保存并退出《剑星》。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(28)
        }
        .overlay { if model.isBusy { BusyOverlay() } }
        .confirmationDialog(
            "清除 DLC 商店外观库存记录？",
            isPresented: $isConfirmingDLCRepair,
            titleVisibility: .visible
        ) {
            Button("清除 \(model.detectedDLCShopCosmeticAliases.count) 个记录", role: .destructive) {
                Task { await model.repairDLCShop() }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("仅在使用旧版修改器提前解锁 DLC 外观后使用。若这些外观是你在游戏商店正常购买的，请取消。修改前会自动备份存档。")
        }
    }
}

struct CategoryEditorView: View {
    let model: TrainerModel
    let category: TrainerCategory

    private var rows: [EditableTrainerItem] { model.items(in: category) }

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 14) {
                HeaderView(
                    eyebrow: "SAVE PARAMETERS",
                    title: category.rawValue,
                    subtitle: category == .skill
                        ? "修改 SPExp 技能经验；进入游戏后获取一次技能经验，让游戏按自身规则结算技能点。"
                        : "勾选要修改的项目，输入目标数值后统一应用。"
                )
                if model.isGameRunning {
                    WarningBanner(message: "游戏正在运行，写入功能已锁定。请保存并退出游戏后重新读取。")
                }
                if let error = model.errorMessage { ErrorBanner(message: error) }
                HStack {
                    Button("推荐值全选") { model.chooseSuggestedValues(in: category) }
                    Spacer()
                    Text("已选择 \(model.selectedCount) 项")
                        .font(.callout.monospacedDigit())
                        .foregroundStyle(.secondary)
                    Button {
                        Task { await model.applySelected() }
                    } label: {
                        Label("应用修改", systemImage: "bolt.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(model.isBusy || model.isGameRunning || model.selectedCount == 0)
                    .keyboardShortcut(.return, modifiers: [.command])
                    .accessibilityIdentifier("applyChanges")
                }
            }
            .padding(24)

            Divider()

            List {
                ForEach(rows) { row in
                    if let index = model.index(for: row.id) {
                        TrainerItemRow(
                            item: row,
                            isSelected: Binding(
                                get: { model.items[index].isSelected },
                                set: { model.items[index].isSelected = $0 }
                            ),
                            targetValue: Binding(
                                get: { model.items[index].targetValue },
                                set: { model.items[index].targetValue = $0 }
                            )
                        )
                    }
                }
            }
            .listStyle(.inset)
        }
        .overlay { if model.isBusy { BusyOverlay() } }
    }
}

struct BackupView: View {
    let model: TrainerModel
    @State private var backupToDelete: URL?
    @State private var isConfirmingDeleteAll = false

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HeaderView(
                eyebrow: "SAFETY NET",
                title: "备份与恢复",
                subtitle: "每次写入前都会保存一份原始存档。恢复前也会再次备份当前文件。"
            )
            if let error = model.errorMessage { ErrorBanner(message: error) }
            if !model.backups.isEmpty {
                HStack {
                    Text("共 \(model.backups.count) 份备份")
                        .font(.callout.monospacedDigit())
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("清空全部备份", role: .destructive) {
                        isConfirmingDeleteAll = true
                    }
                    .disabled(model.isBusy)
                }
            }
            if model.backups.isEmpty {
                ContentUnavailableView("暂无备份", systemImage: "clock.arrow.circlepath", description: Text("第一次应用修改后会自动出现。"))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(model.backups, id: \.path) { backup in
                    HStack(spacing: 12) {
                        Image(systemName: "doc.badge.clock")
                            .foregroundStyle(.purple)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(backup.lastPathComponent)
                                .font(.callout.monospaced())
                            Text(backup.deletingLastPathComponent().path)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Spacer()
                        Button("恢复") {
                            Task { await model.restore(backup) }
                        }
                        .disabled(model.isBusy || model.isGameRunning)
                        Button("删除", role: .destructive) {
                            backupToDelete = backup
                        }
                        .disabled(model.isBusy)
                    }
                    .padding(.vertical, 6)
                }
                .listStyle(.inset)
            }
        }
        .padding(24)
        .overlay { if model.isBusy { BusyOverlay() } }
        .confirmationDialog(
            "删除这份备份？",
            isPresented: Binding(
                get: { backupToDelete != nil },
                set: { if !$0 { backupToDelete = nil } }
            ),
            titleVisibility: .visible
        ) {
            if let backupToDelete {
                Button("删除 \(backupToDelete.lastPathComponent)", role: .destructive) {
                    let selected = backupToDelete
                    self.backupToDelete = nil
                    Task { await model.deleteBackup(selected) }
                }
            }
            Button("取消", role: .cancel) { backupToDelete = nil }
        } message: {
            Text("删除后不能从修改器恢复，但不会影响当前游戏存档。")
        }
        .confirmationDialog(
            "清空全部备份？",
            isPresented: $isConfirmingDeleteAll,
            titleVisibility: .visible
        ) {
            Button("删除全部 \(model.backups.count) 份备份", role: .destructive) {
                Task { await model.deleteAllBackups() }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("全部备份将永久删除，当前游戏存档不会被删除。")
        }
    }
}

struct OutfitEditorView: View {
    let model: TrainerModel

    private let collections = ["伊芙服饰", "节日服饰"]

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 14) {
                HeaderView(
                    eyebrow: "OUTFIT COLLECTION",
                    title: "服饰解锁",
                    subtitle: "勾选未拥有的服饰，点击保存后写入存档。已拥有服饰不会被删除或重复写入。"
                )
                if model.isGameRunning {
                    WarningBanner(message: "游戏正在运行，请保存并退出游戏后再解锁服饰。")
                }
                if let error = model.errorMessage { ErrorBanner(message: error) }
                HStack(spacing: 10) {
                    TextField(
                        "搜索服饰名称或编号",
                        text: Binding(
                            get: { model.outfitSearch },
                            set: { model.outfitSearch = $0 }
                        )
                    )
                        .textFieldStyle(.roundedBorder)
                        .frame(maxWidth: 320)
                    Button("全选未拥有") { model.selectAllMissingOutfits() }
                    Button("清除待解锁") { model.clearPendingOutfits() }
                    Spacer()
                    Text("待解锁 \(model.pendingOutfitCount) 件")
                        .font(.callout.monospacedDigit())
                        .foregroundStyle(.secondary)
                    Button {
                        Task { await model.unlockSelectedOutfits() }
                    } label: {
                        Label("保存并解锁", systemImage: "checkmark.circle.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(model.pendingOutfitCount == 0 || model.isBusy || model.isGameRunning)
                }
            }
            .padding(24)

            Divider()

            if model.snapshot == nil {
                ContentUnavailableView(
                    "尚未读取存档",
                    systemImage: "externaldrive.badge.questionmark",
                    description: Text("请先在“存档位置”中选择 StellarBladeSave00.sav。")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(collections, id: \.self) { collection in
                        let outfits = model.filteredOutfits.filter { $0.collection == collection }
                        if !outfits.isEmpty {
                            Section(collection) {
                                ForEach(outfits) { outfit in
                                    OutfitRow(model: model, outfit: outfit)
                                }
                            }
                        }
                    }
                }
                .listStyle(.inset)
            }
        }
        .overlay { if model.isBusy { BusyOverlay() } }
    }
}

private struct OutfitRow: View {
    let model: TrainerModel
    let outfit: OutfitDefinition

    private var isOwned: Bool { model.ownedOutfitAliases.contains(outfit.alias) }

    var body: some View {
        Toggle(
            isOn: Binding(
                get: { isOwned || model.selectedOutfitAliases.contains(outfit.alias) },
                set: { model.setOutfit(outfit.alias, selected: $0) }
            )
        ) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(outfit.name)
                        .font(.headline)
                    Text(outfit.alias)
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if isOwned {
                    Text("已拥有")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.green)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(.green.opacity(0.12), in: Capsule())
                }
            }
        }
        .toggleStyle(.checkbox)
        .disabled(isOwned)
        .padding(.vertical, 5)
    }
}

struct AppearanceEditorView: View {
    let model: TrainerModel
    @State private var selectedCategory: AppearanceCategory = .hair

    private var rows: [AppearanceDefinition] {
        model.filteredAppearances.filter { $0.category == selectedCategory }
    }

    private var ownedCount: Int {
        AppearanceCatalog.all.count {
            $0.category == selectedCategory && model.ownedAppearanceAliases.contains($0.alias)
        }
    }

    private var categoryCount: Int {
        AppearanceCatalog.all.count { $0.category == selectedCategory }
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 14) {
                HeaderView(
                    eyebrow: "APPEARANCE COLLECTION",
                    title: "外观解锁",
                    subtitle: "解锁非 DLC 的伊芙发型、眼镜/面饰、耳饰、亚当与莉莉服饰、无人机外观。NieR/NIKKE 商店外观已排除。"
                )
                if model.isGameRunning {
                    WarningBanner(message: "游戏正在运行，请保存并退出游戏后再解锁外观。")
                }
                if let error = model.errorMessage { ErrorBanner(message: error) }

                Picker("外观分类", selection: $selectedCategory) {
                    ForEach(AppearanceCategory.allCases) { category in
                        Label(category.rawValue, systemImage: category.symbol)
                            .tag(category)
                    }
                }
                .pickerStyle(.segmented)

                HStack(spacing: 10) {
                    TextField(
                        "搜索中文名称或编号",
                        text: Binding(
                            get: { model.appearanceSearch },
                            set: { model.appearanceSearch = $0 }
                        )
                    )
                    .textFieldStyle(.roundedBorder)
                    .frame(maxWidth: 300)
                    Button("全选本组") {
                        model.selectAllMissingAppearances(in: selectedCategory)
                    }
                    Button("清除待解锁") { model.clearPendingAppearances() }
                    Spacer()
                    Text("已拥有 \(ownedCount)/\(categoryCount) · 待解锁 \(model.pendingAppearanceCount)")
                        .font(.callout.monospacedDigit())
                        .foregroundStyle(.secondary)
                    Button {
                        Task { await model.unlockSelectedAppearances() }
                    } label: {
                        Label("保存并解锁", systemImage: "checkmark.circle.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(model.pendingAppearanceCount == 0 || model.isBusy || model.isGameRunning)
                    .accessibilityIdentifier("unlockAppearances")
                }
            }
            .padding(24)

            Divider()

            if model.snapshot == nil {
                ContentUnavailableView(
                    "尚未读取存档",
                    systemImage: "externaldrive.badge.questionmark",
                    description: Text("请先在“存档位置”中选择 StellarBladeSave00.sav。")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if rows.isEmpty {
                ContentUnavailableView.search(text: model.appearanceSearch)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(rows) { appearance in
                    AppearanceRow(model: model, appearance: appearance)
                }
                .listStyle(.inset)
            }
        }
        .overlay { if model.isBusy { BusyOverlay() } }
    }
}

private struct AppearanceRow: View {
    let model: TrainerModel
    let appearance: AppearanceDefinition

    private var isOwned: Bool { model.ownedAppearanceAliases.contains(appearance.alias) }

    var body: some View {
        Toggle(
            isOn: Binding(
                get: { isOwned || model.selectedAppearanceAliases.contains(appearance.alias) },
                set: { model.setAppearance(appearance.alias, selected: $0) }
            )
        ) {
            HStack(spacing: 12) {
                Image(systemName: appearance.category.symbol)
                    .foregroundStyle(.cyan)
                    .frame(width: 24)
                VStack(alignment: .leading, spacing: 3) {
                    Text(appearance.name)
                        .font(.headline)
                    Text(appearance.alias)
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if isOwned {
                    Text("已拥有")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.green)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(.green.opacity(0.12), in: Capsule())
                }
            }
        }
        .toggleStyle(.checkbox)
        .disabled(isOwned)
        .padding(.vertical, 5)
    }
}

struct SaveLocationView: View {
    let model: TrainerModel

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            HeaderView(
                eyebrow: "SAVE LOCATION",
                title: "存档位置",
                subtitle: "首次使用时选择存档，修改器会记住该位置。换了安装方式、Wine 容器或账号时可在这里重选。"
            )
            if let error = model.errorMessage { ErrorBanner(message: error) }
            GroupBox {
                VStack(alignment: .leading, spacing: 12) {
                    InfoRow(label: "当前文件", value: model.snapshot?.saveURL.path ?? "尚未选择")
                    InfoRow(label: "文件名", value: model.snapshot?.saveURL.lastPathComponent ?? "StellarBladeSave00.sav")
                    InfoRow(label: "读取状态", value: model.statusMessage)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(6)
            } label: {
                Label("已配置存档", systemImage: "externaldrive.fill.badge.checkmark")
            }
            HStack(spacing: 12) {
                Button {
                    model.isChoosingSave = true
                } label: {
                    Label("选择存档文件", systemImage: "folder")
                }
                .buttonStyle(.borderedProminent)
                Button {
                    Task { await model.selectAutomaticallyDetectedSave() }
                } label: {
                    Label("自动查找应用宝存档", systemImage: "sparkle.magnifyingglass")
                }
                Button("清除并重选") { model.resetSaveLocation() }
                    .disabled(model.snapshot == nil)
            }
            Text("只接受 StellarBladeSave00.sav。实际写入前仍会检查 EVAS/GVAS 文件头和 CRC32。")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Spacer()
        }
        .padding(28)
        .overlay { if model.isBusy { BusyOverlay() } }
    }
}

#Preview {
    ContentView()
        .frame(width: 1_080, height: 720)
}
