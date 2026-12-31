import SwiftUI
import WidgetKit
import ImageIO

/// App-wide sync orchestration, shared by the main window, the menu bar, and
/// the background scheduler. Holds the three platform snapshots in memory so
/// opening a window never restarts a sync in progress.
@Observable
@MainActor
final class SyncCoordinator {
    static let shared = SyncCoordinator()
    private static let syncRecordsKey = "platformSyncRecords"
    private static let lastAutoAttemptKey = "lastAutomaticSyncAttempt"
    private static let refreshInterval: TimeInterval = 1_800
    private static let retryInterval: TimeInterval = 900

    let directory: AccountDirectory
    private(set) var widgetPublishFailed = false
    private(set) var isRepublishing = false
    private var publication = 0

    private let recordStore: UserDefaults
    private let writeWidgets: (WidgetSnapshots) throws -> Void
    private let requestReload: (String) -> Void

    init(directory: AccountDirectory = AccountDirectory(), recordStore: UserDefaults = .standard,
         writeWidgets: @escaping (WidgetSnapshots) throws -> Void = WidgetSnapshotStore.save,
         requestReload: @escaping (String) -> Void = { WidgetCenter.shared.reloadTimelines(ofKind: $0) }) {
        self.directory = directory
        self.recordStore = recordStore
        self.writeWidgets = writeWidgets
        self.requestReload = requestReload
        #if HOURCADE_DEMO
        let samples = DemoLibrary.samples()
        steamSnapshot = samples.steam
        nintendoSnapshot = samples.nintendo
        psnSnapshot = samples.playStation
        #else
        steamSnapshot = LocalSnapshotStore.load("steam")
        nintendoSnapshot = LocalSnapshotStore.load("nintendo")
        psnSnapshot = LocalSnapshotStore.load("psn")
        if let data = recordStore.data(forKey: Self.syncRecordsKey),
           let saved = try? JSONDecoder().decode([String: PlatformSyncRecord].self, from: data) {
            syncRecords = saved
        }
        #endif
    }

    #if HOURCADE_DEMO
    private var demoRevision = 0

    func showSamples(_ platforms: Set<GamePlatform>) {
        demoRevision += 1
        let data = DemoLibrary.samples()
        steamSnapshot = platforms.contains(.steam) ? data.steam : nil
        nintendoSnapshot = platforms.contains(.nintendo) ? data.nintendo : nil
        psnSnapshot = platforms.contains(.playStation) ? data.playStation : nil
    }

    func simulateImport(_ platform: GamePlatform) async {
        let revision = demoRevision
        try? await Task.sleep(for: .milliseconds(450))
        guard revision == demoRevision, !Task.isCancelled else { return }
        let sample = DemoLibrary.samples()
        switch platform {
        case .steam: steamSnapshot = sample.steam
        case .nintendo: nintendoSnapshot = sample.nintendo
        case .playStation: psnSnapshot = sample.playStation
        default: return
        }
    }
    #endif

    var accountSources: WidgetSnapshots {
        var value = WidgetSnapshots(steam: steamSnapshot, nintendo: nintendoSnapshot, playStation: psnSnapshot)
        value.extraPlatforms = directory.sources.compactMap { $0.additionalSnapshot?(self) }
        return value
    }

    var previewSources: WidgetSnapshots {
        #if HOURCADE_DEMO
        WidgetSnapshots(steam: steamSnapshot, nintendo: nintendoSnapshot, playStation: psnSnapshot,
                        progress: DemoLibrary.progress(steam: steamSnapshot != nil, psn: psnSnapshot != nil))
        #else
        WidgetSnapshotStore.load() ?? WidgetSnapshots(steam: nil, nintendo: nil, playStation: nil)
        #endif
    }

    var previewSnapshot: GameSnapshot { previewSources.gameSnapshot }

    var steamSnapshot: SteamSnapshot?
    var nintendoSnapshot: NintendoSnapshot?
    var psnSnapshot: PSNSnapshot?
    var isSyncingAll = false
    var steamSyncing = false
    var steamError: AccountMessage?
    private(set) var syncRecords: [String: PlatformSyncRecord] = [:]

    private var activeAccounts: Set<GamePlatform> = []

    func busy(_ platform: GamePlatform) -> Bool {
        isSyncingAll || activeAccounts.contains(platform)
    }

    func beginAccountAction(_ platform: GamePlatform) -> Bool {
        guard !busy(platform) else { return false }
        activeAccounts.insert(platform)
        return true
    }

    func endAccountAction(_ platform: GamePlatform) {
        activeAccounts.remove(platform)
    }

    var steamSyncError: String? { steamError?.text ?? syncRecords[GamePlatform.steam.rawValue]?.lastError }

    /// 卡片只提示下一步操作，完整错误由账号页展示。
    func overviewWarning(for platform: GamePlatform) -> String? {
        if platform == .steam, let steamError {
            switch steamError {
            case .widgetWriteFailure: return L10n.tr("组件更新失败")
            case .text: return L10n.tr("检查账号设置")
            case .failure: return L10n.tr("同步失败")
            case .synced: return nil
            }
        }
        guard let record = syncRecords[platform.rawValue], record.lastError != nil else { return nil }
        return L10n.tr(record.requiresLogin ? "请重新登录" : "同步失败")
    }

    @MainActor
    func runLaunchSequence() async {
        migrateNintendoSessionToken()
        await publishWidgets()
        let previousSteamDate = steamSnapshot?.syncedAt
        let previousNintendoDate = nintendoSnapshot?.syncedAt
        let previousPSNDate = psnSnapshot?.syncedAt
        await refreshIfStale()
        if let steamSnapshot, steamSnapshot.syncedAt == previousSteamDate {
            await SteamAPI.cacheArtwork(for: steamSnapshot)
        }
        // A launch with still-fresh account data must also repair any missing
        // Nintendo or PSN favorite artwork before requesting a new timeline.
        if steamSnapshot?.syncedAt == previousSteamDate,
           nintendoSnapshot?.syncedAt == previousNintendoDate,
           psnSnapshot?.syncedAt == previousPSNDate {
            await refreshWidgetArtwork()
        }
    }

    /// Called on launch, wake and activation. A failed platform can retry after
    /// 15 minutes; successful snapshots are fetched again once 30 minutes old.
    func refreshIfStale() async {
        guard !isSyncingAll else { return }
        let now = Date.now
        if let lastAttempt = UserDefaults.standard.object(forKey: Self.lastAutoAttemptKey) as? Date,
           now.timeIntervalSince(lastAttempt) < Self.retryInterval { return }
        let stale = directory.sources.contains { source in
            !activeAccounts.contains(source.id) && isStale(source.lastSync(self), at: now) && source.hasCredentials()
        }
        guard stale else { return }
        UserDefaults.standard.set(now, forKey: Self.lastAutoAttemptKey)
        await syncAll()
    }

    private func isStale(_ date: Date?, at now: Date) -> Bool {
        guard let date else { return true }
        return now.timeIntervalSince(date) >= Self.refreshInterval
    }

    func updateSyncRecord(_ platform: GamePlatform, success: Date? = nil, error: Error? = nil) {
        var record = syncRecords[platform.rawValue] ?? PlatformSyncRecord()
        if success == nil && error == nil { record.lastAttempt = .now }
        if let success {
            record.lastSuccess = success
            record.lastError = nil
            record.loginRequired = nil
        } else if let error {
            switch error {
            case NintendoError.expiredSession, NintendoError.missingSession,
                 PSNError.expiredSession, PSNError.missingSession, PSNError.authorizationRejected:
                record.loginRequired = true
            default:
                record.loginRequired = false
            }
            record.lastError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
        syncRecords[platform.rawValue] = record
        if let data = try? JSONEncoder().encode(syncRecords) {
            recordStore.set(data, forKey: Self.syncRecordsKey)
        }
    }

    /// 取数和换号确认都通过后才能写入凭据。凭据一旦轮换，本地失败只允许重试同步。
    func completeBrowserLogin<Payload>(
        _ platform: GamePlatform,
        trophies: PSNTrophyStore = .shared,
        fetch: () async throws -> (Payload, String),
        confirm: (Payload) -> Bool,
        saveCredential: (String) throws -> Void,
        saveAccount: (Payload) async throws -> Void
    ) async -> AccountMessage? {
        do {
            let (payload, credential) = try await fetch()
            try Task.checkCancellation()
            guard confirm(payload) else { return nil }
            if platform == .playStation { await trophies.beginNewSession() }
            do {
                try Task.checkCancellation()
                try saveCredential(credential)
            } catch {
                if platform == .playStation { await trophies.restorePreviousSession() }
                throw error
            }
            do {
                try await saveAccount(payload)
            } catch {
                // 从其他页面返回或重启后仍应提供重试，不沿用凭据过期的旧提示。
                updateSyncRecord(platform, error: AccountStorageError())
            }
            return nil
        } catch is CancellationError {
            return nil
        } catch {
            return .failure(error)
        }
    }

    func acceptPlayStationLogin(_ library: PSNLibrary) async throws {
        let next = PSNSnapshot(library: library, syncedAt: .now)
        try LocalSnapshotStore.save(next, as: "psn")
        await PSNTrophyStore.shared.activateSession()
        psnSnapshot = next
        await publishAfterLogin(.playStation, at: next.syncedAt)
    }

    /// 授权和本地保存已成功。组件发布失败只能重试发布，不回退凭据。
    func publishAfterLogin(_ platform: GamePlatform, at date: Date) async {
        updateSyncRecord(platform, success: date)
        await publishWidgets()
        Task { await refreshWidgetArtwork() }
    }

    func republishWidgets() async {
        guard !isRepublishing else { return }
        isRepublishing = true
        defer { isRepublishing = false }
        await publishWidgets()
        if !widgetPublishFailed { await refreshWidgetArtwork() }
    }

    private func publishWidgets() async {
        do { try await saveWidgetSnapshots() }
        catch { widgetPublishFailed = true }
    }

    private func publishSteamWidget(_ snapshot: SteamSnapshot) async {
        await publishWidgets()
        await SteamAPI.cacheArtwork(for: snapshot)
        reloadWidgets()
    }

    /// One-time migration: if the Keychain has no Nintendo session token but a
    /// local JSON file does (left over from development), move it into the
    /// Keychain under the app's own ACL so reading it never triggers a prompt.
    private func migrateNintendoSessionToken() {
        guard KeychainSecret.read("nintendo.sessionToken") == nil else { return }
        let url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)
            .first?.appending(path: "Hourcade/nintendo-session.json")
        guard let url, let data = try? Data(contentsOf: url),
              let migrated = try? JSONDecoder().decode([String: String].self, from: data),
              let token = migrated["session_token"], !token.isEmpty
        else { return }
        try? KeychainSecret.save(token, for: "nintendo.sessionToken")
    }

    /// Downloads cover art so `GameArtwork` can render real images in widgets
    /// instead of gradients. Steam has its own richer pipeline
    /// (`SteamAPI.cacheArtwork`); this covers the Nintendo and PlayStation
    /// CDNs, whose images are direct URLs. Cache wall games, PSN's latest
    /// dated titles, and each platform's lifetime favorite. A1 can show titles
    /// below the wall's top eight, including PSN games with unknown duration.
    private func cachePlatformArtwork() async {
        let merged = WidgetSnapshotStore.load()
        let walls = merged?.gameSnapshot.galleryWalls ?? [:]
        let showcases = merged?.gameSnapshot.showcaseArtwork ?? [:]
        // Nintendo: upgrade to 1024 for better quality when available.
        if let nintendo = nintendoSnapshot {
            var seen = Set<String>()
            let favorite = nintendo.games.max { $0.totalPlayTime < $1.totalPlayTime }?.featuredGame
            let recent = nintendo.games.sorted { $0.fortnightMinutes > $1.fortnightMinutes }.prefix(5).map(\.featuredGame)
            let showcase = nintendo.games.first { $0.featuredGame.artworkName == showcases[.nintendo] }?.featuredGame
            let latest = nintendo.games.sorted {
                ($0.lastPlayedDate ?? .distantPast) > ($1.lastPlayedDate ?? .distantPast)
            }.prefix(5).map(\.featuredGame)
            let visible = latest + Array((walls[.nintendo] ?? []).prefix(8))
                + [favorite, showcase].compactMap { $0 } + recent
            let sources = visible.compactMap { game -> NintendoGame? in
                guard seen.insert(game.id).inserted else { return nil }
                return nintendo.games.first { $0.featuredGame.id == game.id }
            }
            let candidates = sources.compactMap { source -> (URL, String)? in
                guard !source.imageUri.isEmpty,
                      var remote = URL(string: source.imageUri)
                else { return nil }
                if remote.absoluteString.hasSuffix("_512"),
                   let hd = URL(string: remote.absoluteString.replacingOccurrences(of: "_512", with: "_1024")) {
                    remote = hd
                }
                return (remote, source.featuredGame.artworkName)
            }
            for (remote, name) in candidates {
                await downloadAndCache(remote, named: name)
            }
            if let directory = SteamWidgetStore.artworkDirectory {
                await NintendoArtworkStore.shared.cache(
                    titleIDs: sources.compactMap(\.titleId),
                    artworkDirectory: directory
                )
            }
        }
        // PlayStation: the gamelist API gives a direct image URL.
        if let psn = psnSnapshot {
            var seen = Set<String>()
            let favorite = psn.library.games.filter(\.hasPlaytime)
                .max { $0.lifetimeMinutes < $1.lifetimeMinutes }?.featuredGame
            let recent = Array((merged?.gameSnapshot.psnPlayedGames ?? []).prefix(5))
            let visible = Array((walls[.playStation] ?? []).prefix(8))
                + [favorite].compactMap { $0 } + recent
            let candidates = visible.compactMap { game -> (URL, String)? in
                guard let source = psn.library.games.first(where: { $0.featuredGame.id == game.id }),
                      let remote = source.imageURL,
                      seen.insert(game.id).inserted
                else { return nil }
                return (remote, "psn-\(source.id)")
            }
            for (remote, name) in candidates {
                await downloadAndCache(remote, named: name)
            }
        }
        // The M2–M4 backdrop may reference a game outside the walls' top eight;
        // resolve its Steam cover through the app's own pipeline if needed.
        if let steamShowcase = showcases[.steam], steamShowcase.hasPrefix("steam-") {
            let appID = steamShowcase
                .dropFirst("steam-".count)
                .split(separator: "-").first
                .flatMap { Int($0) }
            if let appID {
                await SteamAPI.cacheArtwork(for: appID)
            }
        }
    }

    func refreshWidgetArtwork() async {
        guard !DemoLibrary.enabled else { return }
        await cachePlatformArtwork()
        reloadWidgets()
    }

    private func downloadAndCache(_ remote: URL, named name: String) async {
        guard let destination = SteamWidgetStore.artworkURL(named: name),
              !FileManager.default.fileExists(atPath: destination.path)
        else { return }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }
        do {
            let (data, response) = try await session.data(from: remote)
            guard (response as? HTTPURLResponse)?.statusCode == 200,
                  data.count <= 8 * 1_024 * 1_024,
                  let source = CGImageSourceCreateWithData(data as CFData, nil),
                  CGImageSourceCreateThumbnailAtIndex(source, 0, [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceThumbnailMaxPixelSize: 32
                  ] as CFDictionary) != nil else { return }
            try FileManager.default.createDirectory(
                at: destination.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try data.write(to: destination, options: .atomic)
        } catch {
            // Best effort; the widget falls back to a gradient.
        }
    }

    private func saveWidgetSnapshots() async throws {
        publication += 1
        let ticket = publication
        var snapshots = accountSources
        // Copy achievement/trophy rollups from the app's caches into the
        // widget snapshot: the extension can't reach Application Support.
        if !DemoLibrary.enabled, let steam = snapshots.steam {
            let appIDs = steam.library.games.map(\.id)
            let totals = await SteamAchievementStore.shared.cachedSnapshotProgress(appIDs: appIDs, steamID: steam.library.player?.steamID)
            snapshots.progress.steamEarned = totals.earned
            snapshots.progress.steamTotal = totals.total
            snapshots.progress.achievementsByGame = totals.byGame
        }
        if !DemoLibrary.enabled, let psn = snapshots.playStation {
            let titleIds = psn.library.games.map(\.id)
            let totals = await PSNTrophyStore.shared.cachedSnapshotProgress(titleIds: titleIds)
            snapshots.progress.trophyEarned = totals.earned
            snapshots.progress.trophyDefined = totals.defined
            snapshots.progress.trophiesByTitle = totals.byTitle
            // The A1 tray shows the account-level four tiers, which the sync
            // already rolled up per tier; the per-title cache only has totals.
            // Platinum switches from the per-title cache sum to the account-level
            // rollup, matching gold/silver/bronze (defaults to 0 if rollup is nil).
            let tiers = psn.library.trophies?.earned
            snapshots.progress.trophyPlatinum = tiers?.platinum ?? 0
            snapshots.progress.trophyGold = tiers?.gold ?? 0
            snapshots.progress.trophySilver = tiers?.silver ?? 0
            snapshots.progress.trophyBronze = tiers?.bronze ?? 0
        }
        // 等待缓存读取期间如果别的平台已经触发新一轮发布，不用旧快照覆盖它。
        guard ticket == publication else { return }
        try writeWidgets(snapshots)
        widgetPublishFailed = false
        reloadWidgets()
    }

    private func reloadWidgets() {
        for kind in AggregateStyle.allCases.map(\.liveWidgetKind) + WidgetDisplayOptions.configurableKinds {
            requestReload(kind)
        }
        NotificationCenter.default.post(name: SteamWidgetStore.didChange, object: nil)
    }

    func autoRefreshSteam() async {
        guard let account = UserDefaults.standard.string(forKey: "steam.account"),
              !account.isEmpty, KeychainSecret.read("steam.apiKey") != nil
        else { return }
        _ = await syncSteam(account, "")
    }

    /// Refreshes every platform the user has already connected, in place, without
    /// sending them to each platform page. Platforms without stored credentials are
    /// left alone so the button never turns into an unexpected login prompt.
    func syncAll() async {
        guard !isSyncingAll else { return }
        isSyncingAll = true
        defer { isSyncingAll = false }

        #if HOURCADE_DEMO
        let revision = demoRevision
        for activity in previewSnapshot.connectedPlatforms {
            guard revision == demoRevision else { return }
            await simulateImport(activity.platform)
        }
        NotificationCenter.default.post(name: SteamWidgetStore.didChange, object: nil)
        #else
        await refreshConnectedSources()
        #endif
    }

    func refreshConnectedSources() async {
        // 跳过本轮开始时已有交互的账号，避免授权结束后又立刻刷新同一凭据。
        await directory.refreshAll(on: self, skipping: activeAccounts)
        await publishWidgets()
        Task { @MainActor in await refreshWidgetArtwork() }
    }

    /// 单个平台重试与「同步全部」共用状态记录，切换页面后仍可看到最新结果。
    func retrySync(_ platform: GamePlatform) async {
        guard let source = directory[platform] else { return }
        await source.refresh(self)
        guard syncRecords[platform.rawValue]?.lastError == nil else { return }
        await publishWidgets()
        await refreshWidgetArtwork()
    }

    func refreshNintendo() async {
        guard let token = KeychainSecret.read("nintendo.sessionToken") else { return }
        updateSyncRecord(.nintendo)
        do {
            let result = try await NintendoAPI.load(savedSessionToken: token, login: nil)
            let newSnapshot = NintendoSnapshot(
                games: result.games,
                syncedAt: .now,
                accountName: result.accountName,
                avatarURL: result.avatarURL
            )
            try LocalSnapshotStore.save(newSnapshot, as: "nintendo")
            nintendoSnapshot = newSnapshot
            updateSyncRecord(.nintendo, success: newSnapshot.syncedAt)
        } catch {
            // A failed platform must not discard the others' fresh data.
            updateSyncRecord(.nintendo, error: error)
        }
    }

    func refreshPlayStation() async {
        guard let refresh = KeychainSecret.read("psn.refreshToken") else { return }
        updateSyncRecord(.playStation)
        do {
            let (library, rotated) = try await PSNAPI.load(
                savedRefreshToken: refresh,
                accessCode: nil
            )
            if let rotated { try KeychainSecret.save(rotated, for: "psn.refreshToken") }
            let newSnapshot = PSNSnapshot(library: library, syncedAt: .now)
            try LocalSnapshotStore.save(newSnapshot, as: "psn")
            await PSNTrophyStore.shared.activateSession()
            psnSnapshot = newSnapshot
            updateSyncRecord(.playStation, success: newSnapshot.syncedAt)
        } catch {
            // The previous PlayStation snapshot survives a failed refresh.
            updateSyncRecord(.playStation, error: error)
        }
    }

    func syncSteam(_ account: String, _ enteredKey: String) async -> Bool {
        guard !steamSyncing else { return false }
        steamSyncing = true
        steamError = nil
        defer { steamSyncing = false }
        #if HOURCADE_DEMO
        await simulateImport(.steam)
        return true
        #else
        let key = enteredKey.isEmpty ? KeychainSecret.read("steam.apiKey") : enteredKey
        guard let key, !key.isEmpty else {
            steamError = .text("请输入 Web API Key")
            return false
        }
        updateSyncRecord(.steam)
        do {
            let library = try await SteamAPI.load(account: account, key: key, previousPlayer: steamSnapshot?.library.player)
            let newSnapshot = SteamSnapshot(library: library, syncedAt: .now)
            if !enteredKey.isEmpty { try KeychainSecret.save(enteredKey, for: "steam.apiKey") }
            try LocalSnapshotStore.save(newSnapshot, as: "steam")
            UserDefaults.standard.set(account.trimmingCharacters(in: .whitespacesAndNewlines), forKey: "steam.account")
            steamSnapshot = newSnapshot
            updateSyncRecord(.steam, success: newSnapshot.syncedAt)
            await publishSteamWidget(newSnapshot)
            if library.games.isEmpty {
                steamError = .text("Steam 没有返回游戏。请检查个人资料的“游戏详情”隐私设置；改为公开会让其他人也能查看相关游戏信息")
            }
            return true
        } catch {
            steamError = .failure(error)
            updateSyncRecord(.steam, error: error)
            return false
        }
        #endif
    }
}

private struct AccountStorageError: LocalizedError {
    var errorDescription: String? { L10n.tr("登录凭据已更新，但本地账号数据未保存。请重试同步。") }
}

struct PlatformSyncRecord: Codable {
    var lastAttempt: Date?
    var lastSuccess: Date?
    var lastError: String?
    var loginRequired: Bool?

    var requiresLogin: Bool {
        if let loginRequired { return loginRequired }
        // 老版本只保存了本地化文本。首次重新同步前也要能识别旧会话。
        guard let lastError else { return false }
        return Self.legacyLoginMessages.contains(lastError)
    }

    private static let legacyLoginMessages: Set<String> = {
        let keys = ["Nintendo 会话已过期或无效，请重新登录", "PlayStation 会话已过期或无效，请重新登录",
                    "请先登录 Nintendo 账号", "请先登录 PlayStation 账号", "PlayStation 未授予授权，请重新登录并允许访问"]
        guard let path = Bundle.main.path(forResource: "en", ofType: "lproj"),
              let bundle = Bundle(path: path) else { return Set(keys) }
        return Set(keys + keys.map { bundle.localizedString(forKey: $0, value: $0, table: "App") })
    }()
}

// Messages stay symbolic so a language switch also updates existing sync results.
enum AccountMessage {
    case text(String)
    case widgetWriteFailure(Error)
    case failure(Error)
    case synced(Date)

    var text: String {
        switch self {
        case .text(let key): L10n.tr(key)
        case .widgetWriteFailure(let error): L10n.format("桌面小组件数据写入失败：%@", error.localizedDescription)
        case .failure(let error): (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        case .synced(let date):
            L10n.format("同步成功 · %@", date.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened).locale(L10n.locale)))
        }
    }
}
