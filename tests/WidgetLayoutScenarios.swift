import AppKit
import Foundation
import SwiftUI

// 预览只读取测试构建产物中的本地化文件，不读取应用组或用户设置。
enum L10n {
    nonisolated(unsafe) static var language = "en"
    nonisolated(unsafe) static var strings: [String: String] = [:]
    static var locale: Locale { Locale(identifier: language) }
    static func widget(_ key: String, _ arguments: CVarArg...) -> String {
        String(format: strings[key] ?? key, locale: language == "zh-Hans" ? nil : locale, arguments: arguments)
    }
}

@main
enum WidgetLayoutScenarios {
    @MainActor static func main() throws {
        guard CommandLine.arguments.count == 3 else { fatalError("需要输出目录和组件资源目录") }
        _ = NSApplication.shared
        let output = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let resources = URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        let platforms: [GamePlatform] = [.steam, .nintendo, .playStation] + (4...7).map {
            GamePlatform(rawValue: "source\($0)VeryLongPlatformName")!
        }
        let styles: [AggregateStyle] = [.heroNoValue, .atlas, .platforms, .mini]
        var rendered = 0

        for language in ["en", "zh-Hans"] {
            L10n.language = language
            let file = resources.appending(path: "\(language).lproj/Widgets.strings")
            if let data = try? Data(contentsOf: file),
               let entries = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: String] {
                L10n.strings = entries
            } else {
                fatalError("缺少本地化文件：\(file.path())")
            }
            precondition(4186.localizedGrouped == (language == "en" ? "4,186" : "4186"))
            precondition(12345.localizedGrouped == (language == "en" ? "12,345" : "12345"))
            for count in 0...7 {
                let current = Array(platforms.prefix(count))
                for unknown in [false, true] {
                    let activities = current.enumerated().map { index, platform in
                        PlatformActivity(platform: platform, playedMinutes: unknown ? 0 : 5_000_000 + index * 60_000,
                                         gameCount: 10_000 + index * 1000, hasPlaytime: !unknown)
                    }
                    let games = current.first.map { platform in
                        (0..<5).map { index in
                            FeaturedGame(id: "fixture\(index)", title: "A very long game title \(index)", platform: platform,
                                         artworkName: "", fortnightMinutes: 300 - index * 10,
                                         lifetimeMinutes: unknown ? 0 : 50_000, hasPlaytime: !unknown)
                        }
                    } ?? []
                    let snapshot = GameSnapshot(playerName: "Fixture", platforms: activities, recentGames: [],
                                                fortnightGames: games, allTimeTopGame: games.first ?? .empty,
                                                totalGameCount: activities.reduce(0) { $0 + $1.gameCount }, updatedAt: date,
                                                platformHighlights: games)
                    let content = WidgetDisplayOptions(recentCount: .five).resolve(snapshot: snapshot, at: date)
                    for style in styles {
                        for narrow in [false, true] {
                            let size: CGSize = style.isMedium
                                ? (narrow ? CGSize(width: 260, height: 125) : CGSize(width: 329, height: 155))
                                : (narrow ? CGSize(width: 480, height: 280) : CGSize(width: 704, height: 344))
                            let view = AggregateCard(style: style, content: content)
                                .frame(width: size.width, height: size.height)
                                .background(WidgetPalette.ink)
                            let renderer = ImageRenderer(content: view)
                            renderer.scale = 1
                            guard let image = renderer.cgImage,
                                  let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else {
                                fatalError("无法渲染 \(style.letter)")
                            }
                            let name = "\(language)-\(style.letter)-\(count)-\(unknown ? "unknown" : "known")-\(narrow ? "narrow" : "normal").png"
                            try png.write(to: output.appending(path: name))
                            rendered += 1
                        }
                    }
                }
            }
            var demo = DemoLibrary.samples(at: date)
            demo.progress = DemoLibrary.progress(steam: true, psn: true)
            // 逐档检查右栏收拢、双行居中和隐藏状态，使用桌面链接布局。
            for option in WidgetRecentCount.allCases where option != .automatic {
                let content = WidgetDisplayOptions(recentCount: option).resolve(demo, at: date)
                precondition(content.recentGames.count == option.rawValue)
                let view = AggregateCard(style: .heroNoValue, content: content)
                    .environment(\.widgetLinksEnabled, true)
                    .frame(width: 704, height: 344)
                let renderer = ImageRenderer(content: view)
                renderer.scale = 2
                guard let image = renderer.cgImage, image.width == 1408, image.height == 688,
                      let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else {
                    fatalError("无法渲染 A1 最近游玩")
                }
                try png.write(to: output.appending(path: "\(language)-A1-recent-\(option.rawValue).png"))
                rendered += 1
            }
            for platform in GamePlatform.allCases {
                let content = WidgetDisplayOptions(singlePlatform: platform).resolve(demo, at: date)
                for style in [AggregateStyle.gallery, .steamMini] {
                    let size = style.isMedium ? CGSize(width: 329, height: 155) : CGSize(width: 704, height: 344)
                    let view = AggregateCard(style: style, content: content)
                        .frame(width: size.width, height: size.height)
                        .background(WidgetPalette.ink)
                    let renderer = ImageRenderer(content: view)
                    renderer.scale = 1
                    guard let image = renderer.cgImage,
                          let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else {
                        fatalError("无法渲染 \(platform.rawValue) 单平台模板")
                    }
                    try png.write(to: output.appending(path: "\(language)-single-\(style.letter)-\(platform.rawValue).png"))
                    rendered += 1
                }
            }
        }
        print("已离屏渲染 \(rendered) 张合成数据卡片到 \(output.path())")
    }
}
