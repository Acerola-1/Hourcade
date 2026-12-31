import SwiftUI

/// 平台的宿主能力。SwiftUI 和凭据访问仅在应用内，组件只接收展示数据。
@MainActor
struct AccountSource: Identifiable {
    let id: GamePlatform
    let gallery: AggregateStyle
    let hasCredentials: () -> Bool
    let lastSync: (SyncCoordinator) -> Date?
    let refresh: @MainActor (SyncCoordinator) async -> Void
    // 新来源直接提供展示记录，三个旧来源保留原有的兼容投影。
    var additionalSnapshot: (@MainActor (SyncCoordinator) -> PlatformSnapshotRecord?)? = nil
    let accountPage: @MainActor (SyncCoordinator) -> AnyView

    static var builtins: [AccountSource] { [
        AccountSource(id: .steam, gallery: .gallery, hasCredentials: {
            UserDefaults.standard.string(forKey: "steam.account")?.isEmpty == false
                && KeychainSecret.read("steam.apiKey") != nil
        }, lastSync: { $0.steamSnapshot?.syncedAt }, refresh: { await $0.autoRefreshSteam() }) { coordinator in
            AnyView(SteamSettingsView(
                snapshot: coordinator.steamSnapshot,
                isRefreshing: coordinator.steamSyncing || coordinator.isSyncingAll,
                syncError: coordinator.steamSyncError,
                onSync: { await coordinator.syncSteam($0, $1) }
            ))
        },
        AccountSource(id: .nintendo, gallery: .galleryNintendo, hasCredentials: {
            KeychainSecret.read("nintendo.sessionToken") != nil
        }, lastSync: { $0.nintendoSnapshot?.syncedAt }, refresh: { await $0.refreshNintendo() }) { coordinator in
            AnyView(NintendoSettingsView(snapshot: coordinator.nintendoSnapshot) { next in
                try LocalSnapshotStore.save(next, as: "nintendo")
                coordinator.nintendoSnapshot = next
                await coordinator.publishAfterLogin(.nintendo, at: next.syncedAt)
            })
        },
        AccountSource(id: .playStation, gallery: .galleryPlayStation, hasCredentials: {
            KeychainSecret.read("psn.refreshToken") != nil
        }, lastSync: { $0.psnSnapshot?.syncedAt }, refresh: { await $0.refreshPlayStation() }) { coordinator in
            AnyView(PSNSettingsView(snapshot: coordinator.psnSnapshot) { library in
                try await coordinator.acceptPlayStationLogin(library)
            }.id(coordinator.psnSnapshot?.syncedAt))
        }
    ] }
}

/// 账号页、卡片和同步循环共用同一顺序。缺少适配器或重复登记应在开发时立即暴露。
@MainActor
struct AccountDirectory {
    let sources: [AccountSource]
    private let index: [GamePlatform: AccountSource]

    init(order: [GamePlatform] = GamePlatform.allCases, adapters: [AccountSource] = AccountSource.builtins) {
        let index = Dictionary(uniqueKeysWithValues: adapters.map { ($0.id, $0) })
        self.index = index
        precondition(Set(order) == Set(index.keys) && order.count == index.count)
        sources = order.compactMap { index[$0] }
    }

    subscript(_ platform: GamePlatform) -> AccountSource? { index[platform] }

    func refreshAll(on coordinator: SyncCoordinator, skipping busy: Set<GamePlatform>) async {
        for source in sources where !busy.contains(source.id) {
            await source.refresh(coordinator)
        }
    }

    func activities(in snapshot: GameSnapshot, filter: Set<GamePlatform>?) -> [PlatformActivity] {
        sources.compactMap { source in
            guard filter?.contains(source.id) != false else { return nil }
            return snapshot.platforms.first { $0.platform == source.id } ?? .disconnected(source.id)
        }
    }

    /// 只允许已登记平台，拒绝重复参数、外部地址及空集合。
    func selectedPlatforms(from url: URL) -> Set<GamePlatform>? {
        guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              parts.scheme == "hourcade", parts.host == "platforms", parts.path.isEmpty,
              parts.user == nil, parts.password == nil, parts.port == nil, parts.fragment == nil,
              let query = parts.queryItems, query.count == 1, query[0].name == "ids",
              let value = query[0].value, !value.isEmpty else { return nil }
        let ids = value.components(separatedBy: ",")
        guard ids.count <= sources.count else { return nil }
        let selected = Set(sources.filter { ids.contains($0.id.rawValue) }.map(\.id))
        return selected.count == ids.count ? selected : nil
    }
}
