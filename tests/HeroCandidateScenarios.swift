import Foundation

// These checks compile the production snapshot models directly. Localization
// is isolated so fixtures never access a user's App Group or account data.
enum L10n {
    static let locale = Locale(identifier: "en_US")
    static func widget(_ key: String, _ arguments: CVarArg...) -> String {
        String(format: key, locale: locale, arguments: arguments)
    }
}

@main
enum HeroCandidateScenarios {
    static func primary(_ id: String, platform: GamePlatform = .steam, minutes: Int) -> FeaturedGame {
        FeaturedGame(id: id, title: id, platform: platform, artworkName: id,
                     fortnightMinutes: minutes, lifetimeMinutes: minutes * 10)
    }

    static func psn(_ id: String, date: Date?, lifetime: Int = 0) -> FeaturedGame {
        FeaturedGame(id: id, title: id, platform: .playStation, artworkName: id,
                     fortnightMinutes: 0, lifetimeMinutes: lifetime, lastPlayedDate: date)
    }

    static func snapshot(primary: [FeaturedGame] = [], psn: [FeaturedGame] = [],
                         connected: [GamePlatform] = GamePlatform.allCases,
                         walls: [GamePlatform: [FeaturedGame]] = [:]) -> GameSnapshot {
        GameSnapshot(playerName: "fixture",
                     platforms: connected.map { PlatformActivity(platform: $0, playedMinutes: 100, gameCount: 10) },
                     recentGames: [], fortnightGames: primary, allTimeTopGame: .empty,
                     totalGameCount: 30, updatedAt: .now, galleryWalls: walls, psnPlayedGames: psn)
    }

    static func expect(_ snapshot: GameSnapshot, at date: Date, _ ids: [String], _ label: String) {
        let actual = snapshot.recentHeroCandidates(at: date).map(\.id)
        precondition(actual == ids, "\(label): expected \(ids), got \(actual)")
    }

    static func main() {
        let now = Date.now
        let cutoff = now.addingTimeInterval(-14 * 86_400)
        let steam = (1...10).map { primary("steam-\($0)", minutes: 200 - $0) }
        let nintendo = (1...10).map { primary("switch-\($0)", platform: .nintendo, minutes: 200 - $0 * 2) }
        let newest = psn("ps-new", date: now.addingTimeInterval(-3_600), lifetime: 1)
        let older = psn("ps-old", date: now.addingTimeInterval(-86_400), lifetime: 100_000)
        let oldest = psn("ps-third", date: now.addingTimeInterval(-2 * 86_400))

        expect(snapshot(), at: now, [], "no recent play")
        expect(snapshot(primary: steam + nintendo, psn: [older, newest]), at: now,
               ["steam-1", "steam-2", "ps-new"], "20 primary games reserve third for latest PSN")
        expect(snapshot(primary: steam), at: now,
               ["steam-1", "steam-2", "steam-3"], "no PSN keeps primary top three")
        expect(snapshot(primary: [steam[0]], psn: [older, newest]), at: now,
               ["steam-1", "ps-new"], "one primary appends one PSN without gaps")
        expect(snapshot(psn: [oldest, older, newest, psn("ps-fourth", date: now.addingTimeInterval(-4 * 86_400))]),
               at: now, ["ps-new", "ps-old", "ps-third"], "PSN only ranks by date and caps at three")
        expect(snapshot(psn: [newest]), at: now, ["ps-new"], "PSN only one title")
        expect(snapshot(psn: [older, newest]), at: now, ["ps-new", "ps-old"], "PSN only two titles")
        expect(snapshot(primary: [primary("zero-steam", minutes: 0),
                                  primary("zero-switch", platform: .nintendo, minutes: 0)],
                        psn: [oldest, newest, older]),
               at: now, ["ps-new", "ps-old", "ps-third"], "connected Steam and Switch with zero recent minutes")
        expect(snapshot(primary: steam, psn: [psn("ancient", date: now.addingTimeInterval(-730 * 86_400))]),
               at: now, ["steam-1", "steam-2", "steam-3"], "two-year-old PSN does not reserve a slot")
        expect(snapshot(psn: [psn("boundary", date: cutoff)]), at: now, ["boundary"], "14-day boundary included")
        expect(snapshot(psn: [psn("expired", date: cutoff.addingTimeInterval(-1))]), at: now, [], "expired date excluded")
        expect(snapshot(psn: [psn("future", date: now.addingTimeInterval(60)), newest]),
               at: now, ["ps-new"], "future date excluded without losing valid game")
        expect(snapshot(psn: [psn("unknown", date: nil)]), at: now, [], "missing date excluded")
        expect(snapshot(psn: [newest, newest, older]), at: now, ["ps-new", "ps-old"], "duplicate PSN titles excluded")
        expect(snapshot(psn: [newest], connected: [.steam]), at: now, [], "disconnected PSN ignored")
        expect(snapshot(primary: [steam[0], steam[0], steam[1], steam[2]]), at: now,
               ["steam-1", "steam-2", "steam-3"], "duplicate primary titles do not consume slots")
        expect(snapshot(primary: steam, connected: [.playStation]), at: now, [], "disconnected primary ignored")
        let tied = psn("ps-a", date: newest.lastPlayedDate, lifetime: 0)
        expect(snapshot(psn: [newest, tied]), at: now, ["ps-a", "ps-new"], "equal dates have stable order")

        let formatter = ISO8601DateFormatter()
        var undatedDuration = PSNGame(id: "unknown-duration", name: "fixture", lifetimeMinutes: 0,
                                     lastPlayed: formatter.string(from: now.addingTimeInterval(-600)))
        undatedDuration.hasPlaytime = false
        let library = PSNLibrary(games: [
            PSNGame(id: "invalid", name: "fixture", lifetimeMinutes: 500, lastPlayed: "invalid"),
            PSNGame(id: "future", name: "fixture", lifetimeMinutes: 500,
                    lastPlayed: formatter.string(from: now.addingTimeInterval(86_400))),
            PSNGame(id: "older", name: "fixture", lifetimeMinutes: 999,
                    lastPlayed: formatter.string(from: now.addingTimeInterval(-86_400))),
            undatedDuration
        ])
        let merged = WidgetSnapshots(steam: nil, nintendo: nil,
                                     playStation: PSNSnapshot(library: library, syncedAt: now)).gameSnapshot
        expect(merged, at: now, ["psn-unknown-duration", "psn-older"], "snapshot conversion preserves date without duration")
        precondition(merged.hasRecentHeroGames)
        precondition(merged.showcaseArtwork[.playStation] == undatedDuration.featuredGame.artworkName)
        precondition(merged.lastPlayedRows.first?.date == undatedDuration.lastPlayedDate)
        precondition(merged.fortnightPlayedMinutes == 0 && merged.fortnightSourceLabel.isEmpty,
                     "PSN lifetime minutes must not enter fortnight totals")

        let zero = snapshot(walls: [.steam: [primary("favorite", minutes: 0)]])
        precondition(!zero.hasRecentHeroGames && !zero.heroCandidates.isEmpty,
                     "empty recent pool must still produce a safe widget entry")
        let historicalLatest = psn("historical-latest", date: now.addingTimeInterval(-30 * 86_400), lifetime: 1)
        let historicalFavorite = psn("historical-favorite", date: now.addingTimeInterval(-730 * 86_400), lifetime: 100_000)
        let historical = snapshot(psn: [historicalFavorite, historicalLatest], connected: [.playStation],
                                  walls: [.playStation: [historicalFavorite, historicalLatest]])
        precondition(!historical.hasRecentHeroGames)
        precondition(historical.heroCandidates.map(\.id) == [historicalLatest.id],
                     "PSN background must also use date rather than lifetime playtime")
        let unknownPSN = snapshot(psn: [psn("undated", date: nil, lifetime: 100_000)], connected: [.playStation])
        precondition(unknownPSN.backgroundHeroCandidates.isEmpty,
                     "missing PSN dates cannot establish a last-played background")
        print("23 hero selection and snapshot scenarios passed")

        // 首次导入会把示例链接直接粘进输入框，也可能复制带查询参数的地址。
        let steamID = "76561198000000000"
        precondition(SteamProfile(" steamcommunity.com/id/sample/ ") == .vanity("sample"))
        precondition(SteamProfile("https://www.steamcommunity.com/id/sample/?l=english") == .vanity("sample"))
        precondition(SteamProfile(steamID) == .id(steamID))
        precondition(SteamProfile("https://steamcommunity.com/profiles/\(steamID)") == .id(steamID))
        for bad in ["", "steamcommunity.com.evil.example/id/sample", "steamcommunity.com/id/",
                    "steamcommunity.com/profiles/123", "https://example.org@steamcommunity.com/id/sample",
                    "ftp://steamcommunity.com/id/name"] {
            precondition(SteamProfile(bad) == nil, bad)
        }
        for style in AggregateStyle.allCases {
            precondition(AggregateStyle(widgetURL: style.widgetURL) == style)
        }
        precondition(AggregateStyle(widgetURL: URL(string: "hourcade://widget/invalid")!) == nil)
        precondition(AggregateStyle(widgetURL: URL(string: "hourcade://other/mini")!) == nil)
        precondition(AggregateStyle.galleryNintendo.platform == .nintendo)
        precondition(AggregateStyle.playStationMini.platform == .playStation)
        precondition(AggregateStyle.heroNoValue.platform == nil)
        precondition(AggregateStyle.allCases.filter(\.isMedium).count == 4)

        let hot = SteamGame(id: 100, name: "Hot", lifetimeMinutes: 600, fortnightMinutes: 250, lastPlayedAt: 10)
        let latest = SteamGame(id: 200, name: "Latest", lifetimeMinutes: 30, fortnightMinutes: 20, lastPlayedAt: 20)
        let data = WidgetSnapshots(steam: .init(library: .init(games: [hot, latest], recent: [hot, latest]), syncedAt: now),
                                   nintendo: nil, playStation: nil).gameSnapshot
        precondition(data.showcaseArtwork[.steam] == latest.featuredGame.artworkName)
        precondition(data.galleryWalls[.steam]?.first?.id == hot.featuredGame.id)
        precondition(data.lastPlayedRows.first?.title == latest.name)
        print("Steam profile, widget route and last-played checks passed")

        let fixed = Date(timeIntervalSince1970: 1_700_000_000)
        let dated = (1...5).map { psn("date-\($0)", date: fixed.addingTimeInterval(-Double($0) * 60)) }
        let primaries = (1...5).map { primary("candidate-\($0)", minutes: 200 - $0) }
        let pool = snapshot(primary: primaries, psn: dated)
        for count in WidgetRecentCount.allCases {
            let resolved = WidgetDisplayOptions(recentCount: count).resolve(snapshot: pool, at: fixed)
            let expected = count == .automatic ? 3 : count.rawValue
            precondition(resolved.recentGames.count == expected, "近期封面数量 \(count)")
            if count == .hidden {
                precondition(resolved.featuredGame.id != "empty", "隐藏封面不隐藏背景")
            }
        }
        let fixedBackground = WidgetDisplayOptions(recentCount: .five, showsFortnightStats: false, rotatesBackground: false)
        let first = fixedBackground.resolve(snapshot: pool, at: fixed)
        let later = fixedBackground.resolve(snapshot: pool, at: fixed.addingTimeInterval(900))
        precondition(first.featuredGame.identity == later.featuredGame.identity, "关闭轮换跨时间槽固定背景")
        precondition(first.recentGames.count == 5, "隐藏统计不改变近期游戏")
        precondition(WidgetDisplayOptions(recentCount: .five).resolve(snapshot: snapshot(), at: fixed).featuredGame.id == "empty",
                     "无候选时安全占位")
        let insufficient = snapshot(primary: [primaries[0]], psn: dated)
        precondition(insufficient.recentHeroCandidates(at: fixed, limit: 5).count == 5, "显式数量由日期候选补齐")
        precondition(snapshot(psn: dated).recentHeroCandidates(at: fixed, limit: 5).count == 5, "纯日期来源填满容量")

        var fixtures = WidgetSnapshots(steam: nil, nintendo: nil, playStation: nil)
        let sources = (0..<7).map { GamePlatform(rawValue: "fixture\($0)")! }
        for count in 0...7 {
            fixtures.extraPlatforms = sources.prefix(count).enumerated().map { index, platform in
                let game = PlatformGameRecord(id: "same-id", title: "fixture-\(index)", artworkName: "fixture-\(index)",
                                              lifetimeMinutes: index == 0 ? 10_000 : index * 10,
                                              fortnightMinutes: index == 0 ? 9_000 : index,
                                              lastPlayedDate: fixed.addingTimeInterval(-Double(index + 1)))
                return PlatformSnapshotRecord(platform: platform, isConnected: true, syncedAt: fixed,
                                              count: 1, countScope: .played, supportsLifetimeMinutes: true,
                                              supportsFortnightMinutes: true, games: [game])
            }
            let all = WidgetDisplayOptions().resolve(fixtures, at: fixed)
            precondition(all.snapshot.connectedPlatformCount == count, "全部模式包含 \(count) 个来源")
            let selected = WidgetDisplayOptions(selection: .selected(Set(sources.dropFirst().prefix(count))))
                .resolve(fixtures, at: fixed)
            precondition(!selected.snapshot.connectedPlatforms.contains { $0.platform == sources[0] }, "未选榜首来源")
            precondition(!selected.snapshot.recentGames.contains { $0.platform == sources[0] }, "筛选先于近期截取")
            precondition(!selected.snapshot.heroCandidates(at: fixed).contains { $0.id != "empty" && $0.platform == sources[0] },
                         "未选来源不出现在背景")
            let plan = WidgetPlatformCapacity(count: count, availableWidth: 420, minimumColumnWidth: 84,
                                              maximumColumns: 3, maximumRows: 2)
            precondition(plan.visibleCount + plan.omittedCount == count, "溢出计数包括所有所选来源")
            precondition(plan.visibleCount + (plan.omittedCount > 0 ? 1 : 0) <= plan.columns * 2, "容量不超出两行")
        }
        let empty = WidgetDisplayOptions(selection: .selected([])).resolve(fixtures, at: fixed)
        precondition(!empty.snapshot.hasData && empty.snapshot.recentGames.isEmpty, "指定空集合不泄漏全部来源")
        let only = WidgetDisplayOptions(selection: .selected([sources[1]])).resolve(fixtures, at: fixed)
        precondition(only.snapshot.connectedPlatforms.map(\.platform) == [sources[1]], "每个实例独立选择")
        precondition(WidgetDisplayOptions().resolve(fixtures, at: fixed).snapshot.connectedPlatformCount == 7,
                     "新增来源进入全部模式")
        let url = WidgetDisplayOptions.platformsURL([sources[1], sources[3]])!
        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first?.value
        precondition(url.host == "platforms" && query == "fixture1,fixture3", "溢出链接仅含所选稳定 ID")
        print("Widget options, 0–7 platform capacity, selection and fixed rotation checks passed")
    }
}
