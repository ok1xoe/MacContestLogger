import Foundation
import MCLCore
import Observation

/// The contest and database dialogs of the slice (Kotlin `showNewContestDialog`, `showContestBrowser`,
/// `showNewDatabaseDialog`, `showOpenDatabaseDialog`; the start-up offer is `ContestModel.showStartupDialog`).
///
/// They are separate windows with the Kotlin ids. Dialogs are never reopened at start (Kotlin keeps
/// these flags out of `openWindows`). What a window lists is read **once per opening, off the main thread** —
/// Kotlin re-ran the SQL / directory listing on every composition.
@Observable @MainActor
public final class DialogsModel {

    /// Window ids (the same as Kotlin's `rememberPersistentWindowState` ids; the new-contest window keeps no
    /// geometry).
    public enum Window: String, CaseIterable, Sendable {
        case startup
        case newContest = "new-contest"
        case contests
        case databaseNew = "db-new"
        case databaseOpen = "db-open"
        /// „Zkopírovat závod do jiné databáze".
        case copyContest = "copy-contest"
        /// „Export ADIF podle data".
        case adifRange = "adif-range"
        /// „Přiřadit volačku k zemi".
        case dxccOverrides = "dxcc-overrides"
        /// „Odeslat výsledek na 3830".
        case score3830 = "score-3830"
        /// The operator at the key (Kotlin `OperatorDialog`, Ctrl+O / OPON).
        case operatorLogin = "operator"
        /// N1MM's Edit Contact dialog (Ctrl+Y, the Edit button, Edit Current Contact).
        case qsoEdit = "qso-edit"
        /// The live log of „Aktualizovat definice z internetu".
        case definitionUpdate = "definition-update"

        /// Kotlin default size.
        public var defaultSize: CGSize {
            switch self {
            case .startup: return CGSize(width: 460, height: 330)
            case .newContest: return CGSize(width: 760, height: 900)
            case .contests: return CGSize(width: 620, height: 520)
            case .databaseNew: return CGSize(width: 420, height: 200)
            case .databaseOpen: return CGSize(width: 420, height: 360)
            case .copyContest: return CGSize(width: 520, height: 330)
            case .adifRange: return CGSize(width: 460, height: 300)
            case .dxccOverrides: return CGSize(width: 620, height: 640)
            case .score3830: return CGSize(width: 560, height: 560)
            case .operatorLogin: return CGSize(width: 400, height: 230)
            case .qsoEdit: return CGSize(width: 460, height: 520)
            case .definitionUpdate: return CGSize(width: 620, height: 460)
            }
        }

        /// The new-contest window is a Kotlin `DialogWindow` whose geometry is not saved.
        public var savesGeometry: Bool {
            self != .newContest
        }
    }

    /// The open „Nový závod" window's state (`nil` = closed).
    public private(set) var newContest: NewContestModel?
    /// The open „Zkopírovat závod do jiné databáze" window's state (`nil` = closed).
    public private(set) var copyContest: CopyContestModel?
    /// The open „Export ADIF podle data" window's state (`nil` = closed).
    public private(set) var adifRange: AdifRangeModel?
    /// The open „Přiřadit volačku k zemi" window's state (`nil` = closed).
    public private(set) var dxccOverrides: DxccOverridesModel?
    /// The open „Odeslat výsledek na 3830" window's state (`nil` = closed).
    public private(set) var score3830: ScoreSubmitModel?
    /// The Edit Contact dialog's model while it is open.
    public private(set) var qsoEdit: QsoEditModel?
    public private(set) var showContestBrowser: Bool = false
    public private(set) var showNewDatabase: Bool = false
    public private(set) var showOpenDatabase: Bool = false
    /// The definition update window is open (its content is `DataToolsModel.definitionUpdate`).
    public private(set) var showDefinitionUpdate: Bool = false

    /// The Continue button's label (Kotlin `lastContestLabel()`); `nil` = no button.
    public private(set) var startupLabel: String?
    /// Rows of the contest browser; `nil` while they are read.
    public private(set) var browserRows: [ContestBrowserRow]?
    /// Database names of the open-database window; `nil` while they are read.
    public private(set) var databaseNames: [String]?
    /// The name typed into the new-database window.
    public var newDatabaseName: String = ""

    // MARK: entry dialogs

    /// A text prompt (Kotlin `TextPrompt`, `AS:1028`): title, hint, initial text and what OK does. The texts are
    /// messages translated when shown.
    public struct TextPrompt: Identifiable {
        public let id: Int
        public let title: ContestMessage
        public let hint: ContestMessage
        public let initial: String
        let submit: @MainActor (String) -> Void
    }

    /// A question with OK / Zrušit (`WipeLogConfirmDialog.kt`, the EXIT dialog of `App.kt:276-286`).
    public enum Confirmation: Equatable, Sendable {
        /// WIPELOG / CLEARLOG.
        case wipeLog
        /// Ctrl+D.
        case deleteLast
        /// BYE / EXIT / QUIT.
        case exit
        /// Tools → Clear call history.
        case clearCallHistory
    }

    /// The open text prompt (Kotlin `textPrompt`).
    public private(set) var textPrompt: TextPrompt?
    /// The open confirmation.
    public private(set) var confirmation: Confirmation?
    /// The operator window (Kotlin `showOperatorDialog`, window id `operator`).
    public private(set) var showOperator: Bool = false
    /// Raised when the app should quit (EXITNOW, or EXIT confirmed); the app layer quits through `AppQuit.request`.
    public private(set) var quitRequest: Int = 0
    /// What the wipe and delete confirmations do (wired by the app model).
    @ObservationIgnored var onWipeLog: (@MainActor () -> Void)?
    @ObservationIgnored var onDeleteLast: (@MainActor () -> Void)?
    @ObservationIgnored var onClearCallHistory: (@MainActor () -> Void)?
    @ObservationIgnored private var promptCounter: Int = 0

    @ObservationIgnored private let contest: ContestModel
    @ObservationIgnored private let database: DatabaseModel
    @ObservationIgnored private let config: ConfigModel
    @ObservationIgnored private let status: StatusModel
    @ObservationIgnored private let now: @Sendable () -> Date
    @ObservationIgnored private var work: Task<Void, Never>?

    @ObservationIgnored private let logbook: LogbookModel
    @ObservationIgnored private let operating: OperatingModel
    /// Kotlin `state.clusterConnected` (set by the app: `ClusterSyncModel.connected`).
    @ObservationIgnored var clusterConnected: @MainActor () -> Bool = { false }

    init(contest: ContestModel, database: DatabaseModel, config: ConfigModel, status: StatusModel,
         logbook: LogbookModel, operating: OperatingModel, now: @escaping @Sendable () -> Date) {
        self.contest = contest
        self.database = database
        self.config = config
        self.status = status
        self.logbook = logbook
        self.operating = operating
        self.now = now
    }

    // MARK: - open and close

    public func isOpen(_ window: Window) -> Bool {
        switch window {
        case .startup: return contest.showStartupDialog
        case .newContest: return newContest != nil
        case .contests: return showContestBrowser
        case .databaseNew: return showNewDatabase
        case .databaseOpen: return showOpenDatabase
        case .copyContest: return copyContest != nil
        case .adifRange: return adifRange != nil
        case .dxccOverrides: return dxccOverrides != nil
        case .score3830: return score3830 != nil
        case .operatorLogin: return showOperator
        case .qsoEdit: return qsoEdit != nil
        case .definitionUpdate: return showDefinitionUpdate
        }
    }

    /// The dialogs that should be shown; the main window opens and closes their windows to match.
    public var openDialogs: Set<Window> {
        Set(Window.allCases.filter { isOpen($0) })
    }

    /// Opens the Edit Contact dialog with `model` (a dialog already open is replaced).
    public func openQsoEdit(_ model: QsoEditModel) {
        model.onClose = { [weak self, weak model] in
            guard let self, let model, self.qsoEdit === model else { return }
            self.qsoEdit = nil
        }
        qsoEdit = model
    }

    /// Builds the 3830 window's model (needs the callbook model, wired by the app).
    @ObservationIgnored var makeScoreSubmit: (@MainActor () -> ScoreSubmitModel?)?

    /// The call the „Přiřadit volačku k zemi" window starts with (the one typed in the entry window).
    @ObservationIgnored var prefillCall: @MainActor () -> String = { "" }

    /// The definition update window was closed: a run still going on is cancelled.
    @ObservationIgnored var onDefinitionUpdateClosed: @MainActor () -> Void = {}

    /// Opens or closes a dialog (menu action, a button, the window's close button). Opening resets the window's
    /// state, as Kotlin's `remember` inside a window that is shown again.
    public func setOpen(_ window: Window, _ open: Bool) {
        switch window {
        case .startup:
            contest.showStartupDialog = open
        case .newContest:
            if !open {
                newContest = nil
            } else if newContest == nil {
                let model = NewContestModel(contests: contest.runtime.available, config: config, now: now)
                wireSections(model)
                newContest = model
                loadLastSetup(model)
            }
        case .contests:
            if open && !showContestBrowser {
                browserRows = nil
                // Read here, not from the view: a `Window` scene outlives its closing, so a view `.task` does not
                // run again on the next opening (MCL-151).
                run { await $0.loadBrowser() }
            }
            showContestBrowser = open
        case .databaseNew:
            if open && !showNewDatabase {
                newDatabaseName = ""
            }
            showNewDatabase = open
        case .databaseOpen:
            if open && !showOpenDatabase {
                databaseNames = nil
                // Read here, not from the view (see `.contests`): otherwise the reopened window stays empty.
                run { await $0.loadDatabases() }
            }
            showOpenDatabase = open
        case .copyContest:
            if !open {
                copyContest = nil
            } else if copyContest == nil {
                let model = CopyContestModel(contest: contest, database: database, status: status)
                model.onFinished = { [weak self] in
                    self?.setOpen(.copyContest, false)
                }
                copyContest = model
            }
        case .adifRange:
            if !open {
                adifRange = nil
            } else if adifRange == nil {
                adifRange = AdifRangeModel(logbook: logbook, now: now(), loadAll: { [database] in
                    (try? await database.handle.run { access in
                        try access.service.findAllIncludingDeleted().filter { !$0.deleted }
                    }) ?? []
                })
            }
        case .dxccOverrides:
            if !open {
                dxccOverrides = nil
            } else if dxccOverrides == nil {
                dxccOverrides = DxccOverridesModel(contest: contest, status: status, call: prefillCall())
            }
        case .score3830:
            if !open {
                score3830 = nil
            } else if score3830 == nil {
                score3830 = makeScoreSubmit?()
            }
        case .operatorLogin:
            showOperator = open
        case .definitionUpdate:
            if !open && showDefinitionUpdate { onDefinitionUpdateClosed() }
            showDefinitionUpdate = open
        case .qsoEdit:
            // Opened only with its model (`openQsoEdit`).
            if !open {
                qsoEdit = nil
            }
        }
    }

    // MARK: - reading (once per opening, off the main thread)

    /// The start-up window's Continue label (re-read when the window opens or the database changes).
    public func loadStartup() async {
        startupLabel = await contest.lastContestLabel()
    }

    /// The contest browser's rows.
    public func loadBrowser() async {
        browserRows = await contest.browserRows()
    }

    /// The database names (Kotlin `databaseCatalog.list()`; a failure — a Kotlin crash — shows the error and an
    /// empty list).
    public func loadDatabases() async {
        do {
            databaseNames = try await database.list()
        } catch {
            databaseNames = []
            status.showMessage(ErrorText.message(error))
        }
    }

    // MARK: - actions of the windows

    /// Start-up „Pokračovat: …".
    public func continueLastContest() {
        setOpen(.startup, false)
        run { await $0.contest.continueLastContest() }
    }

    /// Start-up „Nový závod…".
    public func startupNewContest() {
        setOpen(.startup, false)
        setOpen(.newContest, true)
    }

    /// Start-up „Otevřít existující…".
    public func startupOpenContest() {
        setOpen(.startup, false)
        setOpen(.contests, true)
    }

    /// N1MM „Populate all from last log": the setup of the last log opened in this database, read off the main thread.
    private func loadLastSetup(_ model: NewContestModel) {
        run { dialogs in
            await dialogs.contest.refreshRecent()
            guard let last = dialogs.contest.recent.first?.contestId else { return }
            let setup: ContestSetup? = await dialogs.contest.storedSetup(last)
            if dialogs.newContest === model {
                model.lastSetup = setup
            }
        }
    }

    /// The contest calendar's „Vytvořit závod": the new-contest window with the event's definition chosen and its
    /// start and end (UTC) filled in. A contest setup open in that window gives way to the new contest.
    public func openNewContest(definitionId: String, start: Date?, end: Date?) {
        if newContest?.isEditing == true {
            newContest = nil
        }
        setOpen(.newContest, true)
        guard let model = newContest else { return }
        model.select(id: definitionId)
        if let start {
            model.form.startedAt = CalendarListing.formStamp(start)
        }
        if let end {
            model.form.endedAt = CalendarListing.formStamp(end)
        }
    }

    /// File → „Nastavení závodu…" (N1MM: the Contest Setup of an open log): the open contest's setup in the contest
    /// window; OK writes it back to the log. Without an open contest only the status says so.
    public func openContestSetup() {
        guard let id = contest.activeId, let definition = contest.definition else {
            status.show(EntryTexts.noActiveContest)
            return
        }
        let model = NewContestModel(editing: id, definition: definition, setup: contest.activeSetup ?? ContestSetup(),
                                    config: config, now: now)
        model.logOperators = { [weak logbook] in
            logbook?.rows.filter { !$0.deleted }.map(\.operator) ?? []
        }
        wireSections(model)
        newContest = model
    }

    /// The contest dialog's section lists: the data's `multipliers` directory and a reload after a change.
    private func wireSections(_ model: NewContestModel) {
        model.multipliersDir = contest.environment.dataRoot.appendingPathComponent("multipliers")
        model.sectionsChanged = { [weak contest] in
            await contest?.reloadContestData()
        }
    }

    /// N1MM „Delete" in the contest list (after the window's confirmation): the contest is removed, the list re-read.
    public func deleteContest(_ contestId: String) {
        run { dialogs in
            guard await dialogs.contest.deleteContest(contestId) else { return }
            await dialogs.loadBrowser()
        }
    }

    /// New contest „OK": the setup is remembered for the definition (prefill next time), the window closes and the
    /// contest is created and started (Kotlin order). In the edit mode the setup is written to the open log.
    public func confirmNewContest() {
        guard let model = newContest else { return }
        let setup: ContestSetup = model.setup()
        guard let id = model.selectedId else {
            setOpen(.newContest, false)
            return
        }
        if let editing = model.editingContestId {
            let form: NewContestForm = model.form
            config.config.contestSetups[id] = setup
            config.save(failureKey: "Uložení setupu selhalo (%s)")
            setOpen(.newContest, false)
            run { dialogs in
                guard dialogs.contest.activeId == editing else { return }
                if await dialogs.contest.updateSetup({ $0 = form.applied(to: $0) }) {
                    dialogs.status.show("Nastavení závodu uloženo")
                }
            }
            return
        }
        config.config.contestSetups[id] = setup
        config.save(failureKey: "Uložení setupu selhalo (%s)")
        setOpen(.newContest, false)
        run { await $0.contest.createAndStart(definitionId: id, setup: setup) }
    }

    /// A row of the contest browser.
    public func openContest(_ contestId: String) {
        setOpen(.contests, false)
        run { await $0.contest.open(contestId: contestId) }
    }

    /// New database „Založit".
    public func createDatabase() {
        let name: String = newDatabaseName
        setOpen(.databaseNew, false)
        run { await $0.database.create(name) }
    }

    /// A row of the open-database window.
    public func openDatabase(_ name: String) {
        setOpen(.databaseOpen, false)
        run { await $0.database.open(name) }
    }

    /// The first-run dialog chose a directory.
    public func chooseDatabasesDir(_ dir: URL) {
        run { await $0.database.setDatabasesDir(dir) }
    }

    // MARK: - entry dialogs

    /// Opens a text prompt (a newer one replaces an open one, as Kotlin's single `textPrompt`).
    public func prompt(title: ContestMessage, hint: ContestMessage, initial: String,
                       submit: @escaping @MainActor (String) -> Void) {
        promptCounter += 1
        textPrompt = TextPrompt(id: promptCounter, title: title, hint: hint, initial: initial, submit: submit)
    }

    /// OK of the text prompt: the prompt closes, then its action runs with the text.
    public func submitPrompt(_ text: String) {
        guard let open = textPrompt else { return }
        textPrompt = nil
        open.submit(text)
    }

    public func cancelPrompt() {
        textPrompt = nil
    }

    /// Opens a confirmation.
    public func ask(_ question: Confirmation) {
        confirmation = question
    }

    public func cancelConfirmation() {
        confirmation = nil
    }

    /// The confirm button: the dialog closes, then the action runs (`WipeLogConfirmDialog.kt`).
    public func confirm() {
        guard let question = confirmation else { return }
        let emptyLog: Bool = logbook.rows.isEmpty
        if question == .deleteLast && emptyLog {
            // The Kotlin button is disabled on an empty log.
            return
        }
        confirmation = nil
        switch question {
        case .wipeLog:
            onWipeLog?()
        case .deleteLast:
            onDeleteLast?()
        case .exit:
            quitRequest += 1
        case .clearCallHistory:
            onClearCallHistory?()
        }
    }

    /// EXITNOW / QUITNOW: quit without asking.
    public func quitNow() {
        quitRequest += 1
    }

    /// The title of the open confirmation, read when shown (Kotlin reads the log in the composition).
    public var confirmationTitle: ContestMessage? {
        switch confirmation {
        case nil:
            return nil
        case .wipeLog?:
            return ContestMessage("Vymazat celý deník (%s QSO)?", .int(logbook.rows.count))
        case .deleteLast?:
            guard let last = logbook.rows.last else { return ContestMessage("Deník je prázdný") }
            return ContestMessage("Smazat poslední QSO %s?", .string(last.call))
        case .exit?:
            return ContestMessage("Ukončit MacContestLogger?")
        case .clearCallHistory?:
            return ContestMessage("Vymazat call history?")
        }
    }

    /// The text of the open confirmation. WIPELOG adds the cluster note while `clusterConnected` (Kotlin
    /// `state.clusterConnected`: the one-time snapshot of the connection), read when the dialog is shown.
    public var confirmationText: EntryStatus? {
        switch confirmation {
        case nil:
            return nil
        case .wipeLog?:
            let base: EntryStatus = .tr("Smažou se všechna spojení aktuálního deníku a skóre se vynuluje. Akci nelze vzít zpět.")
            return base.appending(NetTexts.wipeNote(connected: clusterConnected()))
        case .deleteLast?:
            return .tr("Spojení se odstraní z deníku a skóre se přepočítá.")
        case .exit?:
            return .tr("Deník je uložený průběžně, nic se neztratí.")
        case .clearCallHistory?:
            return .tr("Soubor call history se přepíše prázdným (zůstanou jen záhlaví sloupců), jeho kopie se uloží vedle něj jako <soubor>.bak-<čas UTC>. Znovu ho naplní Nástroje → Aktualizovat call history z deníku.")
        }
    }

    /// The confirm button's label (Kotlin wrote "Vymazat" / "Smazat" outside `tr`; translated here).
    public var confirmationButton: ContestMessage? {
        switch confirmation {
        case nil: return nil
        case .wipeLog?: return ContestMessage("Vymazat")
        case .deleteLast?: return ContestMessage("Smazat")
        case .exit?: return ContestMessage("Ukončit")
        case .clearCallHistory?: return ContestMessage("Vymazat")
        }
    }

    /// Whether the confirm button is enabled (Ctrl+D on an empty log: disabled).
    public var confirmationEnabled: Bool {
        confirmation != .deleteLast || !logbook.rows.isEmpty
    }

    /// Opens the operator window (OPON without a call, Ctrl+O).
    public func openOperator() {
        showOperator = true
    }

    public func closeOperator() {
        showOperator = false
    }

    /// „Přihlásit" of the operator window: `setOperator(call, persist)`.
    public func confirmOperator(call: String, persist: Bool) {
        showOperator = false
        operating.setOperator(call, persist: persist)
    }

    /// Waits for the actions started here (tests).
    func settle() async {
        while let task = work {
            await task.value
            if task == work {
                return
            }
        }
    }

    /// The actions run one after another (Kotlin runs them synchronously on the UI thread).
    private func run(_ body: @escaping @MainActor (DialogsModel) async -> Void) {
        let previous: Task<Void, Never>? = work
        work = Task { [weak self] in
            await previous?.value
            guard let self else { return }
            await body(self)
        }
    }
}

/// The two lines of a contest-browser row (Kotlin `ContestBrowser.kt`; program output, not translated).
public enum ContestBrowserText {

    /// `"${name}  (${year})"` — a missing name is Kotlin's `null`.
    public static func title(_ row: ContestBrowserRow) -> String {
        (row.name ?? "null") + "  (" + row.year + ")"
    }

    /// `"${dateRange} · ${qsoCount} QSO · ${bands} · ${category} · ${power}"`.
    public static func detail(_ row: ContestBrowserRow) -> String {
        let parts: [String] = [row.dateRange, String(row.qsoCount) + " QSO", row.bands, row.category, row.power]
        return parts.joined(separator: " · ")
    }
}
