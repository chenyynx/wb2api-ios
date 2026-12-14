import Foundation
import Observation

/// 账号列表的数据、筛选与单号操作。
@MainActor
@Observable
final class AccountsModel {
    private let loader = Loader<OverviewResponse>()

    var query = ""
    var filter: AccountFilter = .all
    var toast: Toast?
    private(set) var busyUIDs: Set<String> = []
    /// 覆盖「同步上游余额 + 重拉 overview」整段；按钮转圈用它，别只看 loader.isLoading
    private(set) var isReloading = false
    /// 当前归档策略与派生出的 uid 集合。
    private(set) var archive = AccountArchivePolicy()
    private(set) var archivedUIDs: Set<String> = []

    var accounts: [Account] { loader.value?.accounts ?? [] }
    var isLoading: Bool { loader.isLoading }
    var error: String? { loader.error }
    var lastUpdated: Date? { loader.lastUpdated }

    var archivedCount: Int { archivedUIDs.count }

    var isSearching: Bool {
        !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// 搜索 + 筛选后的结果，顺序沿用面板返回顺序。
    /// 搜索时「在用」会连归档账号一起搜——否则失效号像被删掉一样找不到。
    var filtered: [Account] {
        let keyword = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return accounts.filter { account in
            let matchesKeyword = keyword.isEmpty
                || account.displayName.localizedCaseInsensitiveContains(keyword)
                || account.uid.localizedCaseInsensitiveContains(keyword)
            guard matchesKeyword else { return false }
            if filter == .all && !keyword.isEmpty { return true }
            return filter.matches(account, archived: archivedUIDs)
        }
    }

    var emptyTitle: String {
        switch filter {
        case .archived: return "没有已归档账号"
        case .all: return accounts.isEmpty ? "还没有账号" : "没有在用账号"
        default: return "没有符合条件的账号"
        }
    }

    var emptyIcon: String {
        filter == .archived ? "archivebox" : "person.2.slash"
    }

    var emptyMessage: String {
        switch filter {
        case .archived:
            return "登录态失效的账号会自动收进这里；也可以在账号详情里手动归档。"
        case .all:
            return accounts.isEmpty
                ? "在网页端登录 WorkBuddy 账号后，下拉刷新即可出现"
                : "失效账号都收进归档了，点下方入口查看。"
        default:
            return "换个筛选条件，或把筛选切回「在用」"
        }
    }

    func count(for option: AccountFilter) -> Int {
        accounts.filter { option.matches($0, archived: archivedUIDs) }.count
    }

    func isArchived(_ account: Account) -> Bool {
        archivedUIDs.contains(account.uid)
    }

    // MARK: 读取

    func refreshIfStale(after interval: TimeInterval = 3, using client: APIClient?) async {
        if loader.isLoading { return }
        if let last = loader.lastUpdated, Date().timeIntervalSince(last) < interval { return }
        await load(using: client)
    }

    /// - Parameter syncBalance: 用户主动刷新时为 true——先让后端查一轮上游余额，
    ///   否则面板缓存的积分不会变。节流期内跳过上游同步但仍然重拉 overview。
    /// - Parameter force: 动作完成后必须传入 true——否则遇到进行中的轮询会被跳过，
    ///   列表看起来「操作了但状态没变」。
    func load(using client: APIClient?, syncBalance: Bool = false, force: Bool = false) async {
        guard let client else {
            toast = Toast(kind: .failure, text: "尚未配置服务器地址")
            return
        }
        if syncBalance {
            isReloading = true
            await BalanceSync.refreshAll(client: client)
        }
        defer { if syncBalance { isReloading = false } }
        // 主动刷新 / 动作后重读都强制重发，不被进行中的轮询挡掉
        await loader.load(force: syncBalance || force) { try await client.overview() }
        refreshArchive()
        guard syncBalance else { return }
        if let error = loader.error {
            toast = Toast(kind: .failure, text: error)
        } else {
            toast = Toast(kind: .info, text: "已刷新账号状态")
        }
    }

    /// 与最新账号列表对齐归档标记（自动清理已移除 / 已恢复的账号）。
    private func refreshArchive() {
        guard let list = loader.value?.accounts else { return }
        archive = ArchivedAccounts.sync(with: list)
        archivedUIDs = archive.archivedUIDs(in: list)
    }

    // MARK: 单号操作

    /// 归档 / 移出归档。归档后不计入概览与数据统计。
    func toggleArchive(_ account: Account) {
        let target = !isArchived(account)
        archive = ArchivedAccounts.setArchived(target, for: account)
        archivedUIDs = archive.archivedUIDs(in: accounts)
        toast = Toast(
            kind: .info,
            text: target
                ? "\(account.displayName) 已归档，不计入统计"
                : "\(account.displayName) 已移出归档"
        )
    }

    func perform(_ command: AccountCommand, on account: Account, using client: APIClient?) async {
        guard let client else {
            toast = Toast(kind: .failure, text: "尚未配置服务器地址")
            return
        }
        guard !busyUIDs.contains(account.uid) else { return }

        busyUIDs.insert(account.uid)
        defer { _ = busyUIDs.remove(account.uid) }

        do {
            let outcome = ActionOutcome(try await client.accountAction(account.uid, action: command.rawValue))
            guard outcome.ok else {
                toast = Toast(
                    kind: .failure,
                    text: "\(command.title)失败：\(outcome.message ?? "服务器拒绝了该操作")"
                )
                return
            }
            toast = Toast(
                kind: .success,
                text: outcome.message ?? "\(account.displayName) · \(command.title)已提交"
            )
            // 强制重读：复活 / 恢复后必须立刻反映到列表状态
            await load(using: client, force: true)
        } catch {
            toast = Toast(kind: .failure, text: "\(command.title)失败：\(error.humanMessage)")
        }
    }
}
