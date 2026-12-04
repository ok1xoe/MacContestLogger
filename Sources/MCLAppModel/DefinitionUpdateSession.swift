import Foundation
import MCLCore
import Observation

/// The live state of one „Aktualizovat definice z internetu" run, shown by the update window: a log of what the
/// updater is doing right now (the index, every file, the outcome of each), a progress fraction and the final
/// summary. Fed from `DefinitionUpdater.Progress` (in order, on the main actor) by `DataToolsModel`.
@Observable @MainActor
public final class DefinitionUpdateSession {

    /// What a log line is about (the window colours and marks it).
    public enum Kind: Equatable, Sendable {
        case step, new, updated, unchanged, kept, failed, removed
    }

    /// One log line: a translatable message and, for a failed or kept file, the updater's detail text.
    public struct Line: Identifiable, Equatable, Sendable {
        public let id: Int
        public let kind: Kind
        public let message: ContestMessage
        public let detail: String?
    }

    public enum Phase: Equatable, Sendable {
        case running
        case finished(DefinitionUpdater.Report)
        /// The whole update failed (nothing is stored); the updater's message.
        case failed(String)
        /// The user stopped the update (Zrušit or closing the window); nothing was stored.
        case cancelled
    }

    public private(set) var lines: [Line] = []
    public private(set) var phase: Phase = .running
    /// 0…1 once the number of files is known, `nil` (an indeterminate bar) before.
    public private(set) var fraction: Double?
    @ObservationIgnored private var nextId: Int = 0
    /// Stops the work behind this session (set by `DataToolsModel` while it runs).
    @ObservationIgnored var cancelAction: (() -> Void)?
    /// The user asked to stop; the update ends at the next file.
    public private(set) var isCancelling = false

    public init() {}

    /// Asks the running update to stop (Zrušit, closing the window). Does nothing once it has ended.
    public func requestCancel() {
        guard isRunning, !isCancelling else { return }
        isCancelling = true
        add(.step, ContestMessage("Rušení aktualizace…"))
        cancelAction?()
    }

    /// The update is still running (the window's Zrušit is on).
    public var isRunning: Bool { phase == .running }

    /// The closing summary (counts of new, updated, unchanged, kept and failed files); `nil` while running and
    /// after a failure.
    public var report: DefinitionUpdater.Report? {
        if case .finished(let report) = phase { return report }
        return nil
    }

    /// Whether anything went wrong (the whole update or a single file).
    public var hasProblems: Bool {
        switch phase {
        case .running, .cancelled: return false
        case .failed: return true
        case .finished(let report): return report.count(.failed) > 0
        }
    }

    // MARK: - feeding

    func handle(_ progress: DefinitionUpdater.Progress) {
        switch progress {
        case .discardingCache:
            add(.step, ContestMessage("Zahazuji data z mezipaměti…"))
        case .fetchingIndex(let name):
            add(.step, ContestMessage("Stahuji index definic (%s)…", .string(name)))
        case .indexFallback(let reason):
            add(.step, ContestMessage("Úplný index není dostupný, zkouším starší index.txt"), detail: reason)
        case .indexLoaded(_, let count):
            add(.step, ContestMessage("Index načten: %s souborů", .int(count)))
            fraction = 0
        case .downloading(let path, let number, let total):
            add(.step, ContestMessage("Stahuji %s (%s z %s)", .string(path), .int(number), .int(total)))
            fraction = total > 0 ? 0.5 * Double(number - 1) / Double(total) : nil
        case .downloadFailed(let path, let message):
            add(.failed, ContestMessage("Stažení selhalo: %s", .string(path)), detail: message)
        case .applied(let result, let number, let total):
            let name: Translator.Arg = .string(result.path)
            switch result.status {
            case .new: add(.new, ContestMessage("Nová definice: %s", name))
            case .updated: add(.updated, ContestMessage("Aktualizováno: %s", name))
            case .unchanged: add(.unchanged, ContestMessage("Beze změny: %s", name))
            case .skippedLocalChanges:
                add(.kept, ContestMessage("Lokální úpravy ponechány: %s", name), detail: result.detail)
            case .failed: add(.failed, ContestMessage("Chyba: %s", name), detail: result.detail)
            case .removed, .keptStale: break // reported by `.removedStale`
            }
            fraction = total > 0 ? 0.5 + 0.5 * Double(number) / Double(total) : nil
        case .removedStale(let result):
            let name: Translator.Arg = .string(result.path)
            switch result.status {
            case .removed: add(.removed, ContestMessage("Odstraněno (už není v indexu): %s", name))
            case .keptStale:
                add(.kept, ContestMessage("Zastaralý soubor s lokálními úpravami ponechán: %s", name),
                    detail: result.detail)
            default: add(.failed, ContestMessage("Chyba: %s", name), detail: result.detail)
            }
        case .savingManifest:
            add(.step, ContestMessage("Ukládám seznam stažených souborů…"))
        }
    }

    /// A step the updater does not report itself (the reload of the contest data after the files are stored).
    func note(_ message: ContestMessage) {
        add(.step, message)
    }

    func finish(_ result: Result<DefinitionUpdater.Report, DefinitionUpdaterError>) {
        switch result {
        case .success(let report):
            fraction = 1
            phase = .finished(report)
        case .failure(let error) where error.isCancellation:
            add(.failed, ContestMessage("Aktualizace definic zrušena"))
            phase = .cancelled
        case .failure(let error):
            add(.failed, ContestMessage("Aktualizace definic selhala: %s", .string(error.message)))
            phase = .failed(error.message)
        }
    }

    private func add(_ kind: Kind, _ message: ContestMessage, detail: String? = nil) {
        nextId += 1
        lines.append(Line(id: nextId, kind: kind, message: message,
                          detail: detail.flatMap { KotlinStrings.isBlank($0) ? nil : $0 }))
    }
}

/// A `DataFetcher` that never reaches the network (`MCL_INERT_NETWORK`): every download fails with the same text
/// the other inert network features show, so the update window explains why nothing happens.
public struct InertDataFetcher: DataFetcher {
    struct Disabled: LocalizedError {
        var errorDescription: String? { "Síť je vypnutá (MCL_INERT_NETWORK)" }
    }

    public init() {}

    public func fetch(_ url: URL) async throws -> (status: Int, data: Data) {
        throw Disabled()
    }
}
