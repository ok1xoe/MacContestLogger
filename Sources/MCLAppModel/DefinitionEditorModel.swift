import Foundation
import MCLCore
import Observation

/// The contest definition editor (Kotlin `DefinitionEditorWindow`, `DE:1-244`; N1MM UDC Editor): the YAML files of
/// `contests/`, the text with a live check and preview, a new contest from the template, a duplicate, a QSO party,
/// the county import, saving (with a reload of the contest data) and discarding.
///
/// Kotlin computes the directories and lists in `remember` blocks and reads/writes files on the UI thread; here the
/// listing, reading, writing and the check run off the main thread. The lists follow `config.contestDataDir`, a save,
/// a county import and every contest-data reload (also a definition update while the editor is open — Kotlin keeps
/// its stale list there). The check runs 250 ms after the last change of the text, the contest or the known sets
/// (Kotlin `LaunchedEffect` + `delay(250)`), with a generation: a late result for an older text is dropped.
@Observable @MainActor
public final class DefinitionEditorModel {

    /// The contest data root (Kotlin `state.contestDataRoot()`).
    public private(set) var root: URL
    /// `<root>/contests`, or the root when only it is a directory (`ContestDataPaths.contestsDir`).
    public private(set) var contestsDir: URL
    /// The multiplier sets of `<root>/multipliers` (`DefinitionEditing.knownSets`).
    public private(set) var knownSets: [String] = []
    /// The definition ids of `contestsDir` (`DefinitionEditing.listIds`).
    public private(set) var ids: [String] = []
    /// The definition being edited; `nil` = none.
    public private(set) var currentId: String?
    /// The text as last read or saved (Kotlin `original`; `""` for a new contest).
    public private(set) var original: String = ""
    /// The edited text.
    public var text: String = "" {
        didSet {
            documentGeneration += 1
            scheduleCheck()
        }
    }
    /// The last finished check; `nil` = none yet, or no definition open.
    public private(set) var check: DefinitionEditing.Check?
    /// The editor's own status (Kotlin `status`, shown in the footer before anything else).
    public private(set) var status: StatusText?

    /// Kotlin `dirty = text != original` (`String.equals`: UTF-16 units, not canonical equivalence).
    public var isDirty: Bool {
        !text.utf16.elementsEqual(original.utf16)
    }

    /// The check found errors in an open definition (the footer turns red).
    public var hasCheckErrors: Bool {
        currentId != nil && (check?.hasErrors ?? false)
    }

    /// The footer: the status, else the error warning, else „Neuloženo" when dirty, else nothing.
    public var footerText: String {
        if let status {
            let shown: String = language.text(status)
            if !shown.isEmpty {
                return shown
            }
        }
        if hasCheckErrors {
            return language.tr("Definice má chyby — se chybami se závod nenačte")
        }
        return isDirty ? language.tr("Neuloženo") : ""
    }

    /// „Uložit" (Kotlin `enabled = currentId != null && dirty`).
    public var canSave: Bool {
        currentId != nil && isDirty
    }

    /// „Uložit a přenačíst závody" (`currentId != null`).
    public var canSaveAndReload: Bool {
        currentId != nil
    }

    /// Called after the definition started from the contest calendar was saved: the event's name and the saved id (the
    /// calendar remembers the link; wired by the app model).
    @ObservationIgnored public var onCalendarDefinitionSaved: @MainActor (_ eventName: String, _ id: String) -> Void =
        { _, _ in }
    /// The calendar event the open (new) definition was started for.
    @ObservationIgnored private var calendarEvent: String?
    @ObservationIgnored private let config: ConfigModel
    @ObservationIgnored private let contest: ContestModel
    @ObservationIgnored private let language: LanguageModel
    @ObservationIgnored private let defaultRoot: URL
    @ObservationIgnored private let clock: any RescoreClock
    @ObservationIgnored private var checkTimer: (any RescoreTimer)?
    @ObservationIgnored private var checkGeneration: Int = 0
    @ObservationIgnored private var listGeneration: Int = 0
    /// Raised by every change of the document (text, open, new); a slow read of `open` is dropped when it changed.
    @ObservationIgnored private var documentGeneration: Int = 0
    @ObservationIgnored private var observedDataDir: String?
    @ObservationIgnored private var tasks: [Int: Task<Void, Never>] = [:]
    @ObservationIgnored private var nextTaskId: Int = 0

    init(config: ConfigModel, contest: ContestModel, language: LanguageModel, dataDir: URL, clock: any RescoreClock) {
        self.config = config
        self.contest = contest
        self.language = language
        self.clock = clock
        defaultRoot = dataDir.appendingPathComponent("contest-data")
        let root: URL = ContestDataPaths.root(contestDataDir: config.config.contestDataDir, default: defaultRoot)
        self.root = root
        contestsDir = root.appendingPathComponent("contests")
    }

    // MARK: - lists

    /// Reads the directories and lists again off the main thread (window shown, a save, a reload, a changed
    /// `contestDataDir`).
    public func refresh() {
        let root: URL = ContestDataPaths.root(contestDataDir: config.config.contestDataDir, default: defaultRoot)
        listGeneration += 1
        let generation: Int = listGeneration
        track { [weak self] in
            let lists: Lists? = try? await BlockingQueue.run {
                let contestsDir: URL = ContestDataPaths.contestsDir(root: root)
                return Lists(contestsDir: contestsDir,
                             knownSets: DefinitionEditing.knownSets(root.appendingPathComponent("multipliers")),
                             ids: DefinitionEditing.listIds(contestsDir))
            }
            guard let self, let lists, generation == self.listGeneration else { return }
            let setsChanged: Bool = lists.knownSets != self.knownSets
            self.root = root
            self.contestsDir = lists.contestsDir
            self.ids = lists.ids
            self.knownSets = lists.knownSets
            if setsChanged {
                // Kotlin keys the check on `knownSets` too.
                self.scheduleCheck()
            }
        }
    }

    private struct Lists: Sendable {
        let contestsDir: URL
        let knownSets: [String]
        let ids: [String]
    }

    /// Refreshes the lists when `config.contestDataDir` changes (Kotlin `remember(state.configRevision)`), re-armed
    /// after every change.
    func observeDataDir() {
        withObservationTracking {
            _ = config.config.contestDataDir
        } onChange: { [weak self] in
            MainHop.post {
                guard let self else { return }
                let current: String? = self.config.config.contestDataDir
                if current != self.observedDataDir {
                    self.observedDataDir = current
                    self.refresh()
                }
                self.observeDataDir()
            }
        }
        observedDataDir = config.config.contestDataDir
    }

    // MARK: - opening and new definitions

    /// Kotlin `open(id)`: refused while the text is unsaved; the file is read like `Files.readString` (strict UTF-8).
    public func open(_ id: String) async {
        if isDirty {
            showBlockedBySavedChanges()
            return
        }
        let file: URL = contestsDir.appendingPathComponent(id + ".yaml")
        let generation: Int = documentGeneration
        let read: Result<String, JavaIOError> = await Self.read(file)
        // The text was edited (or another definition opened) meanwhile: the newer document wins.
        guard generation == documentGeneration else { return }
        switch read {
        case .success(let content):
            currentId = id
            calendarEvent = nil
            original = content
            text = content
            status = nil
        case .failure(let error):
            showStatus(ContestMessage("Nelze otevřít %s.yaml: %s", .string(id),
                                      .string(IoTexts.template(error.message))))
        }
    }

    /// The contest calendar's „Zobrazit / upravit definici": the existing definition `id` opened in the editor (the
    /// lists are read again first, so a definition just downloaded is there). Refused, with the reason, while another
    /// definition has unsaved changes.
    public func openFromCalendar(_ id: String) async {
        refresh()
        await settle()
        await open(id)
    }

    /// Why the list does not switch: the open definition (a new one made from the calendar included) is unsaved. Names
    /// it and both ways out.
    private func showBlockedBySavedChanges() {
        showStatus(ContestMessage("Nelze přepnout: definice %s má neuložené změny — ulož je (Uložit), nebo je zahoď (Zahodit změny)",
                                  .string(currentId ?? "")))
    }

    nonisolated private static func read(_ file: URL) async -> Result<String, JavaIOError> {
        do {
            return .success(try await BlockingQueue.run {
                try LogImporter.readText(file)
            })
        } catch let error as JavaIOError {
            return .failure(error)
        } catch {
            return .failure(JavaIOError(ErrorText.message(error)))
        }
    }

    /// „Nový ze šablony…": `DefinitionEditing.template(id, id)` with the trimmed id.
    public func startNew(id: String) {
        let trimmed: String = KotlinStrings.trim(id)
        startNew(trimmed, content: DefinitionEditing.template(trimmed, trimmed))
    }

    /// „Duplikovat…": the current text (unsaved edits included) under the trimmed id; nothing without an open
    /// definition (Kotlin disables the button).
    public func duplicate(id: String) {
        guard currentId != nil else { return }
        let trimmed: String = KotlinStrings.trim(id)
        startNew(trimmed, content: DefinitionEditing.withId(text, trimmed))
    }

    /// The contest calendar's „Otevřít definici závodu": a new, unsaved definition made from the request's template
    /// (the editor's own template without one) with the event's name, a free id and the bands and modes the event
    /// lists; saving it tells the calendar. Refused while the text is unsaved.
    public func startFromCalendar(_ request: CalendarDefinitionRequest) async {
        if isDirty {
            showBlockedBySavedChanges()
            return
        }
        let dir: URL = contestsDir
        let templateId: String? = request.templateId
        let generation: Int = documentGeneration
        let loaded: (ids: [String], template: String?)? = try? await BlockingQueue.run {
            let ids: [String] = DefinitionEditing.listIds(dir)
            let template: String? = templateId.flatMap { id in
                try? LogImporter.readText(dir.appendingPathComponent(id + ".yaml"))
            }
            return (ids, template)
        }
        guard generation == documentGeneration else { return }
        let known: [String] = loaded?.ids ?? ids
        ids = known
        var id: String = DefinitionEditing.isValidId(request.suggestedId) ? request.suggestedId : "calendar-contest"
        let base: String = id
        var suffix = 2
        while known.contains(id) {
            id = base + "-" + String(suffix)
            suffix += 1
        }
        let content: String = Self.calendarDefinition(template: loaded?.template, id: id, request: request)
        startNew(id, content: content)
        if currentId == id {
            calendarEvent = request.eventName
        }
    }

    /// The text of a definition for a calendar event: the template (or the editor's own) under the new id, with the
    /// event's name, a note instead of the template's description, the Cabrillo name from the id, and the event's
    /// bands and modes when it lists some.
    static func calendarDefinition(template: String?, id: String, request: CalendarDefinitionRequest) -> String {
        let safeName: String = request.eventName.replacingOccurrences(of: "\"", with: "'")
        let base: String = template ?? DefinitionEditing.template(id, request.eventName)
        var lines: [String] = DefinitionEditing.withId(base, id).components(separatedBy: "\n")
        var named = false
        for index in lines.indices {
            let line: String = lines[index]
            if line.hasPrefix("  name:"), !named {
                lines[index] = "  name: \"" + safeName + "\""
                named = true
            } else if line.hasPrefix("  description:") {
                lines[index] = "  description: \"Defined from the contest calendar"
                    + (request.templateId.map { " after " + $0 } ?? "")
                    + "; check the exchange, scoring and multipliers against the rules.\""
            } else if line.hasPrefix("bands: ["), line.hasSuffix("]"), !request.bands.isEmpty {
                lines[index] = "bands: [" + request.bands.joined(separator: ", ") + "]"
            } else if line.hasPrefix("modes: ["), line.hasSuffix("]"), !request.modes.isEmpty {
                lines[index] = "modes: [" + request.modes.joined(separator: ", ") + "]"
            } else if line.hasPrefix("cabrillo:"), let range = line.range(of: "contestName: ") {
                let rest: Substring = line[range.upperBound...]
                let end: String.Index = rest.firstIndex { $0 == "," || $0 == " " || $0 == "}" } ?? rest.endIndex
                lines[index] = String(line[..<range.upperBound]) + id.uppercased() + String(rest[end...])
            }
        }
        return lines.joined(separator: "\n")
    }

    /// „Nová QSO party…": `CountyListImport.qsoPartyTemplate` with `ContestDataPaths.qsoPartyArguments`.
    public func newQsoParty(id: String) {
        let arguments = ContestDataPaths.qsoPartyArguments(id: id)
        startNew(arguments.id, content: CountyListImport.qsoPartyTemplate(arguments.id, arguments.name,
                                                                           arguments.countySet))
    }

    /// Kotlin `startNew(id, content)`: an invalid or existing id is refused; otherwise the new text replaces the
    /// editor's — **unsaved changes are dropped without a question**, as in Kotlin.
    private func startNew(_ id: String, content: String) {
        calendarEvent = nil
        if !DefinitionEditing.isValidId(id) {
            showStatus(ContestMessage("Id smí mít jen malá písmena, číslice, - a _"))
        } else if ids.contains(where: { $0.utf16.elementsEqual(id.utf16) }) {
            showStatus(ContestMessage("Závod '%s' už existuje", .string(id)))
        } else {
            currentId = id
            original = ""
            text = content
            showStatus(ContestMessage("Nový závod %s — ulož ho", .string(id)))
        }
    }

    // MARK: - UDC import

    /// „Importovat UDC…" (N1MM user defined contest): the `.udc` file converted (`UdcImport`) and opened as a new,
    /// unsaved definition with the conversion notes as comments at its top; an id already taken gets `-2`, `-3`….
    /// The open sets the definition needs are written into `<root>/multipliers` (an existing set is kept).
    public func importUdc(file: URL) async {
        await tracked { await self.performImportUdc(file: file) }
    }

    private func performImportUdc(file: URL) async {
        let dxcc: (any DxccLookup)? = contest.runtime.dxccLookup
        let multipliers: URL = root.appendingPathComponent("multipliers")
        let converted: Result<UdcImport.Result, any Error>
        do {
            converted = .success(try await BlockingQueue.run {
                let text: String = UdcImport.decode(try Data(contentsOf: file))
                let result = UdcImport.convert(UdcImport.parse(text)) { prefix in
                    dxcc?.resolve(prefix)?.adifDxcc
                }
                for (id, yaml) in result.sets {
                    let target: URL = multipliers.appendingPathComponent(id + ".yaml")
                    if !FileManager.default.fileExists(atPath: target.path) {
                        try FileManager.default.createDirectory(at: multipliers, withIntermediateDirectories: true)
                        try Data(yaml.utf8).write(to: target, options: .atomic)
                    }
                }
                return result
            })
        } catch {
            converted = .failure(error)
        }
        switch converted {
        case .failure(let error):
            showStatus(ContestMessage("Import UDC: %s", .message(ErrorText.message(error))))
        case .success(let result):
            if !result.sets.isEmpty {
                refresh()
                await contest.reloadContestData()
            }
            var id: String = result.id
            var suffix = 2
            while ids.contains(id) {
                id = result.id + "-" + String(suffix)
                suffix += 1
            }
            startNew(id, content: DefinitionEditing.withId(result.yaml, id))
            showStatus(ContestMessage("UDC %s převeden — %s poznámek v komentářích nahoře, zkontroluj a ulož",
                                      .string(file.lastPathComponent), .int(result.notes.count)))
        }
    }

    // MARK: - county import

    /// „Importovat okresy…": the file read like `Files.readAllLines` (strict UTF-8), `CountyListImport.parse` and
    /// `write` into `<root>/multipliers` as the set `setId` (trimmed, also its name), then the sets refreshed and the
    /// contest data reloaded.
    public func importCounties(file: URL, setId: String) async {
        await tracked { await self.performImportCounties(file: file, setId: setId) }
    }

    private func performImportCounties(file: URL, setId: String) async {
        let id: String = KotlinStrings.trim(setId)
        let multipliers: URL = root.appendingPathComponent("multipliers")
        let written: Result<Int, any Error>
        do {
            written = .success(try await BlockingQueue.run {
                let values = CountyListImport.parse(try GoalFileIO.readLines(file.path))
                return try CountyListImport.write(multipliers, setId: id, name: id, values: values)
            })
        } catch {
            written = .failure(error)
        }
        switch written {
        case .success(let count):
            showStatus(ContestMessage("Sada %s: %s okresů z %s", .string(id), .int(count),
                                      .string(file.lastPathComponent)))
            refresh()
            await contest.reloadContestData()
        case .failure(let error):
            showStatus(ContestMessage("Import okresů: %s", .message(ErrorText.message(error))))
        }
    }

    // MARK: - saving

    /// Kotlin `save(reload)`: `DefinitionEditing.save` (atomic), the list refreshed, with `reload` the contest data
    /// reloaded; status „Uloženo <file>" + „ a definice přenačteny", or „Uložení selhalo: …".
    public func save(reload: Bool) async {
        await tracked { await self.performSave(reload: reload) }
    }

    private func performSave(reload: Bool) async {
        guard let id = currentId else { return }
        let saved: String = text
        let dir: URL = contestsDir
        let result: Result<URL, any Error>
        do {
            result = .success(try await BlockingQueue.run {
                try DefinitionEditing.save(dir, id: id, yaml: saved)
            })
        } catch {
            result = .failure(error)
        }
        switch result {
        case .success(let file):
            if currentId == id {
                original = saved
            }
            refresh()
            // A definition made for a calendar event is reloaded in any case: the calendar can only create the
            // contest from a definition the app knows.
            let forCalendar: String? = currentId == id ? calendarEvent : nil
            let reloaded: Bool = reload || forCalendar != nil
            if reloaded {
                await contest.reloadContestData()
            }
            if let forCalendar {
                onCalendarDefinitionSaved(forCalendar, id)
            }
            var parts: [ContestMessage] = [ContestMessage("Uloženo %s", .string(file.lastPathComponent))]
            if reloaded {
                parts.append(ContestMessage(" a definice přenačteny"))
            }
            status = .joined(parts, separator: "")
        case .failure(let error):
            showStatus(ContestMessage("Uložení selhalo: %s", .message(ErrorText.message(error))))
        }
    }

    /// „Zahodit změny": the text back to the original.
    public func discard() {
        text = original
        showStatus(ContestMessage("Změny zahozeny"))
    }

    /// The editor window closed (Kotlin's state lives in the window's `remember` blocks, `DE:60-64`, and is gone with
    /// it): no definition, no text (unsaved changes are dropped without a question, as in Kotlin), no check, no
    /// status. A pending check and an `open` still reading are dropped (generations). Not called on quit.
    public func reset() {
        currentId = nil
        calendarEvent = nil
        original = ""
        text = ""
        checkTimer?.cancel()
        checkTimer = nil
        checkGeneration += 1
        documentGeneration += 1
        check = nil
        status = nil
    }

    private func showStatus(_ message: ContestMessage) {
        status = .message(message)
    }

    // MARK: - check

    /// Kotlin `LaunchedEffect(text, currentId, knownSets) { delay(250); check = … }`: the pending check is replaced;
    /// without a definition the check becomes `nil`.
    private func scheduleCheck() {
        checkTimer?.cancel()
        checkGeneration += 1
        let generation: Int = checkGeneration
        checkTimer = clock.schedule(afterMilliseconds: 250) { [weak self] in
            self?.runCheck(generation)
        }
    }

    private func runCheck(_ generation: Int) {
        guard generation == checkGeneration else { return }
        guard let id = currentId else {
            check = nil
            return
        }
        let yaml: String = text
        let sets: [String] = knownSets
        track { [weak self] in
            let result: DefinitionEditing.Check? = try? await BlockingQueue.run {
                DefinitionEditing.check(yaml, fileId: id, knownSets: sets)
            }
            guard let self, let result, generation == self.checkGeneration else { return }
            self.check = result
        }
    }

    // MARK: - tasks

    private func track(_ body: @escaping @MainActor () async -> Void) {
        let id: Int = nextTaskId
        nextTaskId += 1
        tasks[id] = Task { [weak self] in
            await body()
            self?.tasks[id] = nil
        }
    }

    /// Runs a save or import as a tracked task, so that `settle()` (shutdown) waits for it, its reload included.
    private func tracked(_ body: @escaping @MainActor () async -> Void) async {
        let id: Int = nextTaskId
        nextTaskId += 1
        let task = Task { [weak self] in
            await body()
            self?.tasks[id] = nil
        }
        tasks[id] = task
        await task.value
    }

    /// Waits for the listings, checks, saves and imports in flight (tests, shutdown).
    func settle() async {
        while let task = tasks.values.first {
            await task.value
        }
    }
}
