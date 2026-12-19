import Foundation

@main enum BubbleprintEnvelopeChecks {
    static func rejects(_ work: () throws -> Void) {
        do { try work(); fatalError("Expected malformed envelope to fail") }
        catch {}
    }

    static func main() throws {
        typealias Envelope = BubbleprintEnvelope
        let input = Data("{\"signature\":\"hola ✨\",\"version\":1}".utf8)
        let code = try Envelope.offline(input)
        let decoded = try Envelope.readOffline(code)
        precondition(code.utf8.count <= 1800 && decoded == input)
        let fixture = try Envelope.readOffline("bp1:y0jNyckHAA")
        precondition(fixture == Data("hello".utf8)) // RFC 1951 raw DEFLATE, no header or checksum
        let first = try Envelope.seal(input)
        let second = try Envelope.seal(input)
        precondition(first.ciphertext != second.ciphertext && first.key != second.key)
        let id = String(repeating: "A", count: 22)
        let url = try first.link(id: id)
        let parsed = try Envelope.parse(url.absoluteString)
        let unsealed = try Envelope.open(first.ciphertext, key: parsed.key)
        precondition(parsed.id == id && unsealed == input)
        let appURL = "nextbubble://p/\(id)#\(first.key)"
        let parsedApp = try Envelope.parse(appURL)
        precondition(parsedApp.id == id && parsedApp.key == first.key)
        rejects { _ = try Envelope.open(first.ciphertext, key: second.key) }
        rejects { _ = try Envelope.open("Q" + first.ciphertext, key: first.key) }
        rejects { _ = try Envelope.parse(url.absoluteString + "&next=evil") }
        rejects { _ = try Envelope.parse(url.absoluteString.replacingOccurrences(of: "nextbubble", with: "othertest")) }
        rejects { _ = try Envelope.parse(url.absoluteString.replacingOccurrences(of: "#", with: "?")) }
        rejects { _ = try Envelope.readOffline(code + "==") }
        rejects { _ = try Envelope.readOffline("bp1:" + String(repeating: "a", count: 2000)) }
        rejects { _ = try Envelope.readOffline("bp1:y0jNyckH") }
        rejects { _ = try Envelope.offline(Data(count: Envelope.maxPlain + 1)) }
        let account = UUID(), password = BubbleprintRecovery.newCode()
        let file = try BubbleprintRecovery.sign(input, code: password, account: account)
        precondition(BubbleprintRecovery.split(file).document == input)
        precondition(BubbleprintRecovery.verifies(file, code: password, account: account))
        precondition(!BubbleprintRecovery.verifies(file, code: password, account: UUID()))
        precondition(!BubbleprintRecovery.verifies(file, code: BubbleprintRecovery.newCode(), account: account))
        precondition(!BubbleprintRecovery.verifies(input, code: password, account: account))
        precondition(!BubbleprintRecovery.verifies(file + Data([32]), code: password, account: account))
        print("Bubbleprint sealed-link, tamper, malformed URL, raw DEFLATE and offline QR checks passed")
    }
}
