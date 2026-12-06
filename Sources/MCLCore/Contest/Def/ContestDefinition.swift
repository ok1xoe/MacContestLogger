import Foundation

/// Declarative contest definition loaded from YAML. Pure data — no contest
/// logic; the nested types describe the individual DSL sections and the engine interprets them.
///
/// Multipliers are **not owned** here — they only reference a set from the registry
/// (`MultiplierBinding.set`) and say where the key comes from
/// (`MultiplierBinding.from` = `"callsign"` or the id of a received field).
///
/// Port of Java `contest/def/ContestDefinition.java` (a record, 26 nested
/// records, 4 enums), read by Jackson. Hence:
/// - **Every Java field** of every record is read (Jackson checks the type
///   even for fields nobody reads afterwards), via the `YamlObject` accessors.
/// - A Java primitive is `Int`/`Bool`/`Double` with a zero default
///   (`schemaVersion`, `ExchangeField.required`, `QsoPoints.defaultValue`,
///   `PerKm.factor`); a Java `Integer`/`Boolean`/`String` is optional.
///   Text fields hold `nil`, not `""` — the validator and editing distinguish them.
/// - Lists carry `nil` elements (`bands: [~, 160m]` → `[nil, "160m"]`),
///   maps `nil` values — Java lets both through.
/// - Enums are case-sensitive and also take the ordinal (`scope: 1` → `PER_BAND_MODE`);
///   the case order is Java's.
/// - `period: 24` (a scalar instead of a map) is `Period(durationHours: 24,
///   sessions: nil)` — the Java one-parameter constructor, see `Period`.
/// - Java secondary constructors are default `nil` arguments here.
public struct ContestDefinition: YamlRecord, Equatable, Sendable {

    // MARK: - Enums (case order = Java constant order, because of the ordinal)

    public enum FieldType: String, YamlEnum, Sendable {
        case RST, RS, SERIAL, INTEGER, TEXT, LOCATOR, CQ_ZONE, ITU_ZONE, DXCC, PREFIX, HQ, NATIONAL,
             STATE, PROVINCE, DISTRICT, IOTA, QTC
    }

    /// Where the value of the sent field comes from. `ROVER_QTH` = the rover's
    /// current county (N1MM ROVERQTH), in county-line mode the county of the given QSO copy.
    public enum FieldSource: String, YamlEnum, Sendable {
        case MANUAL, AUTO_RST, AUTO_SERIAL, FROM_STATION, DERIVED, ROVER_QTH
    }

    public enum Scope: String, YamlEnum, Sendable {
        case PER_BAND, PER_BAND_MODE, PER_MODE, ONCE
    }

    public enum PointsMode: String, YamlEnum, Sendable {
        case FIRST_MATCH, SUM
    }

    // MARK: - Operation

    /// Operating rules that the Info window timers live on. Optional —
    /// contests without them omit the block and the timers run only as information.
    public struct Operating: YamlRecord, Equatable, Sendable {
        public var offTime: OffTime?
        public var bandChange: BandChange?
        public var rules: [OperatingRule?]?

        public init(offTime: OffTime?, bandChange: BandChange?, rules: [OperatingRule?]? = nil) {
            self.offTime = offTime
            self.bandChange = bandChange
            self.rules = rules
        }

        public init(yaml object: YamlObject) {
            offTime = object.decode("offTime", as: OffTime.self)
            bandChange = object.decode("bandChange", as: BandChange.self)
            rules = object.list("rules", of: OperatingRule.self)
        }
    }

    /// Operating rules for some categories only: `when` = category dimension →
    /// value (`OPERATOR: MULTI-OP`), all items must match.
    public struct OperatingRule: YamlRecord, Equatable, Sendable {
        /// Java `Map<String, String>` (`LinkedHashMap`), values may be `nil`.
        public var when: YamlOrderedMap<String>?
        public var offTime: OffTime?
        public var bandChange: BandChange?

        public init(when: YamlOrderedMap<String>?, offTime: OffTime?, bandChange: BandChange?) {
            self.when = when
            self.offTime = offTime
            self.bandChange = bandChange
        }

        public init(yaml object: YamlObject) {
            when = object.map("when", of: String.self)
            offTime = object.decode("offTime", as: OffTime.self)
            bandChange = object.decode("bandChange", as: BandChange.self)
        }
    }

    /// Off-time: `minimumMinutes` = the shortest countable break,
    /// `requiredMinutes` = the total of breaks the station must accumulate.
    public struct OffTime: YamlRecord, Equatable, Sendable {
        public var minimumMinutes: Int?
        public var requiredMinutes: Int?

        public init(minimumMinutes: Int?, requiredMinutes: Int?) {
            self.minimumMinutes = minimumMinutes
            self.requiredMinutes = requiredMinutes
        }

        public init(yaml object: YamlObject) {
            minimumMinutes = object.int("minimumMinutes").map(Int.init)
            requiredMinutes = object.int("requiredMinutes").map(Int.init)
        }
    }

    /// Band change: `minimumMinutes` on the new band (the ten-minute rule),
    /// `perHour` allowed number of changes per hour.
    public struct BandChange: YamlRecord, Equatable, Sendable {
        public var minimumMinutes: Int?
        public var perHour: Int?

        public init(minimumMinutes: Int?, perHour: Int?) {
            self.minimumMinutes = minimumMinutes
            self.perHour = perHour
        }

        public init(yaml object: YamlObject) {
            minimumMinutes = object.int("minimumMinutes").map(Int.init)
            perHour = object.int("perHour").map(Int.init)
        }
    }

    // MARK: - Description and time

    public struct Metadata: YamlRecord, Equatable, Sendable {
        public var name: String?
        public var organizer: String?
        public var description: String?
        public var officialUrl: String?

        public init(name: String?, organizer: String?, description: String?, officialUrl: String?) {
            self.name = name
            self.organizer = organizer
            self.description = description
            self.officialUrl = officialUrl
        }

        public init(yaml object: YamlObject) {
            name = object.string("name")
            organizer = object.string("organizer")
            description = object.string("description")
            officialUrl = object.string("officialUrl")
        }
    }

    /// Contest duration and optional sessions (periods).
    ///
    /// The Java record additionally has a constructor `Period(Integer)`, which Jackson
    /// uses as a delegating creator, so a scalar passes instead of a map too
    /// (measured, probe `ProbeContest`):
    /// - an integer in `int` range → `Period(n, nil)` (`24`, `0x18`, `-3`),
    ///   out of range is an error at the **start** of the token (not at the end as for an `int` field),
    /// - text → Java `trim()` and `Integer.parseInt` (`"24"`, `" 24 "`, `"+24"`,
    ///   `"٣"`); empty/blank text and `"null"` are an **error** (for an `Integer` field
    ///   it would give `null`),
    /// - a decimal number (`1.5`, `1e3`), a boolean and a sequence are an error.
    ///   Beware: the baseline (3.1) and the assignment both claim `1.5` → 1 — measured that it is **not**.
    public struct Period: YamlDecodable, Equatable, Sendable {
        public var durationHours: Int?
        /// The exact contest length in minutes for a contest that does not last whole hours (`90` for 0600-0730 UTC,
        /// MCL-211). When set it is used instead of `durationHours`. Swift-only key read only from the mapping form;
        /// an older app ignores it and keeps using `durationHours`, so a published definition sets both, the hours
        /// rounded up (`durationHours: 2, durationMinutes: 90`) — it needs no `requires`.
        public var durationMinutes: Int?
        public var sessions: Sessions?
        /// N1MM `StartOfContest`: the weekday (`MON`…`SUN`) and the UTC time (`hhmm`) the contest usually starts on —
        /// the New contest dialog proposes the next such date. Swift-only keys.
        public var startWeekday: String?
        public var startTime: String?

        public init(durationHours: Int?, sessions: Sessions? = nil, startWeekday: String? = nil,
                    startTime: String? = nil, durationMinutes: Int? = nil) {
            self.durationHours = durationHours
            self.durationMinutes = durationMinutes
            self.sessions = sessions
            self.startWeekday = startWeekday
            self.startTime = startTime
        }

        /// The contest length in seconds: `durationMinutes` when set, otherwise `durationHours`; `nil` without either
        /// (the contest has no end). For an hour-only definition it is exactly `durationHours * 3600` as before.
        public var lengthSeconds: Int64? {
            if let minutes = durationMinutes {
                return Int64(minutes) * 60
            }
            return durationHours.map { Int64($0) * 3_600 }
        }

        /// The length in whole hours, a part of an hour counted as a whole one (`durationMinutes: 90` → 2) — the
        /// clock hours of the goal editor. `durationHours` when there are no minutes.
        public var wholeHours: Int? {
            guard let minutes = durationMinutes else { return durationHours }
            return minutes <= 0 ? minutes / 60 : (minutes + 59) / 60
        }

        public init?(yamlNode node: YamlNode) {
            switch node.value {
            case .mapping:
                guard let object = node.object() else { return nil }
                self = Period(durationHours: object.int("durationHours").map(Int.init),
                              sessions: object.decode("sessions", as: Sessions.self),
                              startWeekday: object.string("startWeekday"), startTime: object.string("startTime"),
                              durationMinutes: object.int("durationMinutes").map(Int.init))
            case .int(let value, _):
                guard let exact = Int32(exactly: value) else {
                    node.typeMismatch("číslo \(value) je mimo rozsah int (délka závodu v hodinách)")
                    return nil
                }
                self = Period(durationHours: Int(exact))
            case .string(let text):
                let trimmed = JavaText.trim(text)
                if trimmed.isEmpty {
                    node.typeMismatch("prázdný text nejde převést na délku závodu")
                    return nil
                }
                guard let value = JavaInteger.parseInt(trimmed) else {
                    node.typeMismatch("„\(text)\" není celé číslo (délka závodu v hodinách)")
                    return nil
                }
                self = Period(durationHours: Int(value))
            default:
                node.typeMismatch("\(node.value.kindDescription) nejde převést na délku závodu (čeká se celé číslo nebo mapa)")
                return nil
            }
        }
    }

    /// Contest session: start `hhmm` UTC and length in minutes.
    public struct Sessions: YamlRecord, Equatable, Sendable {
        public var start: String?
        public var minutes: Int?
        /// N1MM `ResetMultsEverySession`: the multipliers count anew in every session (Swift-only key).
        public var resetMultipliers: Bool?
        /// `false`: a station worked in an earlier session is still a dupe (the sessions only reset the multipliers,
        /// DXLog `MULTn_COUNT=PER_PERIOD` with `DOUBLE_QSO=PER_BAND`). `nil`/`true`: each session is worked anew, as
        /// N1MM TOUR (MCL-201). Swift-only key.
        public var resetDupes: Bool?
        /// A session length of its own for some modes (MCL-260): `{ RTTY: 15 }` makes the sessions of RTTY QSOs
        /// 15 minutes long (counted from the same `start`) while the other modes keep `minutes` (SRAL Kalakukko:
        /// one-hour periods for SSB and CW, 15 minutes for RTTY). A key is a mode (`RTTY`) or a mode group
        /// (`CW`, `PHONE`, `DIGI`), the mode wins; a length below `Tour.minDuration` is an error. The sessions are
        /// numbered per mode length, so use it with a mode-specific scope (`PER_BAND_MODE`). Engine level 2.
        public var minutesByMode: YamlOrderedMap<Int>?

        public init(start: String?, minutes: Int?, resetMultipliers: Bool? = nil, resetDupes: Bool? = nil,
                    minutesByMode: YamlOrderedMap<Int>? = nil) {
            self.start = start
            self.minutes = minutes
            self.resetMultipliers = resetMultipliers
            self.resetDupes = resetDupes
            self.minutesByMode = minutesByMode
        }

        public init(yaml object: YamlObject) {
            start = object.string("start")
            minutes = object.int("minutes").map(Int.init)
            resetMultipliers = object.bool("resetMultipliers")
            resetDupes = object.bool("resetDupes")
            minutesByMode = Scoring.intMap(object.map("minutesByMode", of: Int32.self))
        }
    }

    public struct Category: YamlRecord, Equatable, Sendable {
        public var id: String?
        public var label: String?

        public init(id: String?, label: String?) {
            self.id = id
            self.label = label
        }

        public init(yaml object: YamlObject) {
            id = object.string("id")
            label = object.string("label")
        }
    }

    public struct StationClass: YamlRecord, Equatable, Sendable {
        public var id: String?
        public var when: Condition?

        public init(id: String?, when: Condition?) {
            self.id = id
            self.when = when
        }

        public init(yaml object: YamlObject) {
            id = object.string("id")
            when = object.decode("when", as: Condition.self)
        }
    }

    // MARK: - Exchange

    public struct Exchange: YamlRecord, Equatable, Sendable {
        public var sent: [ExchangeField?]?
        public var received: [ExchangeField?]?
        /// `freeForm: true` (Swift-only key, N1MM Sweepstakes): the entry window has one exchange box, its words
        /// are assigned to the received fields by what they look like, in any order (`ExchangeFreeForm`).
        public var freeForm: Bool
        /// `stages` (Swift-only key, engine level 2, MCL-210): a different sent exchange from a later stage (session of
        /// `period.sessions`) on. Stage 1 uses `sent`; see `ExchangeStage` and `ContestStages.swift`.
        public var stages: [ExchangeStage?]?

        public init(sent: [ExchangeField?]?, received: [ExchangeField?]?, freeForm: Bool = false,
                    stages: [ExchangeStage?]? = nil) {
            self.sent = sent
            self.received = received
            self.freeForm = freeForm
            self.stages = stages
        }

        public init(yaml object: YamlObject) {
            sent = object.list("sent", of: ExchangeField.self)
            received = object.list("received", of: ExchangeField.self)
            freeForm = object.bool("freeForm") ?? false
            stages = object.list("stages", of: ExchangeStage.self)
        }
    }

    /// The sent exchange of one contest stage (`exchange.stages`, MCL-210): from stage number `stage` (1-based, the
    /// n-th session of `period.sessions`) until the next entry, the station sends `sent` instead of `exchange.sent`.
    public struct ExchangeStage: YamlRecord, Equatable, Sendable {
        public var stage: Int?
        public var sent: [ExchangeField?]?

        public init(stage: Int?, sent: [ExchangeField?]?) {
            self.stage = stage
            self.sent = sent
        }

        public init(yaml object: YamlObject) {
            stage = object.int("stage").map(Int.init)
            sent = object.list("sent", of: ExchangeField.self)
        }
    }

    public struct ExchangeField: YamlRecord, Equatable, Sendable {
        public var id: String?
        public var type: FieldType?
        /// Java `boolean`: a missing key and `~` → `false`.
        public var required: Bool
        public var source: FieldSource?
        public var appliesWhen: AppliesWhen?
        public var validation: FieldValidation?
        /// Value estimate from the callsign; `nil` = none.
        public var estimate: String?
        /// A `DERIVED` sent field's value (Swift-only key): `lastCall2L` = the last two letters, `lastCallSuffix` =
        /// the suffix of the previous QSO's call (N1MM `Last2L` / `LastCallSuff`).
        public var derive: String?
        /// A `DERIVED` sent field's value from the previous QSO (Swift-only key, level 2): the id of a received field
        /// whose value in the previous QSO of the log is sent again (NRRL Fylkestest: the county code received in the
        /// previous contact). Until there is a previous QSO with that value the setup's value of this sent field's own
        /// id is sent (the first QSO).
        public var lastReceived: String?
        /// `split: true` (Swift-only key, N1MM 7QP county line): a received value `A/B/C` logs one QSO per part;
        /// a shorter part takes the leading characters of the first one (`ORDES/JEF` = `ORDES` + `ORJEF`).
        public var split: Bool
        /// A received field's default value (Swift-only key, N1MM's ARRL DX default power): the first rule whose
        /// `when` matches the worked station (no `when` = always) fills the empty field on the space bar.
        public var prefill: [PrefillRule?]?
        /// A received field's value is rewritten by this expression before it is checked and scored (`value` = the
        /// entered text, `call` = the worked call): `normalize: "pad(value, 3)"` (DXLog `FIELD_…_FORMAT_FX`;
        /// MCL-202). An expression error keeps the entered text. Swift-only key.
        public var normalize: String?

        public init(id: String?, type: FieldType?, required: Bool, source: FieldSource?,
                    appliesWhen: AppliesWhen?, validation: FieldValidation?, estimate: String? = nil,
                    derive: String? = nil, split: Bool = false, prefill: [PrefillRule?]? = nil,
                    normalize: String? = nil, lastReceived: String? = nil) {
            self.lastReceived = lastReceived
            self.normalize = normalize
            self.derive = derive
            self.split = split
            self.prefill = prefill
            self.id = id
            self.type = type
            self.required = required
            self.source = source
            self.appliesWhen = appliesWhen
            self.validation = validation
            self.estimate = estimate
        }

        public init(yaml object: YamlObject) {
            id = object.string("id")
            type = object.decode("type", as: FieldType.self)
            required = object.bool("required") ?? false
            source = object.decode("source", as: FieldSource.self)
            appliesWhen = object.decode("appliesWhen", as: AppliesWhen.self)
            validation = object.decode("validation", as: FieldValidation.self)
            estimate = object.string("estimate")
            derive = object.string("derive")
            lastReceived = object.string("lastReceived")
            split = object.bool("split") ?? false
            prefill = object.list("prefill", of: PrefillRule.self)
            normalize = object.string("normalize")
        }

        /// `derive: lastCall2L` / `lastCallSuffix` (case-insensitive) of a `DERIVED` field.
        public var derivesFromLastCall: LastCall.Part? {
            guard source == .DERIVED, let derive else { return nil }
            switch KotlinText.trim(derive).lowercased() {
            case "lastcall2l": return .lastTwoLetters
            case "lastcallsuffix": return .suffix
            default: return nil
            }
        }
    }

    /// Single-component record — it does **not** accept a scalar (`appliesWhen: wve` is an error).
    public struct AppliesWhen: YamlRecord, Equatable, Sendable {
        public var workedClass: String?

        public init(workedClass: String?) {
            self.workedClass = workedClass
        }

        public init(yaml object: YamlObject) {
            workedClass = object.string("workedClass")
        }
    }

    /// One rule of a received field's `prefill`: `{ when: <condition>, value: "200" }`.
    public struct PrefillRule: YamlRecord, Equatable, Sendable {
        public var when: Condition?
        public var value: String?

        public init(when: Condition? = nil, value: String?) {
            self.when = when
            self.value = value
        }

        public init(yaml object: YamlObject) {
            when = object.decode("when", as: Condition.self)
            value = object.string("value")
        }
    }

    public struct FieldValidation: YamlRecord, Equatable, Sendable {
        public var regex: String?
        public var min: Int?
        public var max: Int?
        public var length: Int?

        public init(regex: String?, min: Int?, max: Int?, length: Int?) {
            self.regex = regex
            self.min = min
            self.max = max
            self.length = length
        }

        public init(yaml object: YamlObject) {
            regex = object.string("regex")
            min = object.int("min").map(Int.init)
            max = object.int("max").map(Int.init)
            length = object.int("length").map(Int.init)
        }
    }

    // MARK: - Condition

    /// Condition (a recursive tree). Evaluated by the evaluator; here only data.
    /// Only the relevant part (predicates / combinators) is always filled in.
    ///
    /// `not` is a recursive value — the struct holds it in a box
    /// (`ConditionBox`), outwardly it is an ordinary `Condition?` property.
    public struct Condition: YamlRecord, Equatable, Sendable {
        public var allOf: [Condition?]?
        public var anyOf: [Condition?]?
        private var notBox: ConditionBox?
        public var ownDxcc: Bool?
        public var sameDxcc: Bool?
        public var sameContinent: Bool?
        public var otherContinent: Bool?
        public var continentIs: String?
        public var ownContinentIs: String?
        public var workedClass: String?
        public var dxccIn: [String?]?
        public var bandIn: [String?]?
        public var mode: String?
        /// `modeGroup: CW | PHONE | DIGI` (engine level 2, MCL-229): the QSO mode belongs to the group (`CW`; `PHONE` =
        /// SSB, AM, FM; `DIGI` = RTTY, PSK, FT8 and the other data modes).
        public var modeGroup: String?
        public var fieldEquals: FieldEquals?
        public var fieldPresent: String?
        public var expr: String?
        public var bonusStation: Bool?
        /// The QSO time is in the UTC window `"HHMM-HHMM"` (both minutes included; `"2200-0559"` wraps midnight).
        /// N1MM `PointsMultAtTimeGMT`. Swift-only key.
        public var timeBetween: String?
        /// The QSO time is inside one of these UTC operating periods, each `"SAT 1600-SUN 0359"` (weekday and `HHMM`
        /// at both ends, both minutes included, it may wrap the end of the week). For a contest with a break between
        /// two periods: use it in `workable` so a QSO made in the break does not count. A list that has no readable
        /// period never matches. Engine level 2.
        public var inPeriods: [String?]?
        /// My own country is one of these DXCC codes (like `dxccIn` for the worked station). Swift-only key.
        public var ownDxccIn: [String?]?
        /// The worked / my own station's ADIF DXCC entity number is one of these (`291` = USA, `1` = Canada, `6` = Alaska):
        /// unlike the country codes of `dxccIn` they tell Alaska, Hawaii or Asiatic Russia apart. Swift-only keys.
        public var entityIn: [Int?]?
        public var ownEntityIn: [Int?]?
        /// I am an in-state station of the QSO party (`inState.sections` holds my ARRL section). Swift-only key.
        public var inState: Bool?
        /// The received field matches the regex (whole value, after trimming and upper-casing). Swift-only key.
        public var fieldMatches: FieldMatches?
        /// The worked station is maritime mobile (its call ends with `/MM`), e.g. OK-OM DX 6.3 or CQ WW, where it
        /// is no country multiplier (MCL-177). Swift-only key.
        public var workedMaritimeMobile: Bool?
        /// The received field equals my own sent value of a sent field, both trimmed and upper-cased: my own
        /// district is no multiplier (OK CW, DXLog `OWN_MULT_VALID=NO`; MCL-199). False when either is missing.
        /// Swift-only key.
        public var receivedEqualsSent: ReceivedEqualsSent?
        /// The worked call matches the regex (whole value, trimmed and upper-cased), e.g. `"^RI1AN.*"` or
        /// `".*/(P|M)"` (DXLog `DEST->CALL`; MCL-201). Swift-only key.
        public var callMatches: String?
        /// My own call matches the regex (whole value; DXLog `SOURCE->CALL`; MCL-201). Swift-only key.
        public var ownCallMatches: String?
        /// My own sent value of a sent field matches the regex (whole value, trimmed and upper-cased), e.g. "I send
        /// `DX`" — `sentMatches: { field: exch, regex: "DX" }` (DXLog `CONFIG->EXCHANGE`; MCL-201). False without a
        /// sent value. Swift-only key.
        public var sentMatches: FieldMatches?
        /// My contest category (the setup's Cabrillo category, e.g. `POWER`, `OVERLAY`, `STATION`) matches the
        /// regex as a whole: `ownCategoryMatches: { field: POWER, regex: "QRP|LOW" }` (DXLog `CONFIG->CLASS`,
        /// `CONFIG->OVERLAY`…; MCL-201). False when the category is not set. Swift-only key.
        public var ownCategoryMatches: FieldMatches?
        /// The worked / my own prefix area — the main DXCC prefix, `.` and the call area digit (`SM.0`, `EA.7`,
        /// `OH0.0`) — matches the regex as a whole (DXLog `DEST->PFX_AREA` / `SOURCE->PFX_AREA`; MCL-202).
        /// Swift-only keys.
        public var prefixAreaMatches: String?
        public var ownPrefixAreaMatches: String?
        /// The worked station is in my own prefix area (the same main DXCC prefix and call area digit as my call,
        /// e.g. both `EA.4`): my own call district is no multiplier (CNCW; MCL-232). False when either area is
        /// unknown. Swift-only key.
        public var sameAsOwnPrefixArea: Bool?
        /// The distance to the worked locator (`field`) meets the expression of `km`:
        /// `distanceMatches: { field: grid, expr: "km > 500 && km <= 2500" }` (DXLog `QRB>…`; MCL-202). False
        /// without a distance. Swift-only key.
        public var distanceMatches: DistanceMatches?

        public var not: Condition? {
            get { notBox?.value }
            set { notBox = newValue.map(ConditionBox.init) }
        }

        public init(allOf: [Condition?]? = nil, anyOf: [Condition?]? = nil, not: Condition? = nil,
                    ownDxcc: Bool? = nil, sameDxcc: Bool? = nil, sameContinent: Bool? = nil,
                    otherContinent: Bool? = nil, continentIs: String? = nil, ownContinentIs: String? = nil,
                    workedClass: String? = nil, dxccIn: [String?]? = nil, bandIn: [String?]? = nil,
                    mode: String? = nil, fieldEquals: FieldEquals? = nil, fieldPresent: String? = nil,
                    expr: String? = nil, bonusStation: Bool? = nil, timeBetween: String? = nil, inPeriods: [String?]? = nil,
                    ownDxccIn: [String?]? = nil, entityIn: [Int?]? = nil, ownEntityIn: [Int?]? = nil) {
            self.timeBetween = timeBetween
            self.inPeriods = inPeriods
            self.ownDxccIn = ownDxccIn
            self.entityIn = entityIn
            self.ownEntityIn = ownEntityIn
            self.allOf = allOf
            self.anyOf = anyOf
            self.notBox = not.map(ConditionBox.init)
            self.ownDxcc = ownDxcc
            self.sameDxcc = sameDxcc
            self.sameContinent = sameContinent
            self.otherContinent = otherContinent
            self.continentIs = continentIs
            self.ownContinentIs = ownContinentIs
            self.workedClass = workedClass
            self.dxccIn = dxccIn
            self.bandIn = bandIn
            self.mode = mode
            self.fieldEquals = fieldEquals
            self.fieldPresent = fieldPresent
            self.expr = expr
            self.bonusStation = bonusStation
        }

        public init(yaml object: YamlObject) {
            allOf = object.list("allOf", of: Condition.self)
            anyOf = object.list("anyOf", of: Condition.self)
            notBox = object.decode("not", as: Condition.self).map(ConditionBox.init)
            ownDxcc = object.bool("ownDxcc")
            sameDxcc = object.bool("sameDxcc")
            sameContinent = object.bool("sameContinent")
            otherContinent = object.bool("otherContinent")
            continentIs = object.string("continentIs")
            ownContinentIs = object.string("ownContinentIs")
            workedClass = object.string("workedClass")
            dxccIn = object.list("dxccIn", of: String.self)
            bandIn = object.list("bandIn", of: String.self)
            mode = object.string("mode")
            modeGroup = object.string("modeGroup")
            fieldEquals = object.decode("fieldEquals", as: FieldEquals.self)
            fieldPresent = object.string("fieldPresent")
            expr = object.string("expr")
            bonusStation = object.bool("bonusStation")
            timeBetween = object.string("timeBetween")
            inPeriods = object.list("inPeriods", of: String.self)
            ownDxccIn = object.list("ownDxccIn", of: String.self)
            entityIn = object.list("entityIn", of: Int32.self).map { $0.map { $0.map(Int.init) } }
            ownEntityIn = object.list("ownEntityIn", of: Int32.self).map { $0.map { $0.map(Int.init) } }
            inState = object.bool("inState")
            fieldMatches = object.decode("fieldMatches", as: FieldMatches.self)
            workedMaritimeMobile = object.bool("workedMaritimeMobile")
            receivedEqualsSent = object.decode("receivedEqualsSent", as: ReceivedEqualsSent.self)
            callMatches = object.string("callMatches")
            ownCallMatches = object.string("ownCallMatches")
            sentMatches = object.decode("sentMatches", as: FieldMatches.self)
            ownCategoryMatches = object.decode("ownCategoryMatches", as: FieldMatches.self)
            prefixAreaMatches = object.string("prefixAreaMatches")
            ownPrefixAreaMatches = object.string("ownPrefixAreaMatches")
            sameAsOwnPrefixArea = object.bool("sameAsOwnPrefixArea")
            distanceMatches = object.decode("distanceMatches", as: DistanceMatches.self)
        }
    }

    /// Immutable box for the recursive `Condition.not`; equality by content.
    final class ConditionBox: Equatable, Sendable {
        let value: Condition

        init(_ value: Condition) {
            self.value = value
        }

        static func == (lhs: ConditionBox, rhs: ConditionBox) -> Bool {
            lhs.value == rhs.value
        }
    }

    /// `distanceMatches: { field: grid, expr: "km > 500" }`.
    public struct DistanceMatches: YamlRecord, Equatable, Sendable {
        public var field: String?
        public var expr: String?

        public init(field: String?, expr: String?) {
            self.field = field
            self.expr = expr
        }

        public init(yaml object: YamlObject) {
            field = object.string("field")
            expr = object.string("expr")
        }
    }

    /// `receivedEqualsSent: { field: district, sent: out }` — a received field id and a sent field id.
    public struct ReceivedEqualsSent: YamlRecord, Equatable, Sendable {
        public var field: String?
        public var sent: String?

        public init(field: String?, sent: String?) {
            self.field = field
            self.sent = sent
        }

        public init(yaml object: YamlObject) {
            field = object.string("field")
            sent = object.string("sent")
        }
    }

    public struct FieldMatches: YamlRecord, Equatable, Sendable {
        public var field: String?
        public var regex: String?

        public init(field: String?, regex: String?) {
            self.field = field
            self.regex = regex
        }

        public init(yaml object: YamlObject) {
            field = object.string("field")
            regex = object.string("regex")
        }
    }

    public struct FieldEquals: YamlRecord, Equatable, Sendable {
        public var field: String?
        public var value: String?

        public init(field: String?, value: String?) {
            self.field = field
            self.value = value
        }

        public init(yaml object: YamlObject) {
            field = object.string("field")
            value = object.string("value")
        }
    }

    // MARK: - Scoring

    public struct Scoring: YamlRecord, Equatable, Sendable {
        public var qsoPoints: QsoPoints?
        public var bonuses: [Bonus?]?
        public var total: String?
        /// QTC traffic (WAE): `nil` = the contest has no QTC.
        public var qtc: Qtc?
        /// N1MM `PowerMult`: the final score multiplied by the factor of the Cabrillo power category chosen in the
        /// contest setup (`HIGH: 1, LOW: 2, QRP: 4`); a category that is not listed = ×1. Swift-only key.
        public var powerFactor: YamlOrderedMap<Int>?
        /// Several contests scored from one log (Swift-only key, N1MM's combined same-weekend QSO parties): each part
        /// takes the QSOs matching its `when`, its own multiplier bindings and formula, and the score is the sum of
        /// the parts. Older versions ignore the key and use `total`, so `total` stays a valid fallback formula.
        public var parts: [ScorePart?]?
        /// Band-by-band scoring (Swift-only key, `engine: 2`): `total` is evaluated for every band from that band's
        /// QSO points, QSO count and multipliers, and the score is the sum over the bands. Ignored with `parts`.
        public var perBandScore: Bool?

        public init(qsoPoints: QsoPoints?, bonuses: [Bonus?]?, total: String?, qtc: Qtc? = nil,
                    powerFactor: YamlOrderedMap<Int>? = nil, parts: [ScorePart?]? = nil,
                    perBandScore: Bool? = nil) {
            self.perBandScore = perBandScore
            self.qsoPoints = qsoPoints
            self.bonuses = bonuses
            self.total = total
            self.qtc = qtc
            self.powerFactor = powerFactor
            self.parts = parts
        }

        public init(yaml object: YamlObject) {
            qsoPoints = object.decode("qsoPoints", as: QsoPoints.self)
            bonuses = object.list("bonuses", of: Bonus.self)
            total = object.string("total")
            qtc = object.decode("qtc", as: Qtc.self)
            powerFactor = Self.intMap(object.map("powerFactor", of: Int32.self))
            parts = object.list("parts", of: ScorePart.self)
            perBandScore = object.bool("perBandScore")
        }

        /// Is the score summed band by band (`perBandScore`, and no `parts`, which take precedence)?
        public var scoresPerBand: Bool {
            (perBandScore ?? false) && scoredParts.isEmpty
        }

        /// The non-`nil` parts; empty = the contest is scored by `total` alone.
        public var scoredParts: [ScorePart] {
            (parts ?? []).compactMap { $0 }
        }

        /// Does the score depend on the power category of the contest setup (`powerFactor` here or in a part)?
        public var usesPowerCategory: Bool {
            powerFactor != nil || scoredParts.contains { $0.powerFactor != nil }
        }

        static func intMap(_ map: YamlOrderedMap<Int32>?) -> YamlOrderedMap<Int>? {
            map.map { values in
                var out = YamlOrderedMap<Int>()
                for pair in values.pairs {
                    out.set(pair.key, pair.value.map(Int.init))
                }
                return out
            }
        }

        /// The factor of a power category (`HIGH`, `LOW`, `QRP`; N1MM `HP`/`LP` are accepted as keys too).
        public func powerFactorFor(_ category: String?) -> Int {
            Self.factor(powerFactor, category)
        }

        /// The factor of `category` in a `powerFactor` map; no map, no category or a category not listed = ×1.
        static func factor(_ powerFactor: YamlOrderedMap<Int>?, _ category: String?) -> Int {
            guard let powerFactor, let category else { return 1 }
            let wanted: String = KotlinText.trim(category).uppercased()
            let aliases: [String: String] = ["HP": "HIGH", "LP": "LOW"]
            for pair in powerFactor.pairs {
                let key: String = KotlinText.trim(pair.key ?? "").uppercased()
                if key == wanted || aliases[key] == wanted, let value = pair.value {
                    return value
                }
            }
            return 1
        }
    }

    /// One part of `scoring.parts`: `{ id: in, label: "Indiana", when: <condition>, multipliers: [inCounties],
    /// total: "qsoPoints * multTotal", powerFactor: { QRP: 3, LOW: 2, HIGH: 1 } }`. The part's formula sees the
    /// points and count of the QSOs matching `when` (`qsoPoints`, `qsoCount`), the sum of its `multipliers` bindings
    /// (`multTotal`) and every `mult.<id>`; a missing `total` is `qsoPoints * multTotal`.
    public struct ScorePart: YamlRecord, Equatable, Sendable {
        public var id: String?
        public var label: String?
        public var when: Condition?
        public var multipliers: [String?]?
        public var total: String?
        public var powerFactor: YamlOrderedMap<Int>?

        public init(id: String?, label: String? = nil, when: Condition?, multipliers: [String?]?,
                    total: String? = nil, powerFactor: YamlOrderedMap<Int>? = nil) {
            self.id = id
            self.label = label
            self.when = when
            self.multipliers = multipliers
            self.total = total
            self.powerFactor = powerFactor
        }

        public init(yaml object: YamlObject) {
            id = object.string("id")
            label = object.string("label")
            when = object.decode("when", as: Condition.self)
            multipliers = object.list("multipliers", of: String.self)
            total = object.string("total")
            powerFactor = Scoring.intMap(object.map("powerFactor", of: Int32.self))
        }

        /// The formula, `qsoPoints * multTotal` when the part has none.
        public var formula: String {
            guard let total, !JavaText.isBlank(total) else { return "qsoPoints * multTotal" }
            return total
        }
    }

    /// QTC (WAE DX Contest): each QTC = `points` points; at most `maxPerStation`
    /// QTCs with one station and `groupSize` in one series.
    public struct Qtc: YamlRecord, Equatable, Sendable {
        public var points: Int?
        public var maxPerStation: Int?
        public var groupSize: Int?

        public init(points: Int?, maxPerStation: Int?, groupSize: Int?) {
            self.points = points
            self.maxPerStation = maxPerStation
            self.groupSize = groupSize
        }

        public init(yaml object: YamlObject) {
            points = object.int("points").map(Int.init)
            maxPerStation = object.int("maxPerStation").map(Int.init)
            groupSize = object.int("groupSize").map(Int.init)
        }

        public var pointsOrDefault: Int { points ?? 1 }
        public var maxPerStationOrDefault: Int { maxPerStation ?? 10 }
        public var groupSizeOrDefault: Int { groupSize ?? 10 }
    }

    public struct QsoPoints: YamlRecord, Equatable, Sendable {
        public var mode: PointsMode?
        /// YAML key **`default`** (Java `@JsonProperty("default")`); the key
        /// `defaultValue` is ignored as unknown. Java `int` → default `0`.
        public var defaultValue: Int
        public var rules: [PointRule?]?
        /// N1MM `PointsMultAtTime…`, `PointsMultByBand/Mode/Continent/Country`: the points of a QSO multiplied by the
        /// factor of every entry whose condition holds. Swift-only key.
        public var factors: [PointFactor?]?

        public init(mode: PointsMode?, defaultValue: Int, rules: [PointRule?]?, factors: [PointFactor?]? = nil) {
            self.mode = mode
            self.defaultValue = defaultValue
            self.rules = rules
            self.factors = factors
        }

        public init(yaml object: YamlObject) {
            mode = object.decode("mode", as: PointsMode.self)
            defaultValue = object.int("default").map(Int.init) ?? 0
            rules = object.list("rules", of: PointRule.self)
            factors = object.list("factors", of: PointFactor.self)
        }
    }

    /// One `qsoPoints.factors` entry: `{ when: …, factor: 2 }`.
    public struct PointFactor: YamlRecord, Equatable, Sendable {
        public var when: Condition?
        public var factor: Double?

        public init(when: Condition?, factor: Double?) {
            self.when = when
            self.factor = factor
        }

        public init(yaml object: YamlObject) {
            when = object.decode("when", as: Condition.self)
            factor = object.double("factor")
        }
    }

    public struct PointRule: YamlRecord, Equatable, Sendable {
        public var when: Condition?
        public var value: PointValue?

        public init(when: Condition?, value: PointValue?) {
            self.when = when
            self.value = value
        }

        public init(yaml object: YamlObject) {
            when = object.decode("when", as: Condition.self)
            value = object.decode("value", as: PointValue.self)
        }
    }

    /// Exactly one of the variants is non-zero: fixed points / expression / points per km / table.
    public struct PointValue: YamlRecord, Equatable, Sendable {
        public var fixed: Int?
        public var expr: String?
        public var perKm: PerKm?
        /// Points from a table of my own value against the worked one (engine level 2, MCL-265). Swift-only key.
        public var pointsTable: PointsTable?

        public init(fixed: Int?, expr: String?, perKm: PerKm?, pointsTable: PointsTable? = nil) {
            self.fixed = fixed
            self.expr = expr
            self.perKm = perKm
            self.pointsTable = pointsTable
        }

        public init(yaml object: YamlObject) {
            fixed = object.int("fixed").map(Int.init)
            expr = object.string("expr")
            perKm = object.decode("perKm", as: PerKm.self)
            pointsTable = object.decode("pointsTable", as: PointsTable.self)
        }
    }

    /// `pointsTable` (engine level 2, MCL-265): the points of a QSO read from a table, a row for my own value of the
    /// sent field `own` (Russian Championship: my zone) and a column for the worked station's value of the received
    /// field `field`: `{ own: zone, field: zone, columns: "1 2 3", rows: { "1": "11 12 13", "2": "12 11 12" } }`.
    /// `columns` lists the worked values, every row has one number per column; a value that is not in the table
    /// (also an empty one) gives 0 points.
    public struct PointsTable: YamlRecord, Equatable, Sendable {
        public var own: String?
        public var field: String?
        public var columns: String?
        public var rows: YamlOrderedMap<String>?

        public init(own: String?, field: String?, columns: String?, rows: YamlOrderedMap<String>?) {
            self.own = own
            self.field = field
            self.columns = columns
            self.rows = rows
        }

        public init(yaml object: YamlObject) {
            own = object.string("own")
            field = object.string("field")
            columns = object.string("columns")
            rows = object.map("rows", of: String.self)
        }

        private static func words(_ text: String?) -> [String] {
            (text ?? "").split(whereSeparator: { $0 == " " || $0 == "\t" || $0 == "," }).map(String.init)
        }

        /// The columns: the worked values, upper-cased (the worked value is compared upper-cased).
        public var columnKeys: [String] {
            Self.words(columns).map { $0.uppercased() }
        }

        /// The numbers of one row, `nil` when a word is not a whole number.
        public static func numbers(_ row: String?) -> [Int]? {
            var out: [Int] = []
            for word in words(row) {
                guard let number = Int(word) else { return nil }
                out.append(number)
            }
            return out
        }

        /// The points of my value `ownValue` against the worked `worked` (both compared upper-cased); 0 when either
        /// is not in the table.
        public func points(ownValue: String?, worked: String?) -> Int {
            guard let ownValue, let worked,
                  let row = rows?[ownValue.uppercased()] ?? rows?[ownValue],
                  let column = columnKeys.firstIndex(of: worked.uppercased()),
                  let numbers = Self.numbers(row), numbers.indices.contains(column) else { return 0 }
            return numbers[column]
        }
    }

    public struct PerKm: YamlRecord, Equatable, Sendable {
        public var field: String?
        /// Java `double`: a missing key and `~` → `0.0`.
        public var factor: Double
        public var round: String?
        public var min: Int?
        public var max: Int?
        /// Points as an expression of the distance `km` instead of `km × factor`: `formula: "1 + floor(km / 500)"`
        /// (DXLog `POINTS_CALC_F`; MCL-202); `round`, `min` and `max` apply to its result. Swift-only key.
        public var formula: String?
        /// A fixed locator the distance is measured to instead of the received field's value (UA1DZ: every station
        /// of St. Petersburg and the Leningrad Oblast counts as `KO59`; MCL-267). Swift-only key.
        public var workedLocator: String?
        /// A fixed locator the distance is measured from instead of the station's own grid (UA1DZ, the version for
        /// stations of St. Petersburg and the Leningrad Oblast: their own position is `KO59`). Swift-only key.
        public var ownLocator: String?

        public init(field: String?, factor: Double, round: String?, min: Int?, max: Int?, formula: String? = nil,
                    workedLocator: String? = nil, ownLocator: String? = nil) {
            self.workedLocator = workedLocator
            self.ownLocator = ownLocator
            self.formula = formula
            self.field = field
            self.factor = factor
            self.round = round
            self.min = min
            self.max = max
        }

        public init(yaml object: YamlObject) {
            field = object.string("field")
            factor = object.double("factor") ?? 0
            round = object.string("round")
            min = object.int("min").map(Int.init)
            max = object.int("max").map(Int.init)
            formula = object.string("formula")
            workedLocator = object.string("workedLocator")
            ownLocator = object.string("ownLocator")
        }
    }

    public struct Bonus: YamlRecord, Equatable, Sendable {
        public var id: String?
        public var when: Condition?
        public var value: PointValue?
        public var scope: Scope?

        public init(id: String?, when: Condition?, value: PointValue?, scope: Scope?) {
            self.id = id
            self.when = when
            self.value = value
            self.scope = scope
        }

        public init(yaml object: YamlObject) {
            id = object.string("id")
            when = object.decode("when", as: Condition.self)
            value = object.decode("value", as: PointValue.self)
            scope = object.decode("scope", as: Scope.self)
        }
    }

    // MARK: - Multipliers, dupes, output

    public struct MultiplierBinding: YamlRecord, Equatable, Sendable {
        public var id: String?
        public var set: String?
        public var from: String?
        public var scope: Scope?
        public var label: String?
        public var appliesWhen: AppliesWhen?
        /// Multiple of the number of multipliers per band (WAE: 80m ×4, 40m ×3, higher ×2);
        /// only for scope `PER_BAND`/`PER_BAND_MODE`, `nil` = weight 1.
        /// Java `Map<String, Integer>` (`LinkedHashMap`), values may be `nil`.
        public var bandWeights: YamlOrderedMap<Int>?
        /// The multiplier counts only for QSOs meeting this condition (N1MM `CountMultOnlyFor`,
        /// `DoNotCountMultOnlyFor`, `DoNotCountMeAsMult`: `when: { not: { ownDxcc: true } }`). Swift-only key.
        public var when: Condition?
        /// The binding counts into the multiplier `countsAs` (its id): an exception of a multiplier for some QSOs
        /// (DXLog `MULTn_EXCEPTION`: another set, source or a fixed value), still one multiplier. Swift-only key.
        public var countsAs: String?
        /// A fixed multiplier value instead of `from` (DXLog `VALUE:DX`: every DX station is the multiplier `DX`).
        /// Swift-only key.
        public var value: String?
        /// An expression giving the multiplier value from the source: `value` (the field, or the call with
        /// `from: callsign`) and `call` (the worked call) — `key: "left(value, 4)"` (DXLog `MULTn_FX`; MCL-202).
        /// Swift-only key.
        public var key: String?
        /// The id of a sent exchange field whose value (my own district, square... from the QSO's sent exchange) always
        /// counts as a multiplier of this binding: it is seeded into the scope (once / band / mode) of the first QSO
        /// the binding evaluates there, so it counts in `multTotal` and a QSO with that value is not a new multiplier
        /// (SSB liga, VKV Provozní aktiv; MCL-209). An empty value, or one invalid for the set (or unknown to a
        /// `closed` set), seeds nothing. Swift-only key.
        public var includeOwn: String?

        /// The multiplier the binding counts into: `countsAs`, otherwise its own id.
        public var trackerId: String? { countsAs ?? id }

        public init(id: String?, set: String?, from: String?, scope: Scope?, label: String?,
                    appliesWhen: AppliesWhen?, bandWeights: YamlOrderedMap<Int>? = nil, when: Condition? = nil,
                    countsAs: String? = nil, value: String? = nil, key: String? = nil, includeOwn: String? = nil) {
            self.key = key
            self.includeOwn = includeOwn
            self.when = when
            self.countsAs = countsAs
            self.value = value
            self.id = id
            self.set = set
            self.from = from
            self.scope = scope
            self.label = label
            self.appliesWhen = appliesWhen
            self.bandWeights = bandWeights
        }

        public init(yaml object: YamlObject) {
            id = object.string("id")
            set = object.string("set")
            from = object.string("from")
            scope = object.decode("scope", as: Scope.self)
            label = object.string("label")
            appliesWhen = object.decode("appliesWhen", as: AppliesWhen.self)
            when = object.decode("when", as: Condition.self)
            countsAs = object.string("countsAs")
            value = object.string("value")
            key = object.string("key")
            includeOwn = object.string("includeOwn")
            bandWeights = object.map("bandWeights", of: Int32.self).map { weights in
                var out = YamlOrderedMap<Int>()
                for pair in weights.pairs {
                    out.set(pair.key, pair.value.map(Int.init))
                }
                return out
            }
        }
    }

    public struct Dupe: YamlRecord, Equatable, Sendable {
        public var scope: Scope?
        public var dupeWorthZero: Bool?
        /// N1MM `DupeType 4`: no dupe check, a station may be worked any number of times. Swift-only key.
        public var none: Bool?
        /// N1MM `DupeQSOMinutesAgo`: the same station may be worked again after this many minutes. Swift-only key.
        public var reworkMinutes: Int?
        /// N1MM `DupeSqlString`: a received field that is part of the dupe key (a rover or mobile in another
        /// county / grid may be worked again). Swift-only key.
        public var byField: String?
        /// `byModeGroup: true` (engine level 2, MCL-229): with `PER_MODE` / `PER_BAND_MODE` the mode is its group
        /// (`CW`, `PHONE` = SSB, AM, FM, `DIGI` = RTTY, PSK, FT8, ...), so RTTY and PSK are one category.
        public var byModeGroup: Bool?
        /// `noConsecutiveModeGroup: true` (engine level 2, MCL-255): working the same station straight after the
        /// previous QSO, on the same band but in another mode group, is a dupe (CQ-WE: "working the same station
        /// consecutively on the same band in different categories is not allowed").
        public var noConsecutiveModeGroup: Bool?

        public init(scope: Scope?, dupeWorthZero: Bool?, none: Bool? = nil, reworkMinutes: Int? = nil,
                    byField: String? = nil, byModeGroup: Bool? = nil, noConsecutiveModeGroup: Bool? = nil) {
            self.byModeGroup = byModeGroup
            self.noConsecutiveModeGroup = noConsecutiveModeGroup
            self.scope = scope
            self.dupeWorthZero = dupeWorthZero
            self.none = none
            self.reworkMinutes = reworkMinutes
            self.byField = byField
        }

        public init(yaml object: YamlObject) {
            scope = object.decode("scope", as: Scope.self)
            dupeWorthZero = object.bool("dupeWorthZero")
            none = object.bool("none")
            reworkMinutes = object.int("reworkMinutes").map(Int.init)
            byField = object.string("byField")
            byModeGroup = object.bool("byModeGroup")
            noConsecutiveModeGroup = object.bool("noConsecutiveModeGroup")
        }
    }

    /// The level of the definition language this app knows. 1: v0.9.0-rc1. 2: the keys of
    /// `engineLevel2Keys` (MCL-177 – MCL-229); a definition using one declares `requires: { engine: 2 }`.
    public static let engineLevel: Int = 2

    /// Keys added after v0.9.0-rc1 that an older app would silently get wrong (it ignores an unknown key).
    public static let engineLevel2Keys: [String] = [
        "workedMaritimeMobile", "receivedEqualsSent", "callMatches", "ownCallMatches", "sentMatches", "resetDupes",
        "countsAs", "ownCategoryMatches", "key", "normalize", "prefixAreaMatches", "ownPrefixAreaMatches",
        "distanceMatches", "formula", "includeOwn", "stages", "modeGroup", "byModeGroup", "noConsecutiveModeGroup", "perMode", "inPeriods", "sameAsOwnPrefixArea", "perBandScore",
        "minutesByMode", "workedLocator", "ownLocator", "pointsTable", "lastReceived",
    ]

    /// `requires`: the definition language level the definition needs.
    public struct Requires: YamlRecord, Equatable, Sendable {
        public var engine: Int?

        public init(engine: Int?) {
            self.engine = engine
        }

        public init(yaml object: YamlObject) {
            engine = object.int("engine").map(Int.init)
        }
    }

    public struct Cabrillo: YamlRecord, Equatable, Sendable {
        public var contestName: String?
        public var sentOrder: [String?]?
        public var receivedOrder: [String?]?

        public init(contestName: String?, sentOrder: [String?]?, receivedOrder: [String?]?) {
            self.contestName = contestName
            self.sentOrder = sentOrder
            self.receivedOrder = receivedOrder
        }

        public init(yaml object: YamlObject) {
            contestName = object.string("contestName")
            sentOrder = object.list("sentOrder", of: String.self)
            receivedOrder = object.list("receivedOrder", of: String.self)
        }
    }

    public struct Ui: YamlRecord, Equatable, Sendable {
        public var entryOrder: [String?]?
        public var logColumns: [String?]?

        public init(entryOrder: [String?]?, logColumns: [String?]?) {
            self.entryOrder = entryOrder
            self.logColumns = logColumns
        }

        public init(yaml object: YamlObject) {
            entryOrder = object.list("entryOrder", of: String.self)
            logColumns = object.list("logColumns", of: String.self)
        }
    }

    // MARK: - Root

    /// Java `int`: a missing key and `~` → `0`. A version above
    /// `ContestDefinitionLoader.currentSchemaVersion` is rejected by the loader.
    public var schemaVersion: Int
    public var id: String?
    public var metadata: Metadata?
    public var period: Period?
    public var bands: [String?]?
    public var modes: [String?]?
    public var categories: [Category?]?
    public var stationClasses: [StationClass?]?
    public var exchange: Exchange?
    public var scoring: Scoring?
    public var multipliers: [MultiplierBinding?]?
    public var dupe: Dupe?
    public var cabrillo: Cabrillo?
    /// `requires: { engine: 2 }`: the definition needs this level of the definition language
    /// (`ContestDefinition.engineLevel`); an app that knows a lower level does not load it (MCL-201). Swift-only key.
    public var requires: Requires?
    public var ui: Ui?
    public var operating: Operating?
    /// N1MM `QsoNumbersByBand`: serial numbering (Swift-only key).
    public var numbering: Numbering?
    /// N1MM `IsWorkable`: who may be worked (`continentIs: EU`, `not: { ownDxcc: true }`…); a QSO outside it is
    /// logged with a warning and scores nothing. Swift-only key.
    public var workable: Condition?
    /// QSO party in-state stations (Swift-only key): my ARRL section from the station data is one of `sections`
    /// (N1MM decides in-state / out-of-state the same way). Read by the condition `inState`.
    public var inState: InState?
    /// Extra ADIF fields of the file export (Swift-only key): ADIF name → received field id, or `=text` for a fixed
    /// value (`{ SAT_NAME: sat, PROP_MODE: "=SAT" }`, N1MM DXSATELLIT).
    public var adif: YamlOrderedMap<String>?
    /// The generic text export (Swift-only key): `export: { text: "{date:10} {time:4} {call:13} {nr:-4}" }`.
    public var export: Export?
    /// The contest's member list (Swift-only key): a `MEMBERS` list file in the contest data's `multipliers/`
    /// directory (`callHistory: cwops_members.yml`), merged into the call history while the contest is open. An
    /// older app ignores the key, so it needs no `requires`.
    public var callHistory: String?

    public struct Export: YamlRecord, Equatable, Sendable {
        public var text: String?

        public init(text: String?) {
            self.text = text
        }

        public init(yaml object: YamlObject) {
            text = object.string("text")
        }
    }

    public struct InState: YamlRecord, Equatable, Sendable {
        public var sections: [String?]?

        public init(sections: [String?]?) {
            self.sections = sections
        }

        public init(yaml object: YamlObject) {
            sections = object.list("sections", of: String.self)
        }

        /// Is the ARRL section one of `sections`? (trimmed, case-insensitive; blank = no)
        public func contains(section: String?) -> Bool {
            let wanted: String = KotlinText.trim(section ?? "").uppercased()
            guard !wanted.isEmpty, let sections else { return false }
            return sections.contains { ($0.map { KotlinText.trim($0).uppercased() }) == wanted }
        }
    }

    /// `numbering`: `perBand` = a sequence of its own on every band; `perMode` = on every mode; `multiOpOnly` = only in a multi-transmitter
    /// category (N1MM `QsoNumbersByBand 2`).
    public struct Numbering: YamlRecord, Equatable, Sendable {
        public var perBand: Bool?
        public var multiOpOnly: Bool?
        /// A sequence of its own for every mode (the serial number restarts for CW and for SSB).
        public var perMode: Bool?

        public init(perBand: Bool?, multiOpOnly: Bool? = nil, perMode: Bool? = nil) {
            self.perBand = perBand
            self.multiOpOnly = multiOpOnly
            self.perMode = perMode
        }

        public init(yaml object: YamlObject) {
            perBand = object.bool("perBand")
            multiOpOnly = object.bool("multiOpOnly")
            perMode = object.bool("perMode")
        }

        /// Numbering per band for the setup's categories (`TRANSMITTER` other than `ONE` counts as multi).
        public func perBand(category: [String: String]) -> Bool {
            guard perBand == true else { return false }
            guard multiOpOnly == true else { return true }
            let transmitter: String = (category["TRANSMITTER"] ?? "").uppercased()
            let op: String = (category["OPERATOR"] ?? "").uppercased()
            return op == "MULTI-OP" && (transmitter == "UNLIMITED" || transmitter == "DISTRIBUTED")
        }
    }

    public init(schemaVersion: Int = 0, id: String?, metadata: Metadata? = nil, period: Period? = nil,
                bands: [String?]? = nil, modes: [String?]? = nil, categories: [Category?]? = nil,
                stationClasses: [StationClass?]? = nil, exchange: Exchange? = nil, scoring: Scoring? = nil,
                multipliers: [MultiplierBinding?]? = nil, dupe: Dupe? = nil, cabrillo: Cabrillo? = nil,
                ui: Ui? = nil, operating: Operating? = nil) {
        self.schemaVersion = schemaVersion
        self.id = id
        self.metadata = metadata
        self.period = period
        self.bands = bands
        self.modes = modes
        self.categories = categories
        self.stationClasses = stationClasses
        self.exchange = exchange
        self.scoring = scoring
        self.multipliers = multipliers
        self.dupe = dupe
        self.cabrillo = cabrillo
        self.ui = ui
        self.operating = operating
    }

    public init(yaml object: YamlObject) {
        schemaVersion = object.int("schemaVersion").map(Int.init) ?? 0
        id = object.string("id")
        metadata = object.decode("metadata", as: Metadata.self)
        period = object.decode("period", as: Period.self)
        bands = object.list("bands", of: String.self)
        modes = object.list("modes", of: String.self)
        categories = object.list("categories", of: Category.self)
        stationClasses = object.list("stationClasses", of: StationClass.self)
        exchange = object.decode("exchange", as: Exchange.self)
        scoring = object.decode("scoring", as: Scoring.self)
        multipliers = object.list("multipliers", of: MultiplierBinding.self)
        dupe = object.decode("dupe", as: Dupe.self)
        cabrillo = object.decode("cabrillo", as: Cabrillo.self)
        requires = object.decode("requires", as: Requires.self)
        ui = object.decode("ui", as: Ui.self)
        operating = object.decode("operating", as: Operating.self)
        numbering = object.decode("numbering", as: Numbering.self)
        workable = object.decode("workable", as: Condition.self)
        inState = object.decode("inState", as: InState.self)
        adif = object.map("adif", of: String.self)
        export = object.decode("export", as: Export.self)
        callHistory = object.string("callHistory")
    }
}
