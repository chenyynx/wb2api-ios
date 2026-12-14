import Foundation

extension UsageSnapshot {
    /// 排除归档账号后的用量快照。
    ///
    /// 面板只提供聚合结果，没有按账号过滤的参数，因此这里做客户端减法：
    /// - 合计：从 `totals` 里减掉被排除账号在 `by_account` 中的聚合值；
    /// - 按账号 / 积分按账号：直接过滤；
    /// - 按域：按账号的 realm 汇总后从对应域减去；
    /// - 按模型 / 时序：面板只给全局聚合，无法按账号拆分，保持原样。
    func excluding(accounts uids: Set<String>) -> UsageSnapshot {
        guard !uids.isEmpty else { return self }

        let accounts = byAccount ?? []
        let dropped = accounts.filter { uids.contains($0.key ?? "") }
        guard !dropped.isEmpty else { return self }

        let droppedCredits = (creditByAccount ?? []).filter { uids.contains($0.key ?? "") }
        let droppedByRealm = Dictionary(grouping: dropped) { $0.realm ?? "" }

        return UsageSnapshot(
            totals: totals?.subtracting(dropped),
            byRealm: (byRealm ?? []).map { group in
                guard let realmDropped = droppedByRealm[group.key ?? ""], !realmDropped.isEmpty else {
                    return group
                }
                return group.subtracting(realmDropped)
            },
            byAccount: accounts.filter { !uids.contains($0.key ?? "") },
            byModel: byModel,
            series: series,
            creditByAccount: (creditByAccount ?? []).filter { !uids.contains($0.key ?? "") },
            creditByModel: creditByModel
        )
    }
}

private extension UsageTotals {
    /// 从合计里减去若干账号的聚合值。缺失字段按 0 处理，结果不为负。
    /// prompt/completion/cache 这些细分字段面板没有按账号给出，保持原值。
    func subtracting(_ groups: [UsageGroup]) -> UsageTotals {
        func sum(_ keyPath: KeyPath<UsageGroup, Int?>) -> Int {
            groups.reduce(0) { $0 + ($1[keyPath: keyPath] ?? 0) }
        }
        let droppedCredits = groups.reduce(0.0) { $0 + ($1.credits ?? 0) }

        return UsageTotals(
            requests: max(0, (requests ?? 0) - sum(\.requests)),
            errors: max(0, (errors ?? 0) - sum(\.errors)),
            promptTokens: promptTokens,
            completionTokens: completionTokens,
            totalTokens: max(0, (totalTokens ?? 0) - sum(\.totalTokens)),
            cacheHitTokens: cacheHitTokens,
            avgLatencyMs: avgLatencyMs,
            avgTokensPerSecond: avgTokensPerSecond,
            credits: credits.map { max(0, $0 - droppedCredits) },
            creditsPer1mTokens: creditsPer1mTokens,
            cacheHitRate: cacheHitRate
        )
    }
}

private extension UsageGroup {
    /// 从一个聚合行里减去若干行（同维度）的数值。质量类字段（延迟）保持原值。
    func subtracting(_ groups: [UsageGroup]) -> UsageGroup {
        func sum(_ keyPath: KeyPath<UsageGroup, Int?>) -> Int {
            groups.reduce(0) { $0 + ($1[keyPath: keyPath] ?? 0) }
        }
        let droppedCredits = groups.reduce(0.0) { $0 + ($1.credits ?? 0) }

        return UsageGroup(
            key: key,
            extra: extra,
            nickname: nickname,
            realm: realm,
            requests: max(0, (requests ?? 0) - sum(\.requests)),
            errors: max(0, (errors ?? 0) - sum(\.errors)),
            totalTokens: max(0, (totalTokens ?? 0) - sum(\.totalTokens)),
            credits: credits.map { max(0, $0 - droppedCredits) },
            avgLatencyMs: avgLatencyMs
        )
    }
}
