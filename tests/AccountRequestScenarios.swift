import Foundation

@main
enum AccountRequestScenarios {
    static func main() {
        func rejected(_ stage: AccountRequestFailure.Stage, _ code: String, status: Int = 400) -> Bool {
            let data = Data(#"{"error":"\#(code)"}"#.utf8)
            return AccountRequestFailure(stage: stage, status: status, data: data).rejectedCredential
        }

        for stage in [AccountRequestFailure.Stage.nintendoToken, .psnToken] {
            precondition(rejected(stage, "invalid_grant"))
            precondition(rejected(stage, "invalid_token"))
            precondition(!rejected(stage, "invalid_request"))
            precondition(!rejected(stage, "invalid_client"))
            precondition(!rejected(stage, "unknown"))
            precondition(!rejected(stage, "invalid_grant", status: 429))
            precondition(!rejected(stage, "invalid_grant", status: 503))
            precondition(!rejected(stage, "invalid_grant", status: 403))
            precondition(!rejected(stage, "invalid_grant", status: 0))
            precondition(!AccountRequestFailure(stage: stage, status: 400, data: Data()).rejectedCredential)
        }
        precondition(rejected(.nintendoToken, "invalid_session_token"))
        precondition(!rejected(.psnToken, "invalid_session_token"))
        for stage in [AccountRequestFailure.Stage.nintendoLogin, .nintendoProfile, .nintendoHistory, .psnData] {
            precondition(!rejected(stage, "invalid_grant"))
        }
        print("账号授权错误分类检查通过")
    }
}
