import Foundation

/// What the running build may do. The Mac App Store build runs in the app sandbox, the Developer ID build does not;
/// it is told apart at run time, so both are built from the same code and the Developer ID build behaves as it
/// always has.
public struct PlatformFeatures: Equatable, Sendable {

    public let isSandboxed: Bool

    public init(isSandboxed: Bool) {
        self.isSandboxed = isSandboxed
    }

    /// The Developer ID build (and the tools and tests): everything.
    public static let direct = PlatformFeatures(isSandboxed: false)
    /// The Mac App Store build.
    public static let appStore = PlatformFeatures(isSandboxed: true)
    /// The build of the running process.
    public static let current = PlatformFeatures(environment: ProcessInfo.processInfo.environment)

    /// macOS sets `APP_SANDBOX_CONTAINER_ID` in every sandboxed process.
    public init(environment: [String: String]) {
        isSandboxed = !(environment["APP_SANDBOX_CONTAINER_ID"] ?? "").isEmpty
    }

    /// A sandboxed app cannot run a `rigctld` installed on the system; it connects to a running one over TCP.
    public var launchesRigctld: Bool { !isSandboxed }
    /// The Tailscale client's command line cannot be run from the sandbox.
    public var discoversTailscale: Bool { !isSandboxed }
    /// The system drops the arguments a sandboxed app passes to a program it opens.
    public var passesProgramArguments: Bool { !isSandboxed }
    /// The App Store delivers updates; the app must not offer its own.
    public var checksForUpdates: Bool { !isSandboxed }
    /// A new instance with another data folder cannot be started (the environment is not passed on).
    public var relaunchesWithDataFolder: Bool { !isSandboxed }

    /// The rig configuration as this build can use it: without a `rigctld` of its own, „start rigctld" means a
    /// running one on this Mac at the configured port.
    public func effective(_ rig: RigConfig) -> RigConfig {
        guard !launchesRigctld, rig.mode == .launchDaemon else { return rig }
        var copy: RigConfig = rig
        copy.mode = .connectRunning
        copy.host = "localhost"
        return copy
    }

    /// The menu items this build does not offer.
    public var hiddenMenuActions: Set<String> {
        checksForUpdates ? [] : ["help.checkUpdates", "tools.checkVersion", "tools.checkVersionAtStart"]
    }

    /// The UI language of a fresh installation, from the system's preferred languages: Czech (also for Slovak),
    /// German, otherwise English.
    public static func freshInstallLanguage(preferred: [String]) -> String {
        for tag in preferred {
            let code: String = String(tag.prefix { $0 != "-" && $0 != "_" }).lowercased()
            switch code {
            case "cs", "sk": return "cs"
            case "de": return "de"
            case "en": return "en"
            default: continue
            }
        }
        return "en"
    }
}
