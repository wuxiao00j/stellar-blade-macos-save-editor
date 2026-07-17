import Foundation

public enum AppearanceCategory: String, CaseIterable, Identifiable, Sendable {
    case hair = "伊芙发型"
    case adam = "亚当服饰"
    case lily = "莉莉服饰"
    case drone = "无人机外观"

    public var id: String { rawValue }

    public var symbol: String {
        switch self {
        case .hair: "comb.fill"
        case .adam: "person.fill"
        case .lily: "person.crop.circle.fill"
        case .drone: "dot.scope"
        }
    }
}

public struct AppearanceDefinition: Identifiable, Hashable, Sendable {
    public let alias: String
    public let name: String
    public let category: AppearanceCategory

    public var id: String { alias }
}

public enum AppearanceCatalog {
    /// Names are taken from the Simplified Chinese localization shipped with the game.
    public static let all: [AppearanceDefinition] = [
        .init(alias: "Hair_000", name: "星球空降马尾", category: .hair),
        .init(alias: "Hair_001", name: "卡西姆的抉择", category: .hair),
        .init(alias: "Hair_002", name: "最可爱的发型", category: .hair),
        .init(alias: "Hair_003", name: "希雍公主", category: .hair),
        .init(alias: "Hair_004", name: "桃香", category: .hair),
        .init(alias: "Hair_005", name: "哥特时代", category: .hair),
        .init(alias: "Hair_006", name: "女儿的回忆", category: .hair),
        .init(alias: "Hair_007", name: "初恋", category: .hair),
        .init(alias: "Hair_008", name: "武士刀", category: .hair),
        .init(alias: "Hair_009", name: "情人节", category: .hair),
        .init(alias: "Hair_010", name: "卡西姆的招牌发型", category: .hair),
        .init(alias: "Hair_011", name: "假日", category: .hair),
        .init(alias: "Hair_012", name: "创新之作", category: .hair),
        .init(alias: "Hair_Christmas_01", name: "圣诞女孩", category: .hair),
        .init(alias: "Hair_Nier_001", name: "寄叶二号B型发型", category: .hair),
        .init(alias: "Hair_Nier_002", name: "白狐面具发型", category: .hair),
        .init(alias: "Hair_Nier_003", name: "寄叶A型二号发型", category: .hair),
        .init(alias: "Hair_Nikke_01", name: "月下美人", category: .hair),
        .init(alias: "Hair_Nikke_02", name: "高贵典雅", category: .hair),
        .init(alias: "Hair_Nikke_03", name: "标准长发", category: .hair),
        .init(alias: "Hair_Nikke_04", name: "活力刘海", category: .hair),
        .init(alias: "Hair_Nikke_05", name: "初恋", category: .hair),
        .init(alias: "Hair_Nikke_06", name: "潮流双马尾", category: .hair),

        .init(alias: "AdamCostume_001", name: "下水道老鼠", category: .adam),
        .init(alias: "AdamCostume_002", name: "占星师服装", category: .adam),
        .init(alias: "AdamCostume_003", name: "拾荒人", category: .adam),
        .init(alias: "AdamCostume_003_Var2", name: "废品回收人", category: .adam),
        .init(alias: "AdamCostume_004", name: "变色龙", category: .adam),
        .init(alias: "AdamCostume_004_Var2", name: "夜鹰", category: .adam),
        .init(alias: "AdamCostume_Christmas_01", name: "我不是圣诞老人", category: .adam),
        .init(alias: "AdamCostume_Nier_001", name: "艾米尔的头巾", category: .adam),

        .init(alias: "LilyCostume_001", name: "阿尔忒弥斯", category: .lily),
        .init(alias: "LilyCostume_002", name: "占星师外套", category: .lily),
        .init(alias: "LilyCostume_003", name: "忧郁之雨", category: .lily),
        .init(alias: "LilyCostume_003_Var2", name: "雨天", category: .lily),
        .init(alias: "LilyCostume_004", name: "休假日", category: .lily),
        .init(alias: "LilyCostume_004_Var2", name: "休息日", category: .lily),
        .init(alias: "LilyCostume_Nier_001", name: "寄叶九号S型制服", category: .lily),

        .init(alias: "DroneSeal_001", name: "战术包", category: .drone),
        .init(alias: "DroneSeal_002", name: "占星师套装", category: .drone),
        .init(alias: "DroneSeal_002_Var2", name: "铁甲套装", category: .drone),
        .init(alias: "DroneSeal_003", name: "装甲包", category: .drone),
        .init(alias: "DroneSeal_004", name: "兔宝宝套装", category: .drone),
        .init(alias: "DroneSeal_004_Var2", name: "迷你兔套装", category: .drone),
        .init(alias: "DroneSeal_005", name: "毛绒熊熊套装", category: .drone),
        .init(alias: "DroneSeal_Christmas_01", name: "驯鹿鲁道夫套装", category: .drone),
        .init(alias: "DroneSeal_Nier_001", name: "辅助机042套装", category: .drone),
    ]
}
