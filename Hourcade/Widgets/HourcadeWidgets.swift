import SwiftUI
import WidgetKit
import AppIntents

/// 系统编辑界面的平台选择按稳定 ID 保存，失联时不删除选择。
struct WidgetPlatformEntity: AppEntity {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: LocalizedStringResource("Platform", table: "Widgets"))
    static let defaultQuery = WidgetPlatformQuery()

    let id: String
    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(GamePlatform(rawValue: id)?.title ?? id)")
    }
}

struct WidgetPlatformQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [WidgetPlatformEntity] {
        identifiers.map { WidgetPlatformEntity(id: $0) }
    }

    func suggestedEntities() async throws -> [WidgetPlatformEntity] {
        GamePlatform.allCases.map { WidgetPlatformEntity(id: $0.rawValue) }
    }
}

enum WidgetSelectionMode: String, AppEnum {
    case all, selected
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: LocalizedStringResource("Platforms", table: "Widgets"))
    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .all: DisplayRepresentation(title: LocalizedStringResource("All connected", table: "Widgets")),
        .selected: DisplayRepresentation(title: LocalizedStringResource("Selected platforms", table: "Widgets"))
    ]
}

enum WidgetLargeTemplate: String, AppEnum {
    case hero, data, platforms, wall
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: LocalizedStringResource("Template", table: "Widgets"))
    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .hero: DisplayRepresentation(title: LocalizedStringResource("A1 Overview", table: "Widgets")),
        .data: DisplayRepresentation(title: LocalizedStringResource("A2 Data overview", table: "Widgets")),
        .platforms: DisplayRepresentation(title: LocalizedStringResource("A3 Platforms", table: "Widgets")),
        .wall: DisplayRepresentation(title: LocalizedStringResource("Game wall", table: "Widgets"))
    ]
    var style: AggregateStyle {
        switch self {
        case .hero: .heroNoValue
        case .data: .atlas
        case .platforms: .platforms
        case .wall: .gallery
        }
    }
}

enum WidgetMediumTemplate: String, AppEnum {
    case overview, ranking
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: LocalizedStringResource("Template", table: "Widgets"))
    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .overview: DisplayRepresentation(title: LocalizedStringResource("M1 Overview", table: "Widgets")),
        .ranking: DisplayRepresentation(title: LocalizedStringResource("Platform ranking", table: "Widgets"))
    ]
    var style: AggregateStyle { self == .overview ? .mini : .steamMini }
}

enum WidgetIntentRecentCount: String, AppEnum {
    case automatic, hidden, one, two, three, four, five
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: LocalizedStringResource("Recent games", table: "Widgets"))
    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .automatic: DisplayRepresentation(title: LocalizedStringResource("Automatic", table: "Widgets")),
        .hidden: DisplayRepresentation(title: LocalizedStringResource("Hidden", table: "Widgets")), .one: "1", .two: "2",
        .three: "3", .four: "4", .five: "5"
    ]
    var value: WidgetRecentCount {
        switch self {
        case .automatic: .automatic
        case .hidden: .hidden
        case .one: .one
        case .two: .two
        case .three: .three
        case .four: .four
        case .five: .five
        }
    }
}

private func selectedPlatforms(_ mode: WidgetSelectionMode, _ entities: [WidgetPlatformEntity]?) -> WidgetPlatformSelection {
    switch mode {
    case .all: .all
    case .selected: .selected(Set((entities ?? []).compactMap { GamePlatform(rawValue: $0.id) }))
    }
}

protocol HourcadeWidgetIntent: WidgetConfigurationIntent {
    static var defaultStyle: AggregateStyle { get }
    var style: AggregateStyle { get }
    var options: WidgetDisplayOptions { get }
}

struct LargeWidgetIntent: HourcadeWidgetIntent {
    static let defaultStyle: AggregateStyle = .heroNoValue
    static let title: LocalizedStringResource = LocalizedStringResource("Custom large widget", table: "Widgets")
    @Parameter(title: LocalizedStringResource("Template", table: "Widgets"), default: .hero) var template: WidgetLargeTemplate
    @Parameter(title: LocalizedStringResource("Platform selection", table: "Widgets"), default: .all) var selection: WidgetSelectionMode
    @Parameter(title: LocalizedStringResource("Selected platforms", table: "Widgets")) var platforms: [WidgetPlatformEntity]?
    @Parameter(title: LocalizedStringResource("Platform for game wall", table: "Widgets")) var singlePlatform: WidgetPlatformEntity?
    @Parameter(title: LocalizedStringResource("Recent games", table: "Widgets"), default: .automatic) var recentCount: WidgetIntentRecentCount
    @Parameter(title: LocalizedStringResource("Show 14-day statistics", table: "Widgets"), default: true) var showsFortnightStats: Bool
    @Parameter(title: LocalizedStringResource("Rotate background", table: "Widgets"), default: true) var rotatesBackground: Bool

    static var parameterSummary: some ParameterSummary {
        When(\.$template, .equalTo, .wall) {
            Summary { \.$template; \.$singlePlatform }
        } otherwise: {
            When(\.$template, .equalTo, .hero) {
                When(\.$selection, .equalTo, .selected) {
                    Summary { \.$template; \.$selection; \.$platforms; \.$recentCount; \.$showsFortnightStats; \.$rotatesBackground }
                } otherwise: {
                    Summary { \.$template; \.$selection; \.$recentCount; \.$showsFortnightStats; \.$rotatesBackground }
                }
            } otherwise: {
                When(\.$selection, .equalTo, .selected) {
                    Summary { \.$template; \.$selection; \.$platforms }
                } otherwise: {
                    Summary { \.$template; \.$selection }
                }
            }
        }
    }

    var style: AggregateStyle { template.style }
    var options: WidgetDisplayOptions {
        var options = WidgetDisplayOptions(selection: selectedPlatforms(selection, platforms),
                                           recentCount: recentCount.value, showsFortnightStats: showsFortnightStats,
                                           rotatesBackground: rotatesBackground)
        if template == .wall {
            if let singlePlatform {
                options.singlePlatform = GamePlatform(rawValue: singlePlatform.id)
                if options.singlePlatform == nil { options.selection = .selected([]) }
            } else {
                options.singlePlatform = .steam
            }
        }
        return options
    }
}

struct MediumWidgetIntent: HourcadeWidgetIntent {
    static let defaultStyle: AggregateStyle = .mini
    static let title: LocalizedStringResource = LocalizedStringResource("Custom medium widget", table: "Widgets")
    @Parameter(title: LocalizedStringResource("Template", table: "Widgets"), default: .overview) var template: WidgetMediumTemplate
    @Parameter(title: LocalizedStringResource("Platform selection", table: "Widgets"), default: .all) var selection: WidgetSelectionMode
    @Parameter(title: LocalizedStringResource("Selected platforms", table: "Widgets")) var platforms: [WidgetPlatformEntity]?
    @Parameter(title: LocalizedStringResource("Platform for ranking", table: "Widgets")) var singlePlatform: WidgetPlatformEntity?

    static var parameterSummary: some ParameterSummary {
        When(\.$template, .equalTo, .ranking) {
            Summary { \.$template; \.$singlePlatform }
        } otherwise: {
            When(\.$selection, .equalTo, .selected) {
                Summary { \.$template; \.$selection; \.$platforms }
            } otherwise: {
                Summary { \.$template; \.$selection }
            }
        }
    }

    var style: AggregateStyle { template.style }
    var options: WidgetDisplayOptions {
        var options = WidgetDisplayOptions(selection: selectedPlatforms(selection, platforms))
        if template == .ranking {
            if let singlePlatform {
                options.singlePlatform = GamePlatform(rawValue: singlePlatform.id)
                if options.singlePlatform == nil { options.selection = .selected([]) }
            } else {
                options.singlePlatform = .steam
            }
        }
        return options
    }
}

struct AggregateEntry: TimelineEntry {
    let date: Date
    let snapshot: GameSnapshot
    let featuredGame: FeaturedGame
}

struct AggregateProvider: TimelineProvider {
    let style: AggregateStyle

    private var snapshot: GameSnapshot {
        WidgetSnapshotStore.load()?.gameSnapshot ?? .empty
    }

    func placeholder(in context: Context) -> AggregateEntry {
        AggregateEntry(date: .now, snapshot: .empty, featuredGame: .empty)
    }

    func getSnapshot(in context: Context, completion: @escaping (AggregateEntry) -> Void) {
        let data = snapshot
        let now = Date.now
        let candidates = data.heroCandidates
        let slot = Int(now.timeIntervalSince1970 / Self.entryStep)
        completion(AggregateEntry(date: now, snapshot: data,
                                  featuredGame: candidates[slot % candidates.count]))
    }

    /// How long one timeline covers before WidgetKit asks for the next batch.
    private static let batchInterval: TimeInterval = 30 * 60
    /// Apple's recommended minimum spacing between timeline entries is about
    /// five minutes; the system still decides when they appear on the desktop.
    private static let entryStep: TimeInterval = 5 * 60

    func getTimeline(in context: Context, completion: @escaping (Timeline<AggregateEntry>) -> Void) {
        let data = snapshot
        let start = Date.now
        let candidates = data.heroCandidates

        // Only A1 renders the hero game. A pool of one has nothing to rotate.
        guard style == .heroNoValue, candidates.count > 1 else {
            let entry = AggregateEntry(date: start, snapshot: data, featuredGame: candidates[0])
            completion(Timeline(entries: [entry], policy: .after(start.addingTimeInterval(Self.batchInterval))))
            return
        }

        // Use absolute five-minute slots. An app-triggered reload during a
        // batch keeps the currently scheduled game instead of treating a
        // future entry as if it had already appeared on screen.
        let firstSlot = Int(start.timeIntervalSince1970 / Self.entryStep)
        let nextBoundary = Date(timeIntervalSince1970: Double(firstSlot + 1) * Self.entryStep)
        let entryCount = Int(Self.batchInterval / Self.entryStep)
        let entries = (0..<entryCount).map { index in
            AggregateEntry(date: index == 0 ? start : nextBoundary.addingTimeInterval(Self.entryStep * Double(index - 1)),
                           snapshot: data,
                           featuredGame: candidates[(firstSlot + index) % candidates.count])
        }
        let reloadAt = nextBoundary.addingTimeInterval(Self.entryStep * Double(entryCount - 1))
        completion(Timeline(entries: entries, policy: .after(reloadAt)))
    }
}

struct AggregateWidget: Widget {
    let style: AggregateStyle

    init() { self.init(style: .heroNoValue) }

    init(style: AggregateStyle) {
        self.style = style
    }

    // The mini family composes for the medium size; the desktop cards are extra-large.
    private var supportedFamilies: [WidgetFamily] {
        style.isMedium ? [.systemMedium] : [.systemExtraLarge]
    }

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: style.liveWidgetKind, provider: AggregateProvider(style: style)) { entry in
            AggregateCard(style: style, snapshot: entry.snapshot, featuredGame: entry.featuredGame,
                          rendersHeroBackdropInContent: style != .heroNoValue)
                .environment(\.widgetLinksEnabled, true)
                .widgetURL(style.widgetURL)
                .containerBackground(for: .widget) {
                    if style == .heroNoValue {
                        GeometryReader { geometry in
                            HeroArtworkBackdrop(featuredGame: entry.featuredGame, size: geometry.size)
                        }
                    } else {
                        LinearGradient(colors: [WidgetPalette.ink, WidgetPalette.ink],
                                       startPoint: .topLeading, endPoint: .bottomTrailing)
                    }
                }
        }
        .configurationDisplayName(Text(verbatim: "\(style.letter) \(style.title)"))
        .description(Text(verbatim: L10n.widget("Your gaming life, at a glance.")))
        .supportedFamilies(supportedFamilies)
        .contentMarginsDisabled()
    }
}

struct ConfigurableEntry: TimelineEntry {
    let date: Date
    let style: AggregateStyle
    let content: WidgetResolvedContent
}

struct ConfigurableProvider<Intent: HourcadeWidgetIntent>: AppIntentTimelineProvider {
    private static var batchInterval: TimeInterval { 30 * 60 }

    func placeholder(in context: Context) -> ConfigurableEntry {
        let now = Date.now
        return ConfigurableEntry(date: now, style: Intent.defaultStyle,
                                 content: WidgetDisplayOptions().resolve(snapshot: .empty, at: now))
    }

    func snapshot(for configuration: Intent, in context: Context) async -> ConfigurableEntry {
        let now = Date.now
        return entry(configuration, at: now)
    }

    func timeline(for configuration: Intent, in context: Context) async -> Timeline<ConfigurableEntry> {
        let now = Date.now
        let initial = entry(configuration, at: now)
        let options = configuration.options
        guard configuration.style == .heroNoValue, options.rotatesBackground else {
            return Timeline(entries: [initial], policy: .after(now.addingTimeInterval(Self.batchInterval)))
        }

        let step = WidgetDisplayOptions.rotationInterval
        let slot = floor(now.timeIntervalSince1970 / step)
        let nextBoundary = Date(timeIntervalSince1970: (slot + 1) * step)
        let entryCount = Int(Self.batchInterval / step)
        let entries = (0..<entryCount).map { index in
            let date = index == 0 ? now : nextBoundary.addingTimeInterval(step * Double(index - 1))
            let content = options.resolve(snapshot: initial.content.snapshot, at: date)
            return ConfigurableEntry(date: date, style: configuration.style, content: content)
        }
        let reloadAt = nextBoundary.addingTimeInterval(step * Double(entryCount - 1))
        return Timeline(entries: entries, policy: .after(reloadAt))
    }

    private func entry(_ configuration: Intent, at date: Date) -> ConfigurableEntry {
        let options = configuration.options
        let content = WidgetSnapshotStore.load().map { options.resolve($0, at: date) }
            ?? options.resolve(snapshot: .empty, at: date)
        return ConfigurableEntry(date: date, style: configuration.style, content: content)
    }
}

private struct ConfigurableCard: View {
    let entry: ConfigurableEntry

    var body: some View {
        AggregateCard(style: entry.style, content: entry.content,
                      rendersHeroBackdropInContent: entry.style != .heroNoValue)
            .environment(\.widgetLinksEnabled, true)
            .widgetURL(entry.content.options.singlePlatform.flatMap { platform in
                entry.content.snapshot.connectedPlatforms.contains(where: { $0.platform == platform })
                    ? WidgetDisplayOptions.platformURL(platform) : nil
            } ?? (entry.content.options.singlePlatform == nil
                  ? WidgetDisplayOptions.platformsURL(entry.content.snapshot.connectedPlatforms.map(\.platform)) : nil))
            .containerBackground(for: .widget) {
                if entry.style == .heroNoValue {
                    GeometryReader { geometry in
                        HeroArtworkBackdrop(featuredGame: entry.content.featuredGame, size: geometry.size)
                    }
                } else {
                    WidgetPalette.ink
                }
            }
    }
}

struct ConfigurableLargeWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: WidgetDisplayOptions.configurableKinds[0],
                               intent: LargeWidgetIntent.self, provider: ConfigurableProvider<LargeWidgetIntent>()) { entry in
            ConfigurableCard(entry: entry)
        }
        .configurationDisplayName(Text(verbatim: L10n.widget("Custom large widget")))
        .description(Text(verbatim: L10n.widget("Choose a template and platforms for this widget.")))
        .supportedFamilies([.systemExtraLarge])
        .contentMarginsDisabled()
    }
}

struct ConfigurableMediumWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: WidgetDisplayOptions.configurableKinds[1],
                               intent: MediumWidgetIntent.self, provider: ConfigurableProvider<MediumWidgetIntent>()) { entry in
            ConfigurableCard(entry: entry)
        }
        .configurationDisplayName(Text(verbatim: L10n.widget("Custom medium widget")))
        .description(Text(verbatim: L10n.widget("Choose a template and platforms for this widget.")))
        .supportedFamilies([.systemMedium])
        .contentMarginsDisabled()
    }
}

@main
struct HourcadeWidgets: WidgetBundle {
    var body: some Widget {
        AggregateWidget(style: .heroNoValue)
        AggregateWidget(style: .atlas)
        AggregateWidget(style: .platforms)
        AggregateWidget(style: .gallery)
        AggregateWidget(style: .galleryNintendo)
        AggregateWidget(style: .galleryPlayStation)
        AggregateWidget(style: .mini)
        AggregateWidget(style: .steamMini)
        AggregateWidget(style: .nintendoMini)
        AggregateWidget(style: .playStationMini)
        ConfigurableLargeWidget()
        ConfigurableMediumWidget()
    }
}
