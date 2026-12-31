import SwiftUI

struct PageShell<Content: View>: View {
    let title: String
    var showsHeading = true
    var eyebrow: String? = nil
    var subtitle: String? = nil
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if showsHeading {
                    if let eyebrow {
                        Text(eyebrow.uppercased())
                            .font(.caption.weight(.semibold))
                            .tracking(1.4)
                            .foregroundStyle(.secondary)
                    }
                    Text(title).font(.largeTitle.bold())
                    if let subtitle {
                        Text(subtitle).foregroundStyle(.secondary)
                    }
                }
                content
            }
            .frame(maxWidth: 860, alignment: .leading)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 28).padding(.vertical, 20)
        }
        .navigationTitle(title)
    }
}

struct SettingsPanel<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(title).font(.headline)
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(22)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(.quaternary))
    }
}

/// The account's own avatar with the platform mark as the fallback; the mark
/// stays visible while the avatar loads.
struct PlatformAvatarView: View {
    let url: URL?
    let platform: GamePlatform
    var size: CGFloat = 52
    @State private var image: CGImage?

    var body: some View {
        Group {
            if let image {
                Image(decorative: image, scale: 2)
                    .resizable()
                    .scaledToFill()
                    .frame(width: size, height: size)
                    .clipShape(RoundedRectangle(cornerRadius: size * 0.28))
            } else {
                AccountPlatformMark(platform: platform, size: size)
            }
        }
        .task(id: url) {
            guard let url else { return }
            image = await CoverStore.shared.image(primary: url, fallback: nil, appID: nil)
        }
    }
}

struct StatsRow: View {
    struct Stat {
        let value: String
        let label: String
    }

    let stats: [Stat]

    var body: some View {
        HStack(spacing: 0) {
            ForEach(stats.indices, id: \.self) { index in
                if index > 0 {
                    Divider().frame(height: 38).padding(.horizontal, 18)
                }
                VStack(spacing: 4) {
                    Text(stats[index].value)
                        .font(.title3.bold().monospacedDigit())
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    Text(stats[index].label)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .padding(.vertical, 18)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(.quaternary))
    }
}

enum TrophyPalette {
    static let platinum = Color(red: 0.72, green: 0.78, blue: 0.86)
    static let gold = Color(red: 0.98, green: 0.79, blue: 0.25)
    static let silver = Color(red: 0.71, green: 0.75, blue: 0.82)
    static let bronze = Color(red: 0.80, green: 0.51, blue: 0.28)
}

struct TrophyCountRow: View {
    let counts: PSNTrophyCounts

    var body: some View {
        HStack(spacing: 22) {
            trophy(L10n.tr("白金"), count: counts.platinum, color: TrophyPalette.platinum)
            trophy(L10n.tr("黄金"), count: counts.gold, color: TrophyPalette.gold)
            trophy(L10n.tr("白银"), count: counts.silver, color: TrophyPalette.silver)
            trophy(L10n.tr("黄铜"), count: counts.bronze, color: TrophyPalette.bronze)
            Spacer()
        }
        .padding(.vertical, 14)
        .padding(.horizontal, 22)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(.quaternary))
    }

    private func trophy(_ label: String, count: Int, color: Color) -> some View {
        HStack(spacing: 7) {
            Image(systemName: "trophy.fill")
                .font(.subheadline)
                .foregroundStyle(color)
            Text(count.localizedGrouped)
                .font(.subheadline.bold().monospacedDigit())
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

private enum LibraryOrder: CaseIterable, Identifiable {
    case standard, recent, time, name
    var id: Self { self }
    var title: String {
        switch self {
        case .standard: L10n.tr("默认排序")
        case .recent: L10n.tr("上次游玩")
        case .time: L10n.tr("总时长")
        case .name: L10n.tr("名称")
        }
    }
}

private protocol LibraryGame: Identifiable {
    var name: String { get }
    var lastPlayedDate: Date? { get }
    var lifetimeMinutes: Int { get }
    var fortnightMinutes: Int { get }
}
extension SteamGame: LibraryGame {}
extension NintendoGame: LibraryGame {
    fileprivate var lifetimeMinutes: Int { totalPlayTime }
}
extension PSNGame: LibraryGame {
    fileprivate var fortnightMinutes: Int { 0 }
}

private struct GameListPanel<Game: LibraryGame, Row: View>: View {
    let games: [Game]
    let columns: [String]
    let columnWidths: [CGFloat]
    @ViewBuilder let row: (Game) -> Row
    @State private var query = ""
    @State private var order = LibraryOrder.standard

    private var results: [Game] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return games.filter { term.isEmpty || $0.name.localizedStandardContains(term) }
            .sorted { lhs, rhs in
                if order == .name { return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending }
                if order == .standard, let first = GameListOrder.fortnight(lhs.fortnightMinutes, rhs.fortnightMinutes) {
                    return first
                }
                if order != .time, let first = GameListOrder.lastPlayed(lhs.lastPlayedDate, rhs.lastPlayedDate) {
                    return first
                }
                return lhs.lifetimeMinutes > rhs.lifetimeMinutes
            }
    }

    var body: some View {
        let displayed = results
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Text(L10n.format("我的游戏 · %lld", displayed.count)).font(.title3.bold())
                Spacer(minLength: 0)
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField(L10n.tr("搜索游戏"), text: $query).textFieldStyle(.plain)
                        .accessibilityLabel(L10n.tr("搜索游戏"))
                    if !query.isEmpty {
                        Button { query = "" } label: { Image(systemName: "xmark.circle.fill") }
                            .buttonStyle(.plain).accessibilityLabel(L10n.tr("清除"))
                    }
                }
                .padding(.horizontal, 10).padding(.vertical, 6)
                .frame(minWidth: 100, maxWidth: 200)
                .background(.quaternary.opacity(0.6), in: Capsule())
                Picker(L10n.tr("排序"), selection: $order) {
                    ForEach(LibraryOrder.allCases) { option in
                        Text(option.title).tag(option)
                    }
                }.labelsHidden().frame(width: 120)
            }
            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    Text(L10n.tr("游戏"))
                    Spacer(minLength: 0)
                    ForEach(columns.indices, id: \.self) { index in
                        Text(columns[index]).lineLimit(1).minimumScaleFactor(0.85).frame(width: columnWidths[index], alignment: .leading)
                    }
                }
                .font(.caption).foregroundStyle(.secondary)
                .padding(.horizontal, 16).padding(.vertical, 10)
                Divider()
                if displayed.isEmpty {
                    ContentUnavailableView(L10n.tr(games.isEmpty ? "还没有游戏记录" : "没有匹配的游戏"),
                                           systemImage: games.isEmpty ? "gamecontroller" : "magnifyingglass")
                        .padding(.vertical, 24)
                } else {
                    LazyVStack(spacing: 0) {
                        ForEach(displayed) { game in
                            row(game)
                                .overlay(alignment: .bottom) {
                                    if game.id != displayed.last?.id { Divider().padding(.leading, 16) }
                                }
                        }
                    }
                }
            }
            .background(.background.secondary, in: RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(.quaternary))
        }
    }
}

struct SteamGameList: View {
    let games: [SteamGame]
    let steamID: String?
    let key: String

    var body: some View {
        GameListPanel(games: games, columns: [L10n.tr("两周内"), L10n.tr("上次游玩"), L10n.tr("成就")], columnWidths: [64, 78, 80]) { game in
            SteamGameRow(game: game, steamID: steamID, key: key).id(steamID.map { "\($0)-\(game.id)" } ?? String(game.id))
        }
    }
}

struct SteamGameRow: View {
    let game: SteamGame
    let steamID: String?
    let key: String
    @State private var achievements: SteamAchievementStore.Entry?

    var body: some View {
        HStack(spacing: 12) {
            GameCover(
                primary: URL(string: "https://cdn.cloudflare.steamstatic.com/steam/apps/\(game.id)/header.jpg"),
                fallback: nil,
                storeAppID: game.id,
                size: CGSize(width: 84, height: 39)
            )
            VStack(alignment: .leading, spacing: 3) {
                Text(game.name)
                    .font(.subheadline.weight(.medium))
                    .lineLimit(1)
                Text(game.hasLifetimeMinutes ? DisplayFormat.compactHours(game.lifetimeMinutes) : "—")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Text(game.hasFortnightMinutes ? DisplayFormat.compactHours(game.fortnightMinutes) : "—")
                .font(.callout.monospacedDigit())
                .frame(width: 64, alignment: .leading)
            Text(DisplayFormat.relative(game.lastPlayedDate))
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(width: 78, alignment: .leading)
            Group {
                if let achievements {
                    Text("\(achievements.earned.localizedGrouped)/\(achievements.total.localizedGrouped)")
                        .monospacedDigit()
                } else {
                    Text("—").foregroundStyle(.tertiary)
                }
            }
            .font(.callout)
            .frame(width: 80, alignment: .leading)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
        .task(id: game.id) {
            #if HOURCADE_DEMO
            guard DemoLibrary.achievements.indices.contains(game.id - 101) else { return }
            achievements = .init(earned: DemoLibrary.achievements[game.id - 101], total: 40, fetchedAt: .now)
            #else
            guard achievements == nil, !key.isEmpty, let steamID, !steamID.isEmpty else { return }
            achievements = await SteamAchievementStore.shared.summary(appID: game.id, steamID: steamID, key: key)
            #endif
        }
    }
}

struct NintendoGameList: View {
    let games: [NintendoGame]

    var body: some View {
        GameListPanel(games: games, columns: [L10n.tr("两周内"), L10n.tr("上次游玩")], columnWidths: [64, 78]) { game in
            NintendoGameRow(game: game)
        }
    }
}

struct NintendoGameRow: View {
    let game: NintendoGame

    var body: some View {
        HStack(spacing: 12) {
            GameCover(primary: URL(string: game.imageUri), fallback: nil, storeAppID: nil)
            VStack(alignment: .leading, spacing: 3) {
                Text(game.name)
                    .font(.subheadline.weight(.medium))
                    .lineLimit(1)
                Text(game.hasLifetimeMinutes ? DisplayFormat.compactHours(game.totalPlayTime) : "—")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Text(game.hasFortnightMinutes ? DisplayFormat.compactHours(game.fortnightMinutes) : "—")
                .font(.callout.monospacedDigit())
                .frame(width: 64, alignment: .leading)
            Text(DisplayFormat.relative(game.lastPlayedDate))
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(width: 78, alignment: .leading)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
    }
}

struct PSNGameList: View {
    let games: [PSNGame]

    var body: some View {
        GameListPanel(games: games, columns: [L10n.tr("奖杯数"), L10n.tr("奖杯进度"), L10n.tr("游戏时长")], columnWidths: [136, 46, 64]) { game in
            PSNGameRow(game: game)
        }
    }
}

struct PSNGameRow: View {
    let game: PSNGame
    @State private var trophies: PSNTrophyStore.Entry?
    private var needsLogin: Bool {
        SyncCoordinator.shared.syncRecords[GamePlatform.playStation.rawValue]?.requiresLogin == true
    }

    var body: some View {
        HStack(spacing: 12) {
            GameCover(primary: game.imageURL, fallback: nil, storeAppID: nil)
            Text(game.name)
                .font(.subheadline.weight(.medium))
                .lineLimit(1)
            Spacer(minLength: 8)
            Group {
                if let trophies {
                    HStack(spacing: 8) {
                        miniTrophy(TrophyPalette.platinum, count: trophies.platinum, digits: 7)
                        miniTrophy(TrophyPalette.gold, count: trophies.gold, digits: 13)
                        miniTrophy(TrophyPalette.silver, count: trophies.silver, digits: 13)
                        miniTrophy(TrophyPalette.bronze, count: trophies.bronze, digits: 19)
                    }
                } else {
                    Text("—").foregroundStyle(.tertiary)
                }
            }
            .frame(width: 136, alignment: .leading)
            Group {
                if let trophies {
                    Text("\(trophies.progress)%").monospacedDigit()
                } else {
                    Text("—").foregroundStyle(.tertiary)
                }
            }
            .font(.callout)
            .frame(width: 46, alignment: .leading)
            Text(game.hasPlaytime ? DisplayFormat.compactHours(game.lifetimeMinutes) : "—")
                .font(.callout.monospacedDigit())
                .frame(width: 64, alignment: .leading)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
        .task(id: TrophyLookup(id: game.id, cacheOnly: needsLogin)) {
            #if HOURCADE_DEMO
            guard let id = Int(game.id), DemoLibrary.trophies.indices.contains(id - 301) else { return }
            let earned = DemoLibrary.trophies[id - 301]
            let platinum = earned == 40 ? 1 : 0
            let gold = earned >= 20 ? 3 : 0
            let silver = earned >= 20 ? 7 : 1
            trophies = .init(bronze: earned - silver - gold - platinum, silver: silver, gold: gold, platinum: platinum,
                             defined: 40, progress: earned * 100 / 40, fetchedAt: .now)
            #else
            let result = await PSNTrophyStore.shared.summary(titleId: game.id, cacheOnly: needsLogin)
            if !Task.isCancelled { trophies = result }
            #endif
        }
    }

    private struct TrophyLookup: Equatable {
        let id: String
        let cacheOnly: Bool
    }

    /// One trophy tier inside the list row. Every tier gets a fixed-width slot
    /// sized for its plausible digit count (platinum 1, gold/silver 2, bronze 3),
    /// so the same tier lines up vertically across all rows.
    private func miniTrophy(_ color: Color, count: Int, digits: CGFloat) -> some View {
        HStack(spacing: 2) {
            Image(systemName: "trophy.fill")
                .font(.system(size: 8))
            Text(count.localizedGrouped)
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.primary)
                .frame(width: digits, alignment: .leading)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
        }
        .foregroundStyle(color)
    }
}
