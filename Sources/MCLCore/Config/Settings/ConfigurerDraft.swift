/// Working copy of the configuration for the Settings window — `ConfigurerDraft` (`ui/configurer/ConfigurerDraft.kt:
/// 23-317`). The window edits the draft; the configuration changes only on OK (`applied(to:now:)`), Cancel drops it.
///
/// Fields and their initial texts match Kotlin one by one: numbers as `toString()` text, `repeatSeconds` as
/// `String.format(Locale.US, "%.1f")`, `contestDataDir` as the configured directory or the default one. Kotlin reads
/// the band plan and the digi frequencies in the constructor from the **old** `contestDataDir`; Swift takes them as
/// arguments so that the caller reads the files off the main thread.
///
/// Stored properties start from neutral values and are filled per group in the initializer (short expressions).
public struct ConfigurerDraft: Sendable, Equatable {

    // MARK: Hardware (rig / rigctld) — `CD:24-37`

    public var rigMode: ConnectionMode = .launchDaemon
    public var rigModel: Int = 0
    public var rigModelLabel: String = ""
    public var device: String = ""
    public var baud: Int = 0
    public var dataBits: Int = 0
    public var stopBits: Int = 0
    public var parity: SerialParity = .none
    public var flow: FlowControl = .auto
    public var dtr: PinState = .unset
    public var rts: PinState = .unset
    public var host: String = ""
    public var rigPort: String = ""
    /// N1MM per-radio options (`RigConfig.civAddress` … `timeoutSeconds`).
    public var civAddress: String = ""
    public var pollRate: PollRate = .normal
    public var reverseCw: Bool = false
    public var muteMicOnVoice: Bool = false
    public var subReceiverOn: Bool = false
    public var rigTimeout: String = ""
    /// N1MM „Use Reverse CW Radio 2" (SO2R rig 2).
    public var rig2ReverseCw: Bool = false

    // MARK: Station — `CD:39-62` (latitude/longitude are derived from the locator, `gridLatLon`)

    public var call: String = ""
    public var `operator`: String = ""
    public var grid: String = ""
    public var name: String = ""
    public var address1: String = ""
    public var address2: String = ""
    public var city: String = ""
    public var stateRegion: String = ""
    public var zip: String = ""
    public var country: String = ""
    public var cqZone: String = ""
    public var ituZone: String = ""
    public var license: String = ""
    public var stationTxRx: String = ""
    public var power: String = ""
    public var antenna: String = ""
    public var antHeight: String = ""
    public var asl: String = ""
    public var arrlSection: String = ""
    public var roverQth: String = ""
    public var club: String = ""
    public var email: String = ""

    // MARK: Cluster (network multi-op log) — `CD:64-76`

    public var clusterEnabled: Bool = false
    public var brokerHost: String = ""
    public var clusterPort: String = ""
    public var username: String = ""
    public var password: String = ""
    public var stationId: String = ""
    public var tls: Bool = false
    public var shareSpots: Bool = false
    public var interlock: Interlock.Scope = .none
    public var serialServer: Bool = false
    public var stationType: OperatingGuard.StationType = .none
    /// N1MM Multi-two Run1/Run2 (`cluster.runNumber`).
    public var runNumber: Int = 0
    /// `cluster.master` / `cluster.timeFromMaster`.
    public var clusterMaster: Bool = false
    public var timeFromMaster: Bool = false
    /// `cluster.interlockLastWins`.
    public var interlockLastWins: Bool = false
    public var ruleEnforcement: OperatingGuard.Enforcement = .warn

    // MARK: DX Cluster — `CD:78-103`

    public var dxFavorites: [DxFavoriteDraft] = []
    /// Blacklist values from `callBlacklist`/`spotterBlacklist` (`BlacklistService.values`).
    public var blacklistedCalls: [String] = []
    public var blacklistedSpotters: [String] = []
    public var spotBufferMinutes: String = ""
    public var wheelStepHz: String = ""
    public var wheelStepShiftHz: String = ""
    public var selfSpotThresholdHz: String = ""
    public var minSkimmers: String = ""
    public var autoSplit: Bool = false
    public var showBandPlan: Bool = false
    public var showUsLicenseLines: Bool = false
    public var callFrame: Bool = false
    public var tuningToleranceCwHz: String = ""
    public var tuningToleranceSsbHz: String = ""
    public var tuningToleranceDigiHz: String = ""
    public var spotModeOnTune: Bool = false
    public var filterCwWideHz: String = ""
    public var filterCwNarrowHz: String = ""
    public var filterSsbWideHz: String = ""
    public var filterSsbNarrowHz: String = ""
    public var filterDigiWideHz: String = ""
    public var filterDigiNarrowHz: String = ""
    public var spotFilter: SpotFilter = .default

    // MARK: HamQTH and QRZ.com — `CD:105-117`

    public var hamQthEnabled: Bool = false
    public var hamQthUsername: String = ""
    public var hamQthPassword: String = ""
    public var hamQthCallModes: [String] = []
    public var hamQthFetchFields: [String] = []
    public var qrzEnabled: Bool = false
    public var qrzUsername: String = ""
    public var qrzPassword: String = ""
    public var qrzCallModes: [String] = []
    public var qrzFetchFields: [String] = []

    // MARK: Band plan and digi frequencies — `CD:119-129`

    public var bandSegments: [BandSegmentDraft] = []
    public var digiChannels: [DigiChannelDraft] = []

    // MARK: Map, keys, contest data — `CD:149-176`

    public var mapScheme: String = ""
    public var mapPolitical: Bool = false
    /// Remapped keys (action id → keys, `""` = no key) — the whole `keyBindings` map.
    public var keyOverrides: [String: String] = [:]
    public var scpFile: String = ""
    public var callHistoryFile: String = ""
    /// Additional call history files merged after `callHistoryFile` (`AppConfig.callHistoryExtraFiles`).
    public var callHistoryExtraFiles: [String] = []
    public var callHistoryLookupEnabled: Bool = true
    public var callHistoryShowUserInfo: Bool = true
    public var scpSuggestionsEnabled: Bool = true
    /// Connect CAT at start when it was connected at the last quit (`AppConfig.catAutoConnect`, MCL-148).
    public var catAutoConnect: Bool = true
    public var nPlusOneEnabled: Bool = true
    /// The online callbook of the entry window's lookup button (`CallbookService.rawValue`).
    public var preferredCallbook: String = CallbookService.hamQth.rawValue
    /// The Dupesheet windows sort each column by suffix.
    public var dupesheetSortBySuffix: Bool = true
    public var ccCabrilloToScp: Bool = false
    public var showSentCw: Bool = false
    /// Shift+PgUp/PgDn CW speed step (WPM), as typed.
    public var cwSpeedStepSecondary: String = ""
    public var clearPrefilledExchange: Bool = false
    public var resetRxAfterRunQso: Bool = false
    /// `AppConfig.autoSendThreshold` as typed.
    public var autoSendThreshold: String = ""
    /// The `{PGUP}`/`{PGDN}` QSY step (kHz), as typed.
    public var macroQsyStepKHz: String = ""
    public var functionKeysPerOperator: Bool = false
    public var clEnabled: Bool = false
    public var clEmail: String = ""
    public var clPassword: String = ""
    public var clCallsign: String = ""
    public var clApiKey: String = ""
    /// `clubLog.ctyEnabled` (Swift only): DXCC from Club Log's `cty.xml`.
    public var clCtyEnabled: Bool = true
    public var srEnabled: Bool = false
    public var srUrl: String = ""
    public var srMinutes: String = ""
    public var srBreakdown: Bool = false
    public var autoBackupMinutes: String = ""
    public var autoBackupKeep: String = ""
    public var autoBackupDir: String = ""
    public var contestDataDir: String = ""

    // MARK: Broadcast, WSJT-X, N1MM, ADIF UDP — `CD:178-200`

    public var bcContactsEnabled: Bool = false
    public var bcContactsTargets: String = ""
    public var bcRadioEnabled: Bool = false
    public var bcRadioTargets: String = ""
    public var bcScoreEnabled: Bool = false
    public var bcScoreTargets: String = ""
    public var bcAppInfoEnabled: Bool = false
    public var bcAppInfoTargets: String = ""
    public var wxReceiveEnabled: Bool = false
    public var wxReceiveBind: String = ""
    public var wxSendEnabled: Bool = false
    public var wxSendTargets: String = ""
    public var nrReceiveEnabled: Bool = false
    public var nrReceiveBind: String = ""
    public var auReceiveEnabled: Bool = false
    public var auReceiveBind: String = ""
    public var bcSpotsEnabled: Bool = false
    public var bcSpotsTargets: String = ""
    public var bcLookupEnabled: Bool = false
    public var bcLookupTargets: String = ""
    public var bcAllQsosEnabled: Bool = false
    public var nrSharePort: Bool = false
    public var auSharePort: Bool = false

    // MARK: Voice keyer, modes, steps, appearance, antennas, rotator, SO2R — `CD:248-289`

    public var vkOutput: String = ""
    public var vkOutput2: String = ""
    public var vkOutputLevel: String = ""
    public var vkInput: String = ""
    public var rxAudio: String = ""
    public var ttsVoice: String = ""
    public var radioMode: String = ""
    public var modeRule: String = ""
    public var modeAlways: String = ""
    public var dataMode: String = ""
    public var rttyAfsk: Bool = false
    public var cwSpeedStep: String = ""
    public var tuneStepCw: String = ""
    public var tuneStepSsb: String = ""
    public var beepOnDupe: Bool = false
    public var themeMode: String = ""
    public var language: String = ""
    public var ntpServer: String = ""
    public var ntpCorrect: Bool = false
    public var themeAccent: String = ""
    /// `colorOverrides`, `fontFamily`, `fixedFontFamily`, `spotTooltips` (Colors, Fonts, Tooltips).
    public var colorOverrides: [String: String] = [:]
    public var fontFamily: String = ""
    public var fixedFontFamily: String = ""
    public var spotTooltips: Bool = true
    /// `digiRadioMode`, `stationPerDatabase`.
    public var digiRadioMode: String = "PKTUSB"
    public var stationPerDatabase: Bool = false
    public var ritClearAfterLog: Bool = false
    public var antennas: [AntennaDraft] = []
    public var antennaViaRig: Bool = false
    /// N1MM „Auto-select antenna based on azimuth" when the call is entered (`RotorSetup.autoAntenna`).
    public var antennaAutoByAzimuth: Bool = false
    public var transverters: [TransverterDraft] = []
    public var footswitchPort: String = ""
    public var footswitchPin: String = ""
    public var footswitchAction: String = ""
    public var rotatorHost: String = ""
    public var rotorUdpHost: String = ""
    public var rotorUdpPort: String = ""
    public var rotorUdpName: String = ""
    public var rotatorPort: String = ""
    public var rig2Host: String = ""
    public var rig2Port: String = ""
    public var otrspPort: String = ""
    /// The protocol of the SO2R controller (`So2rSetup.Controller.rawValue`).
    public var so2rController: String = So2rSetup.Controller.otrsp.rawValue
    public var cwPitch: String = ""
    public var vkPttViaCat: Bool = false
    public var vkPttDelay: String = ""
    public var vkMaxRecord: String = ""
    public var vkWavDir: String = ""
    public var vkLettersPath: String = ""
    public var vkRun: [FunctionKeyDraft] = []
    public var vkSp: [FunctionKeyDraft] = []

    // MARK: Run / S&P, ESM — `CD:291-300`

    public var runAutoSwitch: Bool = false
    public var runOnCqFrequency: Bool = false
    public var repeatSeconds: String = ""
    public var autoReload: Bool = false
    public var esmEnabled: Bool = false
    public var esmSpCallOnce: Bool = false
    public var esmWorkDupes: Bool = false
    /// `esm.nextCallKey` (-1 = none).
    public var esmNextCallKey: Int = -1
    /// The ESM key assignments (`EsmKeyMap.keys` order).
    public var esmKeyMap: [Int] = EsmKeyMap.n1mm.keys
    public var esmSendPartialCalls: Bool = false
    public var esmCallExchangeSeparator: String = " "
    public var repeatMaxMinutes: String = ""
    public var cwStackMessages: Bool = false
    public var callStackOrder: String = CallStack.Order.multsFirst.rawValue
    public var callStackClearOnBandChange: Bool = true
    public var digitalCallStacking: Bool = false
    public var rttyInterface: String = RttyInterface.fldigi.rawValue
    /// `digital.so2rTxLockout`.
    public var so2rTxLockout: String = DigitalTxLockout.off.rawValue
    public var tncType: String = TncType.pk232.rawValue
    public var tncPort: String = ""
    public var tncBaud: Int = 9600
    public var tncTx: String = ""
    public var tncRx: String = ""
    public var tncEsc: String = ""
    public var tinyFskPort: String = ""
    public var wkRttyBaud: Int = 45
    public var wkRttyReverse: Bool = false
    public var wkRttyFskOnKey: Bool = false
    public var diFontName: String = ""
    public var diTextColor: String = ""
    public var diBackgroundColor: String = ""
    public var fldigi2Host: String = "127.0.0.1"
    public var fldigi2Port: Int = 0
    public var extraRx: String = ""
    public var extraRxToGrab: Bool = true
    public var highlightCalls: Bool = true
    public var mirrorDxCall: Bool = true
    public var clearDecodesOnBandChange: Bool = true
    public var jtdxTcpEnabled: Bool = false
    public var jtdxTcpBind: String = "127.0.0.1:52001"
    public var programPath: String = ""
    public var programArgs: String = ""
    public var radio2Id: String = ""
    public var openDecodesOnLaunch: Bool = true
    public var alignRttyHz: Int = 2210
    public var alignOtherHz: Int = 1500
    public var afcOnCq: Bool = false
    public var netWithRunChange: Bool = false
    public var shiftCompEnabled: Bool = false
    public var shiftCompHz: Int = 170
    public var cwIdEnabled: Bool = false
    public var cwIdText: String = "DE {MYCALL}"
    public var diButtonCount: Int = 0
    public var rxOutputToFile: Bool = false
    public var diMessages: [FunctionKeyDraft] = []
    public var grabOrder: String = GrabList.Order.lifo.rawValue
    public var grabNoDupes: Bool = true
    public var grabOnlyScp: Bool = false
    public var grabClearOnQsy: Bool = false
    public var grabClearOnCq: Bool = false
    public var grabSendSpace: Bool = false
    public var grabAddToBandmap: Bool = false
    public var callValidity: String = DigitalCallValidity.combined.rawValue
    public var validateScp: Bool = true
    public var validateCallHistory: Bool = true
    public var validateSpotted: Bool = true
    public var validateLogged: Bool = true
    public var scpGarbageSearch: Bool = false
    public var highlightBackground: Bool = false
    public var nonScrollingRx: Bool = false
    public var pauseOnCallHover: Bool = false
    public var hoverMode: Bool = false
    public var rightClickReturn: Bool = false
    public var sendSpaceOnClick: Bool = false
    public var captionRadioFrequency: Bool = false
    public var autoTrxUpdate: Bool = true
    public var rttyModem: String = "RTTY"
    public var pskModem: String = "BPSK31"

    // MARK: CW keyer and digital modes — `CD:302-317`

    public var cwMethod: CwKeyerConfig.Method = .cat
    public var cwPort: String = ""
    public var cwSpeed: String = ""
    public var cwCutNumbers: Bool = false
    public var cwLeadingZeros: Bool = false
    public var cwCutStyle: CutStyle = .tn
    /// Weight, word spacing and the Winkeyer setup.
    public var cwOptions: CwKeyingOptions = CwKeyingOptions()
    public var cwRun: [FunctionKeyDraft] = []
    public var cwSp: [FunctionKeyDraft] = []
    public var digiEngine: DigitalConfig.Engine = .none
    /// The built-in modem's options as typed.
    public var builtinModem: BuiltinModemSetup {
        get { BuiltinModemSetup(builtinModemSetup) }
        set { builtinModemSetup = newValue.values }
    }
    /// `builtinModemSetup`: the built-in RTTY modem's options (one map, read through `BuiltinModemSetup`).
    public var builtinModemSetup: [String: String] = [:]
    public var fldigiHost: String = ""
    public var fldigiPort: String = ""
    public var digiRun: [FunctionKeyDraft] = []
    public var digiSp: [FunctionKeyDraft] = []

    /// `ConfigurerDraft(config)`. `bandSegments`/`digi` are what Kotlin reads in the constructor
    /// (`BandPlanFile.read`/`DigiFreqFile.read` of the old `contestDataDir ?: default`); `defaultContestDataDir`
    /// is `AppPaths.defaultContestDataDir()` as text.
    public init(
        config: AppConfig, bandSegments: [BandPlanFile.Segment], digi: DigiFreqFile.Table,
        defaultContestDataDir: String
    ) {
        loadHardware(config.rig)
        loadStation(config.station)
        loadCluster(config.cluster)
        loadDxCluster(config.dxCluster)
        loadCallbooks(config)
        self.bandSegments = bandSegments.map { BandSegmentDraft($0) }
        self.digiChannels = digi.channels.map { DigiChannelDraft($0) }
        loadContestData(config, defaultContestDataDir: defaultContestDataDir)
        loadNetwork(config)
        loadOther(config)
        loadRigExtras(config)
        loadVoiceKeyer(config.voiceKeyer)
        loadOperating(config)
        loadKeyers(config)
    }

    /// `addDxFavorite()`: a new favorite with the defaults of `DxClusterFavorite()`.
    public mutating func addDxFavorite() {
        dxFavorites.append(DxFavoriteDraft(DxClusterFavorite()))
    }

    /// Directory the band data are written to on OK (`writeBandData`: `Path.of(contestDataDir.trim())`, the **new**
    /// directory).
    public var bandDataDir: String {
        KotlinText.trim(contestDataDir)
    }

    /// Band plan and digi table written on OK (`writeBandData`, `CD:132-139`): rows that do not convert are dropped.
    public func bandData() -> (segments: [BandPlanFile.Segment], table: DigiFreqFile.Table) {
        let segments: [BandPlanFile.Segment] = bandSegments.compactMap { $0.toSegment() }
        let channels: [DigiFreqFile.Channel] = digiChannels.compactMap { $0.toChannel() }
        return (segments, DigiFreqFile.Table(channels: channels))
    }
}

// MARK: - Initial values per group

extension ConfigurerDraft {

    private mutating func loadHardware(_ rig: RigConfig) {
        rigMode = rig.mode
        rigModel = rig.model
        rigModelLabel = rig.modelLabel
        device = rig.device
        baud = rig.baud
        dataBits = rig.dataBits
        stopBits = rig.stopBits
        parity = rig.parity
        flow = rig.flowControl
        dtr = rig.dtr
        rts = rig.rts
        host = rig.host
        rigPort = String(rig.port)
        civAddress = rig.civAddress
        pollRate = rig.pollRate
        reverseCw = rig.reverseCw
        muteMicOnVoice = rig.muteMicOnVoice
        subReceiverOn = rig.subReceiverOn
        rigTimeout = String(rig.timeoutSeconds)
    }

    private mutating func loadStation(_ station: StationConfig) {
        call = station.call
        `operator` = station.operator
        grid = station.gridSquare
        name = station.name
        address1 = station.address1
        address2 = station.address2
        city = station.city
        stateRegion = station.state
        zip = station.zip
        country = station.country
        cqZone = station.cqZone
        ituZone = station.ituZone
        license = station.license
        stationTxRx = station.stationTxRx
        power = station.power
        antenna = station.antenna
        antHeight = station.antHeight
        asl = station.asl
        arrlSection = station.arrlSection
        roverQth = station.roverQth
        club = station.club
        email = station.email
    }

    private mutating func loadCluster(_ cluster: ClusterConfig) {
        clusterEnabled = cluster.enabled
        brokerHost = cluster.brokerHost
        clusterPort = String(cluster.port)
        username = cluster.username
        password = cluster.password
        stationId = cluster.stationId
        tls = cluster.tls
        shareSpots = cluster.shareSpots
        interlock = cluster.interlock
        serialServer = cluster.serialServer
        stationType = cluster.stationType
        runNumber = cluster.runNumber
        clusterMaster = cluster.master
        timeFromMaster = cluster.timeFromMaster
        interlockLastWins = cluster.interlockLastWins
        ruleEnforcement = cluster.ruleEnforcement
    }

    private mutating func loadDxCluster(_ dx: DxClusterConfig) {
        dxFavorites = dx.favorites.map { DxFavoriteDraft($0) }
        blacklistedCalls = BlacklistService.values(dx.callBlacklist)
        blacklistedSpotters = BlacklistService.values(dx.spotterBlacklist)
        spotBufferMinutes = String(dx.spotBufferMinutes)
        wheelStepHz = String(dx.wheelStepHz)
        wheelStepShiftHz = String(dx.wheelStepShiftHz)
        selfSpotThresholdHz = String(dx.selfSpotThresholdHz)
        minSkimmers = String(dx.minSkimmers)
        autoSplit = dx.autoSplit
        showBandPlan = dx.showBandPlan
        showUsLicenseLines = dx.showUsLicenseLines
        callFrame = dx.callFrame
        tuningToleranceCwHz = String(dx.tuningToleranceCwHz)
        tuningToleranceSsbHz = String(dx.tuningToleranceSsbHz)
        tuningToleranceDigiHz = String(dx.tuningToleranceDigiHz)
        spotModeOnTune = dx.spotModeOnTune
        filterCwWideHz = String(dx.filterCwWideHz)
        filterCwNarrowHz = String(dx.filterCwNarrowHz)
        filterSsbWideHz = String(dx.filterSsbWideHz)
        filterSsbNarrowHz = String(dx.filterSsbNarrowHz)
        filterDigiWideHz = String(dx.filterDigiWideHz)
        filterDigiNarrowHz = String(dx.filterDigiNarrowHz)
        spotFilter = dx.spotFilter
    }

    private mutating func loadCallbooks(_ config: AppConfig) {
        hamQthEnabled = config.hamQth.enabled
        hamQthUsername = config.hamQth.username
        hamQthPassword = config.hamQth.password
        hamQthCallModes = config.hamQth.callModes
        hamQthFetchFields = config.hamQth.fetchFields
        qrzEnabled = config.qrz.enabled
        qrzUsername = config.qrz.username
        qrzPassword = config.qrz.password
        qrzCallModes = config.qrz.callModes
        qrzFetchFields = config.qrz.fetchFields
    }

    private mutating func loadContestData(_ config: AppConfig, defaultContestDataDir: String) {
        mapScheme = config.map.scheme
        mapPolitical = config.map.political
        keyOverrides = config.keyBindings
        scpFile = config.scpFile
        callHistoryFile = config.callHistoryFile
        callHistoryExtraFiles = config.callHistoryExtraFiles
        callHistoryLookupEnabled = config.callHistoryLookupEnabled
        callHistoryShowUserInfo = config.callHistoryShowUserInfo
        scpSuggestionsEnabled = config.scpSuggestionsEnabled
        catAutoConnect = config.catAutoConnect
        nPlusOneEnabled = config.nPlusOneEnabled
        preferredCallbook = config.preferredCallbook
        dupesheetSortBySuffix = config.dupesheetSortBySuffix
        ccCabrilloToScp = config.ccCabrilloToScp
        showSentCw = config.showSentCw
        cwSpeedStepSecondary = String(config.cwSpeedStepSecondary)
        clearPrefilledExchange = config.clearPrefilledExchange
        resetRxAfterRunQso = config.resetRxAfterRunQso
        autoSendThreshold = String(config.autoSendThreshold)
        macroQsyStepKHz = String(config.macroQsyStepKHz)
        functionKeysPerOperator = config.functionKeysPerOperator
        clEnabled = config.clubLog.enabled
        clEmail = config.clubLog.email
        clPassword = config.clubLog.appPassword
        clCallsign = config.clubLog.callsign
        clApiKey = config.clubLog.apiKey
        clCtyEnabled = config.clubLog.ctyEnabled
        srEnabled = config.scoreReportingEnabled
        srUrl = config.scoreReportingUrl
        srMinutes = String(config.scoreReportingMinutes)
        srBreakdown = config.scoreReportingBreakdown
        autoBackupMinutes = String(config.autoBackupMinutes)
        autoBackupKeep = String(config.autoBackupKeep)
        autoBackupDir = config.autoBackupDir
        contestDataDir = config.contestDataDir ?? defaultContestDataDir
    }

    private mutating func loadNetwork(_ config: AppConfig) {
        bcContactsEnabled = config.broadcast.contactsEnabled
        bcContactsTargets = config.broadcast.contactsTargets
        bcRadioEnabled = config.broadcast.radioEnabled
        bcRadioTargets = config.broadcast.radioTargets
        bcScoreEnabled = config.broadcast.scoreEnabled
        bcScoreTargets = config.broadcast.scoreTargets
        bcAppInfoEnabled = config.broadcast.appInfoEnabled
        bcAppInfoTargets = config.broadcast.appInfoTargets
        wxReceiveEnabled = config.wsjtx.receiveEnabled
        wxReceiveBind = config.wsjtx.receiveBind
        wxSendEnabled = config.wsjtx.sendEnabled
        wxSendTargets = config.wsjtx.sendTargets
        nrReceiveEnabled = config.n1mmRecv.receiveEnabled
        nrReceiveBind = config.n1mmRecv.receiveBind
        auReceiveEnabled = config.adifUdp.receiveEnabled
        auReceiveBind = config.adifUdp.receiveBind
        bcSpotsEnabled = config.broadcast.spotsEnabled
        bcSpotsTargets = config.broadcast.spotsTargets
        bcLookupEnabled = config.broadcast.lookupEnabled
        bcLookupTargets = config.broadcast.lookupTargets
        bcAllQsosEnabled = config.broadcast.allQsosEnabled
        nrSharePort = config.n1mmRecv.sharePort
        auSharePort = config.adifUdp.sharePort
    }

    private mutating func loadOther(_ config: AppConfig) {
        vkOutput = config.voiceKeyer.outputDevice
        vkOutput2 = config.voiceKeyer.outputDevice2
        vkOutputLevel = String(config.voiceKeyer.outputLevel)
        vkInput = config.voiceKeyer.inputDevice
        rxAudio = config.rxAudioDevice
        ttsVoice = config.ttsVoice
        radioMode = config.radioMode
        modeRule = config.modeRule
        modeAlways = config.modeAlways
        dataMode = config.dataMode
        rttyAfsk = config.rttyAfsk
        cwSpeedStep = String(config.cwSpeedStep)
        tuneStepCw = String(config.tuneStepCwHz)
        tuneStepSsb = String(config.tuneStepSsbHz)
        beepOnDupe = config.beepOnDupe
        themeMode = config.themeMode
        language = config.language
        ntpServer = config.ntpServer
        ntpCorrect = config.ntpCorrectQsoTime
        themeAccent = config.themeAccent
        colorOverrides = config.colorOverrides
        fontFamily = config.fontFamily
        fixedFontFamily = config.fixedFontFamily
        spotTooltips = config.spotTooltips
        digiRadioMode = config.digiRadioMode
        stationPerDatabase = config.stationPerDatabase
        ritClearAfterLog = config.ritClearAfterLog
    }

    private mutating func loadRigExtras(_ config: AppConfig) {
        antennas = config.antennas.map { AntennaDraft($0) }
        antennaViaRig = config.antennaViaRig
        antennaAutoByAzimuth = config.rotor.autoAntenna
        transverters = config.transverters.map { TransverterDraft($0) }
        footswitchPort = config.footswitchPort
        footswitchPin = config.footswitchPin
        footswitchAction = config.footswitchAction
        rotatorHost = config.rotatorHost
        rotorUdpHost = config.rotorUdpHost
        rotorUdpPort = String(config.rotorUdpPort)
        rotorUdpName = config.rotorUdpName
        rotatorPort = String(config.rotatorPort)
        rig2Host = config.rig2.host
        rig2Port = String(config.rig2.port)
        rig2ReverseCw = config.rig2.reverseCw
        otrspPort = config.otrspPort
        so2rController = config.so2r.controller.rawValue
        cwPitch = String(config.cwPitchHz)
    }

    private mutating func loadVoiceKeyer(_ vk: VoiceKeyerConfig) {
        vkPttViaCat = vk.pttViaCat
        vkPttDelay = String(vk.pttDelayMs)
        vkMaxRecord = String(vk.maxRecordSeconds)
        vkWavDir = vk.wavDir
        vkLettersPath = vk.lettersPath
        vkRun = vk.runMessages.map { FunctionKeyDraft($0) }
        vkSp = vk.spMessages.map { FunctionKeyDraft($0) }
    }

    private mutating func loadOperating(_ config: AppConfig) {
        runAutoSwitch = config.runMode.autoSwitch
        runOnCqFrequency = config.runMode.runOnCqFrequency
        repeatSeconds = JavaFormat.format("%.1f", .double(config.runMode.repeatSeconds))
        autoReload = config.autoReloadLastContest
        esmEnabled = config.esm.enabled
        esmSpCallOnce = config.esm.spCallOnce
        esmWorkDupes = config.esm.workDupes
        esmNextCallKey = config.esm.nextCallKey
        esmKeyMap = config.esm.keyMap
        esmSendPartialCalls = config.esm.sendPartialCalls
        esmCallExchangeSeparator = config.esm.callExchangeSeparator
        repeatMaxMinutes = String(config.runMode.repeatMaxMinutes)
        cwStackMessages = config.cwKeyer.stackMessages
        callStackOrder = config.esm.callStackOrder
        callStackClearOnBandChange = config.esm.callStackClearOnBandChange
        digitalCallStacking = config.digital.digitalCallStacking
        rttyInterface = config.digital.rttyInterface
        so2rTxLockout = config.digital.so2rTxLockout
        tncType = config.digital.tncType
        tncPort = config.digital.tncPort
        tncBaud = config.digital.tncBaud
        tncTx = config.digital.tncTx
        tncRx = config.digital.tncRx
        tncEsc = config.digital.tncEsc
        tinyFskPort = config.digital.tinyFskPort
        wkRttyBaud = config.digital.wkRttyBaud
        wkRttyReverse = config.digital.wkRttyReverse
        wkRttyFskOnKey = config.digital.wkRttyFskOnKey
        diFontName = config.digital.diFontName
        diTextColor = config.digital.diTextColor
        diBackgroundColor = config.digital.diBackgroundColor
        fldigi2Host = config.digital.fldigi2Host
        fldigi2Port = config.digital.fldigi2Port
        extraRx = config.digital.extraRx
        extraRxToGrab = config.digital.extraRxToGrab
        highlightCalls = config.wsjtx.highlightCalls
        mirrorDxCall = config.wsjtx.mirrorDxCall
        clearDecodesOnBandChange = config.wsjtx.clearDecodesOnBandChange
        jtdxTcpEnabled = config.wsjtx.jtdxTcpEnabled
        jtdxTcpBind = config.wsjtx.jtdxTcpBind
        programPath = config.wsjtx.programPath
        programArgs = config.wsjtx.programArgs
        radio2Id = config.wsjtx.radio2Id
        openDecodesOnLaunch = config.wsjtx.openDecodesOnLaunch
        alignRttyHz = config.digital.alignRttyHz
        alignOtherHz = config.digital.alignOtherHz
        afcOnCq = config.digital.afcOnCq
        netWithRunChange = config.digital.netWithRunChange
        shiftCompEnabled = config.digital.shiftCompEnabled
        shiftCompHz = config.digital.shiftCompHz
        cwIdEnabled = config.digital.cwIdEnabled
        cwIdText = config.digital.cwIdText
        diButtonCount = config.digital.diButtonCount
        rxOutputToFile = config.digital.rxOutputToFile
        diMessages = config.digital.diMessages.map { FunctionKeyDraft($0) }
        grabOrder = config.digital.grabOrder
        grabNoDupes = config.digital.grabNoDupes
        grabOnlyScp = config.digital.grabOnlyScp
        grabClearOnQsy = config.digital.grabClearOnQsy
        grabClearOnCq = config.digital.grabClearOnCq
        grabSendSpace = config.digital.grabSendSpace
        grabAddToBandmap = config.digital.grabAddToBandmap
        callValidity = config.digital.callValidity
        validateScp = config.digital.validateScp
        validateCallHistory = config.digital.validateCallHistory
        validateSpotted = config.digital.validateSpotted
        validateLogged = config.digital.validateLogged
        scpGarbageSearch = config.digital.scpGarbageSearch
        highlightBackground = config.digital.highlightBackground
        nonScrollingRx = config.digital.nonScrollingRx
        pauseOnCallHover = config.digital.pauseOnCallHover
        hoverMode = config.digital.hoverMode
        rightClickReturn = config.digital.rightClickReturn
        sendSpaceOnClick = config.digital.sendSpaceOnClick
        captionRadioFrequency = config.digital.captionRadioFrequency
        autoTrxUpdate = config.digital.autoTrxUpdate
        rttyModem = config.digital.rttyModem
        pskModem = config.digital.pskModem
    }

    private mutating func loadKeyers(_ config: AppConfig) {
        cwMethod = config.cwKeyer.method
        cwPort = config.cwKeyer.winkeyerPort
        cwSpeed = String(config.cwKeyer.speed)
        cwCutNumbers = config.cwKeyer.cutNumbers
        cwLeadingZeros = config.cwKeyer.leadingZeros
        cwCutStyle = config.cwKeyer.cutStyle
        cwOptions = config.cwKeyer.options
        cwRun = config.cwKeyer.runMessages.map { FunctionKeyDraft($0) }
        cwSp = config.cwKeyer.spMessages.map { FunctionKeyDraft($0) }
        digiEngine = config.digital.engine
        builtinModemSetup = config.builtinModemSetup
        fldigiHost = config.digital.fldigiHost
        fldigiPort = String(config.digital.fldigiPort)
        digiRun = config.digital.runMessages.map { FunctionKeyDraft($0) }
        digiSp = config.digital.spMessages.map { FunctionKeyDraft($0) }
    }
}
