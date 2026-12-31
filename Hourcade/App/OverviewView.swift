import SwiftUI
import CryptoKit

struct OverviewView: View {
    @Environment(\.locale) private var locale
    let directory: AccountDirectory
    @Binding var filter: Set<GamePlatform>?
    let sources: WidgetSnapshots
    let steamConfigured: Bool
    let isRefreshing: Bool
    let syncWarning: (GamePlatform) -> String?
    let selectPlatform: (GamePlatform) -> Void
    let syncAll: () -> Void

    let showWidgets: () -> Void
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var artworkRevision = 0

    private var selectedIDs: Set<GamePlatform> {
        filter ?? Set(directory.sources.map(\.id))
    }

    var body: some View {
        let _ = locale
        let games = recentGames
        let data = sources.gameSnapshot(selecting: selectedIDs, at: .now)
        let activities = directory.activities(in: data, filter: filter)
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                if filter != nil {
                    HStack {
                        Label(L10n.tr("组件所选平台"), systemImage: "line.3.horizontal.decrease.circle")
                        Spacer()
                        Button(L10n.tr("显示全部平台")) { filter = nil }
                    }
                }
                hero(games, data: data).id(artworkRevision)
                VStack(alignment: .leading, spacing: 12) {
                    Text(L10n.tr(data.hasData ? "平台账号" : "选择要连接的平台")).font(.title2.bold())
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12),
                                              count: max(1, min(3, activities.count))), spacing: 12) {
                        ForEach(activities) { item in
                            platformCard(item, total: data.totalPlayedMinutes)
                        }
                    }
                }
                if !games.isEmpty {
                    recentSection(games)
                } else if !data.hasData {
                    Label(L10n.tr("可随时添加其他账号。首次同步后，桌面组件就能显示你的游玩记录。"), systemImage: "info.circle")
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: 1024, alignment: .leading)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 28).padding(.vertical, 20)
        }
        .navigationTitle(L10n.tr("总览"))
        .onReceive(NotificationCenter.default.publisher(for: SteamWidgetStore.didChange)) { _ in
            artworkRevision += 1
        }
        .toolbar {
            if data.hasData || steamConfigured {
                Button(action: syncAll) {
                    Label(L10n.tr(isRefreshing ? "同步中" : "同步全部"), systemImage: "arrow.clockwise")
                        .symbolEffect(.rotate, options: .repeating, isActive: isRefreshing && !reduceMotion)
                }
                .disabled(isRefreshing)
                .keyboardShortcut("r")
                .help(L10n.tr("同步全部"))
            }
        }
    }

    private func countLabel(_ data: GameSnapshot) -> String {
        if data.gameCountScopes.isEmpty { return "—" }
        if data.gameCountIsPartial { return L10n.format("已知 %lld 款", data.totalGameCount) }
        return L10n.format(data.gameCountScopes == [.played] ? "玩过 %lld 款" : "%lld 款游戏", data.totalGameCount)
    }

    private func hero(_ games: [RecentRow], data: GameSnapshot) -> some View {
        let hasData = data.hasData
        let coverage = data.playtimeCoverage
        let artwork = hasData ? games.prefix(3).map(\.id) : ["CoverSignalCity", "CoverHarborlight", "CoverEmberGate"]
        return HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                if hasData {
                    Text(L10n.tr(coverage.isPartial ? "已知游玩时间" : "累计游玩时间")).font(.headline).foregroundStyle(.white.opacity(0.85))
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(coverage.knownMinutes.map { ($0 / 60).localizedGrouped } ?? "—")
                            .font(.system(size: 58, weight: .bold, design: .rounded)).monospacedDigit()
                        Text(L10n.tr("小时")).font(.title2.weight(.medium))
                    }
                    .lineLimit(1).minimumScaleFactor(0.65)
                    HStack(spacing: 12) {
                        Label(countLabel(data), systemImage: "gamecontroller.fill")
                        if data.hasFortnightDataSource {
                            Divider().overlay(.white.opacity(0.35)).frame(height: 14)
                            Text(L10n.format(data.periodCoverage?.isPartial == true ? "近 14 天已知 %@" : "近 14 天 %@", data.fortnightPlayedMinutes.hoursMinutesLabel))
                                .help(L10n.tr("近 14 天时长仅包含 Steam 和 Nintendo Switch。"))
                        }
                    }
                    .font(.callout.weight(.medium)).foregroundStyle(.white.opacity(0.88))
                } else {
                    Text(L10n.tr("你的游戏时间")).font(.system(size: 32, weight: .bold))
                    Text(L10n.tr("把游玩记录和最爱的游戏封面放到桌面。"))
                        .font(.title3).foregroundStyle(.white.opacity(0.85)).padding(.top, 8)
                }
                Spacer(minLength: 18)
                Button(action: showWidgets) {
                    Label(L10n.tr("查看桌面组件"), systemImage: "rectangle.on.rectangle")
                        .font(.body.weight(.semibold)).padding(.horizontal, 5)
                }
                .buttonStyle(.bordered).controlSize(.large).environment(\.colorScheme, .dark)
            }
            .padding(26)
            .layoutPriority(1)
            Spacer(minLength: 0)
            if !artwork.isEmpty {
                GeometryReader { proxy in
                    let span = min(94, proxy.size.width * 0.25)
                    let width = min(118, proxy.size.width * 0.44)
                    ZStack {
                        ForEach(Array(artwork.enumerated().reversed()), id: \.offset) { i, name in
                            let shift = CGFloat(i) - CGFloat(artwork.count - 1) / 2
                            GameArtwork(name: name, role: .portrait, maxPixelSize: 480)
                                .scaledToFill().frame(width: width, height: width * 1.44)
                                .clipShape(RoundedRectangle(cornerRadius: 12))
                                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.white.opacity(0.32), lineWidth: 1))
                                .shadow(color: .black.opacity(0.44), radius: 12, x: -4, y: 9)
                                .rotationEffect(.degrees(shift * 9))
                                .offset(x: shift * span, y: abs(shift) * 9)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .frame(maxWidth: 380).padding(.trailing, 14)
                .accessibilityHidden(true)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 228, alignment: .leading)
        .foregroundStyle(.white)
        .background {
            GeometryReader { proxy in
                GameArtwork(name: artwork.first ?? "", role: .hero, maxPixelSize: 1280)
                    .scaledToFill().frame(width: proxy.size.width, height: proxy.size.height)
                    .blur(radius: 7)
                    .overlay(LinearGradient(colors: [WidgetPalette.ink, WidgetPalette.ink.opacity(0.83), WidgetPalette.ink.opacity(0.22)],
                                            startPoint: .leading, endPoint: .trailing))
            }
            .background(WidgetPalette.ink)
        }
        .clipShape(RoundedRectangle(cornerRadius: 22))
    }

    private func platformCard(_ item: PlatformActivity, total: Int) -> some View {
        let platform = item.platform
        let name = platform == .nintendo ? "Nintendo Switch" : platform.title
        return Button { selectPlatform(platform) } label: {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 8) {
                    AccountPlatformMark(platform: platform, size: 30)
                    VStack(alignment: .leading, spacing: 2) {
                        ViewThatFits(in: .horizontal) {
                            Text(name).fixedSize()
                            Text(platform.title).lineLimit(1).minimumScaleFactor(0.8)
                        }.font(.headline)
                        if let warning = syncWarning(platform) {
                            HStack(spacing: 4) {
                                Image(systemName: "exclamationmark.triangle").accessibilityHidden(true)
                                Text(warning).lineLimit(1)
                            }
                            .font(.caption.weight(.medium))
                            .foregroundStyle(colorScheme == .dark ? Color.orange : Color(red: 0.63, green: 0.30, blue: 0))
                        }
                    }
                    .frame(minHeight: 32, alignment: .leading)
                    Spacer(minLength: 0)
                    Image(systemName: item.isConnected ? "chevron.right" : "plus.circle")
                        .font(.callout.weight(.medium)).foregroundStyle(.secondary)
                }
                if item.isConnected {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(item.hasPlaytime ? DisplayFormat.compactHours(item.playedMinutes) : "—")
                            .font(.system(size: 20, weight: .semibold, design: .rounded))
                        Spacer(minLength: 0)
                        Text(item.hasGameCount ? L10n.format(item.countScope == .played ? "玩过 %lld 款" : "%lld 款游戏", item.gameCount) : "—").font(.callout).foregroundStyle(.secondary)
                    }
                    .lineLimit(1).minimumScaleFactor(0.75)
                    GeometryReader { proxy in
                        Capsule().fill(.quaternary)
                            .overlay(alignment: .leading) {
                                Capsule().fill(WidgetPalette.color(for: platform))
                                    .brightness(platform == .steam && colorScheme == .dark ? 0.36 : 0)
                                    .frame(width: proxy.size.width * CGFloat(item.playedMinutes) / CGFloat(max(total, 1)))
                            }
                    }
                    .frame(height: 5)
                    .accessibilityHidden(true)
                } else {
                    Text(L10n.tr(platform == .steam ? "个人资料链接和密钥" : "使用浏览器登录"))
                        .font(.callout).foregroundStyle(.secondary)
                    Text(L10n.tr(platform == .steam && steamConfigured ? "继续同步" : "连接账号"))
                        .font(.callout.weight(.semibold)).foregroundStyle(Color.accentColor)
                }
            }
            .padding(16).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(.background.secondary, in: RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(.quaternary))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(platformHint(item, total: total))
    }

    private func platformHint(_ item: PlatformActivity, total: Int) -> String {
        let synced = directory[item.platform]?.lastSync(.shared)
        guard let synced else { return L10n.tr("连接账号") }
        let sync = L10n.format("上次同步 %@", DisplayFormat.syncDate(synced))
        guard total > 0, item.hasPlaytime else { return sync }
        let share = (Double(item.playedMinutes) / Double(total)).formatted(.percent.locale(L10n.locale))
        return L10n.format("平台占比 %@", share) + " · " + sync
    }

    // MARK: 近期游玩（全平台合并）

    private struct RecentRow: Identifiable {
        let id: String
        var identity: String { platform.rawValue + ":" + id }
        let name: String
        let platform: GamePlatform
        let lastPlayed: Date?
        let minutes: Int
        let minutesIsRecentWindow: Bool
        var hasPlaytime = true
        let artwork: URL?
        let fallbackArtwork: URL?
        // Steam appid for the store lookup when both fixed CDN paths 404.
        let storeAppID: Int?
    }

    /// Every connected platform contributes its best-known last-played date and
    /// the rows merge newest first, so a new platform needs no change here.
    private var recentGames: [RecentRow] {
        var candidates: [RecentRow] = []

        if selectedIDs.contains(.steam), let steam = sources.steam {
            // Owned games carry `rtime_last_played`; snapshots saved before that
            // field shipped fall back to the already recency-ordered recent list.
            let dated = steam.library.games.filter { $0.lastPlayedDate != nil }
            let ranked = dated.isEmpty
                ? steam.library.recent
                : dated.sorted { ($0.lastPlayedDate ?? .distantPast) > ($1.lastPlayedDate ?? .distantPast) }
            candidates += ranked.prefix(6).map { game in
                RecentRow(
                    id: "steam-\(game.id)",
                    name: game.name,
                    platform: .steam,
                    lastPlayed: game.lastPlayedDate,
                    minutes: game.fortnightMinutes,
                    minutesIsRecentWindow: true,
                    hasPlaytime: game.hasFortnightMinutes,
                    artwork: URL(string: "https://cdn.cloudflare.steamstatic.com/steam/apps/\(game.id)/library_600x900.jpg"),
                    // The portrait library capsule is sharp at tile size; the
                    // wide header covers games without library assets.
                    fallbackArtwork: URL(string: "https://cdn.cloudflare.steamstatic.com/steam/apps/\(game.id)/header.jpg"),
                    storeAppID: game.id
                )
            }
        }

        if selectedIDs.contains(.nintendo), let nintendo = sources.nintendo {
            let ranked = nintendo.games.sorted { ($0.lastPlayedDate ?? .distantPast) > ($1.lastPlayedDate ?? .distantPast) }
            candidates += ranked.prefix(6).map { game in
                RecentRow(
                    id: game.featuredGame.artworkName,
                    name: game.name,
                    platform: .nintendo,
                    lastPlayed: game.lastPlayedDate,
                    minutes: game.totalPlayTime,
                    minutesIsRecentWindow: false,
                    hasPlaytime: game.hasLifetimeMinutes,
                    artwork: URL(string: game.imageUri),
                    fallbackArtwork: nil,
                    storeAppID: nil
                )
            }
        }

        if selectedIDs.contains(.playStation), let playStation = sources.playStation {
            let ranked = playStation.library.games.sorted { ($0.lastPlayedDate ?? .distantPast) > ($1.lastPlayedDate ?? .distantPast) }
            candidates += ranked.prefix(6).map { game in
                RecentRow(
                    id: "psn-\(game.id)",
                    name: game.name,
                    platform: .playStation,
                    lastPlayed: game.lastPlayedDate,
                    minutes: game.lifetimeMinutes,
                    minutesIsRecentWindow: false,
                    hasPlaytime: game.hasPlaytime,
                    artwork: game.imageURL,
                    fallbackArtwork: nil,
                    storeAppID: nil
                )
            }
        }

        for source in sources.extraPlatforms where selectedIDs.contains(source.platform) && source.isConnected {
            candidates += source.games.compactMap { game in
                guard let lastPlayed = game.lastPlayedDate, lastPlayed <= .now else { return nil }
                return RecentRow(id: game.artworkName, name: game.title, platform: source.platform,
                                 lastPlayed: lastPlayed, minutes: game.lifetimeMinutes ?? 0,
                                 minutesIsRecentWindow: false, hasPlaytime: game.lifetimeMinutes != nil,
                                 artwork: nil, fallbackArtwork: nil, storeAppID: nil)
            }
        }
        return candidates.enumerated()
            .sorted { lhs, rhs in
                switch (lhs.element.lastPlayed, rhs.element.lastPlayed) {
                case let (l?, r?): return l == r ? lhs.offset < rhs.offset : l > r
                case (.some, nil): return true
                case (nil, .some): return false
                default: return lhs.offset < rhs.offset
                }
            }
            .prefix(8)
            .map(\.element)
    }

    private func recentSection(_ games: [RecentRow]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L10n.tr("近期游玩")).font(.title2.bold())
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: 14) {
                    ForEach(games, id: \.identity) { game in
                        Button { selectPlatform(game.platform) } label: {
                            VStack(alignment: .leading, spacing: 7) {
                                GameCover(primary: game.artwork, fallback: game.fallbackArtwork,
                                          storeAppID: game.storeAppID, size: CGSize(width: 134, height: 165))
                                    .overlay(alignment: .bottomLeading) {
                                        AccountPlatformMark(platform: game.platform, size: 24)
                                            .shadow(radius: 4).padding(8)
                                    }
                                Text(game.name).font(.headline).lineLimit(1)
                                Text(RelativeTime.text(for: game.lastPlayed))
                                    .font(.callout).foregroundStyle(.secondary)
                            }
                            .frame(width: 134, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).help(caption(for: game))
                        .accessibilityLabel("\(game.name), \(caption(for: game)), \(RelativeTime.text(for: game.lastPlayed))")
                    }
                }
                .padding(.bottom, 10)
            }
        }
    }

    private func caption(for game: RecentRow) -> String {
        guard game.hasPlaytime else { return game.platform.title }
        let hours = L10n.format("%lld小时 %lld分钟", game.minutes / 60, game.minutes % 60)
        return game.minutesIsRecentWindow
            ? L10n.format("%1$@ · 近两周 %2$@", game.platform.title, hours)
            : L10n.format("%1$@ · 总计 %2$@", game.platform.title, hours)
    }
}

/// Shared cover pipeline for every in-app artwork tile: memory → disk →
/// network. Steam covers whose fixed CDN paths 404 (everything published after
/// the 2023 asset migration) get their hashed store asset resolved through one
/// `appdetails` lookup; positive resolutions persist to disk, failures are
/// retried after an hour.
actor CoverStore {
    static let shared = CoverStore()

    private var memory: [String: CGImage] = [:]
    private var resolved: [Int: ResolvedHeader]?
    private var missingSince: [Int: Date] = [:]

    private struct ResolvedHeader: Codable {
        let url: URL
        let fetchedAt: Date
    }

    static var coversDirectory: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)
            .first?.appending(path: "Hourcade/covers", directoryHint: .isDirectory)
    }

    private static var resolvedFile: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)
            .first?.appending(path: "Hourcade/steam-headers.json")
    }

    func image(primary: URL?, fallback: URL?, appID: Int?) async -> CGImage? {
        let key = appID.map { "steam-\($0)" } ?? primary?.absoluteString ?? ""
        guard !key.isEmpty else { return nil }
        if let hit = memory[key] { return hit }
        if let data = diskData(key), let image = decode(data) {
            memory[key] = image
            return image
        }

        var data = await download(primary)
        if data == nil { data = await download(fallback) }
        if data == nil, let appID, let resolvedURL = await storeHeaderURL(for: appID) {
            data = await download(resolvedURL)
        }
        guard let data, let image = decode(data) else { return nil }
        memory[key] = image
        persist(data, key: key)
        return image
    }

    /// Wipes the in-app cover cache (disk and memory).
    func clear() {
        memory.removeAll()
        resolved = nil
        missingSince.removeAll()
        if let dir = Self.coversDirectory {
            try? FileManager.default.removeItem(at: dir)
        }
        if let file = Self.resolvedFile {
            try? FileManager.default.removeItem(at: file)
        }
    }

    private func download(_ url: URL?) async -> Data? {
        guard let url else { return nil }
        guard let (data, response) = try? await URLSession.shared.data(from: url),
              (response as? HTTPURLResponse)?.statusCode == 200, !data.isEmpty else { return nil }
        return data
    }

    private func decode(_ data: Data) -> CGImage? {
        NSBitmapImageRep(data: data)?.cgImage
    }

    private func diskData(_ key: String) -> Data? {
        guard let file = Self.coversDirectory?.appending(path: "\(Self.diskName(key)).jpg") else { return nil }
        return try? Data(contentsOf: file)
    }

    private func persist(_ data: Data, key: String) {
        guard let dir = Self.coversDirectory else { return }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try? data.write(to: dir.appending(path: "\(Self.diskName(key)).jpg"), options: .atomic)
    }

    private static func diskName(_ key: String) -> String {
        String(SHA256.hash(data: Data(key.utf8)).prefix(8).map { String(format: "%02x", $0) }.joined())
    }

    private func storeHeaderURL(for appID: Int) async -> URL? {
        if resolved == nil {
            if let file = Self.resolvedFile, let data = try? Data(contentsOf: file) {
                resolved = (try? JSONDecoder().decode([Int: ResolvedHeader].self, from: data)) ?? [:]
            } else {
                resolved = [:]
            }
        }
        if let hit = resolved?[appID] { return hit.url }
        if let since = missingSince[appID], Date().timeIntervalSince(since) < 3_600 { return nil }

        let components = URLComponents(string: "https://store.steampowered.com/api/appdetails?appids=\(appID)&filters=basic")!
        let request = URLRequest(url: components.url!)
        var remote: URL?
        if let (data, response) = try? await URLSession.shared.data(for: request),
           (response as? HTTPURLResponse)?.statusCode == 200,
           let payload = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            // Steam sometimes re-keys the response under a migrated internal
            // appid; match on the inner payload instead of the wrapper key.
            let entry = payload.values
                .compactMap { $0 as? [String: Any] }
                .first(where: { ($0["success"] as? Bool) == true })?["data"] as? [String: Any]
            if let header = entry?["header_image"] as? String {
                remote = URL(string: header)
            }
        }
        guard let remote else {
            if missingSince[appID] == nil { missingSince[appID] = .now }
            return nil
        }
        missingSince[appID] = nil
        resolved?[appID] = ResolvedHeader(url: remote, fetchedAt: .now)
        if let file = Self.resolvedFile, let resolved, let data = try? JSONEncoder().encode(resolved) {
            try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: file, options: .atomic)
        }
        return remote
    }
}

/// Thin tile view over the shared cover pipeline; falls back to a plain
/// rounded rectangle while loading or when every source fails.
struct GameCover: View {
    let primary: URL?
    let fallback: URL?
    let storeAppID: Int?
    var size: CGSize = CGSize(width: 56, height: 56)
    @State private var image: CGImage?

    var body: some View {
        ZStack {
            if DemoLibrary.enabled {
                GameArtwork(name: storeAppID.map { "steam-\($0)" } ?? primary?.host ?? "", role: .portrait)
                    .scaledToFill().frame(width: size.width, height: size.height).clipped()
            } else if let image {
                Image(decorative: image, scale: 2)
                    .resizable()
                    .scaledToFill()
                    .frame(width: size.width, height: size.height)
                    .clipped()
            } else {
                RoundedRectangle(cornerRadius: 10).fill(.quaternary)
            }
        }
        .frame(width: size.width, height: size.height)
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .accessibilityHidden(true)
        .task(id: "\(primary?.absoluteString ?? "")|\(fallback?.absoluteString ?? "")|\(storeAppID ?? 0)") {
            guard !DemoLibrary.enabled else { return }
            image = await CoverStore.shared.image(primary: primary, fallback: fallback, appID: storeAppID)
        }
    }
}
