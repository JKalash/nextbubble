#if !targetEnvironment(simulator)
#error("Test account fixtures belong only in the isolated simulator host")
#endif
import AuthenticationServices
import SwiftUI

// The test application uses these local types in place of the system Apple sheet.
// Exercise the same button callbacks and nonce handling without touching an Apple ID.
struct ASAuthorizationAppleIDCredential {
    let authorizationCode: Data?
    var fullName: PersonNameComponents? = nil
}
struct ASAuthorization {
    let credential: Any
}
struct SignInWithAppleButton: View {
    enum Label { case `continue`, signIn }
    private let start: (ASAuthorizationAppleIDRequest) -> Void
    private let complete: (Result<ASAuthorization, Error>) -> Void

    init(_ label: Label, onRequest: @escaping (ASAuthorizationAppleIDRequest) -> Void,
         onCompletion: @escaping (Result<ASAuthorization, Error>) -> Void) {
        start = onRequest
        complete = onCompletion
    }

    var body: some View {
        Button("Simulate sign-in") {
            let request = ASAuthorizationAppleIDProvider().createRequest()
            start(request)
            guard request.nonce == AccountFixture.challenge else { return }
            let credential = ASAuthorizationAppleIDCredential(authorizationCode: Data("test-code".utf8))
            complete(.success(ASAuthorization(credential: credential)))
        }
    }
}
