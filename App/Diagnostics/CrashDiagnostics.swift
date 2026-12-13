import Foundation
#if canImport(Sentry)
import Sentry
#endif

/// Sentry is linked only to the companion app, never to either extension.
@MainActor
enum CrashDiagnostics {
    static let consentKey = "remoteCrashConsent.v1"
    private static var started = false
    static var configured: Bool { dsn != nil }
    private static var dsn: String? {
        guard let value = Bundle.main.object(forInfoDictionaryKey: "NBSentryDSN") as? String,
              let url = URL(string: value), url.scheme == "https", url.user?.isEmpty == false,
              url.host?.hasSuffix("sentry.io") == true, !url.path.isEmpty else { return nil }
        return value
    }

    static func update() {
        #if canImport(Sentry)
        let allowed = UserDefaults.standard.bool(forKey: consentKey)
        guard allowed, let dsn else {
            if started { SentrySDK.close(); started = false }
            // Clear only our dedicated SDK cache. No app content is stored here.
            if let directory = cacheDirectory { try? FileManager.default.removeItem(at: directory) }
            return
        }
        guard !started else { return }
        SentrySDK.start { options in
            options.dsn = dsn
            if let directory = cacheDirectory { options.cacheDirectoryPath = directory.path }
            options.sendDefaultPii = false
            options.enableMemoryIntrospection = false
            options.enableAutoBreadcrumbTracking = false
            options.enableNetworkBreadcrumbs = false
            options.maxBreadcrumbs = 0
            options.enableSwizzling = false
            options.enableNetworkTracking = false
            options.enableCaptureFailedRequests = false
            options.enableAutoPerformanceTracing = false
            options.enableAutoSessionTracking = false
            options.enableWatchdogTerminationTracking = false
            options.enableAppHangTracking = false
            options.enableScopePersistence = false
            options.enableLogs = false
            options.enableMetrics = false
            #if os(iOS)
            options.attachScreenshot = false
            options.attachViewHierarchy = false
            options.sessionReplay.sessionSampleRate = 0
            options.sessionReplay.onErrorSampleRate = 0
            #endif
            options.beforeSend = { event in
                guard UserDefaults.standard.bool(forKey: consentKey) else { return nil }
                return scrub(event)
            }
        }
        started = true
        #endif
    }

    private static var cacheDirectory: URL? {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appendingPathComponent("NextBubbleCrashDiagnostics", isDirectory: true)
    }

    #if canImport(Sentry)
    nonisolated static func scrub(_ event: Event) -> Event {
        event.message = nil
        event.error = nil
        event.user = nil
        event.request = nil
        event.breadcrumbs = nil
        event.extra = nil
        event.tags = nil
        event.context = nil
        event.transaction = nil
        event.serverName = nil
        event.fingerprint = nil
        for exception in event.exceptions ?? [] {
            exception.value = "Crash details omitted"
            exception.mechanism = nil
            clean(exception.stacktrace)
        }
        for thread in event.threads ?? [] {
            thread.name = nil
            clean(thread.stacktrace)
        }
        clean(event.stacktrace)
        return event
    }

    nonisolated private static func clean(_ stack: SentryStacktrace?) {
        stack?.registers = [:]
        for frame in stack?.frames ?? [] {
            frame.vars = nil
            frame.contextLine = nil
        }
    }
    #endif
}
