import AuthenticationServices
import Foundation

/// 两个平台共用一个稳定的持久化值；未知值与升级前的缺省值均回退到系统模式。
enum BrowserAuthorizationPreference {
    static let key = "browserAuthorizationMode"

    enum Mode: String {
        case system
        case privateSession

        var prefersEphemeralSession: Bool { self == .privateSession }
    }

    static func read(from defaults: UserDefaults) -> Mode {
        Mode(rawValue: defaults.string(forKey: key) ?? "") ?? .system
    }

    /// 名称不同只提示可能换号；名称不可用时不得借用旧资料填充新快照。
    static func shouldConfirmAccountChange(oldName: String?, newName: String?) -> Bool {
        guard let old = oldName?.trimmingCharacters(in: .whitespacesAndNewlines), !old.isEmpty,
              let new = newName?.trimmingCharacters(in: .whitespacesAndNewlines), !new.isEmpty
        else { return false }
        return old != new
    }
}

/// 注入会话工厂使授权生命周期能够在不打开真实账号或浏览器的情况下验证。
@MainActor
protocol BrowserAuthenticationSession: AnyObject {
    var prefersEphemeralWebBrowserSession: Bool { get set }
    func start() -> Bool
    func cancel()
}

extension ASWebAuthenticationSession: BrowserAuthenticationSession {}

typealias BrowserAuthenticationSessionFactory = @MainActor (
    _ url: URL,
    _ callbackScheme: String,
    _ presentationProvider: any ASWebAuthenticationPresentationContextProviding,
    _ completion: @escaping @Sendable (URL?, Error?) -> Void
) -> any BrowserAuthenticationSession

@MainActor
func makeBrowserAuthenticationSession(
    url: URL,
    callbackScheme: String,
    presentationProvider: any ASWebAuthenticationPresentationContextProviding,
    completion: @escaping @Sendable (URL?, Error?) -> Void
) -> any BrowserAuthenticationSession {
    let session = ASWebAuthenticationSession(url: url, callbackURLScheme: callbackScheme, completionHandler: completion)
    session.presentationContextProvider = presentationProvider
    return session
}
