import Foundation

/// Platform APIs date-stamp play records in slightly different ISO 8601 shapes;
/// this tries the common variants before giving up (the row then sorts last).
enum SnapshotDates {
    nonisolated(unsafe) private static let fractional = makeFractional()
    nonisolated(unsafe) private static let internet = makeInternet()
    private static let plain = makePlain()

    private static func makeFractional() -> ISO8601DateFormatter {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }

    private static func makeInternet() -> ISO8601DateFormatter {
        ISO8601DateFormatter()
    }

    private static func makePlain() -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
        return formatter
    }

    static func parse(_ value: String) -> Date? {
        fractional.date(from: value) ?? internet.date(from: value) ?? plain.date(from: value)
    }
}

struct PSNGame: Identifiable, Codable, Sendable {
    let id: String
    let name: String
    let lifetimeMinutes: Int
    let lastPlayed: String?
    var imageURL: URL? = nil
    var hasPlaytime = true

    var lastPlayedDate: Date? {
        guard let lastPlayed, !lastPlayed.isEmpty else { return nil }
        return SnapshotDates.parse(lastPlayed)
    }

    var featuredGame: FeaturedGame {
        FeaturedGame(id: "psn-" + id, title: name, platform: .playStation,
                     artworkName: "psn-" + id, fortnightMinutes: 0,
                     lifetimeMinutes: lifetimeMinutes, lastPlayedDate: lastPlayedDate,
                     hasPlaytime: hasPlaytime)
    }
}

/// Account-level trophy counts. The per-game breakdown is fetched lazily by
/// the platform page (one request per title) and never persisted here.
extension PSNGame {
    private enum CodingKeys: String, CodingKey { case id, name, lifetimeMinutes, lastPlayed, imageURL, hasPlaytime }
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(String.self, forKey: .id)
        name = try values.decode(String.self, forKey: .name)
        let minutes = try values.decodeIfPresent(Int.self, forKey: .lifetimeMinutes)
        lifetimeMinutes = minutes ?? 0
        lastPlayed = try values.decodeIfPresent(String.self, forKey: .lastPlayed)
        imageURL = try values.decodeIfPresent(URL.self, forKey: .imageURL)
        hasPlaytime = try values.decodeIfPresent(Bool.self, forKey: .hasPlaytime) ?? (minutes != nil)
    }
}

struct PSNTrophyCounts: Codable, Sendable {
    var bronze: Int = 0
    var silver: Int = 0
    var gold: Int = 0
    var platinum: Int = 0
}

extension PSNTrophyCounts {
    private enum CodingKeys: String, CodingKey { case bronze, silver, gold, platinum }
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        bronze = try values.decodeIfPresent(Int.self, forKey: .bronze) ?? 0
        silver = try values.decodeIfPresent(Int.self, forKey: .silver) ?? 0
        gold = try values.decodeIfPresent(Int.self, forKey: .gold) ?? 0
        platinum = try values.decodeIfPresent(Int.self, forKey: .platinum) ?? 0
    }
}

struct PSNTrophies: Codable, Sendable {
    var level: Int? = nil
    var earned: PSNTrophyCounts = PSNTrophyCounts()
    // Summed across every trophy title the account owns; the completion rate
    // is earned ÷ defined.
    var earnedTotal: Int? = nil
    var definedTotal: Int? = nil
}

extension PSNTrophies {
    private enum CodingKeys: String, CodingKey { case level, earned, earnedTotal, definedTotal }
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        level = try values.decodeIfPresent(Int.self, forKey: .level)
        earned = try values.decodeIfPresent(PSNTrophyCounts.self, forKey: .earned) ?? PSNTrophyCounts()
        earnedTotal = try values.decodeIfPresent(Int.self, forKey: .earnedTotal)
        definedTotal = try values.decodeIfPresent(Int.self, forKey: .definedTotal)
    }
}

struct PSNLibrary: Codable, Sendable {
    let games: [PSNGame]
    var onlineID: String? = nil
    var avatarURL: URL? = nil
    var trophies: PSNTrophies? = nil
    var totalMinutes: Int { games.reduce(0) { $0 + $1.lifetimeMinutes } }
}

struct PSNSnapshot: Codable, Sendable {
    let library: PSNLibrary
    let syncedAt: Date
}

struct NintendoGame: Codable, Identifiable, Sendable {
    let name: String
    let imageUri: String
    let totalPlayTime: Int
    let firstPlayedAt: Int
    // Unix timestamp of the play history's `lastPlayedAt`. Snapshots saved before
    // this field shipped have none and fall back to `firstPlayedAt` below.
    var lastPlayedAt: Int? = nil
    // Two-week minutes, summed from the API's daily play records. Snapshots
    // saved before this field shipped have none.
    var fortnightMinutes: Int = 0
    // Nintendo's own title identifier, which the store page and the play history
    // never agree on. Older snapshots saved before the account login shipped have
    // no value and fall back to the fields below.
    var titleId: String? = nil
    var hasLifetimeMinutes = true
    var hasFortnightMinutes = true

    var id: String { titleId ?? name }

    var lastPlayedDate: Date? {
        let timestamp = lastPlayedAt ?? firstPlayedAt
        guard timestamp > 0 else { return nil }
        return Date(timeIntervalSince1970: TimeInterval(timestamp))
    }

    var featuredGame: FeaturedGame {
        FeaturedGame(
            id: "nintendo-" + id,
            title: name,
            platform: .nintendo,
            artworkName: "nintendo-" + (titleId?.lowercased() ?? name),
            fortnightMinutes: fortnightMinutes,
            lifetimeMinutes: totalPlayTime,
            lastPlayedDate: lastPlayedDate,
            hasPlaytime: hasLifetimeMinutes
        )
    }
}

extension NintendoGame {
    private enum CodingKeys: String, CodingKey {
        case name, imageUri, totalPlayTime, firstPlayedAt, lastPlayedAt, fortnightMinutes, titleId
        case hasLifetimeMinutes, hasFortnightMinutes
    }
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        name = try values.decode(String.self, forKey: .name)
        imageUri = try values.decodeIfPresent(String.self, forKey: .imageUri) ?? ""
        let lifetime = try values.decodeIfPresent(Int.self, forKey: .totalPlayTime)
        let fortnight = try values.decodeIfPresent(Int.self, forKey: .fortnightMinutes)
        totalPlayTime = lifetime ?? 0
        firstPlayedAt = try values.decodeIfPresent(Int.self, forKey: .firstPlayedAt) ?? 0
        lastPlayedAt = try values.decodeIfPresent(Int.self, forKey: .lastPlayedAt)
        fortnightMinutes = fortnight ?? 0
        titleId = try values.decodeIfPresent(String.self, forKey: .titleId)
        hasLifetimeMinutes = try values.decodeIfPresent(Bool.self, forKey: .hasLifetimeMinutes) ?? (lifetime != nil)
        hasFortnightMinutes = try values.decodeIfPresent(Bool.self, forKey: .hasFortnightMinutes) ?? (fortnight != nil)
    }
}

struct NintendoSnapshot: Codable, Sendable {
    let games: [NintendoGame]
    let syncedAt: Date
    // The Nintendo Account nickname the history belongs to. Snapshots saved by the
    // nxapi round-trip have none, and the account login fills it best effort.
    var accountName: String? = nil
    var avatarURL: URL? = nil
    var totalMinutes: Int { games.reduce(0) { $0 + $1.totalPlayTime } }
}

/// 只含组件需要的展示字段，不保存凭据或原始网络响应。
struct PlatformGameRecord: Codable, Sendable {
    let id: String
    let title: String
    let artworkName: String
    let lifetimeMinutes: Int?
    let fortnightMinutes: Int?
    let lastPlayedDate: Date?
    var achievementEarned: Int? = nil
    var achievementTotal: Int? = nil
    var trophyEarned: Int? = nil
    var trophyDefined: Int? = nil

    func featured(on platform: GamePlatform) -> FeaturedGame {
        FeaturedGame(id: id, title: title, platform: platform, artworkName: artworkName,
                     fortnightMinutes: fortnightMinutes ?? 0, lifetimeMinutes: lifetimeMinutes ?? 0,
                     achievementEarned: achievementEarned, achievementTotal: achievementTotal,
                     trophyEarned: trophyEarned, trophyDefined: trophyDefined,
                     lastPlayedDate: lastPlayedDate, hasPlaytime: lifetimeMinutes != nil)
    }
}

struct PlatformSnapshotRecord: Codable, Sendable {
    let platform: GamePlatform
    var isConnected: Bool
    var syncedAt: Date?
    var count: Int?
    var countScope: GameCountScope
    var supportsLifetimeMinutes: Bool
    var supportsFortnightMinutes: Bool
    var games: [PlatformGameRecord]
    var playerName: String? = nil
    var avatarName: String? = nil
    var personaState: Int? = nil
    var playingGame: String? = nil
    var level: Int? = nil

    var lifetimeCoverage: PlaytimeCoverage { coverage(\.lifetimeMinutes, supported: supportsLifetimeMinutes) }
    var fortnightCoverage: PlaytimeCoverage { coverage(\.fortnightMinutes, supported: supportsFortnightMinutes) }

    private func coverage(_ key: KeyPath<PlatformGameRecord, Int?>, supported: Bool) -> PlaytimeCoverage {
        let values = games.compactMap { $0[keyPath: key] }.map { max($0, 0) }
        let known = values.isEmpty ? (games.isEmpty && supported ? 0 : nil) : values.reduce(0, +)
        return PlaytimeCoverage(knownMinutes: known, knownRecords: values.count, totalRecords: games.count)
    }
}

struct WidgetSnapshots: Codable, Sendable {
    let steam: SteamSnapshot?
    let nintendo: NintendoSnapshot?
    let playStation: PSNSnapshot?
    // Steam achievement and PSN trophy rollups, computed by the app from its
    // caches and handed to the widget extension through the app group. Empty
    // when the app hasn't refreshed since this feature shipped.
    var progress: PlatformProgress = PlatformProgress()
    // 兼容文件只携带关联标记，扩展来源仅存于版本化文件。
    var publicationID: String? = nil
    var publishedAt: Date? = nil
    var extraPlatforms: [PlatformSnapshotRecord] = []

    /// Per-platform game walls, sorted like the platform pages (recent play
    /// first, then last-played, then lifetime), annotated with per-game
    /// achievement/trophy progress. Feeds the platform cards (A4–A6).
    var gamesByPlatform: [GamePlatform: [FeaturedGame]] {
        var walls: [GamePlatform: [FeaturedGame]] = [:]
        if let steam {
            walls[.steam] = steam.library.games
                .sorted { lhs, rhs in
                    if let r = GameListOrder.fortnight(lhs.fortnightMinutes, rhs.fortnightMinutes) { return r }
                    if let r = GameListOrder.lastPlayed(lhs.lastPlayedDate, rhs.lastPlayedDate) { return r }
                    return lhs.lifetimeMinutes > rhs.lifetimeMinutes
                }
                .map { game in
                    var featured = game.featuredGame
                    if let progress = progress.achievement(appID: game.id) {
                        featured.achievementEarned = progress.earned
                        featured.achievementTotal = progress.total
                    }
                    return featured
                }
        }
        if let nintendo {
            walls[.nintendo] = nintendo.games
                .sorted { lhs, rhs in
                    if let r = GameListOrder.fortnight(lhs.fortnightMinutes, rhs.fortnightMinutes) { return r }
                    if let r = GameListOrder.lastPlayed(lhs.lastPlayedDate, rhs.lastPlayedDate) { return r }
                    return lhs.totalPlayTime > rhs.totalPlayTime
                }
                .map(\.featuredGame)
        }
        if let playStation {
            walls[.playStation] = playStation.library.games
                .sorted { lhs, rhs in
                    if let r = GameListOrder.lastPlayed(lhs.lastPlayedDate, rhs.lastPlayedDate) { return r }
                    return lhs.lifetimeMinutes > rhs.lifetimeMinutes
                }
                .map { game in
                    var featured = game.featuredGame
                    if let progress = progress.trophy(titleId: game.id) {
                        featured.trophyEarned = progress.earned
                        featured.trophyDefined = progress.defined
                    }
                    return featured
                }
        }
        for source in extraPlatforms where source.isConnected {
            walls[source.platform] = source.games.map { $0.featured(on: source.platform) }.sorted { lhs, rhs in
                if let r = GameListOrder.fortnight(lhs.fortnightMinutes, rhs.fortnightMinutes) { return r }
                if let r = GameListOrder.lastPlayed(lhs.lastPlayedDate, rhs.lastPlayedDate) { return r }
                if lhs.lifetimeMinutes != rhs.lifetimeMinutes { return lhs.lifetimeMinutes > rhs.lifetimeMinutes }
                return lhs.id < rhs.id
            }
        }
        return walls
    }

    /// The platform's most recently played game (lifetime top as fallback),
    /// used as the medium widgets' artwork backdrop.
    func recentShowcase(for platform: GamePlatform, at now: Date = .now) -> FeaturedGame? {
        func latest<T>(_ games: [T], date: KeyPath<T, Date?>, minutes: KeyPath<T, Int>) -> T? {
            return games.filter { ($0[keyPath: date] ?? .distantPast) <= now }.max { lhs, rhs in
                let l = lhs[keyPath: date]
                let r = rhs[keyPath: date]
                if l != r { return (l ?? .distantPast) < (r ?? .distantPast) }
                return lhs[keyPath: minutes] < rhs[keyPath: minutes]
            }
        }
        let fallback = extraPlatforms.first { $0.platform == platform && $0.isConnected }?.games
            .filter { ($0.lastPlayedDate ?? .distantPast) <= now }
            .max { lhs, rhs in
                if lhs.lastPlayedDate != rhs.lastPlayedDate {
                    return (lhs.lastPlayedDate ?? .distantPast) < (rhs.lastPlayedDate ?? .distantPast)
                }
                return (lhs.lifetimeMinutes ?? 0) < (rhs.lifetimeMinutes ?? 0)
            }?.featured(on: platform)
        switch platform {
        case .steam:
            return latest(steam?.library.games ?? [], date: \.lastPlayedDate, minutes: \.lifetimeMinutes)?.featuredGame ?? fallback
        case .nintendo:
            return latest(nintendo?.games ?? [], date: \.lastPlayedDate, minutes: \.totalPlayTime)?.featuredGame ?? fallback
        case .playStation:
            return latest(playStation?.library.games ?? [], date: \.lastPlayedDate, minutes: \.lifetimeMinutes)?.featuredGame ?? fallback
        default: return fallback
        }
    }

    /// 从来源记录构建视图之前保留完整列表，确保筛选后仍可补位。
    func platformRecords() -> [PlatformSnapshotRecord] {
        var records: [PlatformSnapshotRecord] = []
        if let steam {
            let recent = Dictionary(steam.library.recent.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            let ownedIDs = Set(steam.library.games.map(\.id))
            let allGames = steam.library.games + steam.library.recent.filter { !ownedIDs.contains($0.id) }
            let games = allGames.map { game in
                let achievement = progress.achievement(appID: game.id)
                let period = recent[game.id] ?? game
                return PlatformGameRecord(id: String(game.id), title: game.name, artworkName: game.featuredGame.artworkName,
                    lifetimeMinutes: game.hasLifetimeMinutes ? game.lifetimeMinutes : nil,
                    fortnightMinutes: period.hasFortnightMinutes ? period.fortnightMinutes : nil,
                    lastPlayedDate: game.lastPlayedDate, achievementEarned: achievement?.earned, achievementTotal: achievement?.total)
            }
            records.append(PlatformSnapshotRecord(platform: .steam, isConnected: true, syncedAt: steam.syncedAt,
                count: steam.library.games.count, countScope: .library, supportsLifetimeMinutes: true, supportsFortnightMinutes: true,
                games: games, playerName: steam.library.player?.name, avatarName: steam.library.player?.avatarName,
                personaState: steam.library.player?.personaState, playingGame: steam.library.player?.playingGame,
                level: steam.library.player?.level))
        }
        if let nintendo {
            let games = nintendo.games.map { game in
                PlatformGameRecord(id: game.featuredGame.id, title: game.name, artworkName: game.featuredGame.artworkName,
                    lifetimeMinutes: game.hasLifetimeMinutes ? game.totalPlayTime : nil,
                    fortnightMinutes: game.hasFortnightMinutes ? game.fortnightMinutes : nil, lastPlayedDate: game.lastPlayedDate)
            }
            records.append(PlatformSnapshotRecord(platform: .nintendo, isConnected: true, syncedAt: nintendo.syncedAt,
                count: games.count, countScope: .played, supportsLifetimeMinutes: true, supportsFortnightMinutes: true,
                games: games, playerName: nintendo.accountName))
        }
        if let playStation {
            let games = playStation.library.games.map { game in
                let trophy = progress.trophy(titleId: game.id)
                return PlatformGameRecord(id: game.featuredGame.id, title: game.name, artworkName: game.featuredGame.artworkName,
                    lifetimeMinutes: game.hasPlaytime ? game.lifetimeMinutes : nil, fortnightMinutes: nil,
                    lastPlayedDate: game.lastPlayedDate, trophyEarned: trophy?.earned, trophyDefined: trophy?.defined)
            }
            records.append(PlatformSnapshotRecord(platform: .playStation, isConnected: true, syncedAt: playStation.syncedAt,
                count: games.count, countScope: .played, supportsLifetimeMinutes: true, supportsFortnightMinutes: false,
                games: games, playerName: playStation.library.onlineID, level: playStation.library.trophies?.level))
        }
        records.append(contentsOf: extraPlatforms)
        return records
    }

    var recentlyPlayedAcrossPlatforms: [RecentGame] { recentlyPlayedAcrossPlatforms(at: .now, limit: 8) }

    func recentlyPlayedAcrossPlatforms(at now: Date, limit: Int) -> [RecentGame] {
        Self.recentGames(in: platformRecords(), at: now, limit: limit)
    }

    private static func recentGames(in records: [PlatformSnapshotRecord], at now: Date, limit: Int) -> [RecentGame] {
        records.filter(\.isConnected).flatMap { source in
            source.games.compactMap { game -> (Date, RecentGame)? in
                guard let date = game.lastPlayedDate, date <= now else { return nil }
                return (date, RecentGame(id: game.id, title: game.title, platform: source.platform,
                                         artworkName: game.artworkName, weekMinutes: game.fortnightMinutes ?? 0))
            }
        }.sorted { lhs, rhs in
            if lhs.0 != rhs.0 { return lhs.0 > rhs.0 }
            return lhs.1.identity < rhs.1.identity
        }.prefix(max(0, limit)).map(\.1)
    }

    var gameSnapshot: GameSnapshot { gameSnapshot(at: .now) }

    func gameSnapshot(at now: Date = .now, recentLimit: Int = 8) -> GameSnapshot {
        gameSnapshot(selecting: Set(GamePlatform.allCases + extraPlatforms.map(\.platform)), at: now, recentLimit: recentLimit)
    }

    func gameSnapshot(selecting selected: Set<GamePlatform>, at now: Date = .now, recentLimit: Int = 8) -> GameSnapshot {
        var chosen = WidgetSnapshots(steam: selected.contains(.steam) ? steam : nil,
                                     nintendo: selected.contains(.nintendo) ? nintendo : nil,
                                     playStation: selected.contains(.playStation) ? playStation : nil)
        chosen.extraPlatforms = extraPlatforms.filter { selected.contains($0.platform) }
        var selectedProgress = progress
        let additionalIDs = Set(chosen.extraPlatforms.filter(\.isConnected).map(\.platform))
        if chosen.steam == nil && !additionalIDs.contains(.steam) {
            selectedProgress.steamEarned = 0; selectedProgress.steamTotal = 0
            selectedProgress.achievementsByGame = [:]
        }
        if chosen.playStation == nil && !additionalIDs.contains(.playStation) {
            selectedProgress.trophyEarned = 0; selectedProgress.trophyDefined = 0; selectedProgress.trophyPlatinum = 0
            selectedProgress.trophyGold = 0; selectedProgress.trophySilver = 0; selectedProgress.trophyBronze = 0
            selectedProgress.trophiesByTitle = [:]
        }
        chosen.progress = selectedProgress
        return chosen.makeGameSnapshot(selected: selected, now: now, recentLimit: recentLimit)
    }

    private func makeGameSnapshot(selected: Set<GamePlatform>, now: Date, recentLimit: Int) -> GameSnapshot {
        let steamData = steam?.gameSnapshot
        let records = platformRecords().filter(\.isConnected)
        // 仅日期来源不和两周分钟比较，保留完整候选直到展示时截取。
        let psnPlayed = records.filter { !$0.supportsFortnightMinutes && $0.isConnected }
            .flatMap { source in source.games.map { $0.featured(on: source.platform) } }
            .filter { $0.lastPlayedDate.map { $0 <= now } ?? false }
            .sorted { lhs, rhs in
                if lhs.lastPlayedDate != rhs.lastPlayedDate {
                    return (lhs.lastPlayedDate ?? .distantPast) > (rhs.lastPlayedDate ?? .distantPast)
                }
                return lhs.identity < rhs.identity
            }
        let nintendoFavorite = nintendo?.games.filter(\.hasLifetimeMinutes).max { $0.totalPlayTime < $1.totalPlayTime }?.featuredGame
        let psnFavorite = playStation?.library.games.filter(\.hasPlaytime).max { $0.lifetimeMinutes < $1.lifetimeMinutes }?.featuredGame
        let extraFavorites = extraPlatforms.filter(\.isConnected).compactMap { source in
            source.games.filter { $0.lifetimeMinutes != nil }
                .max { ($0.lifetimeMinutes ?? 0) < ($1.lifetimeMinutes ?? 0) }?.featured(on: source.platform)
        }
        let favorites = [steamData?.allTimeTopGame, nintendoFavorite, psnFavorite].compactMap { $0 }.filter { $0.id != "empty" } + extraFavorites
        let recordByPlatform = Dictionary(records.map { ($0.platform, $0) }, uniquingKeysWith: { first, _ in first })
        let ordered = (GamePlatform.allCases + extraPlatforms.map(\.platform)).uniqued().filter { selected.contains($0) }
        let platforms: [PlatformActivity] = ordered.map { platform in
            guard let record = recordByPlatform[platform], record.isConnected else { return .disconnected(platform) }
            let coverage = record.lifetimeCoverage
            return PlatformActivity(platform: platform, playedMinutes: coverage.knownMinutes ?? 0,
                                    gameCount: record.count ?? 0, hasPlaytime: coverage.knownMinutes != nil,
                                    hasGameCount: record.count != nil, countScope: record.countScope, playtimeCoverage: coverage)
        }
        let periods = records.filter(\.isConnected).map(\.fortnightCoverage)
        let knownPeriods = periods.compactMap(\.knownMinutes)
        let periodCoverage = PlaytimeCoverage(knownMinutes: knownPeriods.isEmpty ? nil : knownPeriods.reduce(0, +),
            knownRecords: periods.reduce(0) { $0 + ($1.totalRecords == 0 && $1.knownMinutes != nil ? 1 : $1.knownRecords) },
            totalRecords: periods.reduce(0) { $0 + max($1.totalRecords, 1) })
        // The A2 activity panel: each connected platform's most recent session.
        var lastPlayed: [LastPlayedRow] = []
        if let steam, let latest = steam.library.games.compactMap(\.lastPlayedDate).filter({ $0 <= now }).max() {
            let game = steam.library.games
                .filter { $0.lastPlayedDate == latest }
                .max { $0.lifetimeMinutes < $1.lifetimeMinutes }
            if let game {
                lastPlayed.append(LastPlayedRow(platform: .steam, title: game.name, date: latest))
            }
        }
        if let nintendo, let latest = nintendo.games.compactMap(\.lastPlayedDate).filter({ $0 <= now }).max() {
            let game = nintendo.games
                .filter { $0.lastPlayedDate == latest }
                .max { $0.totalPlayTime < $1.totalPlayTime }
            if let game {
                lastPlayed.append(LastPlayedRow(platform: .nintendo, title: game.name, date: latest))
            }
        }
        if let playStation, let latest = psnPlayed.first(where: { $0.platform == .playStation })?.lastPlayedDate {
            let game = playStation.library.games
                .filter { $0.lastPlayedDate == latest }
                .max { $0.lifetimeMinutes < $1.lifetimeMinutes }
            if let game {
                lastPlayed.append(LastPlayedRow(platform: .playStation, title: game.name, date: latest))
            }
        }
        for source in extraPlatforms where source.isConnected {
            if let game = source.games.filter({ $0.lastPlayedDate.map { $0 <= now } ?? false })
                .max(by: { ($0.lastPlayedDate ?? .distantPast) < ($1.lastPlayedDate ?? .distantPast) }) {
                lastPlayed.append(LastPlayedRow(platform: source.platform, title: game.title, date: game.lastPlayedDate))
            }
        }
        lastPlayed.sort { lhs, rhs in
            switch (lhs.date, rhs.date) {
            case let (l?, r?): l > r
            case (.some, nil): true
            case (nil, .some): false
            default: false
            }
        }
        return GameSnapshot(
            playerName: steamData?.playerName ?? playStation?.library.onlineID ?? records.first(where: { $0.isConnected && $0.playerName != nil })?.playerName ?? L10n.widget("Connect your gaming platforms"),
            platforms: platforms,
            recentGames: Self.recentGames(in: records, at: now, limit: recentLimit),
            fortnightGames: records.filter(\.isConnected).flatMap { source in
                source.games.filter { ($0.fortnightMinutes ?? 0) > 0 }.map { $0.featured(on: source.platform) }
            },
            allTimeTopGame: favorites.max { $0.lifetimeMinutes < $1.lifetimeMinutes } ?? .empty,
            totalGameCount: platforms.reduce(0) { $0 + $1.gameCount },
            updatedAt: records.filter(\.isConnected).compactMap(\.syncedAt).max() ?? .distantPast,
            avatarName: steamData?.avatarName ?? records.first(where: { $0.platform == .steam })?.avatarName,
            platformHighlights: favorites,
            galleryWalls: gamesByPlatform,
            showcaseArtwork: Dictionary(uniqueKeysWithValues: ordered.map { ($0, recentShowcase(for: $0, at: now)?.artworkName ?? "") }),
            platformProgress: progress,
            steamPersonaState: steam?.library.player?.personaState ?? recordByPlatform[.steam]?.personaState,
            steamPlayingGame: steam?.library.player?.playingGame ?? recordByPlatform[.steam]?.playingGame,
            steamLevel: steam?.library.player?.level ?? recordByPlatform[.steam]?.level,
            psnTrophyLevel: playStation?.library.trophies?.level ?? recordByPlatform[.playStation]?.level,
            lastPlayedRows: lastPlayed,
            psnPlayedGames: psnPlayed,
            periodCoverage: periodCoverage
        )
    }
}

extension WidgetSnapshots {
    private enum CodingKeys: String, CodingKey { case steam, nintendo, playStation, progress, publicationID, publishedAt }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        // 旧宿主可能只留下这一份文件，单个来源损坏不应连带丢失其他平台。
        steam = try? values.decode(SteamSnapshot.self, forKey: .steam)
        nintendo = try? values.decode(NintendoSnapshot.self, forKey: .nintendo)
        playStation = try? values.decode(PSNSnapshot.self, forKey: .playStation)
        progress = (try? values.decode(PlatformProgress.self, forKey: .progress)) ?? PlatformProgress()
        publicationID = try values.decodeIfPresent(String.self, forKey: .publicationID)
        publishedAt = try values.decodeIfPresent(Date.self, forKey: .publishedAt)
        extraPlatforms = []
    }
}

/// 版本化文件逐项解码：坏来源不影响同代其他来源。
private struct LossyRecord: Decodable {
    let value: PlatformSnapshotRecord?
    init(from decoder: Decoder) throws { value = try? PlatformSnapshotRecord(from: decoder) }
}

struct VersionedWidgetSnapshots: Codable {
    static let currentVersion = 1
    let version: Int
    let publicationID: String
    let publishedAt: Date
    let platforms: [PlatformSnapshotRecord]
    let progress: PlatformProgress

    private enum CodingKeys: String, CodingKey { case version, publicationID, publishedAt, platforms, progress }
    init(publicationID: String, publishedAt: Date, platforms: [PlatformSnapshotRecord], progress: PlatformProgress) {
        version = Self.currentVersion
        self.publicationID = publicationID
        self.publishedAt = publishedAt
        self.platforms = platforms
        self.progress = progress
    }
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        version = try values.decode(Int.self, forKey: .version)
        publicationID = try values.decode(String.self, forKey: .publicationID)
        publishedAt = try values.decode(Date.self, forKey: .publishedAt)
        platforms = try values.decode([LossyRecord].self, forKey: .platforms).compactMap(\.value)
        progress = try values.decodeIfPresent(PlatformProgress.self, forKey: .progress) ?? PlatformProgress()
    }
}

enum WidgetSnapshotStore {
    private static let legacyName = "accounts-widget.json"
    private static let versionedName = "platforms-widget-v1.json"

    static func load() -> WidgetSnapshots? {
        guard let directory = SteamWidgetStore.container else { return nil }
        return load(from: directory)
    }

    /// 支持隔离容器和测试目录；未登记的 ID 不进入可展示数据。
    static func load(from directory: URL, catalog: PlatformCatalog = .published) -> WidgetSnapshots? {
        let decoder = JSONDecoder()
        let legacy = (try? Data(contentsOf: directory.appending(path: legacyName)))
            .flatMap { try? decoder.decode(WidgetSnapshots.self, from: $0) }
        let versioned = (try? Data(contentsOf: directory.appending(path: versionedName)))
            .flatMap { try? decoder.decode(VersionedWidgetSnapshots.self, from: $0) }
        guard let versioned, versioned.version == VersionedWidgetSnapshots.currentVersion else { return legacy }
        // 旧宿主重写文件会删除关联标记；中断也会形成不同代，均只读旧投影。
        if let legacy, legacy.publicationID != versioned.publicationID || legacy.publishedAt != versioned.publishedAt {
            return legacy
        }
        var seen = Set<GamePlatform>()
        let accepted = versioned.platforms.filter { record in
            guard catalog.registration(for: record.platform) != nil, seen.insert(record.platform).inserted else { return false }
            return record.count.map { $0 >= 0 } ?? true
        }
        if var legacy {
            // 发布标记相同时，版本文件还能补回兼容投影中损坏的单条记录。
            legacy.extraPlatforms = accepted.filter { record in
                switch record.platform {
                case .steam: legacy.steam == nil
                case .nintendo: legacy.nintendo == nil
                case .playStation: legacy.playStation == nil
                default: true
                }
            }
            return legacy
        }
        // 兼容文件不可读时仍可恢复同一完整版本的纯展示记录。
        var recovered = WidgetSnapshots(steam: nil, nintendo: nil, playStation: nil, progress: versioned.progress)
        recovered.extraPlatforms = accepted
        return recovered
    }

    static func save(_ snapshots: WidgetSnapshots) throws {
        guard let directory = SteamWidgetStore.container else { throw CocoaError(.fileNoSuchFile) }
        try save(snapshots, to: directory)
    }

    /// 旧扩展仍能读取展示字段和本地头像键，但不需要来源账号 ID 或远端素材地址。
    private static func legacyProjection(_ source: WidgetSnapshots) -> WidgetSnapshots {
        let steam = source.steam.map { snapshot in
            let player = snapshot.library.player.map { player in
                let avatar = player.avatarURL.map { URL(fileURLWithPath: "/").appendingPathComponent($0.lastPathComponent) }
                return SteamPlayer(name: "Steam", avatarURL: avatar, steamID: nil, level: player.level,
                                   countryCode: nil, personaState: player.personaState, playingGame: player.playingGame)
            }
            return SteamSnapshot(library: SteamLibrary(games: snapshot.library.games, recent: snapshot.library.recent,
                                                       player: player), syncedAt: snapshot.syncedAt)
        }
        let nintendo = source.nintendo.map { snapshot in
            let games = snapshot.games.map { game in
                NintendoGame(name: game.name, imageUri: "", totalPlayTime: game.totalPlayTime,
                             firstPlayedAt: game.firstPlayedAt, lastPlayedAt: game.lastPlayedAt,
                             fortnightMinutes: game.fortnightMinutes, titleId: game.titleId,
                             hasLifetimeMinutes: game.hasLifetimeMinutes, hasFortnightMinutes: game.hasFortnightMinutes)
            }
            return NintendoSnapshot(games: games, syncedAt: snapshot.syncedAt, accountName: nil, avatarURL: nil)
        }
        let playStation = source.playStation.map { snapshot in
            let games = snapshot.library.games.map { game in
                PSNGame(id: game.id, name: game.name, lifetimeMinutes: game.lifetimeMinutes, lastPlayed: game.lastPlayed,
                        imageURL: nil, hasPlaytime: game.hasPlaytime)
            }
            let library = PSNLibrary(games: games, onlineID: nil, avatarURL: nil,
                                     trophies: snapshot.library.trophies)
            return PSNSnapshot(library: library, syncedAt: snapshot.syncedAt)
        }
        return WidgetSnapshots(steam: steam, nintendo: nintendo, playStation: playStation, progress: source.progress)
    }

    static func save(_ snapshots: WidgetSnapshots, to directory: URL,
                     write: (Data, URL) throws -> Void = { try $0.write(to: $1, options: .atomic) }) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let publicationID = UUID().uuidString
        let now = Date()
        var legacy = legacyProjection(snapshots)
        legacy.extraPlatforms = []
        legacy.publicationID = publicationID
        legacy.publishedAt = now
        // 卡片只需要平台名称，展示快照不携带账号昵称或在线 ID。
        let records = snapshots.platformRecords().map { record in
            var display = record
            display.playerName = nil
            return display
        }
        let versioned = VersionedWidgetSnapshots(publicationID: publicationID, publishedAt: now,
                                                  platforms: records, progress: snapshots.progress)
        let encoder = JSONEncoder()
        // 先完整编码两个文件，再分别原子替换，失败会向调用者抛出。
        let legacyData = try encoder.encode(legacy)
        let versionedData = try encoder.encode(versioned)
        try write(legacyData, directory.appending(path: legacyName))
        try write(versionedData, directory.appending(path: versionedName))
    }
}
