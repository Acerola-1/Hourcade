import SwiftUI
import AppKit
import ImageIO

private enum WidgetImages {
    static func load(_ name: String, role: GameArtwork.Role? = nil, maxPixelSize: Int) -> CGImage? {
        guard !name.isEmpty, maxPixelSize > 0 else { return nil }
        #if HOURCADE_DEMO
        if let asset = DemoLibrary.cover(name) {
            if asset.hasPrefix("Cover") { return load(asset, role: role, maxPixelSize: maxPixelSize) }
            let file = URL(fileURLWithPath: "/System/Library/Desktop Pictures/.thumbnails").appending(path: asset + ".heic")
            if let source = CGImageSourceCreateWithURL(file as CFURL, nil) {
                return CGImageSourceCreateThumbnailAtIndex(source, 0, [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
                ] as CFDictionary)
            }
            return load("CoverHarborlight", role: role, maxPixelSize: maxPixelSize)
        }
        #endif
        if name.hasPrefix("steam-") || name.hasPrefix("psn-") || name.hasPrefix("nintendo-") {
            // Portrait compositions try the vertical cover first, then the
            // hero backdrop (center-cropped in the view) and only then the
            // 460×215 legacy header, which upscales poorly.
            let candidates: [String]
            switch role {
            case .portrait?: candidates = [name + "-cover-hd", name + "-hero-hd", name]
            case .some(let role): candidates = ["\(name)-\(role.rawValue)-hd", name]
            case .none: candidates = [name]
            }
            for candidate in candidates {
                guard let url = SteamWidgetStore.artworkURL(named: candidate),
                      FileManager.default.fileExists(atPath: url.path),
                      let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
                      let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                        kCGImageSourceCreateThumbnailFromImageAlways: true,
                        kCGImageSourceCreateThumbnailWithTransform: true,
                        kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
                        kCGImageSourceShouldCacheImmediately: true
                      ] as CFDictionary) else { continue }
                return image
            }
            return nil
        }
        guard let source = NSImage(named: name)?.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        // The widget archive only receives bounded raster images; source assets stay untouched.
        let scale = min(1, CGFloat(maxPixelSize) / CGFloat(max(source.width, source.height)))
        let width = max(1, Int(CGFloat(source.width) * scale))
        let height = max(1, Int(CGFloat(source.height) * scale))
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.interpolationQuality = .high
        context.draw(source, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()
    }
}

struct GameArtwork: View {
    enum Role: String {
        case hero
        case cover
        // Vertical composition: cover first, then hero as a sharp fallback.
        case portrait
    }

    let name: String
    var role: Role = .cover
    var maxPixelSize = 400

    var body: some View {
        if let image = WidgetImages.load(name, role: role, maxPixelSize: maxPixelSize) {
            Image(decorative: image, scale: 1).resizable()
        } else {
            LinearGradient(colors: [WidgetPalette.steam.opacity(0.7), WidgetPalette.ink], startPoint: .topTrailing, endPoint: .bottomLeading)
        }
    }
}

enum WidgetPalette {
    static let ink = Color(red: 0.09, green: 0.14, blue: 0.22)
    // Official brand colors: Steam navy (#1B2838), Switch red (#E60012), PS blue (#0070D1).
    static let steam = Color(red: 0.106, green: 0.157, blue: 0.220)
    static let nintendo = Color(red: 0.902, green: 0.0, blue: 0.071)
    static let playStation = Color(red: 0.0, green: 0.439, blue: 0.820)

    static func color(for platform: GamePlatform) -> Color {
        switch PlatformCatalog.published.registration(for: platform)?.colorToken {
        case "steam": steam
        case "nintendo": nintendo
        case "playStation": playStation
        default: Color(red: 0.25, green: 0.40, blue: 0.52)
        }
    }
}

private extension GameSnapshot {
    var widgetPlaytimeLabel: String {
        playtimeCoverage.isPartial ? "≥\(playtimeLabel)" : playtimeLabel
    }

    var widgetPlaytimeTitle: String {
        L10n.widget(playtimeCoverage.isPartial ? "Known playtime" : "Total Playtime")
    }

    var widgetGameCountTitle: String {
        if gameCountIsPartial { return L10n.widget("Known game count") }
        if gameCountScopes.count > 1 { return L10n.widget("Games · mixed scope") }
        return L10n.widget(gameCountScopes.contains(.played) ? "Played games" : "Games")
    }

    var widgetGameCountLabel: String {
        gameCountIsPartial ? "≥\(totalGameCount.localizedGrouped)" : totalGameCount.localizedGrouped
    }
}

private extension PlatformActivity {
    var widgetPlaytimeLabel: String {
        playtimeCoverage?.isPartial == true ? "≥\(playtimeLabel)" : playtimeLabel
    }
}

extension EnvironmentValues {
    @Entry var widgetLinksEnabled = false
}

/// 桌面用系统链接，试摆窗口在进程内处理同一个目标。缩略图仅用于选择样式。
private struct PlatformLink<Content: View>: View {
    @Environment(\.widgetLinksEnabled) private var enabled
    let platform: GamePlatform
    @ViewBuilder let content: Content

    var body: some View {
        if enabled {
            if let destination = destination {
                Link(destination: destination) { content }.buttonStyle(.plain)
            } else {
                content
            }
        } else {
            content
        }
    }

    private var destination: URL? {
        if platform == .steam { return AggregateStyle.gallery.widgetURL }
        if platform == .nintendo { return AggregateStyle.galleryNintendo.widgetURL }
        if platform == .playStation { return AggregateStyle.galleryPlayStation.widgetURL }
        return WidgetDisplayOptions.platformsURL([platform])
    }
}

struct AggregateCard: View {
    let style: AggregateStyle
    let snapshot: GameSnapshot
    var featuredGame: FeaturedGame? = nil
    var rendersHeroBackdropInContent = true
    private var recentGames: [FeaturedGame]? = nil
    private var showsFortnightStats = true
    private var targetPlatform: GamePlatform? = nil
    private var hasExplicitSelection = false

    init(style: AggregateStyle, snapshot: GameSnapshot, featuredGame: FeaturedGame? = nil,
         rendersHeroBackdropInContent: Bool = true) {
        self.style = style
        self.snapshot = snapshot
        self.featuredGame = featuredGame
        self.rendersHeroBackdropInContent = rendersHeroBackdropInContent
    }

    init(style: AggregateStyle, content: WidgetResolvedContent,
         rendersHeroBackdropInContent: Bool = true) {
        self.style = style
        self.snapshot = content.snapshot
        self.featuredGame = content.featuredGame
        self.rendersHeroBackdropInContent = rendersHeroBackdropInContent
        self.recentGames = content.recentGames
        self.showsFortnightStats = content.options.showsFortnightStats
        self.targetPlatform = content.options.singlePlatform
        if case .selected = content.options.selection { self.hasExplicitSelection = true }
    }

    private var effectiveTarget: GamePlatform? {
        if hasExplicitSelection && targetPlatform == nil { return nil }
        return targetPlatform ?? style.platform
    }

    var body: some View {
        GeometryReader { geometry in
            Group {
                if !snapshot.hasData || (effectiveTarget.map { target in
                    !snapshot.connectedPlatforms.contains { $0.platform == target }
                } ?? false) {
                    VStack(spacing: 9) {
                        if let platform = effectiveTarget {
                            PlatformBrandLogo(platform: platform, size: style.isMedium ? 32 : 48)
                            Text(platform.title).font(.headline)
                        } else {
                            HourcadeMark(size: style.isMedium ? 36 : 56)
                        }
                        Text(L10n.widget(hasExplicitSelection ? "Select or connect platforms" : "Open app to connect"))
                            .font(.body.weight(.medium))
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(LinearGradient(colors: [WidgetPalette.ink, WidgetPalette.color(for: effectiveTarget ?? .steam)],
                                               startPoint: .topLeading, endPoint: .bottomTrailing))
                } else {
                    switch style {
                    case .heroNoValue: HeroNoValueCard(snapshot: snapshot, featuredGame: featuredGame ?? snapshot.heroCandidates[0], showsBackdrop: rendersHeroBackdropInContent, recentGames: recentGames, showsFortnightStats: showsFortnightStats)
                    case .atlas: DataAggregateCard(snapshot: snapshot)
                    case .platforms: PlatformAggregateCard(snapshot: snapshot)
                    case .gallery, .galleryNintendo, .galleryPlayStation: GalleryAggregateCard(snapshot: snapshot, platform: targetPlatform ?? style.platform ?? .steam)
                    case .mini: MiniSummaryCard(snapshot: snapshot)
                    case .steamMini, .nintendoMini, .playStationMini: MiniPlatformCard(snapshot: snapshot, platform: targetPlatform ?? style.platform ?? .steam)
                    }
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .frame(width: geometry.size.width, height: geometry.size.height)
            .clipped()
        }
        .environment(\.locale, L10n.locale)
        .accessibilityElement(children: .contain)
    }
}

private struct SyncStatus: View {
    var dark = false
    var updatedAt: Date? = nil

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: "arrow.clockwise")
                .font(.system(size: 11))
            VStack(alignment: .leading, spacing: 0) {
                Text(L10n.widget(updatedAt == nil ? "Updated" : "Last synced"))
                if let updatedAt {
                    Text(updatedAt, format: .dateTime.month().day().hour().minute().locale(L10n.locale))
                } else {
                    Text(L10n.widget("Open app to connect"))
                }
            }
            .font(.system(size: 8))
            .lineLimit(1)
            .minimumScaleFactor(0.75)
        }
        .foregroundStyle(dark ? WidgetPalette.ink.opacity(0.55) : Color.white.opacity(0.70))
        .accessibilityElement(children: .combine)
    }
}

private struct PlatformMark: View {
    let platform: GamePlatform
    var size: CGFloat = 22

    var body: some View {
        PlatformBrandLogo(platform: platform, size: size)
    }
}

private struct PlatformBrandLogo: View {
    let platform: GamePlatform
    var size: CGFloat = 38

    var body: some View {
        (platform.logoAsset.map { Image($0) }
         ?? Image(systemName: PlatformCatalog.published.registration(for: platform)?.symbol ?? "gamecontroller.fill"))
            .resizable()
            .scaledToFit()
            .frame(width: size * 0.65, height: size * 0.65)
            .frame(width: size, height: size)
            .background(WidgetPalette.color(for: platform), in: RoundedRectangle(cornerRadius: size * 0.27))
            .accessibilityLabel(platform.title)
    }
}

struct HeroArtworkBackdrop: View {
    let featuredGame: FeaturedGame
    let size: CGSize

    var body: some View {
        ZStack {
            if featuredGame.artworkName.isEmpty {
                LinearGradient(colors: [WidgetPalette.steam, WidgetPalette.ink], startPoint: .topTrailing, endPoint: .bottomLeading)
            } else {
                ForEach([featuredGame]) { game in
                    HeroArtworkScene(name: game.artworkName, size: size, maxPixelSize: 1440)
                        .transition(.opacity)
                        .accessibilityHidden(true)
                }
            }
            if featuredGame.artworkName.isEmpty { HeroBackdropGrading() }
        }
    }
}

/// Share exact image geometry between the canvas and its frosted information
/// surfaces. Compact source art keeps its whole composition beside a blurred
/// extension; native wide artwork still fills the canvas.
private struct HeroArtworkScene: View {
    let name: String
    let size: CGSize
    let maxPixelSize: Int

    var body: some View {
        let image = WidgetImages.load(name, role: .hero, maxPixelSize: maxPixelSize)
        let ratio = image.map { CGFloat($0.width) / CGFloat($0.height) } ?? 2
        let compact = ratio < 1.3 && !DemoLibrary.enabled
        ZStack(alignment: .leading) {
            if let image {
                if compact {
                    Image(decorative: image, scale: 1).resizable()
                        .scaledToFill()
                        .frame(width: size.width + 48, height: size.height + 48)
                        .blur(radius: 20)
                        .frame(width: size.width, height: size.height)
                        .clipped()
                    Image(decorative: image, scale: 1).resizable()
                        .scaledToFit()
                        .frame(width: min(size.width, size.height * ratio), height: size.height)
                        .mask(LinearGradient(stops: [
                            .init(color: .black, location: 0),
                            .init(color: .black, location: 0.96),
                            .init(color: .clear, location: 1)
                        ], startPoint: .leading, endPoint: .trailing))
                } else {
                    Image(decorative: image, scale: 1).resizable()
                        .scaledToFill()
                        .frame(width: size.width, height: size.height)
                        .clipped()
                }
            } else {
                LinearGradient(colors: [WidgetPalette.steam, WidgetPalette.ink], startPoint: .topTrailing, endPoint: .bottomLeading)
            }
            HeroBackdropGrading(compactArtwork: compact)
        }
        .frame(width: size.width, height: size.height)
        .clipped()
    }
}

/// Two-pass color grading applied over hero game artwork: a horizontal ink grade
/// followed by a top/bottom darkening vignette. Shared across the main backdrop
/// and the subtle shelf glass to keep the visual tone in lockstep.
private struct HeroBackdropGrading: View {
    var compactArtwork = false

    var body: some View {
        Group {
            LinearGradient(
                colors: [WidgetPalette.ink.opacity(compactArtwork ? 0.60 : 0.81), WidgetPalette.ink.opacity(0.18), WidgetPalette.ink.opacity(0.52)],
                startPoint: .leading,
                endPoint: .trailing
            )
            LinearGradient(colors: [.black.opacity(0.12), .clear, .black.opacity(0.48)], startPoint: .top, endPoint: .bottom)
        }
    }
}

private let heroNoValueCoordinateSpace = "HeroNoValueCard"
private let heroInk = Color(red: 0.025, green: 0.055, blue: 0.105)
private let heroEdge = LinearGradient(colors: [.white.opacity(0.32), .white.opacity(0.07), .white.opacity(0.16)],
                                      startPoint: .topLeading, endPoint: .bottomTrailing)

/// 右侧封面和底栏采样同一张背景上的对应区域。
private struct HeroGlassBackdrop: View {
    let featuredGame: FeaturedGame
    let canvasSize: CGSize

    var body: some View {
        GeometryReader { proxy in
            let frame = proxy.frame(in: .named(heroNoValueCoordinateSpace))
            let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
            ZStack(alignment: .topLeading) {
                if !featuredGame.artworkName.isEmpty, canvasSize.width > 0, canvasSize.height > 0 {
                    HeroArtworkScene(name: featuredGame.artworkName, size: canvasSize, maxPixelSize: 620)
                        .offset(x: -frame.minX, y: -frame.minY)
                        .blur(radius: 15)
                        .saturation(1.26)
                }
                LinearGradient(colors: [heroInk.opacity(0.35), heroInk.opacity(0.5)], startPoint: .top, endPoint: .bottom)
                LinearGradient(colors: [.white.opacity(0.085), .clear], startPoint: .topLeading, endPoint: .bottomTrailing)
            }
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
            .clipShape(shape)
            .overlay(shape.strokeBorder(heroEdge, lineWidth: 0.65))
            .shadow(color: .black.opacity(0.13), radius: 7, y: 3)
        }
        .accessibilityHidden(true)
    }
}

private struct HeroNoValueCard: View {
    let snapshot: GameSnapshot
    let featuredGame: FeaturedGame
    let showsBackdrop: Bool
    var recentGames: [FeaturedGame]? = nil
    var showsFortnightStats = true

    var body: some View {
        let games = recentGames ?? snapshot.recentHeroCandidates
        GeometryReader { geometry in
            let size = geometry.size
            let compact = size.height < 330
            let showTotal = showsFortnightStats && snapshot.fortnightPlayedMinutes > 0
            let wideTray = snapshot.connectedPlatformCount <= 3 &&
                size.width - 32 >= CGFloat(snapshot.connectedPlatformCount) * 100 + (showTotal ? 112 : 0)
            ZStack {
                if showsBackdrop {
                    HeroArtworkBackdrop(featuredGame: featuredGame, size: size)
                }
                LinearGradient(stops: [
                    .init(color: heroInk.opacity(0.54), location: 0),
                    .init(color: heroInk.opacity(0.28), location: 0.16),
                    .init(color: .clear, location: 0.36)
                ], startPoint: .top, endPoint: .bottom)
                RadialGradient(colors: [heroInk.opacity(0.5), .clear], center: UnitPoint(x: 0.06, y: 0.62),
                               startRadius: 0, endRadius: 215)
                VStack(alignment: .leading, spacing: 0) {
                    header(compact: compact)
                    Spacer(minLength: 0)
                    HStack(alignment: .bottom, spacing: 18) {
                        mainMetric(compact: compact, showTotal: showTotal && !wideTray)
                        Spacer(minLength: 0)
                        if !games.isEmpty {
                            HeroRecentPanel(featuredGame: featuredGame, recentGames: games, compact: compact)
                                .background(HeroGlassBackdrop(featuredGame: featuredGame, canvasSize: size))
                                .fixedSize()
                        }
                    }
                    .padding(.bottom, compact ? 10 : 14)
                    tray(wide: wideTray, showTotal: showTotal, canvasSize: size)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, compact ? 10 : 14)
            }
            .foregroundStyle(.white)
            .coordinateSpace(name: heroNoValueCoordinateSpace)
            .overlay(RoundedRectangle(cornerRadius: 25, style: .continuous).strokeBorder(heroEdge, lineWidth: 0.65))
        }
        .environment(\.colorScheme, .dark)
    }

    private func header(compact: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 7) {
                if featuredGame.id != "empty" {
                    PlatformBrandLogo(platform: featuredGame.platform, size: 17)
                    Text(featuredGame.platform.title.uppercased())
                        .font(.system(size: 10, weight: .semibold)).tracking(0.9).opacity(0.85)
                }
                Spacer()
                HStack(spacing: 4) {
                    Image(systemName: "arrow.clockwise")
                    let time = Date.FormatStyle().hour(.twoDigits(amPM: .omitted)).minute(.twoDigits).locale(L10n.locale)
                    Text(snapshot.updatedAt, format: Calendar.current.isDateInToday(snapshot.updatedAt) ? time : time.month().day())
                        .monospacedDigit()
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel(L10n.widget("Last synced"))
                .accessibilityValue(Text(snapshot.updatedAt, format: .dateTime.month().day().hour().minute().locale(L10n.locale)))
            }
            .font(.system(size: 10, weight: .medium))
            .foregroundStyle(.white.opacity(0.84))
            Text(featuredGame.title)
                .font(.system(size: compact ? 17 : 20, weight: .semibold)).tracking(-0.3)
                .lineLimit(2)
                .frame(maxWidth: 540, alignment: .leading)
        }
        .padding(.top, 2).padding(.horizontal, 4)
        .shadow(color: .black.opacity(0.27), radius: 3, y: 1)
    }

    private func mainMetric(compact: Bool, showTotal: Bool) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Text(featuredGame.lifetimeHours?.localizedGrouped ?? "—")
                    .font(.system(size: compact ? 45 : 61, weight: .semibold, design: .rounded)).tracking(-2)
                    .minimumScaleFactor(0.5)
                if featuredGame.hasPlaytime {
                    Text(L10n.widget("Hour unit"))
                        .font(.system(size: compact ? 22 : 29, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.93))
                        .fixedSize()
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.leading, -2)
            .shadow(color: .black.opacity(0.18), radius: 5, y: 1)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(featuredGame.playtimeLabel)
            if let recent {
                HStack(spacing: 8) {
                    Text(recent.label).font(.system(size: 10, weight: .medium)).opacity(0.81)
                    Rectangle().fill(.white.opacity(0.28)).frame(width: 0.5, height: 11)
                    Text(recent.value)
                        .font(.system(size: 12, weight: .semibold, design: .rounded)).monospacedDigit()
                }
                .padding(.horizontal, 10).frame(height: 25)
                .background(heroInk.opacity(0.32), in: Capsule())
                .overlay(Capsule().strokeBorder(.white.opacity(0.17), lineWidth: 0.6))
            }
            if showTotal {
                Text(L10n.widget(snapshot.periodCoverage?.isPartial == true ? "Known in 14 days: %1$@" : "Last 14 days: %1$@",
                                 snapshot.fortnightPlayedMinutes.hoursMinutesLabel))
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.white.opacity(0.78))
            }
        }
        .padding(.leading, 4)
    }

    private func tray(wide: Bool, showTotal: Bool, canvasSize: CGSize) -> some View {
        GeometryReader { geometry in
            let activities = snapshot.connectedPlatforms
            if wide {
                let totalWidth: CGFloat = geometry.size.width < 520 ? 112 : 136
                let available = geometry.size.width - (showTotal ? totalWidth : 0)
                let showShares = available >= CGFloat(activities.count) * 140
                HStack(spacing: 0) {
                    ForEach(activities) { activity in
                        PlatformLink(platform: activity.platform) {
                            NoValuePlatformStat(activity: activity, snapshot: snapshot, showShare: showShares)
                        }
                        .frame(maxWidth: .infinity)
                        if activity.id != activities.last?.id || showTotal {
                            Rectangle().fill(.white.opacity(0.19)).frame(width: 0.5).padding(.vertical, 13)
                        }
                    }
                    if showTotal {
                        FortnightTotalPanel(playedMinutes: snapshot.fortnightPlayedMinutes,
                                           sourceLabel: snapshot.fortnightSourceLabel,
                                           isPartial: snapshot.periodCoverage?.isPartial == true)
                            .frame(width: activities.count == 1 ? nil : totalWidth)
                            .frame(maxWidth: activities.count == 1 ? .infinity : nil)
                    }
                }
            } else {
                let rowLimit = activities.count >= 6 || geometry.size.width < CGFloat(activities.count) * 84 ? 2 : 1
                let plan = WidgetPlatformCapacity(count: activities.count, availableWidth: geometry.size.width - 12,
                                                  minimumColumnWidth: 84, maximumColumns: rowLimit == 1 ? 5 : 3,
                                                  maximumRows: rowLimit)
                VStack(spacing: 4) {
                    ForEach(0..<plan.rows, id: \.self) { row in
                        HStack(spacing: 4) {
                            ForEach(0..<plan.columns, id: \.self) { column in
                                let index = row * plan.columns + column
                                if index < plan.visibleCount {
                                    let activity = activities[index]
                                    PlatformLink(platform: activity.platform) {
                                        CompactPlatformStat(activity: activity)
                                    }
                                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                                } else if index == plan.visibleCount && plan.omittedCount > 0 {
                                    PlatformOverflow(count: plan.omittedCount, platforms: activities.map(\.platform))
                                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                                } else {
                                    Color.clear.frame(maxWidth: .infinity)
                                }
                            }
                        }
                        .frame(maxHeight: .infinity)
                    }
                }
                .padding(6)
            }
        }
        .frame(height: 80)
        .background(HeroGlassBackdrop(featuredGame: featuredGame, canvasSize: canvasSize))
    }

    private var recent: (label: String, value: String)? {
        if featuredGame.platform == .playStation {
            guard let date = featuredGame.lastPlayedDate else { return nil }
            return (L10n.widget("Last played"), RelativeTime.text(for: date))
        }
        guard showsFortnightStats, featuredGame.fortnightMinutes > 0 else { return nil }
        return (L10n.widget("Last 14 Days"), featuredGame.fortnightMinutes.hoursMinutesLabel)
    }
}

/// 让封面决定面板宽度。五张时下排居中，不留空格。
private struct HeroRecentPanel: View {
    let featuredGame: FeaturedGame
    let recentGames: [FeaturedGame]
    let compact: Bool

    private var rows: [ArraySlice<FeaturedGame>] {
        guard recentGames.count > 3 else { return [recentGames[...]] }
        let split = (recentGames.count + 1) / 2
        return [recentGames.prefix(split), recentGames.dropFirst(split)]
    }

    private var coverSize: CGSize {
        switch recentGames.count {
        case 1: CGSize(width: 94, height: compact ? 65 : 84)
        case 2: CGSize(width: 68, height: compact ? 68 : 88)
        case 3: CGSize(width: 63, height: compact ? 64 : 80)
        case 4: CGSize(width: 76, height: compact ? 36 : 51)
        default: CGSize(width: 63, height: compact ? 36 : 51)
        }
    }

    var body: some View {
        let groups = rows
        VStack(alignment: .leading, spacing: compact ? 5 : 7) {
            Text(L10n.widget("Recently Played"))
                .font(.system(size: 10.5, weight: .semibold)).foregroundStyle(.white.opacity(0.9))
            VStack(spacing: 6) {
                ForEach(groups.indices, id: \.self) { row in
                    HStack(spacing: 7) {
                        ForEach(groups[row], id: \.identity) { game in
                            PlatformLink(platform: game.platform) {
                                cover(game)
                            }
                        }
                    }
                }
            }
        }
        .padding(compact ? 8 : 10)
    }

    private func cover(_ game: FeaturedGame) -> some View {
        let active = game.identity == featuredGame.identity
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        // 主机平台的方形封面比宽屏背景更适合小图，Steam 竖封面在双行时优先保留上方标题。
        let steam = game.platform == .steam
        return GameArtwork(name: game.artworkName, role: steam ? .portrait : .cover, maxPixelSize: 360)
            .scaledToFill()
            .frame(width: coverSize.width, height: coverSize.height,
                   alignment: steam && recentGames.count > 3 ? .top : .center)
            .overlay(alignment: .bottomTrailing) {
                PlatformBrandLogo(platform: game.platform, size: recentGames.count > 3 ? 13 : 16)
                    .shadow(color: .black.opacity(0.42), radius: 2, y: 1).padding(4)
            }
            .clipShape(shape)
            .overlay(shape.strokeBorder(.white.opacity(active ? 1 : 0.23), lineWidth: active ? 1.6 : 0.6))
            .contentShape(shape)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(game.title), \(game.platform.title)")
            .accessibilityAddTraits(active ? .isSelected : [])
    }
}

private struct CompactPlatformStat: View {
    let activity: PlatformActivity

    var body: some View {
        HStack(spacing: 4) {
            PlatformBrandLogo(platform: activity.platform, size: 19)
            VStack(alignment: .leading, spacing: 1) {
                Text(activity.platform.title).font(.system(size: 9, weight: .medium))
                Text(activity.widgetPlaytimeLabel).font(.system(size: 11, weight: .semibold, design: .rounded))
                    .monospacedDigit()
            }
            .lineLimit(1)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 4)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L10n.widget("%1$@, %2$@", activity.platform.title, activity.widgetPlaytimeLabel))
    }
}

private struct PlatformOverflow: View {
    @Environment(\.widgetLinksEnabled) private var linksEnabled
    let count: Int
    let platforms: [GamePlatform]

    private var label: some View {
        Text(L10n.widget("+%1$d", count))
            .font(.system(size: 12, weight: .semibold, design: .rounded))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
            .accessibilityLabel(L10n.widget("%1$d more platforms", count))
    }

    var body: some View {
        if linksEnabled, let url = WidgetDisplayOptions.platformsURL(platforms) {
            Link(destination: url) { label }.buttonStyle(.plain)
        } else {
            label
        }
    }
}

private struct NoValuePlatformStat: View {
    let activity: PlatformActivity
    let snapshot: GameSnapshot
    let showShare: Bool

    private var share: Double? {
        guard activity.hasPlaytime, snapshot.totalPlayedMinutes > 0 else { return nil }
        return Double(activity.playedMinutes) / Double(snapshot.totalPlayedMinutes)
    }

    private var barColor: Color {
        activity.platform == .steam ? Color(red: 0.46, green: 0.74, blue: 0.98) : WidgetPalette.color(for: activity.platform)
    }

    private var detail: String {
        let games = L10n.widget(activity.countScope == .played ? "Played %1$@ games" : "%1$@ games", activity.gameCountLabel)
        let level: Int? = switch activity.platform {
        case .steam: snapshot.steamLevel
        case .playStation: snapshot.psnTrophyLevel
        default: nil
        }
        return games + (level.map { "  ·  " + L10n.widget("Lv.%lld", $0) } ?? "")
    }

    @ViewBuilder private var progressBadge: some View {
        let progress = snapshot.platformProgress
        if activity.platform == .steam && progress.steamTotal > 0 {
            Image(systemName: "rosette").font(.system(size: 8))
            Text(progress.steamEarned.localizedGrouped).monospacedDigit()
        } else if activity.platform == .playStation && progress.trophyDefined > 0 {
            Image(systemName: "trophy.fill").font(.system(size: 8))
            Text(progress.trophyEarned.localizedGrouped).monospacedDigit()
        }
    }

    var body: some View {
        let fraction = share
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                PlatformBrandLogo(platform: activity.platform, size: 18)
                Text(activity.platform.title).font(.system(size: 10.5, weight: .semibold))
                Spacer(minLength: 2)
                if showShare, let fraction {
                    Text(fraction.formatted(.percent.locale(L10n.locale).precision(.fractionLength(0))))
                        .font(.system(size: 10, weight: .medium, design: .rounded)).monospacedDigit()
                        .foregroundStyle(.white.opacity(0.72))
                }
            }
            .frame(height: 18)
            Text(activity.hasPlaytime ? (activity.playtimeCoverage?.isPartial == true ? "≥" : "") +
                 L10n.widget("%1$@ hours", (activity.playedMinutes / 60).localizedGrouped) : "—")
                .font(.system(size: 16, weight: .semibold, design: .rounded)).monospacedDigit()
                .frame(height: 23)
            HStack(spacing: 3) {
                Text(detail)
                Spacer(minLength: 1)
                progressBadge
            }
            .font(.system(size: 9.5, weight: .medium)).foregroundStyle(.white.opacity(0.75))
            .frame(height: 14)
            GeometryReader { geometry in
                if let fraction {
                    Capsule().fill(.white.opacity(0.16)).overlay(alignment: .leading) {
                        Capsule().fill(barColor).frame(width: geometry.size.width * fraction)
                    }
                }
            }
            .frame(height: 2.5).padding(.top, 4.5)
        }
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

private struct FortnightTotalPanel: View {
    let playedMinutes: Int
    let sourceLabel: String
    let isPartial: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 5) {
                Image(systemName: "calendar").font(.system(size: 10, weight: .medium))
                Text(L10n.widget("Last 14 Days")).font(.system(size: 10.5, weight: .semibold))
            }
            .frame(height: 18).foregroundStyle(.white.opacity(0.9))
            Text(playedMinutes.hoursMinutesLabel)
                .font(.system(size: 16, weight: .semibold, design: .rounded)).monospacedDigit()
                .frame(height: 23)
            Text(verbatim: sourceLabel)
                .font(.system(size: 9.5, weight: .medium)).foregroundStyle(.white.opacity(0.73))
                .frame(height: 14)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 13).padding(.bottom, 7)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L10n.widget(isPartial ? "Known in 14 days: %1$@" : "Played %1$@ in 14 days", playedMinutes.hoursMinutesLabel) + ", " + sourceLabel)
    }
}

private struct DataAggregateCard: View {
    let snapshot: GameSnapshot

    var body: some View {
        ZStack {
            LinearGradient(colors: [.white, Color(red: 0.90, green: 0.92, blue: 0.98)], startPoint: .topLeading, endPoint: .bottomTrailing)
            VStack(alignment: .leading, spacing: 11) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(L10n.widget("Game Life"))
                            .font(.system(size: 19, weight: .semibold))
                        Text(L10n.widget("Your gaming life, at a glance."))
                            .font(.system(size: 9))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    SyncStatus(dark: true, updatedAt: snapshot.hasData ? snapshot.updatedAt : nil)
                }

                HStack(spacing: 16) {
                    PlaytimeRing(snapshot: snapshot)
                        .frame(width: 140, height: 140)
                    // Center the connected rows beside the ring. One or two
                    // accounts should read as a deliberate composition, not
                    // as a three-row list with missing entries.
                    VStack(alignment: .leading, spacing: snapshot.connectedPlatformCount > 3 ? 2 : 13) {
                        Spacer(minLength: 0)
                        let visible = snapshot.connectedPlatformCount > 5 ? 4 : min(snapshot.connectedPlatformCount, 5)
                        ForEach(Array(snapshot.connectedPlatforms.prefix(visible))) { activity in
                            PlatformLink(platform: activity.platform) {
                                HStack(spacing: 8) {
                                    PlatformMark(platform: activity.platform, size: 19)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(activity.widgetPlaytimeLabel)
                                            .font(.system(size: 13, weight: .semibold, design: .rounded))
                                            .monospacedDigit()
                                            .lineLimit(1)
                                        Text(activity.hasPlaytime && snapshot.totalPlayedMinutes > 0
                                             ? L10n.widget("%1$d%%", Int((Double(activity.playedMinutes) / Double(max(snapshot.totalPlayedMinutes, 1)) * 100).rounded()))
                                             : "—")
                                            .font(.system(size: 8))
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                        if snapshot.connectedPlatformCount > visible {
                            PlatformOverflow(count: snapshot.connectedPlatformCount - visible,
                                             platforms: snapshot.connectedPlatforms.map(\.platform))
                                .frame(height: 18)
                        }
                        if snapshot.connectedPlatforms.isEmpty {
                            Text(L10n.widget("Connect your gaming platforms"))
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 0)
                    }
                    .frame(width: 118)
                    Rectangle().fill(WidgetPalette.ink.opacity(0.12)).frame(width: 1)
                    // Live activity panel: Steam presence plus each connected
                    // platform's most recent session — the only "now" data on
                    // an otherwise all-time card.
                    VStack(alignment: .leading, spacing: 7) {
                        if let playingGame = snapshot.steamPlayingGame {
                            HStack(spacing: 6) {
                                Circle().fill(Color(red: 0.20, green: 0.78, blue: 0.35)).frame(width: 7, height: 7)
                                Text(L10n.widget("Playing %1$@", playingGame))
                                    .font(.system(size: 10, weight: .semibold))
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                            }
                        } else if let state = snapshot.steamPersonaState, state > 0 {
                            HStack(spacing: 6) {
                                Circle().fill(WidgetPalette.steam).frame(width: 7, height: 7)
                                Text(L10n.widget("Online on Steam"))
                                    .font(.system(size: 10, weight: .semibold))
                            }
                        }
                        Text(L10n.widget("Last played"))
                            .font(.system(size: 9, weight: .medium))
                            .foregroundStyle(.secondary)
                        ForEach(Array(snapshot.lastPlayedRows.prefix(4).enumerated()), id: \.offset) { _, row in
                            HStack(spacing: 6) {
                                Circle().fill(WidgetPalette.color(for: row.platform)).frame(width: 7, height: 7)
                                Text(row.title)
                                    .font(.system(size: 10, weight: .medium))
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                                Spacer(minLength: 6)
                                Text(RelativeTime.text(for: row.date))
                                    .font(.system(size: 9))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }
                        if snapshot.lastPlayedRows.isEmpty {
                            Text(L10n.widget("No play history"))
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(height: 146)

                HStack {
                    Text(L10n.widget("Recently Played"))
                        .font(.system(size: 10, weight: .semibold))
                    Spacer()
                    Text(L10n.widget("By last played"))
                        .font(.system(size: 9))
                }

                HStack(spacing: 7) {
                    if previewGames.isEmpty {
                        EmptyGameCover()
                    } else {
                        ForEach(Array(previewGames.prefix(6).enumerated()), id: \.offset) { _, game in
                            SmallCover(game: game, wide: previewGames.count <= 2)
                        }
                    }
                }
                .frame(maxHeight: .infinity)
            }
            .padding(19)
            .foregroundStyle(WidgetPalette.ink)
        }
        .environment(\.colorScheme, .light)
    }

    private var previewGames: [RecentGame] {
        snapshot.recentGames
    }
}

private struct PlaytimeRing: View {
    let snapshot: GameSnapshot

    var body: some View {
        ZStack {
            Circle().stroke(WidgetPalette.ink.opacity(0.08), lineWidth: 17)
            ForEach(snapshot.connectedPlatforms, id: \.platform) { activity in
                Circle()
                    .trim(from: start(for: activity.platform), to: end(for: activity.platform))
                    .stroke(WidgetPalette.color(for: activity.platform), lineWidth: 17)
                    .rotationEffect(.degrees(-90))
            }
            VStack(spacing: 0) {
                Text(snapshot.widgetPlaytimeLabel)
                    .font(.system(size: 19, weight: .semibold, design: .rounded))
                Text(L10n.widget(snapshot.playtimeCoverage.isPartial ? "Known" : "Total"))
                    .font(.system(size: 9))
                    .foregroundStyle(.secondary)
            }
            .frame(width: 110)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L10n.widget("Total playtime %1$@", snapshot.widgetPlaytimeLabel))
    }

    private func start(for platform: GamePlatform) -> CGFloat {
        let index = snapshot.platforms.firstIndex { $0.platform == platform } ?? 0
        let before = snapshot.platforms.prefix(index).reduce(0) { $0 + $1.playedMinutes }
        return CGFloat(before) / CGFloat(max(snapshot.totalPlayedMinutes, 1))
    }

    private func end(for platform: GamePlatform) -> CGFloat {
        let activity = snapshot.platforms.first { $0.platform == platform }
        return start(for: platform) + CGFloat(activity?.playedMinutes ?? 0) / CGFloat(max(snapshot.totalPlayedMinutes, 1))
    }
}

private struct EmptyGameCover: View {
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "gamecontroller")
            Text(L10n.widget("No play history")).font(.system(size: 10))
        }
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.gray.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
    }
}

private struct SmallCover: View {
    let game: RecentGame
    var recolor = false
    var wide = false

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .bottomLeading) {
                GameArtwork(name: game.artworkName, role: wide ? .hero : .cover, maxPixelSize: wide ? 960 : 400)
                    .scaledToFill()
                    .frame(width: geometry.size.width, height: geometry.size.height)
                    .hueRotation(.degrees(recolor ? 95 : 0))
                    .clipped()
                    .accessibilityHidden(true)
                LinearGradient(colors: [.clear, .black.opacity(0.80)], startPoint: .center, endPoint: .bottom)
                VStack(alignment: .leading, spacing: 1) {
                    Text(game.title).font(.system(size: 9, weight: .semibold)).lineLimit(1)
                    if game.weekMinutes > 0 {
                        Text(game.weekMinutes.hoursMinutesLabel).font(.system(size: 8))
                    }
                }
                .foregroundStyle(.white)
                .padding(6)
            }
            .clipShape(RoundedRectangle(cornerRadius: 8))
        }
        .frame(maxWidth: .infinity)
    }
}

private struct PlatformAggregateCard: View {
    let snapshot: GameSnapshot

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.18, green: 0.21, blue: 0.22), WidgetPalette.ink], startPoint: .topLeading, endPoint: .bottomTrailing)
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 8) {
                    HourcadeMark(size: 35)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(L10n.widget("Game Life")).font(.system(size: 15, weight: .semibold))
                        Text(L10n.widget("Same Games. A Bigger You."))
                            .font(.system(size: 9))
                            .foregroundStyle(.white.opacity(0.62))
                    }
                    Spacer()
                    SyncStatus(updatedAt: snapshot.hasData ? snapshot.updatedAt : nil)
                }

                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 13) {
                        MetricLine(icon: "clock", value: snapshot.widgetPlaytimeLabel, label: snapshot.widgetPlaytimeTitle)
                        MetricLine(icon: "gamecontroller", value: snapshot.hasData ? snapshot.widgetGameCountLabel : "—", label: snapshot.widgetGameCountTitle)
                        if snapshot.hasFortnightDataSource {
                            MetricLine(icon: "calendar", value: snapshot.fortnightPlayedMinutes.hoursLabelRoundedUp,
                                       label: L10n.widget(snapshot.periodCoverage?.isPartial == true ? "Known last 14 days" : "Last 14 Days"))
                        }
                        Spacer(minLength: 0)
                        // Account-wide completion rollup — Steam achievements
                        // and PSN trophies stacked vertically so the numbers
                        // never fight for width; hidden until data exists.
                        if snapshot.platformProgress.steamTotal > 0 || snapshot.platformProgress.trophyDefined > 0 {
                            VStack(alignment: .leading, spacing: 6) {
                                if snapshot.platformProgress.steamTotal > 0 {
                                    HStack(spacing: 7) {
                                        Image(systemName: "rosette")
                                            .font(.system(size: 9, weight: .semibold))
                                            .foregroundStyle(.white.opacity(0.62))
                                        Text(L10n.widget("%1$d / %2$d", snapshot.platformProgress.steamEarned, snapshot.platformProgress.steamTotal))
                                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                                            .monospacedDigit()
                                            .lineLimit(1)
                                            .minimumScaleFactor(0.7)
                                        Spacer(minLength: 0)
                                        Text(L10n.widget("Achievements"))
                                            .font(.system(size: 8))
                                            .foregroundStyle(.white.opacity(0.62))
                                            .lineLimit(1)
                                    }
                                }
                                if snapshot.platformProgress.trophyDefined > 0 {
                                    HStack(spacing: 7) {
                                        Image(systemName: "trophy.fill")
                                            .font(.system(size: 9, weight: .semibold))
                                            .foregroundStyle(.white.opacity(0.62))
                                        Text(L10n.widget("%1$d / %2$d", snapshot.platformProgress.trophyEarned, snapshot.platformProgress.trophyDefined))
                                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                                            .monospacedDigit()
                                            .lineLimit(1)
                                            .minimumScaleFactor(0.7)
                                        Spacer(minLength: 0)
                                        Text(L10n.widget("Trophies"))
                                            .font(.system(size: 8))
                                            .foregroundStyle(.white.opacity(0.62))
                                            .lineLimit(1)
                                    }
                                }
                            }
                            .padding(9)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 8))
                        }
                    }
                    .frame(width: 145)

                    if snapshot.connectedPlatforms.isEmpty {
                        VStack(spacing: 10) {
                            Image(systemName: "gamecontroller")
                                .font(.system(size: 28, weight: .light))
                            Text(L10n.widget("Connect your gaming platforms"))
                                .font(.system(size: 13, weight: .medium))
                        }
                        .foregroundStyle(.white.opacity(0.72))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 15))
                    } else {
                        if snapshot.connectedPlatformCount <= 3 {
                            ForEach(snapshot.connectedPlatforms) { activity in
                                PlatformLink(platform: activity.platform) {
                                    PlatformPortrait(activity: activity, total: snapshot.totalPlayedMinutes, artworkName: snapshot.showcaseArtwork[activity.platform] ?? "", usesWideArtwork: snapshot.connectedPlatformCount == 1)
                                }
                                .frame(maxWidth: .infinity)
                            }
                        } else {
                            GeometryReader { geometry in
                                let activities = snapshot.connectedPlatforms
                                let plan = WidgetPlatformCapacity(count: activities.count, availableWidth: geometry.size.width,
                                                                  minimumColumnWidth: 82, maximumColumns: 3, maximumRows: 2)
                                VStack(spacing: 6) {
                                    ForEach(0..<plan.rows, id: \.self) { row in
                                        HStack(spacing: 6) {
                                            ForEach(0..<plan.columns, id: \.self) { column in
                                                let index = row * plan.columns + column
                                                if index < plan.visibleCount {
                                                    let activity = activities[index]
                                                    PlatformLink(platform: activity.platform) {
                                                        CompactPlatformPortrait(activity: activity,
                                                                                artworkName: snapshot.showcaseArtwork[activity.platform] ?? "")
                                                    }
                                                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                                                } else if index == plan.visibleCount && plan.omittedCount > 0 {
                                                    PlatformOverflow(count: plan.omittedCount, platforms: activities.map(\.platform))
                                                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                                                } else {
                                                    Color.clear.frame(maxWidth: .infinity)
                                                }
                                            }
                                        }
                                        .frame(maxHeight: .infinity)
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .padding(18)
            .foregroundStyle(.white)
        }
    }
}

private struct CompactPlatformPortrait: View {
    let activity: PlatformActivity
    let artworkName: String

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .bottomLeading) {
                GameArtwork(name: artworkName, role: .portrait, maxPixelSize: 360)
                    .scaledToFill()
                    .frame(width: geometry.size.width, height: geometry.size.height)
                    .clipped()
                    .accessibilityHidden(true)
                LinearGradient(colors: [.clear, .black.opacity(0.86)], startPoint: .center, endPoint: .bottom)
                VStack(alignment: .leading, spacing: 3) {
                    PlatformMark(platform: activity.platform, size: 20)
                    Spacer(minLength: 0)
                    Text(activity.platform.title).font(.system(size: 9, weight: .semibold))
                    Text(activity.widgetPlaytimeLabel).font(.system(size: 12, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                }
                .lineLimit(1)
                .padding(7)
            }
            .clipShape(RoundedRectangle(cornerRadius: 10))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L10n.widget("%1$@, %2$@", activity.platform.title, activity.widgetPlaytimeLabel))
    }
}

/// The Hourcade app icon, used wherever the widgets brand themselves.
struct HourcadeMark: View {
    var size: CGFloat = 15

    var body: some View {
        Image("HourcadeMark")
            .resizable()
            .scaledToFill()
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: size * 0.24, style: .continuous))
            .accessibilityHidden(true)
    }
}

private struct MetricLine: View {
    let icon: String
    let value: String
    let label: String

    var body: some View {
        HStack(alignment: .top, spacing: 9) {
            Image(systemName: icon).font(.system(size: 13)).frame(width: 18)
            VStack(alignment: .leading, spacing: 2) {
                Text(value).font(.system(size: 15, weight: .semibold, design: .rounded))
                Text(label).font(.system(size: 8)).foregroundStyle(.white.opacity(0.68))
            }
        }
    }
}

private struct PlatformPortrait: View {
    let activity: PlatformActivity
    let total: Int
    var artworkName: String? = nil
    var usesWideArtwork = false

    private var artwork: String {
        if let artworkName { return artworkName }
        switch activity.platform {
        case .steam: return "CoverSignalCity"
        case .nintendo: return "CoverHarborlight"
        case .playStation: return "CoverEmberGate"
        default: return ""
        }
    }

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .bottomLeading) {
                GameArtwork(name: artwork, role: usesWideArtwork ? .hero : .portrait, maxPixelSize: usesWideArtwork ? 960 : 600)
                    .scaledToFill()
                    .frame(width: geometry.size.width, height: geometry.size.height)
                    .clipped()
                    .accessibilityHidden(true)
                LinearGradient(colors: [.clear, .black.opacity(0.10), .black.opacity(0.85)], startPoint: .top, endPoint: .bottom)
                VStack(alignment: .leading, spacing: 5) {
                    PlatformMark(platform: activity.platform, size: 27)
                    Spacer()
                    Text(activity.platform.title).font(.system(size: 10, weight: .semibold))
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Text(activity.widgetPlaytimeLabel)
                            .font(.system(size: geometry.size.width < 130 ? 11 : 16, weight: .semibold, design: .rounded))
                            .lineLimit(1)
                        Spacer(minLength: 0)
                        if geometry.size.width >= 130 {
                            Text(activity.isConnected && activity.hasPlaytime && total > 0
                                 ? L10n.widget("%1$d%%", Int((Double(activity.playedMinutes) / Double(total) * 100).rounded()))
                                 : "—")
                                .font(.system(size: 8))
                        }
                    }
                    GeometryReader { bar in
                        Capsule().fill(.white.opacity(0.22))
                            .overlay(alignment: .leading) {
                                Capsule().fill(WidgetPalette.color(for: activity.platform))
                                    .frame(width: bar.size.width * CGFloat(activity.playedMinutes) / CGFloat(max(total, 1)))
                            }
                    }
                    .frame(height: 4)
                }
                .padding(10)
            }
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.white.opacity(0.18)))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L10n.widget("%1$@, %2$@", activity.platform.title, activity.isConnected ? activity.widgetPlaytimeLabel : L10n.widget("Not connected")))
    }
}

/// The D/E/F extra-large cards: one platform's game wall. Lifetime top games
/// as covers, the platform's total playtime as the headline, and the most
/// played game's artwork as the backdrop.
private struct GalleryAggregateCard: View {
    let snapshot: GameSnapshot
    let platform: GamePlatform

    private var activity: PlatformActivity {
        snapshot.platforms.first { $0.platform == platform } ?? .disconnected(platform)
    }

    private var wallGames: [FeaturedGame] {
        snapshot.galleryWalls[platform] ?? []
    }

    private var backdropArtwork: String {
        wallGames.first?.artworkName ?? snapshot.platformHighlights.first { $0.platform == platform }?.artworkName ?? ""
    }

    private var headlineMinutes: Int? {
        activity.isConnected && activity.hasPlaytime ? activity.playedMinutes : nil
    }

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                GameArtwork(name: backdropArtwork, role: .hero, maxPixelSize: 1440)
                    .scaledToFill()
                    .frame(width: geometry.size.width, height: geometry.size.height)
                    .opacity(0.35)
                    .clipped()
                    .accessibilityHidden(true)
                LinearGradient(colors: [WidgetPalette.ink.opacity(0.82), WidgetPalette.color(for: platform).opacity(0.45), WidgetPalette.ink.opacity(0.78)], startPoint: .bottomLeading, endPoint: .topTrailing)

                VStack(alignment: .leading, spacing: 0) {
                    HStack {
                        PlatformBrandLogo(platform: platform, size: 34)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(platform.title).font(.system(size: 15, weight: .semibold))
                            Text(L10n.widget("Game wall")).font(.system(size: 9)).foregroundStyle(.white.opacity(0.62))
                        }
                        Spacer(minLength: 0)
                        SyncStatus(updatedAt: snapshot.hasData ? snapshot.updatedAt : nil)
                    }
                    Spacer(minLength: 12)
                    // Bottom-aligned so the dividers sit flush with the label
                    // baselines instead of floating above them.
                    HStack(alignment: .bottom, spacing: 13) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(activity.widgetPlaytimeLabel)
                                .font(.system(size: 31, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                            Text(snapshot.widgetPlaytimeTitle)
                                .font(.system(size: 9))
                                .foregroundStyle(.white.opacity(0.72))
                        }
                        Rectangle().fill(.white.opacity(0.20)).frame(width: 1, height: 37)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(activity.isConnected ? activity.gameCountLabel : "—").font(.system(size: 20, weight: .semibold, design: .rounded))
                            Text(snapshot.widgetGameCountTitle).font(.system(size: 9)).foregroundStyle(.white.opacity(0.72))
                        }
                        // Platform-flavored third metric: Steam shows the account
                        // achievement rollup, PSN shows the trophy rollup.
                        if (platform == .steam && snapshot.platformProgress.steamTotal > 0)
                            || (platform == .playStation && snapshot.platformProgress.trophyDefined > 0) {
                            Rectangle().fill(.white.opacity(0.20)).frame(width: 1, height: 37)
                        }
                        if platform == .steam, snapshot.platformProgress.steamTotal > 0 {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(L10n.widget("%1$d / %2$d", snapshot.platformProgress.steamEarned, snapshot.platformProgress.steamTotal))
                                    .font(.system(size: 20, weight: .semibold, design: .rounded))
                                    .monospacedDigit()
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.6)
                                Text(L10n.widget("Achievements")).font(.system(size: 9)).foregroundStyle(.white.opacity(0.72))
                            }
                        } else if platform == .playStation, snapshot.platformProgress.trophyDefined > 0 {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(L10n.widget("%1$d / %2$d", snapshot.platformProgress.trophyEarned, snapshot.platformProgress.trophyDefined))
                                    .font(.system(size: 20, weight: .semibold, design: .rounded))
                                    .monospacedDigit()
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.6)
                                Text(L10n.widget("Trophies")).font(.system(size: 9)).foregroundStyle(.white.opacity(0.72))
                            }
                        }
                        Spacer(minLength: 0)
                        if let latest = snapshot.lastPlayedRows.first(where: { $0.platform == platform }) {
                            VStack(alignment: .trailing, spacing: 2) {
                                Text(L10n.widget("LAST PLAYED"))
                                    .font(.system(size: 8, weight: .semibold))
                                    .tracking(0.6)
                                    .foregroundStyle(.white.opacity(0.62))
                                Text(latest.title)
                                    .font(.system(size: 11, weight: .medium))
                                    .lineLimit(1)
                                Text(RelativeTime.text(for: latest.date))
                                    .font(.system(size: 9))
                                    .foregroundStyle(.white.opacity(0.72))
                            }
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                            .frame(maxWidth: geometry.size.width * 0.34)
                        }
                    }
                    Spacer(minLength: 15)
                    HStack(spacing: 7) {
                        ForEach(wallGames.prefix(5)) { game in
                            GalleryCover(game: game)
                                .frame(maxWidth: .infinity)
                        }
                        if wallGames.isEmpty { EmptyGameCover() }
                        if wallGames.count > 5 {
                            ZStack {
                                RoundedRectangle(cornerRadius: 10).fill(.white.opacity(0.10))
                                VStack(spacing: 5) {
                                    Text(L10n.widget("+%1$d", wallGames.count - 5))
                                        .font(.system(size: 18, weight: .semibold))
                                    Text(L10n.widget("More")).font(.system(size: 9))
                                }
                            }
                            .frame(maxWidth: .infinity)
                        }
                    }
                    .frame(height: geometry.size.height * 0.50)
                }
                .padding(18)
                .foregroundStyle(.white)
            }
        }
    }
}

private struct GalleryCover: View {
    let game: FeaturedGame

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .bottomLeading) {
                GameArtwork(name: game.artworkName, role: .cover, maxPixelSize: 400)
                    .scaledToFill()
                    .frame(width: geometry.size.width, height: geometry.size.height)
                    .clipped()
                    .accessibilityHidden(true)
                LinearGradient(colors: [.clear, .black.opacity(0.85)], startPoint: .center, endPoint: .bottom)
                VStack(alignment: .leading, spacing: 2) {
                    Text(game.title).font(.system(size: 10, weight: .semibold)).lineLimit(1)
                    HStack(spacing: 4) {
                        Text(game.hasPlaytime ? game.lifetimeMinutes.hoursLabel : "—")
                        // Steam carries per-game achievements, PSN carries
                        // trophies; Switch has neither and just shows playtime.
                        if let earned = game.achievementEarned, let total = game.achievementTotal, total > 0 {
                            Image(systemName: "rosette")
                                .font(.system(size: 7, weight: .semibold))
                            Text("\(earned.localizedGrouped)/\(total.localizedGrouped)")
                                .monospacedDigit()
                        } else if let earned = game.trophyEarned, let defined = game.trophyDefined, defined > 0 {
                            Image(systemName: "trophy.fill")
                                .font(.system(size: 7, weight: .semibold))
                            Text("\(earned.localizedGrouped)/\(defined.localizedGrouped)")
                                .monospacedDigit()
                        }
                    }
                    .font(.system(size: 8))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                }
                .padding(6)
            }
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.white.opacity(0.18)))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L10n.widget("%1$@, %2$@", game.title, game.hasPlaytime ? game.lifetimeMinutes.hoursLabel : "—"))
    }
}

// MARK: - Mini summary (medium family)

/// A compact multi-platform summary composed for the medium widget family:
/// brand header, two headline metrics, and one colored pill per connected
/// platform. Deliberately leaves out the game-value metric and any user
/// identity — the app has no cross-platform account to attach them to.
private struct MiniSummaryCard: View {
    let snapshot: GameSnapshot

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 7) {
                    HourcadeMark(size: 17)
                    Text(L10n.widget("Hourcade"))
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                    Spacer(minLength: 8)
                    SyncStatus(updatedAt: snapshot.hasData ? snapshot.updatedAt : nil)
                }
                .padding(.horizontal, 16)
                .padding(.top, 14)

                Spacer(minLength: 6)

                HStack(alignment: .firstTextBaseline, spacing: 0) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(snapshot.hasData ? snapshot.widgetPlaytimeLabel : "—")
                            .font(.system(size: width < 300 ? 23 : 30, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                        Text(snapshot.widgetPlaytimeTitle)
                            .font(.system(size: 9))
                            .foregroundStyle(.white.opacity(0.66))
                    }
                    .frame(width: (width - 32) * 0.60, alignment: .leading)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(snapshot.hasData ? snapshot.widgetGameCountLabel : "—")
                            .font(.system(size: width < 300 ? 23 : 30, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                        Text(snapshot.widgetGameCountTitle)
                            .font(.system(size: 9))
                            .foregroundStyle(.white.opacity(0.66))
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                }
                .padding(.horizontal, 16)

                Spacer(minLength: 6)

                HStack(spacing: 6) {
                    if snapshot.connectedPlatforms.isEmpty {
                        Text(L10n.widget("Connect your gaming platforms"))
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.white.opacity(0.75))
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
                    } else {
                        let activities = snapshot.connectedPlatforms
                        if activities.count <= 3 {
                            if activities.count == 1 { Spacer(minLength: 0) }
                            ForEach(activities) { activity in
                                PlatformLink(platform: activity.platform) {
                                    MiniPlatformPill(activity: activity)
                                }
                                .frame(width: activities.count == 1 ? min(width - 32, 170) : nil)
                                .frame(maxWidth: activities.count == 1 ? nil : .infinity)
                            }
                            if activities.count == 1 { Spacer(minLength: 0) }
                        } else {
                            let plan = WidgetPlatformCapacity(count: activities.count, availableWidth: width - 32,
                                                              minimumColumnWidth: 42, maximumColumns: 7, maximumRows: 1)
                            ForEach(0..<(plan.visibleCount + (plan.omittedCount > 0 ? 1 : 0)), id: \.self) { index in
                                if index < plan.visibleCount {
                                    let activity = activities[index]
                                    PlatformLink(platform: activity.platform) {
                                        MiniCompactPlatformPill(activity: activity,
                                                                showsValue: (width - 32) / CGFloat(plan.columns) >= 64)
                                    }
                                    .frame(maxWidth: .infinity)
                                } else {
                                    PlatformOverflow(count: plan.omittedCount, platforms: activities.map(\.platform))
                                        .frame(maxWidth: .infinity)
                                }
                            }
                        }
                    }
                }
                .frame(height: 30)
                .padding(.horizontal, 16)
                .padding(.bottom, 14)
            }
            .foregroundStyle(.white)
        }
        .environment(\.colorScheme, .dark)
        .accessibilityElement(children: .contain)
    }
}

private struct MiniCompactPlatformPill: View {
    let activity: PlatformActivity
    let showsValue: Bool

    var body: some View {
        ViewThatFits(in: .horizontal) {
            if showsValue {
                HStack(spacing: 3) {
                    PlatformBrandLogo(platform: activity.platform, size: 20)
                    Text(activity.widgetPlaytimeLabel)
                        .font(.system(size: 10, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .fixedSize(horizontal: true, vertical: false)
                }
            }
            PlatformBrandLogo(platform: activity.platform, size: 20)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(WidgetPalette.color(for: activity.platform).opacity(0.4), in: RoundedRectangle(cornerRadius: 8))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L10n.widget("%1$@, %2$@", activity.platform.title, activity.widgetPlaytimeLabel))
    }
}

/// One platform's compact medium widget (M2–M4): the platform logo and sync
/// status on top, total playtime as the headline, then the platform's top
/// games as text rows. The most recently played game's cover sits quietly in
/// the backdrop — lifetime top game when nothing recent exists. The layout
/// fills whatever canvas the system provides; only padding and font sizes
/// are fixed.
private struct MiniPlatformCard: View {
    let snapshot: GameSnapshot
    let platform: GamePlatform

    private var activity: PlatformActivity {
        snapshot.platforms.first { $0.platform == platform } ?? .disconnected(platform)
    }

    private var wallGames: [FeaturedGame] {
        snapshot.galleryWalls[platform] ?? []
    }

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                GameArtwork(name: snapshot.showcaseArtwork[platform] ?? "", role: .hero, maxPixelSize: 720)
                    .scaledToFill()
                    .frame(width: geometry.size.width, height: geometry.size.height)
                    .opacity(0.85)
                    .clipped()
                    .accessibilityHidden(true)
                LinearGradient(colors: [WidgetPalette.ink.opacity(0.92), WidgetPalette.ink.opacity(0.25), WidgetPalette.ink.opacity(0.72)],
                               startPoint: .leading, endPoint: .trailing)
                LinearGradient(colors: [.black.opacity(0.18), .clear, .black.opacity(0.68)], startPoint: .top, endPoint: .bottom)
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 7) {
                        PlatformBrandLogo(platform: platform, size: 20)
                        Text(platform.title)
                            .font(.system(size: 11, weight: .semibold))
                        Spacer(minLength: 8)
                        SyncStatus(updatedAt: snapshot.hasData ? snapshot.updatedAt : nil)
                    }
                    Spacer(minLength: 0)
                    HStack(alignment: .firstTextBaseline, spacing: 0) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(activity.widgetPlaytimeLabel)
                                .font(.system(size: 27, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                            Text(snapshot.widgetPlaytimeTitle)
                                .font(.system(size: 9))
                                .foregroundStyle(.white.opacity(0.66))
                        }
                        Spacer(minLength: 0)
                        VStack(alignment: .trailing, spacing: 2) {
                            Text(activity.isConnected ? activity.gameCountLabel : "—")
                                .font(.system(size: 20, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                            Text(snapshot.widgetGameCountTitle)
                                .font(.system(size: 9))
                                .foregroundStyle(.white.opacity(0.66))
                        }
                    }
                    Spacer(minLength: 0)
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(Array(wallGames.prefix(3).enumerated()), id: \.offset) { index, game in
                            HStack(spacing: 7) {
                                Text("\(index + 1)")
                                    .font(.system(size: 9, weight: .bold, design: .rounded))
                                    .foregroundStyle(.white.opacity(0.55))
                                    .frame(width: 10)
                                // Long titles end in an ellipsis at full size:
                                // mixed font sizes across the three platform
                                // widgets read as a rendering bug.
                                Text(game.title)
                                    .font(.system(size: 10, weight: .medium))
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                                Spacer(minLength: 0)
                                Text(game.hasPlaytime ? game.lifetimeMinutes.hoursLabel : "—")
                                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundStyle(.white.opacity(0.85))
                            }
                        }
                        if wallGames.isEmpty {
                            Text(L10n.widget("No games"))
                                .font(.system(size: 10))
                                .foregroundStyle(.white.opacity(0.55))
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 13)
                .frame(width: geometry.size.width, height: geometry.size.height)
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
        }
        .environment(\.colorScheme, .dark)
        .accessibilityElement(children: .contain)
    }
}

private struct MiniPlatformPill: View {
    let activity: PlatformActivity

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 6) {
                PlatformBrandLogo(platform: activity.platform, size: 20)
                Text(activity.widgetPlaytimeLabel)
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .fixedSize(horizontal: true, vertical: false)
            }
            PlatformBrandLogo(platform: activity.platform, size: 20)
        }
        .padding(.horizontal, 7)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 8))
        .background(WidgetPalette.color(for: activity.platform).opacity(0.32), in: RoundedRectangle(cornerRadius: 8))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L10n.widget("%1$@, %2$@", activity.platform.title, activity.widgetPlaytimeLabel))
    }
}
