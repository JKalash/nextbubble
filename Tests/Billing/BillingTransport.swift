#if !targetEnvironment(simulator)
#error("Test host only")
#endif
import Foundation

/// Xcode unit tests issue serial fake replies. Never forward a request.
final class BillingTransport: URLProtocol {
    static private(set) var count = 0
    private static var fixture: ((URLRequest) -> (Int,Data))?

    static func prepare(_ user: LiveSession, status: Int = 200, paid: Bool = false,
                        beforeResponse: @escaping () -> Void = {}) {
        count = 0
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .custom { value, encoder in
            var field = encoder.singleValueContainer()
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime,.withFractionalSeconds]
            try field.encode(formatter.string(from:value))
        }
        var body = try! JSONSerialization.jsonObject(with:encoder.encode(user.account)) as! [String:Any]
        body["paid"] = paid
        let payload = status == 200 ? body : ["error":status == 422 ? "verify_purchase" : "temporarily_unavailable"]
        let data = try! JSONSerialization.data(withJSONObject:payload)
        fixture = { request in
            precondition(request.value(forHTTPHeaderField:"Authorization") == "Bearer " + user.token)
            beforeResponse()
            count += 1
            return (status,data)
        }
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        guard let url = request.url, url.absoluteString == "https://billing.invalid/v1/subscription",
              request.httpMethod == "POST", let reply = Self.fixture else {
            fatalError("Unexpected network request")
        }
        let (status,data) = reply(request)
        let response = HTTPURLResponse(url:url,statusCode:status,httpVersion:nil,headerFields:nil)!
        client?.urlProtocol(self,didReceive:response,cacheStoragePolicy:.notAllowed)
        client?.urlProtocol(self,didLoad:data)
        client?.urlProtocolDidFinishLoading(self)
    }
}
