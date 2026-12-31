import Foundation
import OSLog

/// 仅识别约定的错误码。响应正文、URL、账号和凭据均不进入日志。
struct AccountRequestFailure {
    enum Stage: String {
        case nintendoLogin, nintendoToken, nintendoProfile, nintendoHistory
        case psnToken, psnData
    }

    private enum Reason: String, Decodable {
        case invalidGrant = "invalid_grant"
        case invalidToken = "invalid_token"
        case invalidSessionToken = "invalid_session_token"
        case invalidRequest = "invalid_request"
        case invalidClient = "invalid_client"
        case unsupportedGrant = "unsupported_grant_type"
    }

    private struct Response: Decodable {
        let error: Reason
    }

    private static let logger = Logger(subsystem: "dev.acerola.Hourcade", category: "AccountSync")
    private let stage: Stage
    private let status: Int
    private let reason: Reason?

    init(stage: Stage, status: Int, data: Data) {
        self.stage = stage
        self.status = status
        reason = try? JSONDecoder().decode(Response.self, from: data).error
    }

    var rejectedCredential: Bool {
        guard stage == .nintendoToken || stage == .psnToken, status == 400 else { return false }
        return reason == .invalidGrant || reason == .invalidToken
            || (stage == .nintendoToken && reason == .invalidSessionToken)
    }

    func log() {
        let code = reason?.rawValue ?? "other"
        Self.logger.error("\(stage.rawValue, privacy: .public) HTTP \(status, privacy: .public) \(code, privacy: .public)")
    }
}
