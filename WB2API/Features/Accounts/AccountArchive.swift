import Foundation

/// 账号归档策略：把登录态失效的账号移出主列表与统计口径。
///
/// 纯值类型，便于单测；`ArchivedAccounts` 负责 UserDefaults 持久化。
///
/// 规则优先级：
/// 1. 手动归档 —— 永远归档（即使账号后来恢复健康）；
/// 2. 手动移出 —— 覆盖自动规则（适合「先修一下试试」的失效号）；
/// 3. 默认 —— `needsLogin`（禁用 / 连续会话失效）自动归档，其余不归档。
struct AccountArchivePolicy: Equatable, Sendable {
    /// 手动归档的 uid。
    var manuallyArchived: Set<String> = []
    /// 手动移出归档的 uid（覆盖「失效即归档」的自动规则）。
    var manuallyRestored: Set<String> = []

    func isArchived(_ account: Account) -> Bool {
        if manuallyArchived.contains(account.uid) { return true }
        if manuallyRestored.contains(account.uid) { return false }
        return account.needsLogin
    }

    func archivedUIDs(in accounts: [Account]) -> Set<String> {
        Set(accounts.filter(isArchived).map(\.uid))
    }

    /// 切换某个账号的归档状态，返回新策略。
    func setting(_ archived: Bool, for account: Account) -> AccountArchivePolicy {
        var next = self
        if archived {
            next.manuallyRestored.remove(account.uid)
            next.manuallyArchived.insert(account.uid)
        } else {
            next.manuallyArchived.remove(account.uid)
            // 失效账号被手动移出后，保持可见，直到它恢复健康（pruning 会清掉标记）。
            if account.needsLogin {
                next.manuallyRestored.insert(account.uid)
            } else {
                next.manuallyRestored.remove(account.uid)
            }
        }
        return next
    }

    /// 清理两类陈旧标记：
    /// - 账号恢复健康后，清掉「手动移出」——下次再失效仍按自动规则归档；
    /// - 已从面板移除的账号，从两个集合里剔掉，避免无限增长。
    /// 账号列表为空时（请求失败）原样返回，不能把标记清空。
    func pruning(accounts: [Account]) -> AccountArchivePolicy {
        guard !accounts.isEmpty else { return self }
        let live = Set(accounts.map(\.uid))
        let healthy = Set(accounts.filter { !$0.needsLogin }.map(\.uid))

        var next = self
        next.manuallyArchived.formIntersection(live)
        next.manuallyRestored.formIntersection(live)
        next.manuallyRestored.subtract(healthy)
        return next
    }
}

/// 归档状态的本地持久化入口。
///
/// 归档是客户端行为：面板只提供账号状态，没有归档字段。
/// 失效账号默认归档；pp 也可以在账号详情里手动归档 / 移出。
enum ArchivedAccounts {
    static let archivedKey = "wb2api.accountArchive.manual"
    static let restoredKey = "wb2api.accountArchive.restored"

    static func load() -> AccountArchivePolicy {
        AccountArchivePolicy(
            manuallyArchived: loadSet(archivedKey),
            manuallyRestored: loadSet(restoredKey)
        )
    }

    static func save(_ policy: AccountArchivePolicy) {
        saveSet(policy.manuallyArchived, key: archivedKey)
        saveSet(policy.manuallyRestored, key: restoredKey)
        // 概览 / 数据页据此刷新，避免切换 Tab 后还显示旧口径。
        NotificationCenter.default.post(name: .archivedAccountsDidChange, object: nil)
    }

    /// 与最新账号列表对齐；有变化才写盘（列表每 20 秒轮询一次）。
    @discardableResult
    static func sync(with accounts: [Account]) -> AccountArchivePolicy {
        let current = load()
        let next = current.pruning(accounts: accounts)
        if next != current { save(next) }
        return next
    }

    @discardableResult
    static func setArchived(_ archived: Bool, for account: Account) -> AccountArchivePolicy {
        let next = load().setting(archived, for: account)
        save(next)
        return next
    }

    static func isArchived(_ account: Account) -> Bool {
        load().isArchived(account)
    }

    static func archivedUIDs(in accounts: [Account]) -> Set<String> {
        load().archivedUIDs(in: accounts)
    }

    // MARK: - 存储

    private static func loadSet(_ key: String) -> Set<String> {
        guard let data = UserDefaults.standard.data(forKey: key),
              let list = try? JSONDecoder().decode([String].self, from: data)
        else { return [] }
        return Set(list)
    }

    private static func saveSet(_ set: Set<String>, key: String) {
        let list = Array(set).sorted()
        if let data = try? JSONEncoder().encode(list) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }
}

extension Notification.Name {
    /// 归档集合发生变化（手动归档 / 移出 / 恢复后清理）。
    static let archivedAccountsDidChange = Notification.Name("wb2api.archivedAccountsDidChange")
}
