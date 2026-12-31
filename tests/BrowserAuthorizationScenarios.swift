import AppKit
import AuthenticationServices
import Foundation

// 样例使用独立偏好域和空钥匙串替身，不读取用户账号或 App Group。
enum L10n {
    nonisolated(unsafe) static let defaults = UserDefaults(suiteName: "hourcade.auth.fixture.\(UUID().uuidString)")!
    static let locale = Locale(identifier: "en_US")
    static func tr(_ key: String) -> String { key }
    static func widget(_ key: String, _ arguments: CVarArg...) -> String {
        String(format: key, locale: locale, arguments: arguments)
    }
}

enum KeychainSecret {
    static func read(_ account: String) -> String? { nil }
}

@MainActor
private final class SessionDouble: BrowserAuthenticationSession {
    let url: URL
    let scheme: String
    let completion: @Sendable (URL?, Error?) -> Void
    var prefersEphemeralWebBrowserSession = false
    var started = false
    var cancelled = false

    init(url: URL, scheme: String, completion: @escaping @Sendable (URL?, Error?) -> Void) {
        self.url = url
        self.scheme = scheme
        self.completion = completion
    }

    func start() -> Bool { started = true; return true }
    func cancel() { cancelled = true }

    func complete(code: String = "fixture-code", stateOverride: String? = nil, wrongHost: Bool = false) {
        let state = stateOverride ?? URLComponents(url: url, resolvingAgainstBaseURL: false)!
            .queryItems!.first(where: { $0.name == "state" })!.value!
        let host = wrongHost ? "incorrect" : (scheme.hasPrefix("npf") ? "auth" : "redirect")
        var components = URLComponents()
        components.scheme = scheme
        components.host = host
        if scheme.hasPrefix("npf") {
            var fragment = URLComponents()
            fragment.queryItems = [URLQueryItem(name: "state", value: state), URLQueryItem(name: "session_token_code", value: code)]
            components.percentEncodedFragment = fragment.percentEncodedQuery
        } else {
            components.queryItems = [URLQueryItem(name: "state", value: state), URLQueryItem(name: "code", value: code)]
        }
        completion(components.url!, nil)
    }
}

@MainActor
private final class SessionFactory {
    var sessions: [SessionDouble] = []

    var make: BrowserAuthenticationSessionFactory {
        { [self] url, scheme, _, completion in
            let session = SessionDouble(url: url, scheme: scheme, completion: completion)
            sessions.append(session)
            return session
        }
    }

    func waitForSession(count: Int) async -> SessionDouble {
        for _ in 0..<1_000 {
            if sessions.count >= count { return sessions[count - 1] }
            await Task.yield()
        }
        fatalError("会话未启动")
    }
}

private actor DelayedTrophies {
    private var waiting: CheckedContinuation<PSNTrophyStore.Entry?, Never>?

    func load() async -> PSNTrophyStore.Entry? {
        await withCheckedContinuation { waiting = $0 }
    }

    func waitUntilRequested() async {
        while waiting == nil { await Task.yield() }
    }

    func release() {
        waiting?.resume(returning: .init(bronze: 8, silver: 0, gold: 0, platinum: 0,
                                         defined: 10, progress: 80, fetchedAt: .now))
        waiting = nil
    }
}

@main
@MainActor
enum BrowserAuthorizationScenarios {
    static func main() async throws {
        if CommandLine.arguments.count == 4, CommandLine.arguments[1] == "--read-preference" {
            let reopened = UserDefaults(suiteName: CommandLine.arguments[2])!
            precondition(BrowserAuthorizationPreference.read(from: reopened).rawValue == CommandLine.arguments[3])
            return
        }
        let suite = "hourcade.auth.scenarios.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let key = BrowserAuthorizationPreference.key
        precondition(BrowserAuthorizationPreference.read(from: defaults) == .system)
        defaults.set("unrecognized-future-value", forKey: key)
        precondition(BrowserAuthorizationPreference.read(from: defaults) == .system)
        defaults.set(BrowserAuthorizationPreference.Mode.privateSession.rawValue, forKey: key)
        let reopened = UserDefaults(suiteName: suite)!
        precondition(BrowserAuthorizationPreference.read(from: reopened) == .privateSession)
        defaults.synchronize()
        let child = Process()
        child.executableURL = URL(fileURLWithPath: CommandLine.arguments[0])
        child.arguments = ["--read-preference", suite, BrowserAuthorizationPreference.Mode.privateSession.rawValue]
        try child.run()
        child.waitUntilExit()
        precondition(child.terminationStatus == 0)
        defaults.set(BrowserAuthorizationPreference.Mode.system.rawValue, forKey: key)
        precondition(BrowserAuthorizationPreference.read(from: reopened) == .system)

        let factory = SessionFactory()
        let nintendo = NintendoWebLogin(defaults: defaults, makeSession: factory.make)
        let psn = PSNWebLogin(defaults: defaults, makeSession: factory.make)

        // 首次连接与重新登录共用同一 authorize()；各入口分别运行一次。
        for mode in [BrowserAuthorizationPreference.Mode.system, .privateSession] {
            for _ in ["首次连接", "重新登录"] {
                defaults.set(mode.rawValue, forKey: key)
                let nintendoCount = factory.sessions.count + 1
                let nintendoTask = Task { try await nintendo.authorize() }
                let nintendoSession = await factory.waitForSession(count: nintendoCount)
                precondition(nintendoSession.started && nintendoSession.prefersEphemeralWebBrowserSession == mode.prefersEphemeralSession)
                defaults.set((mode == .system ? BrowserAuthorizationPreference.Mode.privateSession : .system).rawValue, forKey: key)
                precondition(nintendoSession.prefersEphemeralWebBrowserSession == mode.prefersEphemeralSession)
                nintendoSession.complete()
                _ = try await nintendoTask.value
                precondition(nintendoSession.cancelled)

                defaults.set(mode.rawValue, forKey: key)
                let psnCount = factory.sessions.count + 1
                let psnTask = Task { try await psn.authorize() }
                let psnSession = await factory.waitForSession(count: psnCount)
                precondition(psnSession.started && psnSession.prefersEphemeralWebBrowserSession == mode.prefersEphemeralSession)
                defaults.set((mode == .system ? BrowserAuthorizationPreference.Mode.privateSession : .system).rawValue, forKey: key)
                precondition(psnSession.prefersEphemeralWebBrowserSession == mode.prefersEphemeralSession)
                psnSession.complete()
                _ = try await psnTask.value
                precondition(psnSession.cancelled)
            }
        }

        let badCount = factory.sessions.count + 1
        let bad = Task { try await nintendo.authorize() }
        let badSession = await factory.waitForSession(count: badCount)
        badSession.complete(wrongHost: true)
        do { _ = try await bad.value; fatalError("错误来源被接受") } catch {}

        let wrongStateCount = factory.sessions.count + 1
        let wrongState = Task { try await psn.authorize() }
        let wrongStateSession = await factory.waitForSession(count: wrongStateCount)
        wrongStateSession.complete(stateOverride: "wrong-state")
        do { _ = try await wrongState.value; fatalError("错误状态被接受") } catch {}
        let cancelledCount = factory.sessions.count + 1
        let cancelled = Task { try await nintendo.authorize() }
        let cancelledSession = await factory.waitForSession(count: cancelledCount)
        cancelled.cancel()
        do { _ = try await cancelled.value; fatalError("任天堂取消未结束授权") } catch {}

        let duplicateCount = factory.sessions.count + 1
        let first = Task { try await nintendo.authorize() }
        let firstSession = await factory.waitForSession(count: duplicateCount)
        let duplicate = Task { try await nintendo.authorize() }
        do { _ = try await duplicate.value; fatalError("并发授权未拒绝") } catch {}
        precondition(factory.sessions.count == duplicateCount)
        cancelledSession.complete(code: "stale")
        firstSession.complete()
        firstSession.complete(code: "duplicate")
        let accepted = try await first.value
        precondition(accepted.code == "fixture-code")

        let oldCount = factory.sessions.count + 1
        let oldTask = Task { try await psn.authorize() }
        let oldSession = await factory.waitForSession(count: oldCount)
        oldTask.cancel()
        do { _ = try await oldTask.value; fatalError("取消未结束授权") } catch {}
        let newCount = factory.sessions.count + 1
        let newTask = Task { try await psn.authorize() }
        let newSession = await factory.waitForSession(count: newCount)
        oldSession.complete(code: "stale-fixture")
        newSession.complete(code: "current-fixture")
        let currentCode = try await newTask.value
        precondition(currentCode == "current-fixture")

        precondition(BrowserAuthorizationPreference.shouldConfirmAccountChange(oldName: "fixture-a", newName: "fixture-b"))
        precondition(!BrowserAuthorizationPreference.shouldConfirmAccountChange(oldName: nil, newName: "fixture-b"))
        precondition(!BrowserAuthorizationPreference.shouldConfirmAccountChange(oldName: "fixture-a", newName: "fixture-a"))

        guard case .accessDenied = NintendoAPI.responseError(403),
              case .rateLimited = NintendoAPI.responseError(429),
              case .serviceUnavailable = NintendoAPI.responseError(503),
              case .privateLibrary = PSNAPI.responseError(403),
              case .rateLimited = PSNAPI.responseError(429),
              case .serviceUnavailable = PSNAPI.responseError(503)
        else { fatalError("权限、限流或服务错误分类有误") }

        let noRecent = Data(#"{"playHistories":[{"titleId":"fixture-a","titleName":"A","totalPlayedMinutes":0},{"titleId":"fixture-b","titleName":"B"}]}"#.utf8)
        let noRecentGames = try NintendoAPI.parsePlayHistories(noRecent)
        precondition(noRecentGames[0].hasLifetimeMinutes && noRecentGames[0].totalPlayTime == 0)
        precondition(!noRecentGames[1].hasLifetimeMinutes && !noRecentGames[0].hasFortnightMinutes)
        let recent = Data(#"{"playHistories":[{"titleId":"fixture-a","titleName":"A","totalPlayedMinutes":60},{"titleId":"fixture-b","titleName":"B","totalPlayedMinutes":0}],"recentPlayHistories":[{"playedDate":"2025-01-01","dailyPlayHistories":[{"titleId":"fixture-a"},{"titleId":"fixture-b","totalPlayedMinutes":0}]}]}"#.utf8)
        let recentGames = try NintendoAPI.parsePlayHistories(recent, now: Date(timeIntervalSince1970: 1_735_689_600))
        precondition(!recentGames[0].hasFortnightMinutes && recentGames[1].hasFortnightMinutes)
        precondition(recentGames[1].fortnightMinutes == 0)
        let badDaily = Data(#"{"playHistories":[{"titleId":"fixture-a","titleName":"A"}],"recentPlayHistories":[{"dailyPlayHistories":[]}]}"#.utf8)
        let badDailyGames = try NintendoAPI.parsePlayHistories(badDaily)
        precondition(!badDailyGames[0].hasFortnightMinutes)

        let trophySuite = "hourcade.trophy.scenarios.\(UUID().uuidString)"
        let trophyDefaults = UserDefaults(suiteName: trophySuite)!
        defer { trophyDefaults.removePersistentDomain(forName: trophySuite) }
        let directory = FileManager.default.temporaryDirectory.appending(path: "hourcade-trophy-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let oldFile = directory.appending(path: "psn-trophies.json")
        let oldEntry = PSNTrophyStore.Entry(bronze: 1, silver: 0, gold: 0, platinum: 0,
                                            defined: 2, progress: 50, fetchedAt: .now)
        try JSONEncoder().encode(["fixture-title": oldEntry]).write(to: oldFile)
        let gate = DelayedTrophies()
        let store = PSNTrophyStore(defaults: UserDefaults(suiteName: trophySuite)!, directory: directory,
                                   loadToken: { "fixture-token" }, loadTrophies: { _, _ in await gate.load() })
        let oldCached = await store.summary(titleId: "fixture-title", cacheOnly: true)
        precondition(oldCached?.total == 1)
        await store.beginNewSession()
        await store.restorePreviousSession()
        let restored = await store.summary(titleId: "fixture-title", cacheOnly: true)
        precondition(restored?.total == 1)
        let delayed = Task { await store.summary(titleId: "another-fixture-title", cacheOnly: false) }
        await gate.waitUntilRequested()
        await store.beginNewSession()
        let pending = await store.summary(titleId: "fixture-title", cacheOnly: true)
        precondition(pending == nil && FileManager.default.fileExists(atPath: oldFile.path))
        let relaunchedStore = PSNTrophyStore(defaults: UserDefaults(suiteName: trophySuite)!, directory: directory)
        let pendingAfterRelaunch = await relaunchedStore.cachedSnapshotProgress(titleIds: ["fixture-title"])
        precondition(pendingAfterRelaunch.earned == 0 && pendingAfterRelaunch.byTitle.isEmpty)
        await store.activateSession()
        await gate.release()
        let lateResult = await delayed.value
        precondition(lateResult == nil)
        let afterSwitch = await store.cachedSnapshotProgress(titleIds: ["fixture-title", "another-fixture-title"])
        precondition(afterSwitch.earned == 0 && afterSwitch.byTitle.isEmpty)
        await store.activateSession()
        precondition(FileManager.default.fileExists(atPath: oldFile.path))
        print("浏览器偏好、双平台会话与回调检查通过")
    }
}
