import Foundation

enum L10n {
    static let locale = Locale(identifier: "en_US")
    static func widget(_ key: String, _ arguments: CVarArg...) -> String {
        String(format: key, locale: locale, arguments: arguments)
    }
}

@main
enum PlatformSnapshotScenarios {
    static func require(_ value: @autoclosure () -> Bool, _ message: String) {
        precondition(value(), message)
    }

    static func main() throws {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let mock = GamePlatform(rawValue: "fixtureCloud")!
        let second = GamePlatform(rawValue: "fixtureOther")!
        let mockRegistration = PlatformRegistration(platform: mock, title: "虚构来源", logoAsset: nil,
            symbol: "gamecontroller", colorToken: "fixture", capabilities: [.library, .recentDates])
        let secondRegistration = PlatformRegistration(platform: second, title: "另一来源", logoAsset: nil,
            symbol: "gamecontroller", colorToken: "fixture", capabilities: [.library, .recentDates])
        let catalog = try PlatformCatalog(PlatformCatalog.published.entries + [mockRegistration, secondRegistration])
        require(GamePlatform.allCases.map(\.rawValue) == ["steam", "nintendo", "playStation"], "已发布 ID 与顺序")
        require(GamePlatform(rawValue: "futureSource") != nil && GamePlatform(rawValue: "bad/id") == nil, "未知及无效 ID")
        require(PlatformCatalog.published.registration(for: mock) == nil, "正式目录不可泄露测试源")
        do {
            _ = try PlatformCatalog(PlatformCatalog.published.entries + [mockRegistration, mockRegistration])
            preconditionFailure("重复登记必须失败")
        } catch PlatformCatalog.RegistrationError.duplicate(let duplicate) {
            require(duplicate == mock, "重复登记的 ID")
        }

        // 旧文件没有 progress、日期新字段和部分时长字段；登录标记仅为虚构的未知字段。
        let oldJSON = #"""
        {"steam":{"library":{"games":[],"recent":[]},"syncedAt":0},
         "nintendo":{"games":[{"name":"旧记录","imageUri":"","totalPlayTime":0,"firstPlayedAt":0}],"syncedAt":0},
         "playStation":{"library":{"games":[{"id":"legacy","name":"只有日期","lastPlayed":"2023-11-14T21:00:00Z"}],"trophies":{"level":12,"earned":{"platinum":1}}},"syncedAt":0},
         "legacyLoggedIn":true}
        """#
        let old = try JSONDecoder().decode(WidgetSnapshots.self, from: Data(oldJSON.utf8))
        require(old.progress.steamTotal == 0 && old.steam?.library.games.isEmpty == true, "旧文件、空库、无进度")
        require(old.nintendo?.games.first?.hasFortnightMinutes == false, "旧版缺失两周数据不可当成零")
        require(old.playStation?.library.games.first?.hasPlaytime == false, "缺失累计时长不可当成零")
        require(old.playStation?.library.trophies?.earned.platinum == 1 && old.playStation?.library.trophies?.earned.gold == 0,
                "旧奖杯字段兼容")
        let oldView = old.gameSnapshot(at: now)
        require(oldView.connectedPlatformCount == 3 && oldView.playtimeCoverage.knownMinutes == 0, "空库及显式零保留")
        require(oldView.playtimeCoverage.isPartial, "部分未知需标注")
        require(oldView.recentHeroCandidates(at: now).contains { $0.platform == .playStation }, "只有日期也进入近期")
        require(oldView.fortnightPlayedMinutes == 0, "PSN 日期和累计时长不可计入两周")

        let date = Int(now.addingTimeInterval(-120).timeIntervalSince1970)
        let steamGames = (1...12).map { i in
            SteamGame(id: i, name: "共享游戏", lifetimeMinutes: i == 1 ? 60 : 0,
                      fortnightMinutes: 100 - i, lastPlayedAt: date + i)
        }
        let nintendoGame = NintendoGame(name: "共享游戏", imageUri: "", totalPlayTime: 0,
            firstPlayedAt: date - 1000, lastPlayedAt: date - 500, fortnightMinutes: 5, titleId: "1")
        let psnGame = PSNGame(id: "1", name: "共享游戏", lifetimeMinutes: 0,
            lastPlayed: ISO8601DateFormatter().string(from: now.addingTimeInterval(-60)), hasPlaytime: false)
        var progress = PlatformProgress()
        progress.achievementsByGame["1"] = [2, 8]
        progress.trophiesByTitle["1"] = [3, 9]
        let player = SteamPlayer(name: "虚构账号", avatarURL: URL(string: "https://fixture.invalid/fake-avatar.jpg"), steamID: "fixture-account-id", level: 7,
                                 personaState: 1, playingGame: "虚构状态")
        var snapshots = WidgetSnapshots(steam: .init(library: .init(games: steamGames, recent: steamGames,
                                                                     player: player), syncedAt: now),
            nintendo: .init(games: [nintendoGame], syncedAt: now, accountName: "fixture-nickname"),
            playStation: .init(library: .init(games: [psnGame], onlineID: "fixture-online-id"), syncedAt: now), progress: progress)
        let extraGame = PlatformGameRecord(id: "1", title: "共享游戏", artworkName: "fixture-1", lifetimeMinutes: nil,
                                            fortnightMinutes: nil, lastPlayedDate: now.addingTimeInterval(-30))
        snapshots.extraPlatforms = [
            .init(platform: mock, isConnected: true, syncedAt: now, count: 1, countScope: .played,
                  supportsLifetimeMinutes: false, supportsFortnightMinutes: false, games: [extraGame]),
            .init(platform: second, isConnected: true, syncedAt: now, count: 1, countScope: .played,
                  supportsLifetimeMinutes: false, supportsFortnightMinutes: false, games: [extraGame])
        ]
        let all = snapshots.gameSnapshot(at: now)
        require(all.connectedPlatformCount == 5, "测试目录来源进入聚合")
        require(all.playtimeCoverage.knownMinutes == 60 && all.playtimeCoverage.isPartial && all.totalPlayedMinutes == 60,
                "60、零及未知的覆盖和占比分母")
        require(all.gameCountScopes == [.library, .played] && all.totalGameCount == 16, "不同来源与范围独立计数")
        require(all.periodCoverage?.isPartial == true, "两周时长的未知覆盖")
        require(all.fortnightPlayedMinutes == steamGames.map(\.fortnightMinutes).reduce(0, +) + 5, "两周合计")
        let onlyNintendo = snapshots.gameSnapshot(selecting: [.nintendo], at: now, recentLimit: 4)
        require(onlyNintendo.recentGames.count == 1 && onlyNintendo.recentGames.first?.platform == .nintendo,
                "筛选后补位，不受未选择来源的前八名影响")
        require(onlyNintendo.connectedPlatforms.map(\.platform) == [.nintendo], "筛选不可泄露未选来源")
        require(onlyNintendo.platformProgress.achievementsByGame.isEmpty, "筛选不可泄露进度")
        require(all.steamPersonaState == 1 && all.steamPlayingGame == "虚构状态", "在线状态")
        require(all.galleryWalls[.steam]?.first(where: { $0.id == "1" })?.achievementEarned == 2, "成就")
        require(all.galleryWalls[.playStation]?.first?.trophyEarned == 3 && all.galleryWalls[.playStation]?.first?.hasPlaytime == false,
                "奖杯及未知时长游戏墙")
        require(Set(all.recentGames.map(\.identity)).count == all.recentGames.count, "跨平台同 ID 独立")
        require(all.recentHeroCandidates(at: now, limit: 0).isEmpty, "隐藏封面")
        require(all.recentHeroCandidates(at: now, limit: 5).count == 5, "指定封面容量")
        let dated = (1...4).map { index in
            FeaturedGame(id: "p\(index)", title: "日期", platform: .playStation, artworkName: "p\(index)",
                         fortnightMinutes: 0, lifetimeMinutes: 0, lastPlayedDate: now.addingTimeInterval(-Double(index)))
        }
        let mixed = GameSnapshot(playerName: "虚构", platforms: [PlatformActivity(platform: .steam, playedMinutes: 1, gameCount: 1),
            PlatformActivity(platform: .playStation, playedMinutes: 0, gameCount: 4)], recentGames: [],
            fortnightGames: [steamGames[0].featuredGame], allTimeTopGame: .empty, totalGameCount: 5, updatedAt: now,
            psnPlayedGames: dated)
        require(mixed.recentHeroCandidates(at: now).count == 2, "自动模式沿用一个日期席位")
        require(mixed.recentHeroCandidates(at: now, limit: 5).count == 5, "手动数量用日期来源补位")
        require(!all.backgroundHeroCandidates(at: now).isEmpty, "隐藏封面不丢背景")
        let unknown = snapshots.gameSnapshot(selecting: [mock, second], at: now)
        require(unknown.playtimeCoverage.knownMinutes == nil && !unknown.playtimeCoverage.isPartial, "全未知不可当成零")

        let directory = FileManager.default.temporaryDirectory.appending(path: "hourcade-platform-test-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let legacyURL = directory.appending(path: "accounts-widget.json")
        let versionURL = directory.appending(path: "platforms-widget-v1.json")
        try WidgetSnapshotStore.save(snapshots, to: directory)
        let validVersion = try Data(contentsOf: versionURL)
        var threePlatform = snapshots
        threePlatform.extraPlatforms = []
        try WidgetSnapshotStore.save(threePlatform, to: directory)
        let threeVersion = try Data(contentsOf: versionURL)
        func averageDecodeMilliseconds(_ data: Data) throws -> Double {
            let start = ProcessInfo.processInfo.systemUptime
            for _ in 0..<200 { _ = try JSONDecoder().decode(VersionedWidgetSnapshots.self, from: data) }
            return (ProcessInfo.processInfo.systemUptime - start) * 1000 / 200
        }
        let threeMs = try averageDecodeMilliseconds(threeVersion)
        let fiveMs = try averageDecodeMilliseconds(validVersion)
        print(String(format: "虚构样例：三平台 %d bytes / %.3f ms，五平台 %d bytes / %.3f ms（各解码 200 次均值）",
                     threeVersion.count, threeMs, validVersion.count, fiveMs))
        try WidgetSnapshotStore.save(snapshots, to: directory)
        let currentVersion = try Data(contentsOf: versionURL)
        let versionText = String(decoding: currentVersion, as: UTF8.self)
        require(!versionText.contains("fixture-account-id"), "版本化展示文件不含来源账号 ID")
        let legacyText = String(decoding: try Data(contentsOf: legacyURL), as: UTF8.self)
        require(!legacyText.contains("fixture-account-id") && !legacyText.contains("fixture.invalid"), "兼容投影移除账号 ID 和远程地址")
        require(WidgetSnapshotStore.load(from: directory)?.steam?.library.player?.avatarName == "steam-avatar-fake-avatar", "兼容头像缓存键")
        for url in [legacyURL, versionURL] {
            let text = String(decoding: try Data(contentsOf: url), as: UTF8.self).lowercased()
            require(!text.contains("虚构账号") && !text.contains("fixture-nickname") && !text.contains("fixture-online-id"), "两个文件均移除账号名称")
            require(!text.contains("access_token") && !text.contains("refresh_token") && !text.contains("api_key"), "共享文件不含授权字段")
        }
        require(WidgetSnapshotStore.load(from: directory)?.extraPlatforms.isEmpty == true, "正式目录不泄露虚构来源")
        require(WidgetSnapshotStore.load(from: directory, catalog: catalog)?.extraPlatforms.count == 2, "同代注册来源加载")
        let goodLegacy = try Data(contentsOf: legacyURL)
        var damaged = try JSONSerialization.jsonObject(with: goodLegacy) as! [String: Any]
        damaged["steam"] = "damaged"
        let damagedData = try JSONSerialization.data(withJSONObject: damaged)
        let standalone = try JSONDecoder().decode(WidgetSnapshots.self, from: damagedData)
        let remaining = standalone.gameSnapshot(at: now)
        require(remaining.connectedPlatformCount == 2 && remaining.platformProgress.achievementsByGame.isEmpty,
                "兼容文件单项损坏时保留其他来源，不暴露缺失平台进度")
        try damagedData.write(to: legacyURL)
        let repaired = WidgetSnapshotStore.load(from: directory, catalog: catalog)!.gameSnapshot(at: now)
        require(repaired.connectedPlatformCount == 5 && repaired.totalPlayedMinutes == all.totalPlayedMinutes,
                "同代展示记录可补回受损的旧版条目")
        try goodLegacy.write(to: legacyURL)
        var json = try JSONSerialization.jsonObject(with: currentVersion) as! [String: Any]
        json["version"] = 999
        try JSONSerialization.data(withJSONObject: json).write(to: versionURL)
        require(WidgetSnapshotStore.load(from: directory, catalog: catalog)?.extraPlatforms.isEmpty == true, "未知版本退回兼容文件")
        json = try JSONSerialization.jsonObject(with: currentVersion) as! [String: Any]
        var entries = json["platforms"] as! [[String: Any]]
        let brokenIndex = entries.firstIndex { ($0["platform"] as? String) == mock.rawValue }!
        entries[brokenIndex]["games"] = "damaged"
        json["platforms"] = entries
        try JSONSerialization.data(withJSONObject: json).write(to: versionURL)
        let partial = WidgetSnapshotStore.load(from: directory, catalog: catalog)!
        require(partial.extraPlatforms.map(\.platform) == [second] && partial.steam != nil, "损坏条目隔离")
        try currentVersion.write(to: versionURL)
        do {
            try WidgetSnapshotStore.save(snapshots, to: directory) { data, target in
                if target.lastPathComponent == "platforms-widget-v1.json" { throw CocoaError(.fileWriteUnknown) }
                try data.write(to: target, options: .atomic)
            }
            preconditionFailure("第二文件写入失败必须报告")
        } catch { }
        let preservedVersion = try Data(contentsOf: versionURL)
        require(preservedVersion == currentVersion, "写入失败保留旧版本文件")
        require(WidgetSnapshotStore.load(from: directory, catalog: catalog)?.extraPlatforms.isEmpty == true, "跨代不拼接")
        var oldHostWrite = snapshots
        oldHostWrite.publicationID = nil; oldHostWrite.publishedAt = nil
        try JSONEncoder().encode(oldHostWrite).write(to: legacyURL, options: .atomic)
        require(WidgetSnapshotStore.load(from: directory, catalog: catalog)?.extraPlatforms.isEmpty == true, "旧宿主更新优先")
        try FileManager.default.removeItem(at: legacyURL)
        let recovered = WidgetSnapshotStore.load(from: directory, catalog: catalog)!
        require(recovered.gameSnapshot(at: now).connectedPlatformCount == 5, "兼容文件损坏时恢复纯展示记录")
        print("平台目录、旧版解码、筛选、覆盖、版本发布与回退场景通过")
    }
}
