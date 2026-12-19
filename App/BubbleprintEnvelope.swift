import Foundation
import CryptoKit
import Compression

/// No session, network or clipboard access. The symmetric key is held only in
/// the URL fragment. COMPRESSION_ZLIB uses raw RFC 1951 DEFLATE on Apple OSes.
enum BubbleprintEnvelope {
    static let maxPlain = 8 * 1024 * 1024
    static let maxSealed = 256 * 1024
    static let maxCode = 1_800
    enum Failure: Error { case invalid, tooLarge }
    struct Encrypted {
        let ciphertext: String
        let key: String

        func link(id: String) throws -> URL {
            guard validID(id), let url = URL(string: "https://nextbubble.app/p/\(id)#\(key)") else { throw Failure.invalid }
            return url
        }
    }

    private static func encode(_ bytes: Data) -> String {
        bytes.base64EncodedString().replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }

    private static func decode(_ encoded: String, limit: Int) throws -> Data {
        guard !encoded.isEmpty, encoded.utf8.count <= (limit + 2) / 3 * 4 else { throw Failure.invalid }
        let base64 = encoded.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        let padded = base64 + String(repeating: "=", count: (4 - base64.utf8.count % 4) % 4)
        guard let data = Data(base64Encoded: padded), data.count <= limit, encode(data) == encoded else {
            throw Failure.invalid
        }
        return data
    }

    private static func deflate(_ data: Data, limit: Int) throws -> Data {
        guard !data.isEmpty, data.count <= maxPlain else { throw Failure.tooLarge }
        var result = Data(count: limit)
        let count = data.withUnsafeBytes { source in
            result.withUnsafeMutableBytes { destination in
                compression_encode_buffer(destination.bindMemory(to: UInt8.self).baseAddress!, limit,
                    source.bindMemory(to: UInt8.self).baseAddress!, data.count, nil, COMPRESSION_ZLIB)
            }
        }
        guard count > 0 else { throw Failure.tooLarge }
        return result.prefix(count)
    }

    private static func inflate(_ data: Data) throws -> Data {
        guard !data.isEmpty else { throw Failure.invalid }
        return try data.withUnsafeBytes { source in
            var result = Data(count: maxPlain + 1)
            let count = try result.withUnsafeMutableBytes { destination -> Int in
                var stream = compression_stream(dst_ptr: destination.bindMemory(to: UInt8.self).baseAddress!,
                    dst_size: 0, src_ptr: source.bindMemory(to: UInt8.self).baseAddress!, src_size: 0, state: nil)
                guard compression_stream_init(&stream, COMPRESSION_STREAM_DECODE, COMPRESSION_ZLIB) == COMPRESSION_STATUS_OK else {
                    throw Failure.invalid
                }
                defer { compression_stream_destroy(&stream) }
                stream.src_ptr = source.bindMemory(to: UInt8.self).baseAddress!
                stream.src_size = data.count
                stream.dst_ptr = destination.bindMemory(to: UInt8.self).baseAddress!
                stream.dst_size = destination.count
                guard compression_stream_process(&stream, Int32(COMPRESSION_STREAM_FINALIZE.rawValue)) == COMPRESSION_STATUS_END,
                      stream.src_size == 0, stream.dst_size > 0 else { throw Failure.invalid }
                return destination.count - stream.dst_size
            }
            return result.prefix(count)
        }
    }

    static func seal(_ data: Data) throws -> Encrypted {
        let key = SymmetricKey(size: .bits256)
        let box = try AES.GCM.seal(deflate(data, limit: maxSealed - 28), using: key)
        guard let combined = box.combined else { throw Failure.invalid }
        return Encrypted(ciphertext: encode(combined), key: key.withUnsafeBytes { encode(Data($0)) })
    }

    static func validID(_ id: String) -> Bool {
        id.utf8.count == 22 && id.utf8.allSatisfy {
            (65...90).contains($0) || (97...122).contains($0) || (48...57).contains($0) || $0 == 45 || $0 == 95
        }
    }

    static func parse(_ raw: String) throws -> (id: String, key: String) {
        let prefixes = ["https://nextbubble.app/p/", "nextbubble://p/"]
        guard let prefix = prefixes.first(where: { raw.hasPrefix($0) }),
              raw.utf8.count == prefix.utf8.count + 22 + 1 + 43 else { throw Failure.invalid }
        let parts = raw.dropFirst(prefix.count).split(separator: "#")
        guard parts.count == 2, validID(String(parts[0])), try decode(String(parts[1]), limit: 32).count == 32 else {
            throw Failure.invalid
        }
        return (String(parts[0]), String(parts[1]))
    }

    static func open(_ ciphertext: String, key: String) throws -> Data {
        let bytes = try decode(key, limit: 32)
        guard bytes.count == 32 else { throw Failure.invalid }
        let box = try AES.GCM.SealedBox(combined: decode(ciphertext, limit: maxSealed))
        return try inflate(AES.GCM.open(box, using: SymmetricKey(data: bytes)))
    }

    static func offline(_ data: Data) throws -> String {
        let code = try "bp1:" + encode(deflate(data, limit: maxCode))
        guard code.utf8.count <= maxCode else { throw Failure.tooLarge }
        return code
    }

    static func readOffline(_ code: String) throws -> Data {
        guard code.hasPrefix("bp1:"), code.utf8.count <= maxCode else { throw Failure.invalid }
        return try inflate(decode(String(code.dropFirst(4)), limit: maxCode))
    }
}

/// A private backup remains readable by other apps. Only the creating account
/// can restore it, with a second secret that never accompanies the file.
enum BubbleprintRecovery {
    static func newCode() -> String {
        SymmetricKey(size: .bits128).withUnsafeBytes { bytes in
            bytes.map { String(format: "%02x", $0) }.joined()
        }
    }

    private static let field = "nextbubbleRestoreProof"

    private static func key(_ code: String, _ account: UUID) throws -> SymmetricKey {
        guard code.utf8.count == 32, code.allSatisfy(\.isHexDigit) else { throw BubbleprintEnvelope.Failure.invalid }
        let material = Data(("bubbleprint-restore-v1:" + account.uuidString + ":" + code.lowercased()).utf8)
        return SymmetricKey(data: SHA256.hash(data: material))
    }

    /// Keep the signed bytes exactly as encoded, including extension fields.
    static func sign(_ document: Data, code: String, account: UUID) throws -> Data {
        guard document.first == 123, document.last == 125,
              let object = try JSONSerialization.jsonObject(with: document) as? [String:Any],
              object[field] == nil else { throw BubbleprintEnvelope.Failure.invalid }
        let digest = HMAC<SHA256>.authenticationCode(for: document, using: try key(code, account))
        let prefix = Data(("{\"" + field + "\":\"" + Data(digest).base64EncodedString() + "\",").utf8)
        let result = prefix + document.dropFirst()
        guard result.count <= BubbleprintEnvelope.maxPlain else { throw BubbleprintEnvelope.Failure.tooLarge }
        return result
    }

    static func split(_ file: Data) -> (document: Data, proof: Data?) {
        let header = Data(("{\"" + field + "\":\"").utf8)
        let tail = file.dropFirst(header.count)
        guard file.starts(with: header), tail.count > 46, tail.dropFirst(44).starts(with: [34,44]),
              let tag = Data(base64Encoded: Data(tail.prefix(44))), tag.count == 32 else { return (file, nil) }
        return (Data([123]) + tail.dropFirst(46), tag)
    }

    static func verifies(_ file: Data, code: String, account: UUID) -> Bool {
        let (document, proof) = split(file)
        guard let proof, let secret = try? key(code.trimmingCharacters(in: .whitespacesAndNewlines), account) else { return false }
        return HMAC<SHA256>.isValidAuthenticationCode(proof, authenticating: document, using: secret)
    }
}
