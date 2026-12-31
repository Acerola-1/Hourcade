import Foundation
import CryptoKit
import SwiftUI

#if HOURCADE_DEMO
@main
struct AccountDirectoryScenarios {
    @MainActor static func main() async throws {
        precondition(DemoLibrary.enabled)
        let suite = "Hourcade.Tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let oldError = Data(#"{"lastError":"Nintendo 会话已过期或无效，请重新登录"}"#.utf8)
        var legacy = try JSONDecoder().decode(PlatformSyncRecord.self, from: oldError)
        precondition(legacy.requiresLogin)
        legacy.loginRequired = false
        precondition(!legacy.requiresLogin)
        let fixture = GamePlatform(rawValue: "testFourth")!
        let order = GamePlatform.allCases + [fixture]
        precondition(GamePlatform.allCases == [.steam, .nintendo, .playStation])
        precondition(AccountDirectory()[fixture] == nil)
        let now = Date(timeIntervalSince1970: 1_797_000_000)
        var routes = [GamePlatform]()
        var requests = [GamePlatform]()
        let adapters = order.map { id in
            AccountSource(id: id, gallery: .heroNoValue, hasCredentials: { true },
                          lastSync: { _ in now }, refresh: { state in
                requests.append(id)
                if id == .playStation {
                    state.updateSyncRecord(id, error: PSNError.expiredSession)
                } else {
                    state.updateSyncRecord(id, success: now)
                }
            }, additionalSnapshot: { _ in
                guard id == fixture else { return nil }
                return PlatformSnapshotRecord(platform: fixture, isConnected: true, syncedAt: now,
                    count: 0, countScope: .played, supportsLifetimeMinutes: false,
                    supportsFortnightMinutes: false, games: [])
            }, accountPage: { _ in
                routes.append(id)
                return AnyView(EmptyView())
            })
        }
        let directory = AccountDirectory(order: order, adapters: adapters.reversed())
        var writes = 0
        var kinds = [String]()
        let state = SyncCoordinator(directory: directory, recordStore: defaults, writeWidgets: { _ in
            writes += 1
            if writes <= 2 { throw CocoaError(.fileWriteUnknown) }
        }, requestReload: { kinds.append($0) })
        precondition(directory.sources.map(\.id) == order)
        let data = state.accountSources.gameSnapshot(at: now)
        precondition(directory.activities(in: data, filter: nil).map(\.platform) == order)
        precondition(directory.activities(in: data, filter: [fixture]).first?.isConnected == true)
        _ = directory[fixture]?.accountPage(state)
        precondition(routes == [fixture])
        let url = WidgetDisplayOptions.platformsURL([fixture, .steam])!
        precondition(directory.selectedPlatforms(from: url) == [fixture, .steam])
        for bad in ["ids=", "ids=steam,nintendo,steam", "ids=bogus", "ids=steam&more=steam", "ids=steam#other"] {
            precondition(directory.selectedPlatforms(from: URL(string: "hourcade://platforms?" + bad)!) == nil)
        }
        let oldPSN = state.psnSnapshot?.syncedAt
        precondition(state.beginAccountAction(.nintendo))
        precondition(!state.beginAccountAction(.nintendo))
        // 重建页面也不会释放正在进行的授权。
        _ = directory[.nintendo]?.accountPage(state)
        precondition(!state.beginAccountAction(.nintendo))
        await state.refreshConnectedSources()
        precondition(state.widgetPublishFailed && kinds.isEmpty)
        precondition(requests == [.steam, .playStation, fixture])
        precondition(state.psnSnapshot?.syncedAt == oldPSN)
        precondition(state.syncRecords[fixture.rawValue]?.lastSuccess == now)
        precondition(state.overviewWarning(for: .playStation) == L10n.tr("请重新登录"))
        state.endAccountAction(.nintendo)
        precondition(state.beginAccountAction(.nintendo))
        state.endAccountAction(.nintendo)

        let temp = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: temp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: temp) }

        // 同一游戏 ID 出现在两份账号中，且旧文件包含已移出当前库的游戏。
        let store = SteamAchievementStore(directory: temp)
        let suffix = SHA256.hash(data: Data("fixtureOne".utf8)).map { String(format: "%02x", $0) }.joined()
        let entry = SteamAchievementStore.Entry(earned: 2, total: 4, fetchedAt: .now)
        let bytes = try JSONEncoder().encode([1: entry, 2: entry])
        try bytes.write(to: temp.appending(path: "achievements-\(suffix).json"))
        try bytes.write(to: temp.appending(path: "achievements.json"))
        for (owner, expected) in [("fixtureOne", 2), ("fixtureTwo", 0), ("", 0), ("fixtureOne", 2)] {
            let progress = await store.cachedSnapshotProgress(appIDs: [1], steamID: owner)
            precondition(progress.earned == expected && progress.byGame["2"] == nil)
        }
        let trophies = PSNTrophyStore(defaults: UserDefaults(suiteName: suite)!, directory: temp)
        let old = PSNTrophyStore.Entry(bronze: 1, silver: 1, gold: 0, platinum: 0,
                                        defined: 4, progress: 50, fetchedAt: .now)
        try JSONEncoder().encode(["fixture": old]).write(to: temp.appending(path: "psn-trophies.json"))
        for platform in [GamePlatform.nintendo, .playStation] {
            for error: Error in [URLError(.notConnectedToInternet), NintendoAPI.responseError(429),
                                  PSNAPI.responseError(503), PSNAPI.responseError(403)] {
                state.updateSyncRecord(platform, error: error)
                precondition(state.syncRecords[platform.rawValue]?.requiresLogin == false)
                precondition(state.overviewWarning(for: platform) == L10n.tr("同步失败"))
            }
        }
        state.updateSyncRecord(.playStation, error: PSNError.expiredSession)
        var credential = "original"
        var saved = 0
        for step in ["fetch", "decline", "keychain", "disk", "publish"] {
            let result = await state.completeBrowserLogin(.playStation, trophies: trophies, fetch: {
                if step == "fetch" { throw URLError(.notConnectedToInternet) }
                return (1, "replacement")
            }, confirm: { _ in step != "decline" }, saveCredential: { value in
                if step == "keychain" { throw CocoaError(.fileWriteNoPermission) }
                credential = value
            }, saveAccount: { value in
                if step == "disk" { throw CocoaError(.fileWriteOutOfSpace) }
                saved += value
                await trophies.activateSession()
                await state.publishAfterLogin(.playStation, at: now)
            })
            precondition((result != nil) == (step == "fetch" || step == "keychain"))
            let committed = step == "disk" || step == "publish"
            precondition(credential == (committed ? "replacement" : "original"))
            precondition(saved == (step == "publish" ? 1 : 0))
            let cache = await trophies.cachedSnapshotProgress(titleIds: ["fixture"])
            precondition(cache.earned == (committed ? 0 : 2))
            precondition(state.syncRecords[GamePlatform.playStation.rawValue]?.requiresLogin == !committed)
            if step != "publish" { precondition(writes == 1 && state.psnSnapshot?.syncedAt == oldPSN) }
            if step == "disk" { precondition(state.overviewWarning(for: .playStation) == L10n.tr("同步失败")) }
        }
        precondition(state.syncRecords[GamePlatform.playStation.rawValue]?.lastError == nil)
        let records = String(decoding: defaults.data(forKey: "platformSyncRecords")!, as: UTF8.self)
        precondition(!records.contains("replacement") && !records.contains("fixtureOne"))
        precondition(state.widgetPublishFailed && kinds.isEmpty)
        precondition(state.overviewWarning(for: .playStation) == nil)
        precondition(state.syncRecords[GamePlatform.playStation.rawValue]?.lastSuccess == now)
        await state.republishWidgets()
        precondition(!state.widgetPublishFailed && writes == 3 && requests.count == 3)
        precondition(Set(kinds) == Set(AggregateStyle.allCases.map(\.liveWidgetKind) + WidgetDisplayOptions.configurableKinds))
        precondition(kinds.count == 12)
        print("通过：目录顺序、第四来源、筛选链接、重入互斥、故障隔离、换号、取数与存储失败、清错与仅重试组件发布。")
    }
}
#endif
