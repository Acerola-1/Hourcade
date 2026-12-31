import AppIntents
import Foundation
import WidgetKit

// macOS 通过主应用查找默认配置。宿主和组件扩展必须同时导出这些 Intent。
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

// 具体类型直接遵循 WidgetConfigurationIntent。仅间接遵循时，Release 会裁掉宿主中的类型元数据。
protocol HourcadeWidgetIntent {
    static var defaultStyle: AggregateStyle { get }
    var style: AggregateStyle { get }
    var options: WidgetDisplayOptions { get }
}

struct LargeWidgetIntent: WidgetConfigurationIntent, HourcadeWidgetIntent {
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

struct MediumWidgetIntent: WidgetConfigurationIntent, HourcadeWidgetIntent {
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
