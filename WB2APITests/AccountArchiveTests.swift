import XCTest
@testable import WB2API

/// 归档策略：失效账号自动归档、手动覆盖、恢复后清理标记。
final class AccountArchiveTests: XCTestCase {
    override func setUp() {
        super.setUp()
        UserDefaults.standard.removeObject(forKey: ArchivedAccounts.archivedKey)
        UserDefaults.standard.removeObject(forKey: ArchivedAccounts.restoredKey)
    }

    private func account(_ json: String) throws -> Account {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(Account.self, from: Data(json.utf8))
    }

    private func disabledAccount(uid: String = "u1") throws -> Account {
        try account(#"{"uid":"\#(uid)","disabled":true,"disabled_reason":"12153 会话失效"}"#)
    }

    func testInvalidAccountsArchiveAutomatically() throws {
        let disabled = try disabledAccount()
        let sessionDead = try account(#"{"uid":"u2","session_dead_fails":2}"#)
        let healthy = try account(#"{"uid":"u3","credits":10}"#)

        let policy = AccountArchivePolicy()
        XCTAssertTrue(policy.isArchived(disabled))
        XCTAssertTrue(policy.isArchived(sessionDead))
        XCTAssertFalse(policy.isArchived(healthy))
        XCTAssertEqual(policy.archivedUIDs(in: [disabled, sessionDead, healthy]), ["u1", "u2"])
    }

    func testManualArchiveAndRestore() throws {
        let healthy = try account(#"{"uid":"u3"}"#)
        let dead = try disabledAccount()

        let archived = AccountArchivePolicy().setting(true, for: healthy)
        XCTAssertTrue(archived.isArchived(healthy), "手动归档健康账号应立即生效")

        let restored = archived.setting(false, for: healthy)
        XCTAssertFalse(restored.isArchived(healthy))

        // 失效账号被手动移出后保持可见（覆盖自动规则）。
        let deadRestored = AccountArchivePolicy().setting(false, for: dead)
        XCTAssertFalse(deadRestored.isArchived(dead))
    }

    func testRestoredMarkClearsWhenAccountBecomesHealthy() throws {
        let dead = try disabledAccount()
        let healthy = try account(#"{"uid":"u1","credits":5}"#)

        let restored = AccountArchivePolicy().setting(false, for: dead)
        XCTAssertFalse(restored.isArchived(dead))

        // 重新登录成功后，覆盖标记应被清掉；下次再失效仍自动归档。
        let pruned = restored.pruning(accounts: [healthy])
        XCTAssertFalse(pruned.isArchived(healthy))
        let deadAgain = try disabledAccount()
        XCTAssertTrue(pruned.isArchived(deadAgain), "恢复健康后标记已清，再失效应重新自动归档")
    }

    func testPruningDropsRemovedAccounts() throws {
        let healthy = try account(#"{"uid":"gone"}"#)
        let policy = AccountArchivePolicy().setting(true, for: healthy)
        XCTAssertTrue(policy.isArchived(healthy))

        let pruned = policy.pruning(accounts: [try account(#"{"uid":"other"}"#)])
        XCTAssertTrue(pruned.manuallyArchived.isEmpty)
    }

    func testEmptyAccountListKeepsPolicy() throws {
        let policy = AccountArchivePolicy().setting(true, for: try account(#"{"uid":"u1"}"#))
        XCTAssertEqual(policy.pruning(accounts: []), policy)
    }

    func testFilterSeparatesArchivedAccounts() throws {
        let dead = try disabledAccount()
        let healthy = try account(#"{"uid":"u3"}"#)
        let archived: Set<String> = ["u1"]

        XCTAssertTrue(AccountFilter.all.matches(healthy, archived: archived))
        XCTAssertFalse(AccountFilter.all.matches(dead, archived: archived))
        XCTAssertTrue(AccountFilter.archived.matches(dead, archived: archived))
        XCTAssertFalse(AccountFilter.archived.matches(healthy, archived: archived))
        // 状态筛选不重复收录归档账号。
        XCTAssertFalse(AccountFilter.disabled.matches(dead, archived: archived))
        XCTAssertTrue(AccountFilter.disabled.matches(dead, archived: []))
    }

    func testOverviewDigestExcludesArchivedAccounts() throws {
        let dead = try disabledAccount()
        let healthy = try account(
            #"{"uid":"u3","credits":100,"success_count":9,"token_usage":{"request_count":10}}"#
        )
        let overview = OverviewResponse(
            accounts: [dead, healthy],
            healthy: 2,
            cooling: 0,
            disabled: 1,
            inFlightFull: 0,
            balanceRefreshSec: nil,
            balanceRefreshedAt: nil,
            modelLocks: nil
        )

        let digest = OverviewDigest(overview: overview)
        XCTAssertEqual(digest.total, 1)
        XCTAssertEqual(digest.healthy, 1)
        XCTAssertEqual(digest.archived, 1)
        XCTAssertEqual(digest.totalCredits, 100)
        XCTAssertEqual(digest.requests, 10)
        XCTAssertEqual(digest.successRate ?? 0, 0.9, accuracy: 0.001)
    }
}
