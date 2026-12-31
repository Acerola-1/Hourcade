import SwiftUI
import Security
import WidgetKit

private enum DashboardPage: Hashable {
    case overview, account(GamePlatform), general, widgetPreview

    var title: String {
        switch self {
        case .overview: L10n.tr("总览")
        case .account(let platform): platform == .nintendo ? "Nintendo Switch" : platform.title
        case .general: L10n.tr("常规设置")
        case .widgetPreview: L10n.tr("桌面组件")
        }
    }

    var symbol: String {
        switch self {
        case .overview: "house"
        case .account: "gamecontroller.fill"
        case .general: "gearshape"
        case .widgetPreview: "square.grid.2x2"
        }
    }
}

/// Sidebar rows all share one geometry — a 27×27 mark column followed by the
/// title — so platform logos and plain SF symbols line up on the same edges.
private struct SidebarMark: View {
    let symbol: String

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 17, weight: .medium))
            .frame(width: 27, height: 27)
    }
}

struct AccountPlatformMark: View {
    let platform: GamePlatform
    var size: CGFloat = 34

    private var color: Color {
        WidgetPalette.color(for: platform)
    }

    var body: some View {
        (platform.logoAsset.map { Image($0) } ?? Image(systemName: "gamecontroller.fill"))
            .resizable()
            .scaledToFit()
            .frame(width: size * 0.57, height: size * 0.57)
            .frame(width: size, height: size)
            .background(color, in: RoundedRectangle(cornerRadius: size * 0.24))
            .accessibilityHidden(true)
    }
}

/// The main window: navigation chrome only. All data and sync logic live in
/// `SyncCoordinator`, which outlives this window (closing it keeps the app
/// running in the menu bar).
struct ContentView: View {
    @Environment(\.locale) private var locale
    @State private var selection: DashboardPage? = .overview
    @State private var widgetStyle: AggregateStyle = .heroNoValue
    @State private var overviewFilter: Set<GamePlatform>?
    private let coordinator = SyncCoordinator.shared

    var body: some View {
        let _ = locale
        NavigationSplitView {
            List(selection: $selection) {
                sidebarRow(.overview)
                sidebarRow(.widgetPreview)
                Section(L10n.tr("平台账号")) {
                    ForEach(coordinator.directory.sources) { source in
                        sidebarRow(.account(source.id))
                    }
                }
            }
            .safeAreaInset(edge: .bottom) {
                VStack(alignment: .leading, spacing: 12) {
                    #if HOURCADE_DEMO
                    Menu {
                        Button(L10n.tr("从首次连接开始")) {
                            coordinator.showSamples([])
                            selection = .overview
                        }
                        Button(L10n.tr("恢复三平台示例")) {
                            coordinator.showSamples(Set(GamePlatform.allCases))
                            selection = .overview
                        }
                    } label: {
                        Label(L10n.tr("离线演示"), systemImage: "arrow.counterclockwise.circle")
                    }
                    .menuStyle(.borderlessButton)
                    .help(L10n.tr("切换演示数据"))
                    #endif
                    Button { selection = .general } label: {
                        Label(L10n.tr("常规设置"), systemImage: "gearshape")
                            .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .keyboardShortcut(",")
                }
                .padding(.horizontal, 20).padding(.bottom, 19)
            }
            .navigationTitle("Hourcade")
            .navigationSplitViewColumnWidth(min: 200, ideal: 220, max: 260)
        } detail: {
            switch selection ?? .overview {
            case .overview:
                OverviewView(
                    directory: coordinator.directory, filter: $overviewFilter,
                    sources: coordinator.accountSources,
                    steamConfigured: coordinator.steamSnapshot == nil && KeychainSecret.read("steam.apiKey") != nil,
                    isRefreshing: coordinator.isSyncingAll || coordinator.steamSyncing,
                    syncWarning: coordinator.overviewWarning,
                    selectPlatform: { selection = .account($0) },
                    syncAll: { Task { await coordinator.syncAll() } },
                    showWidgets: { selection = .widgetPreview }
                )
            case .account(let platform):
                coordinator.directory[platform]?.accountPage(coordinator)
                    .id(platform)
            case .general:
                GeneralSettingsView()
            case .widgetPreview:
                WidgetPreviewPage(style: $widgetStyle, navigate: navigate, openLink: openLink)
            }
        }
        .frame(minWidth: 860, minHeight: 620)
        .safeAreaInset(edge: .bottom) {
            if coordinator.widgetPublishFailed {
                HStack {
                    Label(L10n.tr("组件更新失败"), systemImage: "exclamationmark.triangle")
                    Button(L10n.tr("重新更新组件")) { Task { await coordinator.republishWidgets() } }
                        .disabled(coordinator.isRepublishing)
                }
                .padding(10)
                .frame(maxWidth: .infinity)
                .background(.bar)
            }
        }
        .onOpenURL(perform: openLink)
        .environment(\.showPlatformWidget, PlatformWidgetAction { platform in
            widgetStyle = coordinator.directory[platform]?.gallery ?? .heroNoValue
            selection = .widgetPreview
        })
    }

    private func openLink(_ url: URL) {
        if let selectionFilter = coordinator.directory.selectedPlatforms(from: url) {
            overviewFilter = selectionFilter
            selection = .overview
            NSApp.activate(ignoringOtherApps: true)
        } else if let target = AggregateStyle(widgetURL: url) {
            navigate(target)
        }
    }

    private func navigate(_ style: AggregateStyle) {
        overviewFilter = nil
        selection = style.platform.map(DashboardPage.account) ?? .overview
        NSApp.activate(ignoringOtherApps: true)
    }

    @ViewBuilder
    private func sidebarRow(_ page: DashboardPage) -> some View {
        HStack(spacing: 10) {
            if case .account(let platform) = page {
                AccountPlatformMark(platform: platform, size: 27)
            } else {
                SidebarMark(symbol: page.symbol)
            }
            Text(page.title)
            if case .account(let platform) = page {
                Spacer(minLength: 0)
                if coordinator.directory[platform]?.lastSync(coordinator) == nil {
                    Image(systemName: "plus.circle").foregroundStyle(.secondary)
                        .accessibilityLabel(L10n.tr("连接账号"))
                }
            }
        }
        .tag(page)
    }
}

extension EnvironmentValues {
    @Entry var showPlatformWidget = PlatformWidgetAction { _ in }
}

struct PlatformWidgetAction {
    let action: (GamePlatform) -> Void
    func callAsFunction(_ platform: GamePlatform) { action(platform) }
}
