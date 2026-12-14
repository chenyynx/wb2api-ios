import Foundation

/// 账号列表的筛选维度。
enum AccountFilter: String, CaseIterable, Identifiable, Sendable {
    case all
    case healthy
    case cooling
    case paused
    case disabled
    case unchecked
    case archived

    var id: String { rawValue }

    var name: String {
        switch self {
        case .all: "在用"
        case .healthy: "可用"
        case .cooling: "冷却"
        case .paused: "已暂停"
        case .disabled: "禁用"
        case .unchecked: "未签到"
        case .archived: "已归档"
        }
    }

    var symbol: String {
        switch self {
        case .all: "line.3.horizontal.decrease.circle"
        case .healthy: "checkmark.circle"
        case .cooling: "hourglass"
        case .paused: "pause.circle"
        case .disabled: "nosign"
        case .unchecked: "seal"
        case .archived: "archivebox"
        }
    }

    var isActive: Bool { self != .all }

    func title(count: Int) -> String {
        "\(name)（\(count)）"
    }

    /// 兼容旧调用点：不传归档集合时按「没有归档账号」处理。
    func matches(_ account: Account) -> Bool {
        matches(account, archived: [])
    }

    /// - Parameter archived: 已归档账号的 uid 集合。
    ///   `.all` 只列未归档账号；`.archived` 只列归档账号；
    ///   其余状态筛选都排除归档账号，避免同一个号在两个分类里重复出现。
    func matches(_ account: Account, archived: Set<String>) -> Bool {
        let isArchived = archived.contains(account.uid)
        switch self {
        case .all:
            return !isArchived
        case .archived:
            return isArchived
        case .healthy:
            return !isArchived && account.isHealthy
        case .cooling:
            return !isArchived && account.isCooling
        case .paused:
            return !isArchived && account.isPaused
        case .disabled:
            return !isArchived && account.isDisabled
        case .unchecked:
            return !isArchived && account.checkinDone == false
        }
    }
}
