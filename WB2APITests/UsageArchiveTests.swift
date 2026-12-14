import XCTest
@testable import WB2API

/// 归档账号的用量排除：合计做减法，账号维度直接过滤，模型/时序保持全量。
final class UsageArchiveTests: XCTestCase {
    private func snapshot() throws -> UsageSnapshot {
        let json = """
        {
          "totals": {"requests": 100, "errors": 10, "prompt_tokens": 600,
                     "completion_tokens": 400, "total_tokens": 1000, "credits": 10.0},
          "by_realm": [
            {"key": "cn", "requests": 100, "errors": 10, "total_tokens": 1000, "credits": 10.0}
          ],
          "by_account": [
            {"key": "a", "realm": "cn", "requests": 60, "errors": 6, "total_tokens": 400, "credits": 4.0},
            {"key": "b", "realm": "cn", "requests": 40, "errors": 4, "total_tokens": 600, "credits": 6.0}
          ],
          "by_model": [
            {"key": "m", "requests": 100, "total_tokens": 1000, "credits": 10.0}
          ],
          "series": [
            {"t": "2026-12-14T10", "requests": 100, "total_tokens": 1000}
          ],
          "credit_by_account": [
            {"key": "a", "credits": 4.0},
            {"key": "b", "credits": 6.0}
          ]
        }
        """
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(UsageSnapshot.self, from: Data(json.utf8))
    }

    func testExcludingArchivedAccountSubtractsTotals() throws {
        let filtered = try snapshot().excluding(accounts: ["a"])

        XCTAssertEqual(filtered.totals?.requests, 40)
        XCTAssertEqual(filtered.totals?.errors, 4)
        XCTAssertEqual(filtered.totals?.totalTokens, 600)
        XCTAssertEqual(filtered.totals?.credits ?? -1, 6.0, accuracy: 0.001)
        XCTAssertEqual(filtered.byAccount?.map(\.key), ["b"])
        XCTAssertEqual(filtered.creditByAccount?.map(\.key), ["b"])
        XCTAssertEqual(filtered.byRealm?.first?.requests, 40)
        XCTAssertEqual(filtered.byRealm?.first?.totalTokens, 600)
    }

    func testModelAndSeriesStayGlobal() throws {
        let filtered = try snapshot().excluding(accounts: ["a", "b"])
        XCTAssertEqual(filtered.totals?.requests, 0)
        XCTAssertEqual(filtered.byModel?.first?.requests, 100, "模型维度无法按账号拆分，保持面板全量口径")
        XCTAssertEqual(filtered.series?.first?.requests, 100, "时序维度保持面板全量口径")
    }

    func testEmptyArchiveSetReturnsOriginal() throws {
        let original = try snapshot()
        let filtered = original.excluding(accounts: [])
        XCTAssertEqual(filtered.totals?.requests, 100)
        XCTAssertEqual(filtered.byAccount?.count, 2)
    }

    func testUnknownArchivedUIDIsNoOp() throws {
        let original = try snapshot()
        let filtered = original.excluding(accounts: ["not-in-window"])
        XCTAssertEqual(filtered.totals?.requests, 100)
        XCTAssertEqual(filtered.byAccount?.count, 2)
    }
}
