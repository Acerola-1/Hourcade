import AppIntents
import Foundation

@main
struct WidgetIntentScenarios {
    @MainActor static func main() async throws {
        let now = Date(timeIntervalSince1970: 1_797_000_000)
        var sources = DemoLibrary.samples(at: now)
        sources.progress = DemoLibrary.progress(steam: true, psn: true)
        let entities = try await WidgetPlatformQuery().suggestedEntities()
        precondition(entities.map(\.id) == GamePlatform.allCases.map(\.rawValue))
        let suite = "HourcadeWidgetTests." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let draft = WidgetDisplayOptions(selection: .selected([.steam, .nintendo]), recentCount: .two,
                                         showsFortnightStats: false, rotatesBackground: false)
        _ = draft.resolve(sources, at: now)
        precondition(WidgetDisplayOptions.saved(for: .heroNoValue, in: defaults) == WidgetDisplayOptions())
        try draft.save(for: .heroNoValue, in: defaults)
        let saved = WidgetDisplayOptions.saved(for: .heroNoValue, in: UserDefaults(suiteName: suite)!)
        precondition(saved == draft)
        let card = CardEntry(date: now, style: .heroNoValue, content: saved.resolve(sources, at: now))
        precondition(card.timeline().entries.count == 1)
        precondition(card.content.snapshot.connectedPlatforms.map(\.platform) == [.steam, .nintendo])
        for style in AggregateStyle.allCases where style != .heroNoValue {
            precondition(WidgetDisplayOptions.saved(for: style, in: defaults) == WidgetDisplayOptions(singlePlatform: style.platform))
        }
        try WidgetDisplayOptions().save(for: .heroNoValue, in: defaults)
        precondition(defaults.data(forKey: AggregateStyle.heroNoValue.liveWidgetKind) == nil)
        let a = LargeWidgetIntent()
        let b = LargeWidgetIntent()
        precondition(a.options.selection == .all && a.options.recentCount == .automatic)
        precondition(a.options.showsFortnightStats && a.options.rotatesBackground)
        a.selection = .selected
        a.platforms = [entities[0]]
        b.selection = .selected
        b.platforms = [entities[1], entities[2]]
        b.recentCount = .five
        b.rotatesBackground = false
        b.showsFortnightStats = false
        let preview = WidgetDisplayOptions(selection: .selected([.nintendo, .playStation]), recentCount: .five,
                                           showsFortnightStats: false, rotatesBackground: false).resolve(sources, at: now)
        for selection in [[entities[0]], [], [WidgetPlatformEntity(id: "unknown")], [entities[1]]] {
            a.platforms = selection
            let resolved = a.options.resolve(sources, at: now)
            if selection.isEmpty || selection.first?.id == "unknown" {
                precondition(!resolved.snapshot.hasData && resolved.recentGames.isEmpty)
            } else {
                precondition(resolved.snapshot.connectedPlatforms.map(\.platform.rawValue) == selection.map(\.id))
            }
            let other = b.options.resolve(sources, at: now)
            precondition(other.snapshot.connectedPlatforms.map(\.platform) == [.nintendo, .playStation])
            precondition(other.snapshot.totalPlayedMinutes == preview.snapshot.totalPlayedMinutes)
            precondition(other.recentGames.map(\.identity) == preview.recentGames.map(\.identity))
            precondition(other.featuredGame.identity == preview.featuredGame.identity)
            precondition(!other.options.showsFortnightStats && !other.options.rotatesBackground)
        }
        // 同一选择跨断开与重连保留。排除更新时间最新且占据榜首的 Steam。
        a.platforms = [entities[1]]
        let missing = WidgetSnapshots(steam: sources.steam, nintendo: nil, playStation: sources.playStation,
                                      progress: sources.progress)
        let disconnected = a.options.resolve(missing, at: now)
        precondition(!disconnected.snapshot.hasData && disconnected.recentGames.isEmpty)
        let older = now.addingTimeInterval(-3600)
        let reconnected = WidgetSnapshots(steam: sources.steam,
            nintendo: NintendoSnapshot(games: sources.nintendo!.games, syncedAt: older),
            playStation: sources.playStation, progress: sources.progress)
        let selected = a.options.resolve(reconnected, at: now)
        let filtered = selected.snapshot
        precondition(filtered.updatedAt == older && filtered.totalGameCount == 6)
        precondition(filtered.totalPlayedMinutes == 388 * 60 && filtered.fortnightPlayedMinutes == 544)
        precondition(filtered.playtimeCoverage.knownMinutes == 388 * 60 && !filtered.playtimeCoverage.isPartial)
        precondition(filtered.steamLevel == nil && filtered.psnTrophyLevel == nil && filtered.steamPersonaState == nil)
        precondition(filtered.platformProgress.achievementsByGame.isEmpty && filtered.platformProgress.trophiesByTitle.isEmpty)
        precondition(filtered.platformProgress.steamTotal == 0 && filtered.platformProgress.trophyDefined == 0)
        precondition(filtered.galleryWalls.keys.map(\.rawValue) == ["nintendo"])
        precondition(filtered.showcaseArtwork.keys.map(\.rawValue) == ["nintendo"])
        precondition(filtered.lastPlayedRows.map(\.platform) == [.nintendo])
        precondition(selected.featuredGame.platform == .nintendo && selected.recentGames.allSatisfy { $0.platform == .nintendo })
        precondition(!filtered.fortnightSourceLabel.contains("Steam") && !filtered.recentPeriodTitle.contains("PlayStation"))
        precondition(WidgetDisplayOptions.platformsURL(filtered.connectedPlatforms.map(\.platform))?.query == "ids=nintendo")
        a.platforms = [entities[2]]
        let dateOnly = a.options.resolve(sources, at: now)
        precondition(!dateOnly.snapshot.hasFortnightDataSource && dateOnly.snapshot.fortnightPlayedMinutes == 0)
        precondition(!dateOnly.recentGames.isEmpty && dateOnly.snapshot.psnTrophyLevel == 82)
        let medium = MediumWidgetIntent()
        medium.template = .ranking
        a.template = .wall
        for entity in entities {
            medium.singlePlatform = entity
            a.singlePlatform = entity
            for options in [a.options, medium.options] {
                let content = options.resolve(sources, at: now)
                precondition(content.snapshot.connectedPlatforms.map(\.platform.rawValue) == [entity.id])
                precondition(content.snapshot.galleryWalls.keys.map(\.rawValue) == [entity.id])
                precondition(options.singlePlatform?.rawValue == entity.id)
                let destination = options.singlePlatform.flatMap(WidgetDisplayOptions.platformURL)
                precondition(destination.flatMap { AggregateStyle(widgetURL: $0) }?.platform?.rawValue == entity.id)
            }
        }
        print("通过：经典款草稿隔离、保存与恢复、按样式筛选、AppIntent 默认值、双实例独立筛选、空集合、未知来源、断开重连、日期来源、进度隔离、固定时刻预览、游戏墙及迷你排行切换。")
    }
}
