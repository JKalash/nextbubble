import SwiftUI

enum SetupMode {
    case full, copies, manual
    var automatic: Bool { self != .manual }

    @MainActor init(_ detection: SetupDetection) {
        if detection.canOfferAll { self = .full }
        else { self = detection.automatic == false ? .manual : .copies }
    }
}

struct SetupChoice {
    let owner: Vault.CaptureContext
    let mode: SetupMode
}

/// A proposal has no effect until the person presses a named permission button.
/// A new profile can add capabilities. Existing learning and device settings
/// are never reset by revisiting the tour.
struct SetupPermissions {
    var copies = false
    var screenshots = false
    var selections = false
    var typing = false
    var edits = false
    var counts = false
    var crashes = false
    var usage = false

    @MainActor static var offerCrashes: Bool {
        CrashDiagnostics.configured && UserDefaults.standard.object(forKey: CrashDiagnostics.consentKey) == nil
    }
    @MainActor static var offerUsage: Bool {
        UsageAnalytics.shared.configured && UserDefaults.standard.object(forKey: UsageAnalytics.consentKey) == nil
    }

    @MainActor static var all: Self {
        Self(copies:true, screenshots:true, selections:true, typing:true, edits:true,
             counts:true, crashes:offerCrashes, usage:offerUsage)
    }

    @MainActor func apply(to owner: Vault.CaptureContext) throws {
        try owner.withCurrent {
            // A stale sheet cannot change previously chosen automatic sources.
            let previous = try Vault.load()
            guard previous.automaticReplies == nil, previous.automaticSelections == nil,
                  previous.automaticScreenshotsSince == nil else {
                throw TranslateIssue("Your choices changed. Review them under What it does.")
            }
            if typing { try TypingStyle.update(owner: owner) { if !$0.enabled { $0.setEnabled(true) } } }
            if edits { try EditMemory.update(owner: owner) { if !$0.enabled { $0.setEnabled(true) } } }
            if counts { try LocalMetrics.setEnabled(true) }
            _ = try owner.updateSuggestions {
                $0.setAutomaticReplies(copies, pasteboardVersion: UIPasteboard.general.changeCount)
                $0.automaticScreenshotsSince = copies && screenshots ? Date() : nil
                $0.automaticSelections = selections
            }
        }
    }

    @MainActor func finishDiagnostics() {
        if Self.offerCrashes {
            UserDefaults.standard.set(crashes, forKey: CrashDiagnostics.consentKey)
            CrashDiagnostics.update()
        }
        if Self.offerUsage { UsageAnalytics.shared.setEnabled(usage) }
    }
}

struct SetupPermissionChoice: View {
    let save: (SetupPermissions) -> Void
    @State private var choices = SetupPermissions()
    @State private var customizing = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Automatic help & learning").font(Quiet.headline)
            #if NEXTBUBBLE_HOSTED
            Text("While open, the keyboard can automatically send new copies, foreign-language selections, paused drafts for translation and text from clear screenshots you share for replies through our service to OpenAI.")
            #else
            Text("While open, the keyboard can automatically send new copies, foreign-language selections, paused drafts for translation and text from clear screenshots you share for replies to OpenAI.")
            #endif
            Text("Images, typing patterns and reply counts stay on this iPhone. It keeps up to 40 suggestions with your edits for up to 90 days, even if unsent. Style hints and examples you add can go to OpenAI.")
            if SetupPermissions.offerCrashes {
                Text("Sentry gets app crashes and device details and may infer approximate location.")
            }
            if SetupPermissions.offerUsage {
                Text("TelemetryDeck gets app opens, setup steps and a random ID.")
            }
            Text("Change these later under What it does.").foregroundStyle(.secondary)
            if customizing {
                Toggle("New copies and draft translations", isOn: $choices.copies)
                if choices.copies {
                    Toggle("Clear shared screenshots", isOn: $choices.screenshots)
                }
                Toggle("Highlighted text", isOn: $choices.selections)
                Toggle("Learn from typing", isOn: $choices.typing)
                Toggle("Learn from edits", isOn: $choices.edits)
                Toggle("Measure replies on this iPhone", isOn: $choices.counts)
                if SetupPermissions.offerCrashes { Toggle("Share crash reports", isOn: $choices.crashes) }
                if SetupPermissions.offerUsage { Toggle("Share app usage", isOn: $choices.usage) }
                Text("Live replies work on request even with all options off. Existing learning settings stay as they are.")
                Button("Use my choices") { save(choices) }.buttonStyle(.borderedProminent).controlSize(.large)
            } else {
                Button("Allow all") { save(.all) }.buttonStyle(.borderedProminent).controlSize(.large)
            }
            Button(customizing ? "Back to all options" : "Choose individually") { customizing.toggle() }
                .buttonStyle(.borderless).frame(minHeight: 44)
        }
        .font(Quiet.text)
        .fixedSize(horizontal:false, vertical:true)
    }
}
