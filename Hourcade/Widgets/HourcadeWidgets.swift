import SwiftUI
import WidgetKit
import AppIntents

/// 经典款按样式读取宿主明确保存的设置，自定义款只读取各自的 Intent。
struct AggregateProvider: TimelineProvider {
    let style: AggregateStyle

    func placeholder(in context: Context) -> CardEntry {
        CardEntry.placeholder(style: style)
    }

    func getSnapshot(in context: Context, completion: @escaping (CardEntry) -> Void) {
        completion(CardEntry.load(style: style, options: .saved(for: style, in: L10n.defaults)))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<CardEntry>) -> Void) {
        completion(CardEntry.load(style: style, options: .saved(for: style, in: L10n.defaults)).timeline())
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
            WidgetCard(entry: entry, classic: true)
        }
        .configurationDisplayName(Text(verbatim: "\(style.letter) \(style.title)"))
        .description(Text(verbatim: L10n.widget(style.platform == nil
            ? "Choose platforms in Hourcade → Widgets." : "Your gaming life, at a glance.")))
        .supportedFamilies(supportedFamilies)
        .contentMarginsDisabled()
    }
}

struct CardEntry: TimelineEntry {
    let date: Date
    let style: AggregateStyle
    let content: WidgetResolvedContent

    static func placeholder(style: AggregateStyle) -> Self {
        let now = Date.now
        return Self(date: now, style: style, content: WidgetDisplayOptions().resolve(snapshot: .empty, at: now))
    }

    static func load(style: AggregateStyle, options: WidgetDisplayOptions) -> Self {
        let now = Date.now
        let content = WidgetSnapshotStore.load().map { options.resolve($0, at: now) }
            ?? options.resolve(snapshot: .empty, at: now)
        return Self(date: now, style: style, content: content)
    }

    func timeline() -> Timeline<Self> {
        let batchInterval: TimeInterval = 30 * 60
        let options = content.options
        guard style == .heroNoValue, options.rotatesBackground else {
            return Timeline(entries: [self], policy: .after(date.addingTimeInterval(batchInterval)))
        }
        let step = WidgetDisplayOptions.rotationInterval
        let slot = floor(date.timeIntervalSince1970 / step)
        let nextBoundary = Date(timeIntervalSince1970: (slot + 1) * step)
        let entryCount = Int(batchInterval / step)
        var entries = [self]
        for index in 1..<entryCount {
            let next = nextBoundary.addingTimeInterval(step * Double(index - 1))
            entries.append(Self(date: next, style: style, content: options.resolve(snapshot: content.snapshot, at: next)))
        }
        return Timeline(entries: entries, policy: .after(nextBoundary.addingTimeInterval(step * Double(entryCount - 1))))
    }
}

struct ConfigurableProvider<Intent: WidgetConfigurationIntent & HourcadeWidgetIntent>: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> CardEntry {
        CardEntry.placeholder(style: Intent.defaultStyle)
    }

    func snapshot(for configuration: Intent, in context: Context) async -> CardEntry {
        CardEntry.load(style: configuration.style, options: configuration.options)
    }

    func timeline(for configuration: Intent, in context: Context) async -> Timeline<CardEntry> {
        CardEntry.load(style: configuration.style, options: configuration.options).timeline()
    }
}

private struct WidgetCard: View {
    let entry: CardEntry

    var classic = false

    private var destination: URL? {
        let options = entry.content.options
        if classic && options.selection == .all { return entry.style.widgetURL }
        let platforms = entry.content.snapshot.connectedPlatforms.map(\.platform)
        if let platform = options.singlePlatform {
            return platforms.contains(platform) ? WidgetDisplayOptions.platformURL(platform) : nil
        }
        return WidgetDisplayOptions.platformsURL(platforms)
    }

    var body: some View {
        AggregateCard(style: entry.style, content: entry.content,
                      rendersHeroBackdropInContent: entry.style != .heroNoValue)
            .environment(\.widgetLinksEnabled, true)
            .widgetURL(destination)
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
            WidgetCard(entry: entry)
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
            WidgetCard(entry: entry)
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
