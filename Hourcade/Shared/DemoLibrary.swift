import Foundation

/// 演示包只使用进程内的虚构账号。正式构建不包含演示数据。
enum DemoLibrary {
    #if HOURCADE_DEMO
    static let enabled = true

    private static let art: [String: String] = [
        "steam-101": "CoverSignalCity", "steam-102": "The Desert Dark", "steam-103": "Peak Light",
        "steam-104": "Catalina Evening", "steam-105": "Big Sur Road", "steam-106": "The Lake Dark",
        "nintendo-201": "CoverHarborlight", "nintendo-202": "Valley Light", "nintendo-203": "The Beach Light",
        "nintendo-204": "Sonoma Light", "nintendo-205": "The Lake Light", "nintendo-206": "Big Sur Horizon",
        "psn-301": "CoverEmberGate", "psn-302": "Catalina Dark", "psn-303": "The Cliffs Light",
        "psn-304": "The Desert Light", "psn-305": "Peak Dark", "psn-306": "Big Sur Coastline"
    ]

    static func cover(_ name: String) -> String? { art[name] }

    static func samples(at now: Date = .now) -> WidgetSnapshots {
        let origin = Int(now.timeIntervalSince1970)
        let steam = [
            ("Signal City", 124, 528, 1), ("Dune Rider", 62, 152, 31), ("Northbound", 281, 115, 70),
            ("Nightfall", 21, 30, 106), ("Route 101", 93, 0, 429), ("Lakeside", 37, 0, 612)
        ].enumerated().map { index, item in
            SteamGame(id: 101 + index, name: item.0, lifetimeMinutes: item.1 * 60,
                      fortnightMinutes: item.2, lastPlayedAt: origin - item.3 * 3600)
        }
        let nintendo = [
            ("Harborlight", 86, 352, 3), ("Wild Valley", 34, 96, 24), ("Tidal Tales", 29, 62, 96),
            ("Little Orchard", 167, 34, 192), ("Stillwater", 10, 0, 385), ("Skyline", 62, 0, 746)
        ].enumerated().map { index, item in
            NintendoGame(name: item.0, imageUri: "demo://nintendo-\(201 + index)", totalPlayTime: item.1 * 60,
                         firstPlayedAt: origin - 9_000_000, lastPlayedAt: origin - item.3 * 3600,
                         fortnightMinutes: item.2, titleId: String(201 + index))
        }
        let psn = [
            ("Ember Gate", 108, 6), ("Black Tide", 53, 38), ("Last Frontier", 116, 83),
            ("Dust & Dawn", 16, 241), ("Icebound", 49, 530), ("Pacific Driveway", 8, 671)
        ].enumerated().map { index, item in
            PSNGame(id: String(301 + index), name: item.0, lifetimeMinutes: item.1 * 60,
                    lastPlayed: now.addingTimeInterval(-Double(item.2 * 3600)).ISO8601Format(),
                    imageURL: URL(string: "demo://psn-\(301 + index)"))
        }
        let player = SteamPlayer(name: "Aster", avatarURL: nil, level: 36, personaState: 1)
        let trophies = PSNTrophies(level: 82, earned: .init(bronze: 96, silver: 30, gold: 12, platinum: 2),
                                    earnedTotal: 140, definedTotal: 240)
        return WidgetSnapshots(
            steam: SteamSnapshot(library: .init(games: steam, recent: steam.filter { $0.fortnightMinutes > 0 },
                                                player: player), syncedAt: now),
            nintendo: NintendoSnapshot(games: nintendo, syncedAt: now, accountName: "Aster"),
            playStation: PSNSnapshot(library: .init(games: psn, onlineID: "Aster_Arcade", trophies: trophies), syncedAt: now)
        )
    }

    static let achievements = [32, 21, 40, 11, 29, 18]
    static let trophies = [40, 23, 40, 8, 25, 4]

    static func progress(steam: Bool, psn: Bool) -> PlatformProgress {
        var result = PlatformProgress()
        if steam {
            for (i, value) in achievements.enumerated() {
                result.achievementsByGame[String(101 + i)] = [value, 40]
                result.steamEarned += value
                result.steamTotal += 40
            }
        }
        if psn {
            for (i, value) in trophies.enumerated() {
                result.trophiesByTitle[String(301 + i)] = [value, 40]
                result.trophyEarned += value
                result.trophyDefined += 40
            }
            result.trophyPlatinum = 2
            result.trophyGold = 12
            result.trophySilver = 30
            result.trophyBronze = 96
        }
        return result
    }
    #else
    static let enabled = false
    #endif
}
