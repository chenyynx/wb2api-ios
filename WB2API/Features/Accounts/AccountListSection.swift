import SwiftUI

/// 账号列表主体：骨架 / 空态 / 卡片集合。
///
/// 原来用 `List` —— List 会把 `glassEffect` 压平，同一张玻璃卡在概览（ScrollView）
/// 里是通透的，在账号页却发灰。这里改成和概览一致：ScrollView + LazyVStack。
/// 行操作（签到/复活/暂停/禁用/归档）保留在长按菜单里。
struct AccountListSection: View {
    @Environment(\.appTheme) private var theme

    let model: AccountsModel
    let zoomNamespace: Namespace.ID
    var onReload: () -> Void
    var onOpen: (Account) -> Void
    var onRelogin: (Account) -> Void
    var onCommand: (AccountCommand, Account) -> Void
    var onToggleArchive: (Account) -> Void = { _ in }
    var onShowArchived: () -> Void = {}
    var onResetFilter: () -> Void = {}
    /// 已忽略登录提醒的账号集合（父层持有，长按切换后写回 UserDefaults）。
    @State private var ignoredWarnings: Set<String> = IgnoredWarnings.load()

    private func toggleIgnore(_ account: Account) {
        if ignoredWarnings.contains(account.uid) {
            IgnoredWarnings.restore(account.uid)
            ignoredWarnings.remove(account.uid)
        } else {
            IgnoredWarnings.ignore(account.uid)
            ignoredWarnings.insert(account.uid)
        }
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: Metrics.s) {
                if let message = model.error {
                    ErrorBanner(message: message, retry: onReload)
                }

                if model.isLoading && model.accounts.isEmpty {
                    LoadingSkeleton(rows: 6)
                } else if model.filtered.isEmpty {
                    AccountsEmptyState(
                        isSearching: model.isSearching,
                        query: model.query,
                        title: model.emptyTitle,
                        systemImage: model.emptyIcon,
                        message: model.emptyMessage,
                        isFiltered: model.filter != .all
                    ) {
                        onResetFilter()
                    }

                    if model.filter == .all && model.archivedCount > 0 {
                        archivedFooter
                    }
                } else {
                    updateStamp

                    ForEach(model.filtered) { account in
                        AccountListRow(
                            account: account,
                            isBusy: model.busyUIDs.contains(account.uid),
                            warningIgnored: ignoredWarnings.contains(account.uid),
                            isArchived: model.isArchived(account),
                            namespace: zoomNamespace,
                            onOpen: { onOpen(account) },
                            onRelogin: { onRelogin(account) }
                        ) { command in
                            onCommand(command, account)
                        } onToggleIgnore: {
                            toggleIgnore(account)
                        } onToggleArchive: {
                            onToggleArchive(account)
                        }
                    }

                    if model.filter == .all && model.archivedCount > 0 && !model.isSearching {
                        archivedFooter
                    }
                }
            }
            .padding(.horizontal, Metrics.m)
            .padding(.bottom, Metrics.xl)
        }
        .scrollIndicators(.hidden)
        // 与概览同款暖紫渐变：玻璃需要背后的颜色才通透。
        .background {
            LinearGradient(
                colors: [theme.soft.opacity(0.9), Color.clear],
                startPoint: .top,
                endPoint: .center
            )
            .ignoresSafeArea()
        }
        .background(.background)
        .navigationTitle("账号")
    }

    /// 「全部」列表底部的归档入口：让归档账号不占主列表，但随时可查。
    private var archivedFooter: some View {
        Button(action: onShowArchived) {
            HStack(spacing: Metrics.s) {
                Image(systemName: "archivebox")
                    .foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 2) {
                    Text("已归档 \(model.archivedCount) 个账号")
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(.primary)
                    Text("归档账号不参与概览与数据统计")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(Metrics.m)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .glassCard(padding: 0, cornerRadius: Metrics.radiusM)
        .padding(.top, Metrics.xs)
        .accessibilityHint("查看已归档账号")
    }

    private var updateStamp: some View {
        HStack(spacing: Metrics.xs) {
            Image(systemName: "clock.arrow.circlepath")
            Text("更新于 \(updateText)")
            Spacer()
        }
        .font(.caption2)
        .foregroundStyle(.tertiary)
        .padding(.top, Metrics.xs)
    }

    private var updateText: String {
        guard let date = model.lastUpdated else { return "—" }
        return date.formatted(date: .omitted, time: .standard)
    }
}
