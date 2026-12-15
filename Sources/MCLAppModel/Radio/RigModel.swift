import Foundation
import MCLCore
import Observation
import os

/// The rigs of v1.1.1 (`AppState.cat1`/`cat2`/`cat`, `CatConnection`; `AS:130-143`, `CC:32-172`) and what the entry
/// windows do with them: tuning (`RigModel+Tuning.swift`), VFO B, split, RIT, SO2V/SO2R and antennas
/// (`RigModel+Vfo.swift`).
///
/// The state (`tuning`, `rit`, `vfo`, the antenna, the status) changes synchronously on the main actor in
/// Kotlin's order; every CAT call goes to the rig's `RigLane` (one serial thread per rig, so commands keep their
/// order) and its result comes back asynchronously. The main actor never calls a `CatSession` getter: it reads
/// `cat1`/`cat2`, the mirrors that `onChange` fills (posted to the main queue in order).
@Observable @MainActor
public final class RigModel {

    /// The mirror of rig 1's session (Kotlin `cat1.state`/`status`/`connected`).
    public private(set) var cat1 = CatSession.Snapshot()
    /// The mirror of rig 2's session (SO2R).
    public private(set) var cat2 = CatSession.Snapshot()
    /// The rigs (0 = rig 1, 1 = rig 2) whose band map radio problem alert shows (N1MM „Radio Problem").
    public internal(set) var radioProblems: Set<Int> = []
    /// The last contact (a polled state) with each rig, for the radio problem alert.
    @ObservationIgnored var lastContact: [Int: Date] = [:]
    /// The scheduled radio problem check of each rig.
    @ObservationIgnored var problemChecks: [Int: Task<Void, Never>] = [:]
    /// The clock of the radio problem alert (tests set it).
    @ObservationIgnored var clock: @MainActor () -> Date = { Date() }
    /// `tunedFreqHz`, `previousFreqHz`, `lastFreqOnBand`, `antennaBand`.
    public internal(set) var tuning = TuningState()
    /// `ritHz` (the last value the rig accepted).
    public internal(set) var rit = RitState()
    /// SO1V / SO2V / SO2R, the active VFO, the VFOs' frequencies, SO2R stereo.
    public internal(set) var vfo: VfoState
    /// `currentAntenna` and its identity (rules (a)–(c)).
    public internal(set) var antenna = AntennaApply()
    /// N1MM `{AUXANTSEL nn}`: the antenna it selected last (announced in the UDP RadioInfo).
    public internal(set) var auxAntenna: AntennaEntry?
    /// N1MM `{ANTRXnTOGGLE}`: the port and RX antenna state per rig index.
    @ObservationIgnored var macroAntenna: [Int: MacroAntennaState] = [:]
    /// N1MM Alt+F12 / Ctrl+Alt+D: the sub receiver (dual watch) last set per rig index.
    @ObservationIgnored var subReceiver: [Int: Bool] = [:]
    /// N1MM `{ACTIVEAUDIO…}` / `{INACTIVEAUDIO…}`: the AF mute last set per rig index.
    @ObservationIgnored var macroMuted: [Int: Bool] = [:]
    /// The pause before the next keying after the transmit focus moved (N1MM radio swap lead + tail time, SO2R).
    @ObservationIgnored var pendingSwapDelayMs: Int = 0
    /// The tail part of it: OTRSP `TX` waits this long after an interrupted transmission.
    @ObservationIgnored var pendingSwapTailMs: Int = 0
    /// The transmit focus moved to the other radio (wired to the keyer: each radio keeps its CW speed).
    @ObservationIgnored var onTxSwap: @MainActor () -> Void = {}
    /// The entry focus moved to window `index` (wired to the operating model: each window's Run/S&P).
    @ObservationIgnored var onFocusMoved: @MainActor (Int) -> Void = { _ in }
    /// Kotlin `focusVfoRequest`: the entry window `vfo` takes the focus (the view clears it).
    public var focusVfoRequest: Int?
    /// With `focusVfoRequest`: the caret goes after the call's text instead of selecting it (typing that came from
    /// another window continues there).
    @ObservationIgnored public var focusCaretAtEnd: Bool = false
    /// N1MM „Grab Focus From Other Apps When Radio Is Tuned": the entry window that brings the app to the front
    /// after its radio was tuned by the operator (the view acts and clears it); `nil` = none.
    public var focusGrabRequest: FocusGrabRequest?
    /// Tells the operator's tuning from the app's (`RadioTuneDetector`).
    @ObservationIgnored var tuneDetector = RadioTuneDetector()
    @ObservationIgnored var focusGrabCounter = 0

    /// The shared live mode mapping of both rigs.
    @ObservationIgnored public let modeStore = HamlibModeStore()
    @ObservationIgnored let lanes: [RigLane]
    @ObservationIgnored let config: ConfigModel
    /// What this build may do: without its own `rigctld` every rig is a running one.
    @ObservationIgnored var features: PlatformFeatures = .direct
    @ObservationIgnored let status: StatusModel
    @ObservationIgnored let language: LanguageModel
    @ObservationIgnored let contest: ContestModel
    @ObservationIgnored let dialogs: DialogsModel
    @ObservationIgnored let windows: WindowsModel
    @ObservationIgnored let peripherals: PeripheralsModel
    @ObservationIgnored public let rotator: RotatorModel
    @ObservationIgnored let catLog: CatTrafficLog
    /// The language and the transverters for the sessions' threads.
    @ObservationIgnored private let shared: SharedRigSettings
    /// The entry windows that follow the rig (weak; the VFO B window joins later).
    @ObservationIgnored private var entries: [WeakEntry] = []
    /// The call typed in the active entry window (Kotlin `typedCall`, the antenna's azimuth).
    @ObservationIgnored var typedCall: @MainActor () -> String = { "" }
    /// The typed station's grid: the contest's grid field, else the call history's grid (`nil` = unknown). With it
    /// the bearing goes from my grid to that grid instead of the country's centre (VHF).
    @ObservationIgnored var typedGrid: @MainActor () -> String? = { nil }
    /// `cwKeyer?.close(); cwKeyer = null` of `resetInterfaces` (the keyer).
    @ObservationIgnored public var resetKeyer: @MainActor () -> Void = {}
    /// The keyer's release before a user disconnect of rig `index` (a CAT carrier, a voice message's PTT).
    @ObservationIgnored var keyerRelease: @MainActor (Int) -> Void = { _ in }
    /// Run on a rig's connect thread with every fresh connection, before its first poll (wired by the app to the
    /// keyer: a PTT release still owed to that rig goes out first).
    @ObservationIgnored let connectRelease = ConnectReleaseHook()
    /// Kotlin `autoSplitActive`: the split was turned on by a spot (only such a split is turned off by the next).
    @ObservationIgnored var autoSplitActive = false
    /// N1MM Ctrl+S with split on: the receive frequency to come back to while listening on the transmit one.
    @ObservationIgnored var splitListenReturnHz: Int64?
    /// The rig that got the footswitch PTT on (the release goes to the same rig even after a VFO switch).
    @ObservationIgnored var footswitchPttRig: Int?
    /// The rig a plugin's `tx.ptt` keyed (`nil` = none).
    public internal(set) var pluginPttRig: Int?
    /// Rigs that lost their connection while a plugin's PTT was on: `T 0` goes out first when they connect again.
    /// Rigs whose plugin PTT release is not confirmed yet (no `T 0` got through): plugins key nothing meanwhile and
    /// the main window warns until one does.
    public internal(set) var pluginPttOwed: Set<Int> = []
    /// The `rigctld` each rig was last connected to (a release or a plugin's own CAT connection goes there).
    @ObservationIgnored var rigEndpoints: [Int: RigEndpoint] = [:]
    /// Releases over a fresh connection still running (the quit waits for them).
    @ObservationIgnored var pendingReleases: [Int: Task<Void, Never>] = [:]
    @ObservationIgnored var nextRelease = 0
    /// A test seam: called right before the quit disconnects the rigs.
    @ObservationIgnored var beforeShutdownDisconnect: (@MainActor () -> Void)?
    /// Plugins' raw CAT goes over a connection of its own, never the operator's lane.
    @ObservationIgnored var pluginCat: PluginCatChannel?
    /// Told whenever a plugin's PTT was released (Esc, a disconnect, the quit, the plugin model itself).
    @ObservationIgnored public var onPluginPttReleased: (@MainActor () -> Void)?
    /// Told when the operator stops transmissions (Esc), before anything is released.
    @ObservationIgnored public var onOperatorStop: (@MainActor () -> Void)?
    /// The active rig's split went on or off (program announcements for blind operators); not called for the first
    /// state after a connect.
    @ObservationIgnored public var onSplitChanged: (@MainActor (Bool) -> Void)?
    /// Raised by every release and operator stop: plugin CAT commands queued before it are dropped, so a safety
    /// `T 0` never waits behind them.
    let pluginCatEpoch = OSAllocatedUnfairLock(initialState: 0)
    /// The plugin-PTT release epoch of each rig: raised by every release requested for it. A plugin `T 1` carries
    /// its rig's epoch and is dropped right before it is written when a release came since; a `T 0` confirms only
    /// the epoch it was sent for.
    let pluginKeyEpochs = OSAllocatedUnfairLock(initialState: [Int: Int]())
    /// Rigs whose release waits for the operator's own transmission on them to end (its `T 0` would cut it).
    @ObservationIgnored var pluginReleaseDeferred: Set<Int> = []
    /// Unanswered plugin `T 1`s per rig whose connection is still read (`PttKeyDrain`): no other `T 0` confirms meanwhile.
    @ObservationIgnored var keyDrains: [Int: Int] = [:]
    /// Rigs whose unanswered plugin `T 1` never answered at all: confirmed only by the operator's „Uvolnit znovu".
    @ObservationIgnored var keyDrainUnknown: Set<Int> = []
    /// Rigs whose release could not be confirmed after the quick retries: the warning offers „Uvolnit znovu".
    public internal(set) var pluginPttCannotConfirm: Set<Int> = []
    /// Whether each rig was connected at its last snapshot (only transitions act).
    @ObservationIgnored var rigConnected: [Int: Bool] = [:]
    /// Rigs with a release retry scheduled.
    @ObservationIgnored var releaseRetryScheduled: Set<Int> = []
    /// The slow retry of a refused plugin release, while the rig stays connected.
    @ObservationIgnored var releaseSlowRetryMs = 10_000
    /// The longest a plugin release waits for the operator's own transmission (the plugin PTT time limit; wired by
    /// the app model).
    @ObservationIgnored var pluginReleaseDeferralLimitMs: @MainActor () -> Int = { 30_000 }
    /// Whether the operator's voice, CW or tune keys rig `index` (wired by the app model).
    @ObservationIgnored var operatorKeying: @MainActor (Int) -> Bool = { _ in false }
    /// Plugin `T 1`s queued or on their way, per rig: a fresh-connection `T 0` sent while one is pending may be
    /// overtaken by it and never confirms a release.
    @ObservationIgnored var pluginKeysInFlight: [Int: Int] = [:]
    /// Lane `T 0` retries of an unconfirmed release, per rig.
    @ObservationIgnored var releaseAttempts: [Int: Int] = [:]
    /// How many quick retries a failed lane `T 0` gets (after 0.5, 1, 1.5 s …) before the slow ones.
    @ObservationIgnored var releaseRetries = 3
    /// Rigs with a plugin's raw CAT command on their lane right now (a release closes that connection first).
    /// The last resort of a plugin PTT release: `T 0` over a fresh connection to the rig's `rigctld` (host, port);
    /// `true` = sent. Never connects under `MCL_INERT_HARDWARE`.
    @ObservationIgnored var freshPttRelease: @Sendable (String, Int) -> Bool = { _, _ in false }
    /// Set when the quit starts releasing the transmitter: a footswitch press is refused from then on (a release
    /// edge still releases), so nothing keys a rig after the transmit-release milestone.
    @ObservationIgnored var transmitClosed = false
    /// The pileup simulator refuses the footswitch PTT while it starts or runs (a status text; a
    /// release is never gated); wired by the app model to `TxPorts.rigKeyingGate`.
    @ObservationIgnored var keyingGate: @MainActor () -> EntryStatus? = { nil }
    /// The footswitch keyed or released the PTT (the network interlock announces it); wired by the app.
    @ObservationIgnored var footswitchKeyed: @MainActor () -> Void = {}
    /// The spot buffer and the exchange prediction of `tuneToSpot` (wired by the app).
    @ObservationIgnored var spotSources = SpotSources()
    /// What the CAT connection test touches (MCL-147).
    @ObservationIgnored let catTest: CatConnectionTest.Environment
    /// The last connection test's steps (`nil` = not run) and whether one runs now.
    public internal(set) var connectionTestSteps: [CatConnectionTest.Step]?
    public internal(set) var connectionTestRunning = false

    struct Dependencies {
        let hardware: HardwarePorts
        let catLog: CatTrafficLog
        let config: ConfigModel
        let status: StatusModel
        let language: LanguageModel
        let contest: ContestModel
        let dialogs: DialogsModel
        let windows: WindowsModel
        let peripherals: PeripheralsModel
        let rotator: RotatorModel
    }

    init(_ dependencies: Dependencies) {
        catTest = dependencies.hardware.catTest
        if !dependencies.hardware.isInert {
            pluginCat = PluginCatChannel(log: dependencies.catLog)
            freshPttRelease = { host, port in
                guard let client = try? RigctldClient(host: host, port: port, timeoutMs: 1_000,
                                                      log: dependencies.catLog) else { return false }
                defer { client.close() }
                return (try? client.setPtt(false)) != nil
            }
        }
        config = dependencies.config
        status = dependencies.status
        language = dependencies.language
        contest = dependencies.contest
        dialogs = dependencies.dialogs
        windows = dependencies.windows
        peripherals = dependencies.peripherals
        rotator = dependencies.rotator
        catLog = dependencies.catLog
        vfo = VfoState(radioMode: dependencies.config.config.radioMode)
        let shared = SharedRigSettings(translator: dependencies.language.translator,
                                       transverters: dependencies.config.config.transverters)
        self.shared = shared
        let mirror = MirrorSink()
        var built: [RigLane] = []
        for index in 0..<2 {
            let transverters: @Sendable () -> [TransverterEntry]
            if index == 0 {
                transverters = { shared.transverters }
            } else {
                transverters = { [] }
            }
            let provider: HamlibModeProvider = modeStore.provider
            let hooks = CatHooks(
                index: index, transverters: transverters, modes: provider, log: dependencies.catLog,
                translate: { key in shared.translate(key) },
                onChange: { snapshot in mirror.post(index, snapshot) },
                onUnexpectedError: { error in mirror.unexpected(index, error) })
            let cat: any CatPort = dependencies.hardware.makeCat(hooks)
            let connectRelease: ConnectReleaseHook = self.connectRelease
            cat.setOnConnected { rig in
                connectRelease.run(index, rig)
            }
            built.append(RigLane(cat: cat, name: "rig-\(index + 1)"))
        }
        lanes = built
        mirror.model = self
        observeShared()
    }

    // MARK: - the mirrors

    /// The snapshot of the rig the entry window `vfo` works with (Kotlin `catFor(vfo)`).
    public func snapshot(vfo index: Int) -> CatSession.Snapshot {
        vfo.catIndex(for: index) == 1 ? cat2 : cat1
    }

    /// The active rig's snapshot (Kotlin `cat`).
    public var active: CatSession.Snapshot {
        vfo.activeCatIndex == 1 ? cat2 : cat1
    }

    /// Kotlin `cat.state`.
    public var activeState: RigState? {
        active.state
    }

    /// Kotlin `catFor(vfo).connected`.
    public func connected(vfo index: Int) -> Bool {
        snapshot(vfo: index).connected
    }

    /// Kotlin `state.cat.connected` (`SettingsServices.catConnected`).
    public var catConnected: Bool {
        active.connected
    }

    /// Kotlin `catFor(vfo).status`: the message, or `tr("TRX odpojen")` translated when shown.
    public func status(vfo index: Int) -> String {
        snapshot(vfo: index).statusMessage ?? language.tr(CatSession.disconnectedText)
    }

    /// The active rig's status (the status line's fallback, Kotlin `state.cat.status`).
    public var activeStatus: String {
        status(vfo: vfo.activeVfo)
    }

    /// The lane of the active rig (Kotlin `cat`).
    var activeLane: RigLane {
        lanes[vfo.activeCatIndex]
    }

    fileprivate func applySnapshot(_ index: Int, _ snapshot: CatSession.Snapshot) {
        diagnose(index, before: index == 0 ? cat1 : cat2, after: snapshot)
        let previous: RigState? = index == 0 ? cat1.state : cat2.state
        if index == 0 {
            cat1 = snapshot
        } else {
            cat2 = snapshot
        }
        pluginPttConnectionChanged(index, connected: snapshot.connected)
        radioContact(index, snapshot)
        radioTuned(index, previous: previous?.freqHz, now: snapshot.state?.freqHz)
        // Kotlin `LaunchedEffect(state.cat.state, …)`: only a different state of the active rig is followed.
        if index == vfo.activeCatIndex && previous != snapshot.state {
            notifyEntries { $0.followRig() }
        }
        if index == vfo.activeCatIndex, let before = previous, let now = snapshot.state, before.split != now.split {
            onSplitChanged?(now.split)
        }
    }

    /// An error Kotlin does not catch in `connect` (it escapes the coroutine): shown and written to the CAT log.
    fileprivate func unexpected(_ message: String) {
        status.showVerbatim(message)
        try? catLog.info(message)
    }

    // MARK: - connection

    /// Kotlin `rigConfigFor(vfo)`: rig 2's configuration only for VFO B in SO2R.
    public func rigConfig(vfo index: Int) -> RigConfig {
        rigSettings(vfo.catIndex(for: index))
    }

    /// The configuration of rig `index` (0 or 1) as this build can use it.
    func rigSettings(_ index: Int) -> RigConfig {
        features.effective(index == 1 ? config.config.rig2 : config.config.rig)
    }

    /// The LED / „TRX" of an entry window: `catFor(vfo).toggle(rigConfigFor(vfo))`. Pressed again during
    /// „Připojuji…" it cancels that connect and waits for it (Kotlin could start a second daemon then).
    public func toggle(vfo index: Int) {
        let rc: RigConfig = rigConfig(vfo: index)
        let rig: Int = vfo.catIndex(for: index)
        releaseBeforeUserDisconnect(onRig: rig)
        lanes[rig].run { cat in
            if cat.isConnecting {
                cat.disconnectCancellingConnect(nil)
            } else {
                cat.toggle(rc)
            }
        }
    }

    /// The reconnect after Settings (`CD:609-611`, `SettingsServices.reconnectCat`): the **active** rig with
    /// `config.rig` (in SO2R with rig 2 active, rig 2 gets rig 1's configuration, as in Kotlin).
    public func reconnect(disconnectFirst: Bool) {
        let rc: RigConfig = rigSettings(0)
        let message: String = language.tr("překonfigurováno")
        releaseBeforeUserDisconnect(onRig: vfo.activeCatIndex)
        activeLane.run { cat in
            if disconnectFirst {
                cat.disconnectCancellingConnect(message)
            } else if cat.isConnecting {
                // A connect still running would otherwise race the new one (and its daemon).
                cat.disconnectCancellingConnect(nil)
            }
            cat.connect(rc)
        }
    }

    /// `cat.disconnect("scan")` before a rig scan (`HW:221`): the active rig, awaited — the scan opens the serial
    /// port itself, so a connect in flight is cancelled and waited for too.
    public func disconnectForScan(reason: String) async {
        let lane: RigLane = activeLane
        releaseBeforeUserDisconnect(onRig: vfo.activeCatIndex)
        lane.run { cat in
            cat.disconnectCancellingConnect(reason)
        }
        await lane.settle()
    }

    /// Kotlin `resetInterfaces()` (`AS:2106-2115`): only rig 1 reconnects (not rig 2, not OTRSP) and the CW
    /// keyer is dropped; `"reset"` is the verbatim disconnect message.
    public func resetInterfaces() {
        let wasConnected: Bool = cat1.connected
        let rc: RigConfig = rigSettings(0)
        if wasConnected {
            releaseBeforeUserDisconnect(onRig: 0)
            lanes[0].run { cat in
                cat.disconnectCancellingConnect(RigTexts.resetDisconnect)
            }
        }
        resetKeyer()
        if wasConnected {
            lanes[0].run { cat in
                cat.connect(rc)
            }
        }
        show(RigTexts.interfacesReset(wasConnected: wasConnected))
    }

    /// Kotlin `applyModeSettings()` (`AS:2362-2364`): Digital Modes / RTTY AFSK into the shared mapping.
    public func applyModeSettings() {
        modeStore.configure(dataMode: Mode.from(adif: config.config.dataMode), rttyAfsk: config.config.rttyAfsk,
                            digiRadioMode: config.config.digiRadioMode)
    }

    /// Kotlin `loggedMode(radio, freqHz)` (`AS:2366-2370`): the mode to log by Mode Control.
    public func loggedMode(_ radio: Mode?, freqHz: Int64) -> Mode? {
        let app: AppConfig = config.config
        let rule: ModeControl.Rule = ModeControl.Rule(rawValue: app.modeRule) ?? .radio
        return ModeControl.loggedMode(rule, radio: radio, bandplan: bandPlanCategory(freqHz),
                                      always: Mode.from(adif: app.modeAlways))
    }

    /// Kotlin `contest.bandPlanCategory(freqHz)`: the band plan of my region (by my call's continent).
    func bandPlanCategory(_ freqHz: Int64) -> BandPlan.ModeCategory? {
        let continent: String? = contest.runtime.dxccLookup?.resolve(config.config.station.call)?.primaryContinent
        let region = BandPlan.IaruRegion.forContinent(continent)
        return contest.environment.bandPlan.modeAt(freqHz, region)
    }

    /// Kotlin `tuneStepHz(mode)` (`AS:2373-2376`).
    public func tuneStepHz(_ mode: Mode) -> Int64 {
        TuningState.tuneStepHz(mode, cwHz: config.config.tuneStepCwHz, ssbHz: config.config.tuneStepSsbHz)
    }

    /// Before a user-initiated disconnect of rig `index` (the LED, a reconnect, the reset, a scan): the keyer's carrier
    /// or voice PTT and a held footswitch PTT on that rig are released — `T 0` is queued on its lane ahead of the
    /// disconnect, so the rig never stays keyed.
    func releaseBeforeUserDisconnect(onRig index: Int) {
        keyerRelease(index)
        releaseFootswitchPtt(onRig: index)
        releasePluginPtt(onRig: index)
    }

    // MARK: - the entry windows

    private struct WeakEntry {
        weak var entry: EntryModel?
    }

    /// An entry window follows the rig (the main entry at start-up, the VFO B window when it is created).
    public func attach(_ entry: EntryModel) {
        entries.removeAll { $0.entry == nil || $0.entry === entry }
        entries.append(WeakEntry(entry: entry))
        entry.rig = self
    }

    /// The other entry window shown next to `entry` (SO2V / SO2R), `nil` without two entry windows.
    func otherEntry(than entry: EntryModel) -> EntryModel? {
        guard vfo.twoEntryWindows else { return nil }
        return entries.compactMap(\.entry).first { $0 !== entry && $0.vfo != entry.vfo && $0.isWindowShown }
    }

    func notifyEntries(_ body: (EntryModel) -> Void) {
        for holder in entries {
            if let entry = holder.entry {
                body(entry)
            }
        }
    }

    // MARK: - shutdown

    /// Waits for the work queued on both lanes (tests).
    func settle() async {
        for lane in lanes {
            await lane.settle()
        }
        await settlePluginReleases()
    }

    /// Waits for the releases over a fresh connection still running.
    func settlePluginReleases() async {
        for task in pendingReleases.values {
            await task.value
        }
    }

    /// Quit: a footswitch PTT still held is released first, then **both** rigs disconnect with
    /// `tr("ukončeno")` (Kotlin only the active one), cancelling a connect in flight and waiting for it, so no
    /// `rigctld` or poller survives the quit.
    func shutdown() async {
        releaseFootswitchPtt()
        releasePluginPtt(stoppingEverything: true)
        // A plugin release over a fresh connection gets through before the rigs (and a launched rigctld) go; each
        // such connection gives up after 1 s.
        await settlePluginReleases()
        pluginCatIdle()
        beforeShutdownDisconnect?()
        let message: String = language.tr("ukončeno")
        for lane in lanes {
            lane.run { cat in
                cat.disconnectCancellingConnect(message)
            }
        }
        await settle()
    }

    // MARK: - helpers

    func show(_ message: EntryStatus) {
        status.showJoined(message.parts, separator: "")
    }

    /// The translator and the transverter table follow the app (the sessions read them on their own threads).
    private func observeShared() {
        withObservationTracking {
            _ = language.translator
            _ = config.config.transverters
        } onChange: { [weak self] in
            MainHop.post {
                guard let self else { return }
                self.shared.update(translator: self.language.translator,
                                   transverters: self.config.config.transverters)
                self.observeShared()
            }
        }
    }
}

/// What the CAT sessions read on their own threads: the UI language (`tr` of their texts) and rig 1's transverters.
final class SharedRigSettings: Sendable {
    private struct State {
        var translator: Translator
        var transverters: [TransverterEntry]
    }

    private let state: OSAllocatedUnfairLock<State>

    init(translator: Translator, transverters: [TransverterEntry]) {
        state = OSAllocatedUnfairLock(initialState: State(translator: translator, transverters: transverters))
    }

    func update(translator: Translator, transverters: [TransverterEntry]) {
        state.withLock { $0 = State(translator: translator, transverters: transverters) }
    }

    func translate(_ key: String) -> String {
        state.withLock { $0.translator }.translate(key)
    }

    var transverters: [TransverterEntry] {
        state.withLock { $0.transverters }
    }
}

/// The sessions' callbacks → the main actor, in the order they came (`MainHop.post` = the main queue's FIFO).
private final class MirrorSink: @unchecked Sendable {
    private let lock = NSLock()
    private weak var target: RigModel?

    var model: RigModel? {
        get { lock.withLock { target } }
        set { lock.withLock { target = newValue } }
    }

    func post(_ index: Int, _ snapshot: CatSession.Snapshot) {
        let model: RigModel? = self.model
        MainHop.post {
            model?.applySnapshot(index, snapshot)
        }
    }

    func unexpected(_ index: Int, _ error: any Error) {
        let model: RigModel? = self.model
        let message: String = ErrorText.message(error)
        MainHop.post {
            model?.unexpected(message)
        }
    }
}

/// The hook a rig's connect thread runs with a fresh connection (rig index, the new rig), set once by the app.
final class ConnectReleaseHook: Sendable {
    private let hook = OSAllocatedUnfairLock<(@Sendable (Int, any RigController) -> Void)?>(initialState: nil)

    func set(_ body: @escaping @Sendable (Int, any RigController) -> Void) {
        hook.withLock { $0 = body }
    }

    func run(_ index: Int, _ rig: any RigController) {
        hook.withLock { $0 }?(index, rig)
    }
}
