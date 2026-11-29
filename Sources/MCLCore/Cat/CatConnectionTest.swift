import Foundation

/// The step-by-step connection test of the CAT window (MCL-147): the serial port exists, rigctld answers, the rig
/// answers, a frequency is read, and the model rigctld reports matches the one set in MCL (MCL-146). Only reading
/// commands reach rigctld (`f`, `m`, `\dump_caps`); the rig is never set or keyed. A rigctld the app starts itself
/// is not started by the test: it runs only while CAT is connected.
public enum CatConnectionTest {

    public enum StepKind: String, CaseIterable, Sendable {
        case port, daemon, rig, frequency, model
    }

    public enum Outcome: Equatable, Sendable {
        case passed
        case failed
        /// Passed with a warning (the model rigctld reports differs from the one set in MCL).
        case warning
        /// Not tried: an earlier step failed, or the step does not apply (no serial port to a running rigctld).
        case skipped
    }

    /// Why a step failed or warned: the UI turns it into a sentence with advice.
    public enum Reason: Equatable, Sendable {
        case noPortChosen
        case portMissing(String)
        /// The app starts rigctld only when CAT connects.
        case daemonNotStarted
        case daemonUnreachable(host: String, port: Int)
        case rigSilent(String)
        case implausibleFrequency(Int64)
        case modelMismatch(reported: String, configured: String)
    }

    public struct Step: Equatable, Sendable {
        public let kind: StepKind
        public let outcome: Outcome
        /// What was found when it passed (`/dev/cu.usbserial-110`, `localhost:4532`, `7158.00 kHz`, the model).
        public let detail: String?
        public let reason: Reason?

        public init(kind: StepKind, outcome: Outcome, detail: String? = nil, reason: Reason? = nil) {
            self.kind = kind
            self.outcome = outcome
            self.detail = detail
            self.reason = reason
        }
    }

    /// An open connection to rigctld: the frequency (`f`) and the model of `\dump_caps`.
    public protocol Link: AnyObject {
        func readFrequency() throws -> Int64
        func reportedModel() -> String?
        func close()
    }

    /// What the test touches: the serial ports and rigctld (tests substitute fakes on 127.0.0.1).
    public struct Environment: Sendable {
        public var portExists: @Sendable (String) -> Bool
        public var open: @Sendable (_ host: String, _ port: Int) throws -> any Link

        public init(portExists: @escaping @Sendable (String) -> Bool,
                    open: @escaping @Sendable (_ host: String, _ port: Int) throws -> any Link) {
            self.portExists = portExists
            self.open = open
        }

        /// The real serial ports and rigctld, with a 2 s timeout per connect and reply.
        public static let live = Environment(
            portExists: { FileManager.default.fileExists(atPath: $0) },
            open: { host, port in try LiveLink(host: host, port: port) })

        /// The given ports and a real rigctld client (tests: a fake daemon on 127.0.0.1).
        public static func rigctld(portExists: @escaping @Sendable (String) -> Bool) -> Environment {
            Environment(portExists: portExists, open: { host, port in try LiveLink(host: host, port: port) })
        }
    }

    /// The frequencies a rig may report (100 kHz to 10 GHz).
    static let plausibleHz: ClosedRange<Int64> = 100_000...10_000_000_000

    /// Runs the steps in order for `rc`; `catConnected` = CAT of this rig is connected now (a rigctld the app starts
    /// runs only then). Blocks (up to a few seconds): run it off the main thread.
    public static func run(_ rc: RigConfig, catConnected: Bool, environment: Environment = .live) -> [Step] {
        var steps: [Step] = []
        let launches: Bool = rc.mode == .launchDaemon
        // 1. The serial port (only when the app starts rigctld on it).
        if launches {
            let device: String = rc.device.trimmingCharacters(in: .whitespaces)
            if device.isEmpty {
                steps.append(Step(kind: .port, outcome: .failed, reason: .noPortChosen))
            } else if !environment.portExists(device) {
                steps.append(Step(kind: .port, outcome: .failed, reason: .portMissing(device)))
            } else {
                steps.append(Step(kind: .port, outcome: .passed, detail: device))
            }
        } else {
            steps.append(Step(kind: .port, outcome: .skipped))
        }
        guard steps.last?.outcome != .failed else {
            return steps + skipped(after: .port)
        }
        // 2. rigctld answers.
        let host: String = launches ? "localhost" : rc.host
        if launches && !catConnected {
            steps.append(Step(kind: .daemon, outcome: .failed, reason: .daemonNotStarted))
            return steps + skipped(after: .daemon)
        }
        let link: any Link
        do {
            link = try environment.open(host, rc.port)
        } catch {
            steps.append(Step(kind: .daemon, outcome: .failed, reason: .daemonUnreachable(host: host, port: rc.port)))
            return steps + skipped(after: .daemon)
        }
        defer { link.close() }
        steps.append(Step(kind: .daemon, outcome: .passed, detail: host + ":" + String(rc.port)))
        // 3. and 4. The rig answers with a frequency that makes sense.
        let freqHz: Int64
        do {
            freqHz = try link.readFrequency()
        } catch {
            steps.append(Step(kind: .rig, outcome: .failed, reason: .rigSilent(ErrorText.message(error))))
            return steps + skipped(after: .rig)
        }
        steps.append(Step(kind: .rig, outcome: .passed))
        if plausibleHz.contains(freqHz) {
            steps.append(Step(kind: .frequency, outcome: .passed,
                              detail: String(format: "%.2f kHz", Double(freqHz) / 1000)))
        } else {
            steps.append(Step(kind: .frequency, outcome: .failed, reason: .implausibleFrequency(freqHz)))
            return steps + skipped(after: .frequency)
        }
        // 5. The model rigctld reports against the one set in MCL.
        steps.append(modelStep(reported: link.reportedModel(), configuredModel: rc.model, label: rc.modelLabel))
        return steps
    }

    /// The model step: passed when rigctld's model is the configured one (or either is unknown), a warning otherwise.
    static func modelStep(reported: String?, configuredModel: Int, label: String) -> Step {
        guard let reported, !reported.isEmpty else {
            return Step(kind: .model, outcome: .skipped)
        }
        let configured: String = RigModelMatch.name(ofLabel: label)
        if configured.isEmpty || RigModelMatch.same(reported: reported, configured: configured) {
            return Step(kind: .model, outcome: .passed, detail: reported)
        }
        return Step(kind: .model, outcome: .warning, detail: reported,
                    reason: .modelMismatch(reported: reported, configured: configured))
    }

    static func skipped(after kind: StepKind) -> [Step] {
        let all: [StepKind] = StepKind.allCases
        guard let index = all.firstIndex(of: kind) else { return [] }
        return all[(index + 1)...].map { Step(kind: $0, outcome: .skipped) }
    }

    /// The real link over `RigctldClient` (its own CAT log: the test's lines stay out of the CAT window's log).
    final class LiveLink: Link {
        private let client: RigctldClient

        init(host: String, port: Int) throws {
            client = try RigctldClient(host: host, port: port, timeoutMs: 2_000, log: CatTrafficLog(maxLines: 50))
        }

        func readFrequency() throws -> Int64 {
            try client.read().freqHz
        }

        func reportedModel() -> String? {
            (try? client.sendRaw("\\dump_caps")).flatMap { $0.code == 0 ? RigctldDiscovery.modelName($0.lines) : nil }
        }

        func close() {
            client.close()
        }
    }
}

/// Is rigctld's rig the one set in MCL (MCL-146)? Compares the model names without the hamlib number, the maker,
/// case and spaces: `Kenwood TS-590SG` matches `2014 — Kenwood TS-590SG` and `ts590sg`, not `Yaesu FTDX-101D`.
public enum RigModelMatch {

    /// The model name of a Settings label (`2014 — Kenwood TS-590SG` → `Kenwood TS-590SG`).
    public static func name(ofLabel label: String) -> String {
        let trimmed: String = label.trimmingCharacters(in: .whitespaces)
        if let range = trimmed.range(of: " — ") {
            return String(trimmed[range.upperBound...]).trimmingCharacters(in: .whitespaces)
        }
        return trimmed
    }

    public static func same(reported: String, configured: String) -> Bool {
        let a: String = key(reported)
        let b: String = key(configured)
        guard !a.isEmpty, !b.isEmpty else { return true }
        return a == b || a.hasSuffix(b) || b.hasSuffix(a)
    }

    /// Letters and digits only, uppercased (`Kenwood TS-590SG` → `KENWOODTS590SG`).
    static func key(_ text: String) -> String {
        String(text.uppercased().filter { $0.isLetter || $0.isNumber })
    }
}
