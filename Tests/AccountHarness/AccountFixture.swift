#if !targetEnvironment(simulator)
#error("Test account fixtures belong only in the isolated simulator host")
#endif
import Foundation

// Each test chooses a distinct host. Its fake session can survive a relaunch in
// that test while other tests see no account. Never contact an external service.
final class AccountFixture: URLProtocol {
    static let challenge = "test-challenge"
    static let host = ProcessInfo.processInfo.environment["ACCOUNT_FIXTURE_HOST"] ?? ""
    private static let token = "test-token"
    private static var reads = 0

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        guard let url = request.url, url.host == Self.host, Self.host.hasSuffix(".invalid") else {
            fatalError("The account harness only accepts isolated fixtures")
        }
        let authorized = request.value(forHTTPHeaderField: "Authorization") == "Bearer " + Self.token
        func send(_ body: [String:Any], status: Int = 200) {
            let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil,
                                           headerFields: ["Content-Type":"application/json"])!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: try! JSONSerialization.data(withJSONObject: body))
            client?.urlProtocolDidFinishLoading(self)
        }
        switch (request.httpMethod, url.path) {
        case ("POST", "/v1/challenge"):
            send(["nonce": Self.challenge])
        case ("POST", "/v1/sign-in"):
            Self.reads = 0
            send(["token": Self.token, "account": Self.account(3)])
        case ("GET", "/v1/account") where authorized:
            Self.reads += 1
            if Self.host.hasPrefix("revoke-") && Self.reads > 1 {
                send(["error":"sign_in"], status:401)
            } else {
                let resumed = Self.host.hasPrefix("low-") && LiveSession.current()?.consent == true
                send(Self.account(resumed || Self.reads > 1 ? 1 : 3))
            }
        case ("POST", "/v1/logout") where authorized && Self.host.hasPrefix("low-"):
            send(["ok":true])
        case ("DELETE", "/v1/account") where authorized && Self.host.hasPrefix("free-"):
            send(["ok":true])
        default:
            fatalError("Unexpected account request")
        }
    }

    private static func account(_ left: Int) -> [String:Any] {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime,.withFractionalSeconds]
        return [
            // Even a misconfigured endpoint cannot activate StoreKit in a free build.
            "accountID":"01234567-1234-4567-89ab-cdef12345678", "paid":false, "productID":"unexpected.test.plus",
            "cap":["reply":10, "guidance":2, "translation":40],
            "remaining":["reply":left, "guidance":1, "translation":20],
            "plus":["reply":100, "guidance":10, "translation":300],
            "expires":formatter.string(from: Date().addingTimeInterval(3600)),
            "reset":formatter.string(from: Date().addingTimeInterval(900))
        ]
    }
}
