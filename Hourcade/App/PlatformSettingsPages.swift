import AppKit
import SwiftUI

@MainActor
private func confirmBrowserAccountChange(oldName: String?, newName: String?) -> Bool {
    guard BrowserAuthorizationPreference.shouldConfirmAccountChange(oldName: oldName, newName: newName) else { return true }
    let alert = NSAlert()
    alert.messageText = L10n.tr("账号名称已变化")
    alert.informativeText = L10n.tr("本次登录可能选择了其他账号。继续后将使用本次登录的数据替换当前账号记录。")
    alert.addButton(withTitle: L10n.tr("继续"))
    alert.addButton(withTitle: L10n.tr("取消"))
    return alert.runModal() == .alertFirstButtonReturn
}

struct SteamSettingsView: View {
    @Environment(\.locale) private var locale
    @State private var account = UserDefaults.standard.string(forKey: "steam.account") ?? ""
    @State private var apiKey = ""
    @State private var isEditing = false
    @State private var savedAccount = UserDefaults.standard.string(forKey: "steam.account") ?? ""
    @State private var savedKey = KeychainSecret.read("steam.apiKey")

    private var ready: Bool {
        DemoLibrary.enabled || (SteamProfile(account) != nil &&
            (savedKey != nil || !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty))
    }

    let snapshot: SteamSnapshot?
    let isRefreshing: Bool
    let syncError: String?
    let onSync: (String, String) async -> Bool

    private var hasConnection: Bool {
        DemoLibrary.enabled ? snapshot != nil : (!savedAccount.isEmpty && savedKey != nil)
    }

    var body: some View {
        let _ = locale
        PageShell(title: "Steam", showsHeading: false) {
            if let snapshot, hasConnection, !isEditing {
                VStack(alignment: .leading, spacing: 18) {
                    HStack(spacing: 13) {
                        PlatformAvatarView(url: snapshot.library.player?.avatarURL, platform: .steam)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(snapshot.library.player?.name ?? account)
                                .font(.headline)
                                .lineLimit(1)
                            Text(L10n.format("最近同步 %@", DisplayFormat.syncDate(snapshot.syncedAt)))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        PlatformWidgetButton(platform: .steam)
                        HStack(spacing: 8) {
                            Button {
                                Task { _ = await onSync(account, "") }
                            } label: {
                                Label(L10n.tr("立即同步"), systemImage: "arrow.clockwise")
                            }
                            .disabled(isRefreshing)
                            Menu {
                                Button(L10n.tr("更换账号或密钥")) { isEditing = true }
                            } label: {
                                Image(systemName: "ellipsis.circle")
                            }
                            if isRefreshing { ProgressView().controlSize(.small) }
                        }
                    }
                    if let syncError {
                        Label(syncError, systemImage: "exclamationmark.triangle")
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                    StatsRow(stats: [
                        .init(value: snapshot.library.player?.level.map { L10n.format("Lv.%lld", $0) } ?? "—", label: L10n.tr("等级")),
                        .init(value: snapshot.library.games.isEmpty || snapshot.library.games.contains(where: \.hasLifetimeMinutes)
                            ? DisplayFormat.totalHours(snapshot.library.totalMinutes) : "—",
                              label: L10n.tr(snapshot.library.games.contains(where: { !$0.hasLifetimeMinutes }) ? "已知游玩时间" : "总时长")),
                        .init(value: "\(snapshot.library.games.count)", label: L10n.tr("游戏数量")),
                    ])
                    SteamGameList(games: snapshot.library.games, steamID: snapshot.library.player?.steamID, key: savedKey ?? "")
                }
            } else {
                SettingsPanel(title: L10n.tr("连接你的账号")) {
                    HStack(spacing: 14) {
                        AccountPlatformMark(platform: .steam, size: 52)
                        VStack(alignment: .leading, spacing: 5) {
                            Text("Steam").font(.title.bold())
                            Text(L10n.tr("同步游戏库、近两周游玩时间和成就。")).foregroundStyle(.secondary)
                        }
                    }
                    Divider()
                    VStack(alignment: .leading, spacing: 7) {
                        HStack {
                            Text(L10n.tr("个人资料链接")).font(.headline)
                            Spacer()
                            if !DemoLibrary.enabled {
                                Link(L10n.tr("打开我的资料 ↗"), destination: URL(string: "https://steamcommunity.com/my/")!)
                            }
                        }
                        TextField("steamcommunity.com/id/…", text: $account)
                            .textFieldStyle(.roundedBorder).controlSize(.large)
                            .accessibilityLabel(L10n.tr("个人资料链接"))
                            .disabled(DemoLibrary.enabled || isRefreshing)
                        if !account.isEmpty, SteamProfile(account) == nil {
                            Label(L10n.tr("请输入 17 位 SteamID 或 steamcommunity.com 个人资料链接"), systemImage: "exclamationmark.triangle")
                                .foregroundStyle(.orange)
                        } else {
                            Text(L10n.tr("例如 steamcommunity.com/id/你的名称；也支持 17 位 SteamID。"))
                                .font(.callout).foregroundStyle(.secondary)
                        }
                    }
                    VStack(alignment: .leading, spacing: 7) {
                        HStack {
                            Text("Web API Key").font(.headline)
                            Spacer()
                            if !DemoLibrary.enabled {
                                Link(L10n.tr("获取 Web API Key"), destination: URL(string: "https://steamcommunity.com/dev/apikey")!)
                            }
                        }
                        SecureField(savedKey != nil ? L10n.tr("留空沿用已保存的密钥") : L10n.tr("粘贴从 Steam 官方页面取得的密钥"), text: $apiKey)
                            .textFieldStyle(.roundedBorder).controlSize(.large)
                            .disabled(DemoLibrary.enabled || isRefreshing)
                        Text(L10n.tr(DemoLibrary.enabled ? "演示使用虚构账号，无需输入任何凭据。" : "只用于向 Steam 请求你的游戏记录，保存在本机钥匙串。"))
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    if let syncError {
                        Label(syncError, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                    }
                    HStack {
                        if isRefreshing { ProgressView().controlSize(.small) }
                        Spacer()
                        if hasConnection {
                            Button(L10n.tr("取消")) {
                                account = savedAccount
                                apiKey = ""
                                isEditing = false
                            }
                            .disabled(isRefreshing)
                        }
                        Button(L10n.tr(isRefreshing ? "连接中…" : (DemoLibrary.enabled ? "导入示例账号" : "连接并同步"))) {
                            Task {
                                let profile = account.trimmingCharacters(in: .whitespacesAndNewlines)
                                if await onSync(profile, apiKey.trimmingCharacters(in: .whitespacesAndNewlines)) {
                                    savedAccount = profile
                                    savedKey = KeychainSecret.read("steam.apiKey")
                                    apiKey = ""
                                    isEditing = false
                                }
                            }
                        }
                        .buttonStyle(.borderedProminent).controlSize(.large).keyboardShortcut(.defaultAction)
                        .disabled(isRefreshing || !ready)
                    }
                }
                .onAppear {
                    if DemoLibrary.enabled {
                        account = "steamcommunity.com/id/aster"
                        apiKey = "demo-only"
                    }
                }
                if !DemoLibrary.enabled {
                    DisclosureGroup(L10n.tr("查看连接说明")) { connectionGuide }
                }
            }
        }
    }

    private var connectionGuide: some View {
        SettingsPanel(title: L10n.tr("首次连接 · 两步完成")) {
            HStack(alignment: .top, spacing: 12) {
                stepNumber("1")
                VStack(alignment: .leading, spacing: 5) {
                    Text(L10n.tr("复制个人资料地址")).font(.subheadline.weight(.semibold))
                    Text(L10n.tr("在 Steam 客户端打开自己的个人资料，复制页面地址。你也可以在浏览器打开 Steam 社区个人主页。"))
                        .font(.subheadline).foregroundStyle(.secondary)
                }
            }
            HStack(alignment: .top, spacing: 12) {
                stepNumber("2")
                VStack(alignment: .leading, spacing: 5) {
                    Text(L10n.tr("获取 Web API Key")).font(.subheadline.weight(.semibold))
                    Text(L10n.tr("Steam 客户端内没有密钥入口。请在浏览器登录 Steam 官方密钥页面，查看或申请密钥，再复制到下方。"))
                        .font(.subheadline).foregroundStyle(.secondary)
                    Link(L10n.tr("打开 Steam 官方密钥页面 ↗"), destination: URL(string: "https://steamcommunity.com/dev/apikey")!)
                        .font(.subheadline)
                }
            }
            Text(L10n.tr("这是当前测试版的接入方式。Web API Key 属于开发者凭据，正式版还需改进授权流程。请勿把密钥发给他人。"))
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private func stepNumber(_ value: String) -> some View {
        Text(value)
            .font(.caption.bold().monospacedDigit())
            .foregroundStyle(.white)
            .frame(width: 24, height: 24)
            .background(Color.blue, in: Circle())
    }
}

struct NintendoSettingsView: View {
    @Environment(\.locale) private var locale
    @State private var status: AccountMessage?
    private var isLoading: Bool { SyncCoordinator.shared.busy(.nintendo) }
    let snapshot: NintendoSnapshot?
    let onSynced: (NintendoSnapshot) async throws -> Void

    private var hasSavedSession: Bool { DemoLibrary.enabled || KeychainSecret.read("nintendo.sessionToken") != nil }
    private var accountName: String {
        snapshot?.accountName ?? "Nintendo Switch"
    }

    var body: some View {
        let _ = locale
        PageShell(title: "Nintendo Switch", showsHeading: false) {
            if let snapshot, hasSavedSession {
                VStack(alignment: .leading, spacing: 18) {
                    ConnectedAccountHeader(
                        platform: .nintendo, avatar: snapshot.avatarURL, name: accountName,
                        syncedAt: snapshot.syncedAt, loading: isLoading, status: status,
                        sync: { Task { await connect(useBrowser: false) } },
                        login: { Task { await connect(useBrowser: true) } }
                    )
                    StatsRow(stats: [
                        .init(value: snapshot.games.isEmpty || snapshot.games.contains(where: \.hasLifetimeMinutes)
                            ? DisplayFormat.totalHours(snapshot.totalMinutes) : "—",
                              label: L10n.tr(snapshot.games.contains(where: { !$0.hasLifetimeMinutes }) ? "已知游玩时间" : "总时长")),
                        .init(value: "\(snapshot.games.count)", label: L10n.tr("游戏数量")),
                    ])
                    NintendoGameList(games: snapshot.games)
                }
            } else {
                BrowserImport(platform: .nintendo, title: "Nintendo Switch",
                              detail: L10n.tr("同步游戏列表、累计时长和近 14 天的每日记录。"), login: L10n.tr("使用 Nintendo 账号登录"),
                              loading: isLoading, status: status,
                              retry: hasSavedSession && !DemoLibrary.enabled ? {
                                  Task { await connect(useBrowser: false) }
                              } : nil) {
                    Task { await connect(useBrowser: true) }
                }
            }
        }
    }

    @MainActor
    private func connect(useBrowser: Bool) async {
        let coordinator = SyncCoordinator.shared
        guard coordinator.beginAccountAction(.nintendo) else { return }
        defer { coordinator.endAccountAction(.nintendo) }
        status = nil
        #if HOURCADE_DEMO
        await SyncCoordinator.shared.simulateImport(.nintendo)
        #else
        guard useBrowser else {
            await coordinator.retrySync(.nintendo)
            return
        }
        status = await coordinator.completeBrowserLogin(.nintendo, fetch: {
            let login = try await NintendoWebLogin.shared.authorize()
            let result = try await NintendoAPI.load(savedSessionToken: nil, login: login)
            let next = NintendoSnapshot(games: result.games, syncedAt: .now,
                                        accountName: result.accountName, avatarURL: result.avatarURL)
            return (next, result.sessionToken)
        }, confirm: {
            confirmBrowserAccountChange(oldName: snapshot?.accountName, newName: $0.accountName)
        }, saveCredential: {
            try KeychainSecret.save($0, for: "nintendo.sessionToken")
        }, saveAccount: onSynced)
        #endif
    }
}

struct PSNSettingsView: View {
    @Environment(\.locale) private var locale
    @State private var status: AccountMessage?
    private var isLoading: Bool { SyncCoordinator.shared.busy(.playStation) }
    let snapshot: PSNSnapshot?
    let onSynced: (PSNLibrary) async throws -> Void

    private var hasSavedSession: Bool { DemoLibrary.enabled || KeychainSecret.read("psn.refreshToken") != nil }
    // The Online ID is discovered from the signed-in account, never typed by the user.
    private var accountName: String {
        snapshot?.library.onlineID ?? "PlayStation Network"
    }

    var body: some View {
        let _ = locale
        PageShell(title: "PlayStation", showsHeading: false) {
            if let snapshot, hasSavedSession {
                VStack(alignment: .leading, spacing: 18) {
                    ConnectedAccountHeader(
                        platform: .playStation, avatar: snapshot.library.avatarURL, name: accountName,
                        syncedAt: snapshot.syncedAt, loading: isLoading, status: status,
                        sync: { Task { await connect(useBrowser: false) } },
                        login: { Task { await connect(useBrowser: true) } }
                    )
                    StatsRow(stats: [
                        .init(value: snapshot.library.trophies?.level.map { L10n.format("Lv.%lld", $0) } ?? "—", label: L10n.tr("等级")),
                        .init(value: snapshot.library.games.isEmpty || snapshot.library.games.contains(where: \.hasPlaytime)
                            ? DisplayFormat.totalHours(snapshot.library.totalMinutes) : "—",
                              label: L10n.tr(snapshot.library.games.contains(where: { !$0.hasPlaytime }) ? "已知游玩时间" : "总时长")),
                        .init(value: "\(snapshot.library.games.count)", label: L10n.tr("游戏数量")),
                        .init(value: completionRate, label: L10n.tr("完成率")),
                    ])
                    if let counts = snapshot.library.trophies?.earned {
                        TrophyCountRow(counts: counts)
                    }
                    PSNGameList(games: snapshot.library.games)
                }
            } else {
                BrowserImport(platform: .playStation, title: "PlayStation",
                              detail: L10n.tr("同步最近游玩的游戏、已记录的时长和奖杯进度。"), login: L10n.tr("使用 PlayStation 账号登录"),
                              loading: isLoading, status: status,
                              retry: hasSavedSession && !DemoLibrary.enabled ? {
                                  Task { await connect(useBrowser: false) }
                              } : nil) {
                    Task { await connect(useBrowser: true) }
                }
            }
        }
    }

    private var completionRate: String {
        guard let trophies = snapshot?.library.trophies,
              let earned = trophies.earnedTotal, let defined = trophies.definedTotal, defined > 0
        else { return "—" }
        return L10n.format("%.1f%%", Double(earned) / Double(defined) * 100)
    }

    @MainActor
    private func connect(useBrowser: Bool) async {
        let coordinator = SyncCoordinator.shared
        guard coordinator.beginAccountAction(.playStation) else { return }
        defer { coordinator.endAccountAction(.playStation) }
        status = nil
        #if HOURCADE_DEMO
        await SyncCoordinator.shared.simulateImport(.playStation)
        #else
        guard useBrowser else {
            await coordinator.retrySync(.playStation)
            return
        }
        status = await coordinator.completeBrowserLogin(.playStation, fetch: {
            let code = try await PSNWebLogin.shared.authorize()
            let (result, refresh) = try await PSNAPI.load(savedRefreshToken: nil, accessCode: code)
            guard let refresh, !refresh.isEmpty else { throw PSNError.missingRefreshToken }
            return (result, refresh)
        }, confirm: {
            confirmBrowserAccountChange(oldName: snapshot?.library.onlineID, newName: $0.onlineID)
        }, saveCredential: {
            try KeychainSecret.save($0, for: "psn.refreshToken")
        }, saveAccount: onSynced)
        #endif
    }
}

private struct ConnectedAccountHeader: View {
    let platform: GamePlatform
    let avatar: URL?
    let name: String
    let syncedAt: Date
    let loading: Bool
    let status: AccountMessage?
    let sync: () -> Void
    let login: () -> Void

    var body: some View {
        let record = SyncCoordinator.shared.syncRecords[platform.rawValue]
        let needsLogin = record?.requiresLogin == true
        let warning = status?.text ?? (needsLogin ? L10n.tr("登录已失效") : record?.lastError)
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 13) {
                PlatformAvatarView(url: avatar, platform: platform)
                VStack(alignment: .leading, spacing: 4) {
                    Text(name).font(.headline).lineLimit(1)
                    Text(L10n.format("最近同步 %@", DisplayFormat.syncDate(syncedAt)))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if loading { ProgressView().controlSize(.small) }
                PlatformWidgetButton(platform: platform)
                if warning == nil { loginButton }
                Button(action: sync) {
                    Label(L10n.tr(warning != nil && !needsLogin ? "重试同步" : "立即同步"), systemImage: "arrow.clockwise")
                }
                .disabled(loading)
            }
            if let warning {
                HStack(spacing: 12) {
                    Label(warning, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                    if needsLogin {
                        loginButton.buttonStyle(.borderedProminent)
                    } else {
                        loginButton
                    }
                }
            }
        }
    }

    private var loginButton: some View {
        Button(L10n.tr("重新登录"), action: login)
            .fixedSize()
            .disabled(loading)
    }
}

private struct PlatformWidgetButton: View {
    @Environment(\.showPlatformWidget) private var showWidget
    let platform: GamePlatform

    var body: some View {
        Button { showWidget(platform) } label: {
            Label(L10n.tr("查看桌面组件"), systemImage: "rectangle.on.rectangle")
                .labelStyle(.iconOnly)
        }.help(L10n.format("查看%@组件", platform.title))
    }
}

private struct BrowserImport: View {
    let platform: GamePlatform
    let title: String
    let detail: String
    let login: String
    let loading: Bool
    let status: AccountMessage?
    let retry: (() -> Void)?
    let action: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 16) {
                AccountPlatformMark(platform: platform, size: 60)
                VStack(alignment: .leading, spacing: 6) {
                    Text(title).font(.title.bold())
                    Text(detail).foregroundStyle(.secondary)
                }
            }
            Divider()
            Label(L10n.tr(DemoLibrary.enabled ? "演示使用虚构账号，无需输入任何凭据。" : "登录窗口由系统打开，Hourcade 不接收你的密码。此连接仍在测试，服务变更可能导致失败。"),
                  systemImage: "lock.shield").foregroundStyle(.secondary)
            if let warning = status?.text ?? SyncCoordinator.shared.syncRecords[platform.rawValue]?.lastError {
                Label(warning, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
            }
            HStack {
                Spacer()
                if loading { ProgressView().controlSize(.small) }
                if let retry {
                    Button(L10n.tr("重试同步"), action: retry).disabled(loading)
                }
                Button(loading ? L10n.tr("连接中…") : (DemoLibrary.enabled ? L10n.tr("导入示例账号") : login), action: action)
                    .buttonStyle(.borderedProminent).controlSize(.large)
                    .keyboardShortcut(.defaultAction).disabled(loading)
            }
        }
        .padding(26)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 20))
        .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(.quaternary))
    }
}
