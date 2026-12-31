import Foundation

/// 系统分别保存每个实例的选择；指定空集合不能退化成全部。
enum WidgetPlatformSelection: Equatable, Codable {
    case all
    case selected(Set<GamePlatform>)
}

enum WidgetRecentCount: Int, Codable, CaseIterable, Identifiable {
    case automatic = -1
    case hidden = 0
    case one = 1
    case two = 2
    case three = 3
    case four = 4
    case five = 5

    var id: Int { rawValue }
    var limit: Int? { self == .automatic ? nil : rawValue }
}

/// 宿主预览和 WidgetKit 时间线共享同一份规范化选项。
struct WidgetDisplayOptions: Equatable, Codable {
    static let configurableKinds = ["Hourcade.Configurable.Large", "Hourcade.Configurable.Medium"]

    var selection: WidgetPlatformSelection = .all
    var singlePlatform: GamePlatform? = nil
    var recentCount: WidgetRecentCount = .automatic
    var showsFortnightStats = true
    var rotatesBackground = true

    // 只在用户点保存时写入，按经典款的稳定 kind 隔离。单平台款始终沿用原平台。
    static func saved(for style: AggregateStyle, in defaults: UserDefaults) -> Self {
        if let platform = style.platform { return Self(singlePlatform: platform) }
        guard let data = defaults.data(forKey: style.liveWidgetKind),
              let options = try? JSONDecoder().decode(Self.self, from: data),
              options.singlePlatform == nil else { return Self() }
        return options
    }

    func save(for style: AggregateStyle, in defaults: UserDefaults) throws {
        guard style.platform == nil, singlePlatform == nil else { return }
        if self == Self() {
            defaults.removeObject(forKey: style.liveWidgetKind)
        } else {
            defaults.set(try JSONEncoder().encode(self), forKey: style.liveWidgetKind)
        }
    }

    func resolve(_ source: WidgetSnapshots, at date: Date) -> WidgetResolvedContent {
        let snapshot: GameSnapshot
        if let singlePlatform {
            snapshot = source.gameSnapshot(selecting: [singlePlatform], at: date)
        } else {
            switch selection {
            case .all:
                snapshot = source.gameSnapshot(at: date)
            case let .selected(platforms):
                snapshot = source.gameSnapshot(selecting: platforms, at: date)
            }
        }
        return resolve(snapshot: snapshot, at: date)
    }

    /// 调用者只能传入已经按当前选择构建的快照。
    func resolve(snapshot: GameSnapshot, at date: Date) -> WidgetResolvedContent {
        let recent = snapshot.recentHeroCandidates(at: date, limit: recentCount.limit)
        // 隐藏封面不会移除背景；其他数量选项则在展示的候选中轮换。
        let backgrounds = recentCount == .hidden || recent.isEmpty
            ? snapshot.heroCandidates(at: date) : recent
        let slot = rotatesBackground ? Int(floor(date.timeIntervalSince1970 / Self.rotationInterval)) : 0
        let index = ((slot % backgrounds.count) + backgrounds.count) % backgrounds.count
        return WidgetResolvedContent(snapshot: snapshot, recentGames: recent,
                                     featuredGame: backgrounds[index], options: self)
    }

    static let rotationInterval: TimeInterval = 5 * 60

    /// 溢出入口只包含当前可见范围的稳定平台标识，不携带账号数据。
    static func platformsURL(_ platforms: [GamePlatform]) -> URL? {
        guard !platforms.isEmpty else { return nil }
        var components = URLComponents()
        components.scheme = "hourcade"
        components.host = "platforms"
        components.queryItems = [URLQueryItem(name: "ids", value: platforms.map(\.rawValue).joined(separator: ","))]
        return components.url
    }

    static func platformURL(_ platform: GamePlatform) -> URL? {
        if platform == .steam { return AggregateStyle.gallery.widgetURL }
        if platform == .nintendo { return AggregateStyle.galleryNintendo.widgetURL }
        if platform == .playStation { return AggregateStyle.galleryPlayStation.widgetURL }
        return platformsURL([platform])
    }
}

struct WidgetResolvedContent {
    let snapshot: GameSnapshot
    let recentGames: [FeaturedGame]
    let featuredGame: FeaturedGame
    let options: WidgetDisplayOptions
}

/// 为溢出入口预留一个格位，并让计数包括被入口替代的来源。
struct WidgetPlatformCapacity {
    let columns: Int
    let rows: Int
    let visibleCount: Int
    let omittedCount: Int

    init(count: Int, availableWidth: Double, minimumColumnWidth: Double,
         maximumColumns: Int, maximumRows: Int) {
        let safeCount = max(0, count)
        let widthColumns = max(1, Int(max(0, availableWidth) / max(1, minimumColumnWidth)))
        columns = max(1, min(maximumColumns, widthColumns, max(1, safeCount)))
        let capacity = columns * max(1, maximumRows)
        visibleCount = safeCount > capacity ? max(0, capacity - 1) : safeCount
        omittedCount = safeCount - visibleCount
        let used = visibleCount + (omittedCount > 0 ? 1 : 0)
        rows = max(1, (used + columns - 1) / columns)
    }
}
