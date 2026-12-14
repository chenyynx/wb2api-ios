import Combine
import SwiftUI

/// 「数据」Tab：一张主摘要卡 + 分组条形图 + 历史入口。
///
/// 归档账号（登录态失效）不参与统计：合计与账号排行按客户端减法排除，
/// 模型 / 趋势维度面板只提供全局聚合，保持全量口径并在页脚说明。
struct DataView: View {
    @Environment(\.appTheme) private var theme

    @Environment(SessionStore.self) private var session
    @State private var loader = Loader<UsageSnapshot>()
    @State private var dimension: UsageDimension = .account
    /// 排行口径持久化：默认按积分消耗，直接回答「哪个模型最烧积分」。
    @AppStorage("wb2api.usageMetric") private var metric: UsageMetric = .credits
    @State private var range: UsageRange = .days7
    /// 已归档账号的 uid（从 overview 快照里读，用于排除统计）。
    @State private var archivedUIDs: Set<String> = []

    /// 排除归档账号后的展示用快照。
    private var snapshot: UsageSnapshot? {
        loader.value?.excluding(accounts: archivedUIDs)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: Metrics.l) {
                    UsageRangePicker(selection: $range)

                    if let error = loader.error {
                        ErrorBanner(message: error, retry: retry)
                    }

                    DataUsageSummaryCard(
                        range: range,
                        totals: snapshot?.totals,
                        isRefreshing: loader.isLoading
                    )

                    if isInitialLoading {
                        LoadingSkeleton(rows: 4)
                    } else if let snapshot {
                        DataBreakdownSection(
                            dimension: $dimension,
                            metric: $metric,
                            snapshot: snapshot
                        )
                        if !archivedUIDs.isEmpty {
                            archivedNote
                        }
                        DataHistoryLinks()
                    } else if loader.error == nil {
                        ContentUnavailableView {
                            Label("暂无用量数据", systemImage: "chart.bar.xaxis")
                        } description: {
                            Text("先在面板产生一次请求，或下拉刷新。")
                        }
                        .glassCard()
                    }
                }
                .padding(.horizontal, Metrics.m)
                .padding(.top, Metrics.s)
                .padding(.bottom, Metrics.tabBarClearance)
            }
            .scrollIndicators(.hidden)
            .background {
                LinearGradient(
                    colors: [theme.soft.opacity(0.7), Color.clear],
                    startPoint: .top,
                    endPoint: .center
                )
                .ignoresSafeArea()
            }
            .background(.background)
            .navigationTitle("数据")
            .refreshable { await load() }
            .task(id: range) { await load() }
            .onReceive(NotificationCenter.default.publisher(for: .archivedAccountsDidChange)) { _ in
                Task { await load() }
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("刷新", systemImage: "arrow.clockwise", action: refresh)
                        .disabled(loader.isLoading)
                }
            }
            .navigationDestination(for: DataRoute.self) { route in
                switch route {
                case .creditHistory: CreditHistoryView()
                case .balanceHistory: BalanceHistoryView()
                }
            }
        }
    }

    // MARK: - 派生

    private var isInitialLoading: Bool {
        loader.isLoading && loader.value == nil
    }

    /// 归档账号的说明：数字口径要讲清楚，避免和面板网页对不上。
    private var archivedNote: some View {
        Label(
            "已排除 \(archivedUIDs.count) 个归档账号：请求 / Token / 积分合计与账号排行不含它们；延迟、缓存命中、模型与趋势仍为面板全量口径。",
            systemImage: "archivebox"
        )
        .font(.caption2)
        .foregroundStyle(.tertiary)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, Metrics.xs)
    }

    // MARK: - 动作

    private func load() async {
        guard let client = session.client() else { return }
        // 归档状态来自账号快照；失败不影响用量读取（只是不排除）。
        if let overview = try? await client.overview() {
            archivedUIDs = ArchivedAccounts.archivedUIDs(in: overview.accounts)
        }
        if let window = range.window() {
            await loader.load(force: true) {
                try await client.usage(from: window.from, to: window.to)
            }
        } else {
            await loader.load(force: true) {
                try await client.usage(hours: range.hours)
            }
        }
    }

    private func refresh() {
        Task { await load() }
    }

    private func retry() {
        loader.clearError()
        Task { await load() }
    }
}

#Preview {
    DataView()
        .environment(SessionStore())
}
