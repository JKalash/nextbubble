#if NEXTBUBBLE_HOSTED
import SwiftUI
import CoreImage.CIFilterBuiltins
import Vision
import PhotosUI

enum BubbleprintLinks {
    struct Link: Decodable, Identifiable {
        let id: String
        let expires: Date
    }
    private struct ListResponse: Decodable { let links: [Link] }
    private struct Payload: Decodable { let ciphertext: String }
    private struct Receipt: Decodable { let ok: Bool }
    private static let revocationKey = "pending-bubbleprint-revoke"

    private static func token(_ owner: Vault.CaptureContext) throws -> String {
        try owner.withCurrent {
            guard let active = LiveSession.current(), active.pendingDeletion != true else { throw TranslateIssue(LiveService.signIn) }
            return active.token
        }
    }

    static func create(_ data: Data, days: Int, owner: Vault.CaptureContext) async throws -> (Link, URL) {
        try await retryRevocation(owner)
        let envelope = try BubbleprintEnvelope.seal(data)
        let resource: Link = try await LiveService.call("bubbleprints", data: ["ciphertext": envelope.ciphertext, "days": days],
                                                       token: token(owner))
        return try owner.withCurrent { (resource, try envelope.link(id: resource.id)) }
    }

    static func list(_ owner: Vault.CaptureContext) async throws -> [Link] {
        try await retryRevocation(owner)
        let response: ListResponse = try await LiveService.call("bubbleprints", method: "GET", token: token(owner))
        return try owner.withCurrent { response.links.filter { BubbleprintEnvelope.validID($0.id) } }
    }

    /// The decryption key never enters a URLRequest. Never follow a QR's host.
    static func read(_ raw: String) async throws -> VoicePortrait {
        let code = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if code.hasPrefix("bp1:") {
            return try VoicePortrait.importData(BubbleprintEnvelope.readOffline(code))
        }
        let link = try BubbleprintEnvelope.parse(code)
        let response: Payload = try await LiveService.call("bubbleprints/" + link.id, method: "GET")
        let data = try BubbleprintEnvelope.open(response.ciphertext, key: link.key)
        return try VoicePortrait.importData(data)
    }

    static func revoke(_ id: String?, owner: Vault.CaptureContext) async throws {
        if let id, !BubbleprintEnvelope.validID(id) { throw BubbleprintEnvelope.Failure.invalid }
        let path = "bubbleprints" + (id.map { "/" + $0 } ?? "")
        let receipt: Receipt = try await LiveService.call(path, method: "DELETE", token: token(owner))
        guard receipt.ok else { throw BubbleprintEnvelope.Failure.invalid }
        if id == nil { try owner.withCurrent { try Vault.save(false, account: revocationKey) } }
    }

    static func requestRevocation(_ owner: Vault.CaptureContext) throws {
        guard owner.hasLogin else { return }
        try owner.withCurrent { try Vault.save(true, account: revocationKey) }
    }

    static func retryRevocation(_ owner: Vault.CaptureContext) async throws {
        guard owner.hasLogin, try owner.withCurrent({ try Vault.load(Bool.self, account: revocationKey) }) == true else { return }
        try await revoke(nil, owner: owner)
    }

    static func compact(_ portrait: VoicePortrait) throws -> String {
        for limit in stride(from: min(10, portrait.moves.count), through: 1, by: -1) {
            do { return try BubbleprintEnvelope.offline(portrait.compactData(limit: limit)) }
            catch BubbleprintEnvelope.Failure.tooLarge { continue }
        }
        throw BubbleprintEnvelope.Failure.tooLarge
    }

    static func qr(_ value: String) -> UIImage? {
        let generator = CIFilter.qrCodeGenerator()
        generator.message = Data(value.utf8)
        generator.correctionLevel = "M"
        guard let raw = generator.outputImage else { return nil }
        let square = raw.extent.insetBy(dx: -4, dy: -4)
        let padded = raw.composited(over: CIImage(color: .white).cropped(to: square))
        let scaled = padded.transformed(by: CGAffineTransform(scaleX: 8, y: 8))
        guard let image = CIContext().createCGImage(scaled, from: scaled.extent) else { return nil }
        return UIImage(cgImage: image)
    }

    static func scan(_ data: Data) async throws -> String {
        try decodeImage(data)
    }

    static func decodeImage(_ data: Data) throws -> String {
        let request = VNDetectBarcodesRequest()
        request.symbologies = [.qr]
        let messages: [String?]
        do {
            try VNImageRequestHandler(data: data).perform([request])
            messages = (request.results ?? []).map(\.payloadStringValue)
        } catch {
            // Vision can fail to initialize even for a valid QR image.
            // Core Image has a separate CPU reader. Apply the same one-code rule.
            guard let image = CIImage(data:data),
                  let detector = CIDetector(ofType:CIDetectorTypeQRCode,
                      context:CIContext(options:[.useSoftwareRenderer:true]),
                      options:[CIDetectorAccuracy:CIDetectorAccuracyHigh]) else { throw error }
            messages = detector.features(in:image).map { ($0 as? CIQRCodeFeature)?.messageString }
        }
        guard messages.count == 1, let raw = messages[0],
              raw.utf8.count <= BubbleprintEnvelope.maxCode else { throw BubbleprintEnvelope.Failure.invalid }
        return raw
    }
}

struct BubbleprintReader: View {
    let open: (VoicePortrait) -> Void
    @State private var code = ""
    @State private var image: PhotosPickerItem?
    @State private var loading = false
    @State private var failed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            PhotosPicker(selection: $image, matching: .images) {
                Label("Choose a QR image", systemImage: "qrcode.viewfinder")
                    .font(Quiet.action).foregroundStyle(Quiet.deep).frame(minHeight: 44)
            }.disabled(loading)
            HStack {
                TextField("Paste a link or code", text: $code)
                    .autocorrectionDisabled().textInputAutocapitalization(.never).privacySensitive()
                    .padding(12).background(Quiet.card, in: RoundedRectangle(cornerRadius: 16))
                if loading { ProgressView() }
                else {
                    Button("Open") {
                        let pasted = code
                        Task { await read(pasted) }
                    }.font(Quiet.action).foregroundStyle(Quiet.deep).frame(minHeight: 44).disabled(code.isEmpty)
                }
            }
            if failed { Text("Couldn’t open this Bubbleprint.").font(Quiet.caption).foregroundStyle(Quiet.danger) }
        }
        .task(id: image) {
            guard let image else { return }
            loading = true
            defer { loading = false; self.image = nil }
            do {
                guard let data = try await image.loadTransferable(type: Data.self) else { throw BubbleprintEnvelope.Failure.invalid }
                let raw = try await BubbleprintLinks.scan(data)
                try Task.checkCancellation()
                // A network request must follow an explicit Open, even for an image.
                if raw.hasPrefix("bp1:") { await read(raw) }
                else {
                    _ = try BubbleprintEnvelope.parse(raw)
                    code = raw
                    failed = false
                }
            } catch { failed = true }
        }
    }

    private func read(_ raw: String) async {
        loading = true
        defer { loading = false }
        do {
            let item = try await BubbleprintLinks.read(raw)
            try Task.checkCancellation()
            code = ""
            failed = false
            open(item)
        } catch { failed = true }
    }
}

struct BubbleprintQR: View {
    let code: String
    var body: some View {
        if let qr = BubbleprintLinks.qr(code) {
            let image = Image(uiImage: qr)
            image.interpolation(.none).resizable().scaledToFit()
                .frame(maxWidth: 350).frame(maxWidth: .infinity).accessibilityHidden(true)
            ShareLink(item: image, preview: SharePreview("My Bubbleprint", image: image)) {
                Label("Share QR", systemImage: "qrcode").font(Quiet.action)
                    .foregroundStyle(Quiet.deep).frame(maxWidth: .infinity, minHeight: 44)
            }
        } else { Text("This Bubbleprint is too large. Try sharing a file.").font(Quiet.caption) }
    }
}

struct BubbleprintPublisher: View {
    let portrait: VoicePortrait
    let owner: Vault.CaptureContext
    @State private var days = 7
    @State private var pending = false
    @State private var shared: (BubbleprintLinks.Link, URL)?
    @State private var errorText: String?

    var body: some View {
        DisclosureGroup("Offline QR") {
            Text("Scan from a saved image in NextBubble. Anyone with this code can keep a copy.")
                .font(Quiet.caption).foregroundStyle(Quiet.muted).padding(.vertical, 12)
            if let compact = try? BubbleprintLinks.compact(portrait) { BubbleprintQR(code: compact) }
            else { Text("This Bubbleprint is too large. Try sharing a file.").font(Quiet.caption) }
        }.font(Quiet.action)
        if owner.hasLogin {
            Divider()
            DisclosureGroup("Encrypted link") {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Anyone with the link can read this copy. Revoking stops new downloads.")
                        .font(Quiet.caption).foregroundStyle(Quiet.muted)
                    if let (record, url) = shared {
                        Text(record.expires, format: .dateTime.day().month().hour().minute()).font(Quiet.label)
                        BubbleprintQR(code: url.absoluteString)
                        ShareLink(item: url.absoluteString) {
                            Label("Share link", systemImage: "link").companionCapsule()
                        }
                        Button("Revoke", role: .destructive) {
                            Task {
                                pending = true
                                defer { pending = false }
                                do {
                                    try await BubbleprintLinks.revoke(record.id, owner: owner)
                                    errorText = nil
                                    shared = nil
                                } catch { errorText = error.localizedDescription }
                            }
                        }.frame(minHeight: 44)
                    } else {
                        Stepper(value: $days, in: 1...30) {
                            HStack { Text("Days"); Text(days, format: .number) }
                        }
                        Button {
                            Task {
                                pending = true
                                defer { pending = false }
                                do {
                                    let data = try portrait.exportData(including: [])
                                    shared = try await BubbleprintLinks.create(data, days: days, owner: owner)
                                    errorText = nil
                                } catch BubbleprintEnvelope.Failure.tooLarge {
                                    errorText = String(localized: "This Bubbleprint is too large. Try sharing a file.")
                                } catch { errorText = error.localizedDescription }
                            }
                        } label: { Text("Create link").companionCapsule() }
                    }
                    if pending { ProgressView() }
                    if let errorText { Text(errorText).font(Quiet.caption).foregroundStyle(Quiet.danger) }
                }.disabled(pending).padding(.vertical, 12)
            }.font(Quiet.action)
        }
    }
}

struct BubbleprintLinkList: View {
    let owner: Vault.CaptureContext
    @State private var links: [BubbleprintLinks.Link]?
    @State private var expanded = false
    @State private var busy = false
    @State private var message: String?

    var body: some View {
        DisclosureGroup("Manage shared links", isExpanded: $expanded) {
            VStack(alignment: .leading, spacing: 8) {
                if let links {
                    if links.isEmpty { Text("No active links").font(Quiet.text) }
                    ForEach(links) { link in
                        HStack {
                            VStack(alignment: .leading) {
                                Text(verbatim: String(link.id.prefix(8))).font(Quiet.label)
                                Text(link.expires, format: .dateTime.day().month().hour().minute()).font(Quiet.caption)
                            }
                            Spacer()
                            Button("Revoke", role: .destructive) { Task { await update(revoke: link.id) } }
                                .foregroundStyle(Quiet.danger).frame(minHeight: 44)
                        }
                    }
                    if links.count > 1 {
                        Button("Revoke all", role: .destructive) { Task { await update(all: true) } }
                            .foregroundStyle(Quiet.danger).frame(minHeight: 44)
                    }
                }
                if busy { ProgressView() }
                if let message { Text(message).font(Quiet.caption).foregroundStyle(Quiet.danger) }
            }.disabled(busy).padding(.vertical, 10)
        }.font(Quiet.action).tint(Quiet.teal)
            .task(id: expanded) { if expanded { await update() } }
    }

    private func update(revoke id: String? = nil, all: Bool = false) async {
        busy = true
        defer { busy = false }
        do {
            if all || id != nil { try await BubbleprintLinks.revoke(id, owner: owner) }
            links = try await BubbleprintLinks.list(owner)
            message = nil
        } catch is CancellationError {} catch { message = error.localizedDescription }
    }
}
#endif
