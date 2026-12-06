# Contest definition editor

![Definition editor — contest YAML, check and preview](img/definition-editor.png)

Equivalent of the N1MM+ **UDC Editor**
([The UDC Editor](https://n1mmwp.hamdocs.com/appendices/udc-editor/#The_UDC_Editor)).
Contests are declarative YAML in the contest data directory ("Nastavení → Závod →
Nastavení dat závodů…", Settings → Contest → Contest data settings...); the editor
edits them directly in the application.

To open it: **"Nástroje → Editor definic…"** (Tools → Definition editor...)

## The window

| Part | What it does |
|---|---|
| **Contests** (left) | definitions from `<data>/contests/*.yaml`; a click opens the file |
| **"Nový ze šablony…"** (New from template...) | asks for an id (= file name, lowercase letters, digits, `-`, `_`) and inserts a valid template: RST + serial number, 1 point per QSO, DXCC multipliers per band |
| **"Duplikovat…"** (Duplicate...) | a copy of the open definition under a new id — the quickest way to a variant of an existing contest |
| **text** (middle) | the YAML definition, monospaced font |
| **Check** (right) | live while typing: YAML syntax (with line and column), unknown keys, the definition validator, **references to nonexistent multiplier sets**, mismatch of `id` with the file name. ✖ error, ⚠ warning |
| **Preview** | name, bands, modes, duration, exchange fields, multipliers, score formula, dupe, Cabrillo name |
| **"Uložit"** (Save) | writes the file atomically (first to a temporary one, then a move) |
| **"Uložit a přenačíst závody"** (Save and reload contests) | additionally reloads the definitions so the contest can be selected right away in New contest |
| **"Zahodit změny"** (Discard changes) | returns the text to the saved state |

The contest calendar can also open the editor: for a contest without a definition, **Otevřít definici závodu** starts
a new definition from the generic one the rules correspond to (see [Contest calendar](contest-calendar.md)). Saving it
reloads the definitions and tells the calendar, so the contest can be created from it. For a contest that already has a
definition, **Zobrazit / upravit definici** opens that definition in the editor.

A definition with errors can be saved (work in progress), but the application
skips it when loading — it does not appear in the contest list until you fix the
errors. You can switch to another file only without unsaved changes; otherwise the footer names the unsaved
definition (a new one made from the calendar counts too, as it is not saved yet) and says to save it with **Uložit** or
discard the changes with **Zahodit změny**.

## The definition language in brief

```yaml
schemaVersion: 1
id: my-contest                 # = název souboru
metadata: { name: "Můj závod", organizer: "", officialUrl: "" }
period: { durationHours: 24 }  # bez period = bez konce; 90 min: durationHours: 2, durationMinutes: 90; sezení: sessions: { start: "1200", minutes: 30 }
bands: [80m, 40m, 20m]
modes: [CW, SSB]
exchange:
  sent:     [ { id: rst, type: RST, source: AUTO_RST }, { id: nr, type: SERIAL, source: AUTO_SERIAL } ]
  received: [ { id: rst, type: RST, required: true },   { id: nr, type: SERIAL, required: true } ]
scoring:
  qsoPoints: { mode: FIRST_MATCH, default: 1 }   # pravidla `rules:` s podmínkami when
  total: "qsoPoints * multTotal"
multipliers:
  - { id: countries, set: dxcc_entities, from: callsign, scope: PER_BAND }
dupe: { scope: PER_BAND_MODE, dupeWorthZero: true }
cabrillo: { contestName: MY-CONTEST, sentOrder: [rst, nr], receivedOrder: [rst, nr] }
ui: { entryOrder: [call, rst, nr], logColumns: [time, call, band, mode, rst, nr] }
```

- field **type**: `RST RS SERIAL INTEGER TEXT LOCATOR CQ_ZONE ITU_ZONE DXCC PREFIX HQ
  NATIONAL STATE PROVINCE DISTRICT IOTA QTC`.
- **source** of a sent field: `MANUAL AUTO_RST AUTO_SERIAL FROM_STATION DERIVED ROVER_QTH`.
- **scope** of multipliers and dupe: `PER_BAND PER_BAND_MODE PER_MODE ONCE`.
  `dupe: { scope: PER_BAND_MODE, byModeGroup: true }` counts the mode group instead of the mode (`CW`, `PHONE` = SSB, AM, FM, `DIGI` = RTTY, PSK, FT8 and the other data modes; RTTY and PSK are one group). `noConsecutiveModeGroup: true` in `dupe` also makes a QSO a dupe when the QSO added just before it was with the same station on the same band in another mode group (CQ-WE: the same station may not be worked consecutively on one band in different categories); a QSO with an unknown mode is never affected.
- the multiplier **set** = the id of a set in `<data>/multipliers/` (the list is
  at the bottom of the right panel).

### Further rules (N1MM UDC equivalents)

| Key | What it does | N1MM UDC |
|---|---|---|
| `when: { workedMaritimeMobile: true }` | a condition that holds when the worked call ends with `/MM` (e.g. no country multiplier for a maritime mobile station: `when: { not: { workedMaritimeMobile: true } }` on the multiplier) | — |
| `when: { receivedEqualsSent: { field: district, sent: out } }` | a condition that holds when the received field equals my own sent value of the sent field `out` (from my sent exchange of the QSO). My own district is then no multiplier: `when: { not: { receivedEqualsSent: … } }` on the multiplier | — |
| `when: { modeGroup: CW }` (`PHONE`, `DIGI`) | a condition that holds when the QSO mode is in the group. With the scope `PER_BAND_MODE_GROUP` for the dupe check and one multiplier per group (`scope: ONCE`, `when: { modeGroup: … }`) plus `scoring.parts` it scores each group separately (CQ-WE) | — |
| `when: { callMatches: "RI1AN.*" }`, `when: { ownCallMatches: ".*/P" }` | a condition that holds when the worked call / my own call matches the regex as a whole (upper case) | — |
| `when: { sentMatches: { field: exch, regex: "DX" } }` | a condition that holds when my own sent value of the sent field matches the regex as a whole (e.g. different points for a station that sends `DX`) | — |
| `when: { ownCategoryMatches: { field: POWER, regex: "QRP\|LOW" } }` | a condition that holds when my category in the contest setup (`POWER`, `OVERLAY`, `STATION`…, the Cabrillo `CATEGORY-` keys) matches the regex as a whole | — |
| `when: { prefixAreaMatches: "SM\\.0" }`, `ownPrefixAreaMatches` | a condition on the worked / my own prefix area: the main DXCC prefix, `.` and the call area digit (`SM.0`, `EA.7`, `OH0.0`) | — |
| `when: { sameAsOwnPrefixArea: true }` | a condition that holds when the worked station is in my own prefix area (the same main DXCC prefix and call area digit as my call). My own call district is then no multiplier: `when: { not: { sameAsOwnPrefixArea: true } }` on the multiplier (CNCW) | — |
| `when: { distanceMatches: { field: grid, expr: "km > 500 && km <= 2500" } }`; `perKm: { field: grid, factor: 1, formula: "1 + floor(km / 500)" }` | a condition on the distance to the worked locator, and points as a formula of the distance (`km`; the formula knows `log10(x)`, the decimal logarithm: `10 * log10(km)` is the UA1DZ points). `perKm: { workedLocator: KO59, … }` measures the distance to that fixed locator instead of the received field (UA1DZ counts every station of St. Petersburg and the Leningrad Oblast at `KO59`; their exchange is an RDA code, not a locator). Needs `requires: { engine: 2 }` | — |
| `when: { timeBetween: "2200-0559" }` | a condition that holds for QSOs in this UTC window (both minutes included, it may wrap midnight) | `PointsMultAtTimeGMT` |
| `when: { inPeriods: ["SAT 1600-SUN 0359", "SUN 1300-SUN 2159"] }` | a condition that holds for QSOs inside one of these UTC operating periods (weekday and `HHMM` at both ends, both minutes included, so a period ending at 04:00 is written `0359`; a period may wrap the end of the week). For a contest with a break between two periods (QSO parties, Makrothen RTTY, RSGB Low Power): put it in `workable` (`workable: { inPeriods: [ … ] }`, or in an `allOf` with the station rule) so a QSO made in the break is logged but gets no points, multipliers or bonuses, like a station that is not workable. The calendar already carries one interval per period; `period` still gives the span from the first start to the last end for the New contest dialog. Needs `requires: { engine: 2 }` | — |
| `value: { pointsTable: { own: zone, field: zone, columns: "1 2 3", rows: { "1": "11 12 13", "2": "12 11 12", "3": "13 12 11" } } }` | the points of a QSO read from a table: the row is my own value of the sent field `own` (my zone), the column is the worked station's value of the received field `field`; `columns` lists the worked values, each row holds one whole number per column (separated by spaces), a value that is not in the table gives 0 points. The columns must be distinct and every row as long as `columns`, the editor checks it. Needs `requires: { engine: 2 }` | Russian Championship (RUCH), Asiatic Russia Championship, Alessandro Volta RTTY DX Contest |
| `qsoPoints.factors: [ { when: …, factor: 2 } ]` | the points of a QSO are multiplied by the factor of every entry whose condition holds (time, band, mode, continent, country…) | `PointsMultAtTime…`, `PointsMultByBand/Mode/Continent/Country` |
| `scoring.powerFactor: { HIGH: 1, LOW: 2, QRP: 4 }` | the final score is multiplied by the factor of the power category chosen in the contest setup (`HP`/`LP` work as keys too); a category not listed = ×1 | `PowerMult` |
| a multiplier's `when: { not: { ownDxcc: true } }` | the multiplier counts only for QSOs meeting the condition — e.g. not for my own country, only for some countries (`dxccIn`) or continents | `DoNotCountMeAsMult`, `CountMultOnlyFor`, `DoNotCountMultOnlyFor` |
| a multiplier's `countsAs: <id>` and `value: DX` | an exception of a multiplier: a second binding with its own `when`, set and source (or a fixed `value`) that counts into the multiplier `<id>` — e.g. US states, and `DX` once for all other stations | — |
| a multiplier's `includeOwn: out` | my own value of the sent field `out` (my district, my locator square... from the sent exchange of the QSO) always counts as a multiplier: the first QSO in each scope of the multiplier (once / per band / per mode) puts it in, it counts in the score and in the multiplier count, and a QSO with that value is no new multiplier. An empty value, or one the set does not accept (a district not in the closed OK/OM list), adds nothing. SSB liga (own district) and VKV Provozní aktiv (own square on each band) use it | — |
| a multiplier's `key: "left(value, 4)"` | the multiplier value is computed by an expression over the source (`value` = the field, or the call with `from: callsign`; `call` = the worked call; `dxcc`, `continent` and `prefixArea` of the worked station). Text functions: `left(x, n)`, `right(x, n)`, `skip(x, n)`, `pad(x, n)` (zeros on the left), `upper(x)`, `lastLetter(x)`, `digits(x)`, `concat(a, b)`, `callArea(x)` (the first digit after the prefix) | — |
| a received field's `normalize: "pad(value, 3)"` | the entered value is rewritten by the expression before it is checked and scored (`value`, `call`); `pad` pads only numbers, `alias(value, 'NF=NL;LB=NL')` replaces whole values by a table | — |
| `dupe: { none: true }` | no dupe check, a station may be worked any number of times | `DupeType 4` |
| `dupe: { reworkMinutes: 30 }` | the same station (within `scope`) may be worked again 30 minutes after the last QSO that counted | `DupeQSOMinutesAgo` |
| `dupe: { byField: qth }` | the received field is part of the dupe: a mobile or rover in another county / grid is a new station | `DupeSqlString` |
| `period.sessions: { start: "1200", minutes: 60, resetMultipliers: true }` | in every session the multipliers count anew | `ResetMultsEverySession` |
| `period.sessions: { …, resetDupes: false }` | a station worked in an earlier session is still a dupe (by default each session is worked anew); with `start: "0000", minutes: 2400` the sessions are UTC days (the length is read as hhmm, so 24 hours is `2400`; `1440` would be 14 hours 40 minutes) | — |
| `period.sessions: { …, minutesByMode: { RTTY: 15 } }` | the sessions of some modes are of their own length (counted from the same `start`; the other modes keep `minutes`): a key is a mode (`RTTY`) or a mode group (`CW`, `PHONE`, `DIGI`), the mode wins; the length is 5 to 999 minutes. The dupe check follows the mode of each QSO (and `resetMultipliers`, whose session numbers are then per mode length, so use it with a mode-specific scope). A `TOUR` command of the operator sets one length for all modes. Kalakukko and Viitosten syysottelu use it (one-hour periods for SSB and CW, shorter ones for RTTY). Periods that follow the clock and have a break between them need no key of their own: sessions that cover each period once, `inPeriods` in `workable` and `resetMultipliers` do it (NRRL Telefonitest, NRRL Vintertest, Russian Cup). Needs `requires: { engine: 2 }` | — |
| `exchange: { stages: [ { stage: 2, sent: [ … ] } ] }` | a different sent exchange from a later stage on. A stage is a session of `period.sessions` counted from the start of the contest (stage 1 = the first session, so `period.sessions` is required): from stage `stage` until the next entry the station sends the fields of that entry's `sent` instead of `exchange.sent`, which stays stage 1. The entry must have as many fields as `exchange.sent` (the stored sent exchange is read by position, and `cabrillo.sentOrder` names the ids of `exchange.sent`); the received fields stay the same for all stages. The contest setup asks for the fields of every stage at once (`FROM_STATION` fields with different ids), and from the start of the next stage the entry window header, the CW exchange (`{EXCH}`) and the sent exchange stored with each QSO follow by themselves; a time before the start counts as stage 1, one after the end as the last stage. SNP Anniversary Contest uses it (postcode + initials, then district + year of birth) | — |
| `numbering: { perBand: true }` | the serial number runs on each band separately; with `multiOpOnly: true` only in a multi-transmitter category (`MULTI-OP` with `UNLIMITED` / `DISTRIBUTED`) | `QsoNumbersByBand 1` / `2` |
| `numbering: { perMode: true }` | the serial number runs on each mode separately (CW and SSB each start at the first serial); it can be combined with `perBand: true`, then every band and mode pair is a series of its own. IPARC Contest uses it | — |
| `workable: { continentIs: EU }` | who may be worked (any condition); a QSO outside it is logged with a warning and scores no points and no multipliers | `IsWorkable` |
| received field `prefill: [ { when: { entityIn: [223] }, value: "400" }, { value: "100" } ]` | the space bar leaving the call field puts the value of the first rule whose condition holds for the worked station (a rule without `when` always does) into the field while it is empty; a typed value is never replaced. The ARRL DX (W/VE and DX) definitions use it for the DX station's default power (100 W; 200 W UA/UA2/UA9/UK/UN/UR; 400 W G/GM/GI/GD/GW; 500 W I/IS) | ARRL DX default power |
| sent field `source: DERIVED` with `derive: lastCall2L` / `lastCallSuffix` | the last two letters / the suffix of the previous QSO's call (anything after `/` is ignored) is sent | `Last2L`, `LastCallSuff` |
| sent field `source: DERIVED` with `lastReceived: prev` | the value that the previous QSO of the log had in the received field `prev` is sent (the received exchange of that QSO is read by position, so it needs a value for every received field); in the first QSO, and when the previous one cannot be read, the value of the contest setup for this sent field's own id is sent, so the setup asks for it. Needs `requires: { engine: 2 }`. NRRL Fylkestest uses it (the county code received in the previous contact) | — |
| `exchange: { freeForm: true, … }` | the entry window has one exchange box instead of a box per field; the words are assigned to the fields by their shape in any order (see below) | Sweepstakes exchange |
| `inState: { sections: [EB, LAX, SCV] }` + condition `inState: true` | a QSO party's in-state stations: my ARRL section (station data) is in the list; a new log says whether you count as in-state or out-of-state | in-state / out-of-state of QSO parties |
| condition `fieldMatches: { field: qth, regex: "^[A-Z]{4}$" }` | the received field matches the regex (e.g. a county code rather than a state); e.g. UK DX BPSK63 counts no multiplier for the DXDA number `0000` of the mobile stations with `when: { not: { fieldMatches: { field: exch, regex: "^0+$" } } }` on the multiplier | `IsWorkable`, section tests |
| a value of a `FIXED` set with `attributes: { countsAs: CA }` | another spelling of that multiplier, not a value of its own (a California county counts as CA) | state multipliers of QSO parties |
| a `FIXED` set with `closed: true` | the set's list is complete: a value outside it (a typo such as district `QQQ`) is still flagged as unknown, but counts as no multiplier; without the key an unknown value is flagged and counts. The OK/OM districts and the sets with a complete official list (ARRL/RAC sections, the county and state lists of the QSO parties, US states and Canadian provinces, the national lists of EA, HA, HB, JA, LZ, PA, REF, SP, UR, UKEI, XE, YO and YU) are closed; organiser-maintained lists (RDA, KDA, SP poviats, NRAU-Baltic, PA-Beker, Portugal Day, 9A) and the sets of IARU HQ societies and Italian provinces stay open. Older versions ignore the key and count the unknown value | — |
| `scoring.parts: [ { id: in, label: "Indiana", when: …, multipliers: [inCounties], total: "qsoPoints * multTotal", powerFactor: { QRP: 3 } } ]` | several contests scored from one log: each part takes the points and QSOs matching its `when`, the sum of its own multiplier bindings (`multTotal`; every `mult.<id>` is available too) and its own formula (default `qsoPoints * multTotal`) and power factor; the score is the sum of the parts and the Score window lists them. Versions without the key ignore it and use `scoring.total`, so keep `total` as a sensible fallback. A comparison in a formula is 1 or 0, so a bonus for a part with enough QSOs is `"qsoPoints * multTotal + 100 * (qsoCount >= 5)"` (`qsoCount` counts every QSO of the part, dupes included) | combined same-weekend QSO parties (`IN7QPNE`), CQ-WE |
| `scoring: { perBandScore: true, total: "qsoPoints * multTotal" }` | band-by-band scoring: `total` is evaluated for every band from that band's own `qsoPoints`, `qsoCount` and multipliers (`multTotal`, every `mult.<id>`), and the score is the sum over the bands (the Score window lists the bands like parts). Only multipliers with a band in their scope (`PER_BAND`, `PER_BAND_MODE`) count in a band; `bonusPoints` and `qtcPoints` are 0 in the band formula and are added to the sum once. Ignored with `scoring.parts`. Versions without the key multiply the sum of the points of all bands by the sum of all multipliers, so the definition needs `requires: { engine: 2 }` | Balkan HF, AGCW QRP/QRP Party, IPARC, VKV Provozní aktiv |
| `scoring.total: "qsoPoints + sessionsWorked * sent.staz"` | two more variables in the total formula (a part's and a band's too): `sessionsWorked` is the number of sessions of `period.sessions` with at least one QSO (dupes included; 0 without `sessions`), and `sent.<id>` is the station's own sent value of a field (the latest QSO's; text read as a number, 0 when empty), so an own value can be added once for every period worked. Versions without them read both as 0, so the definition needs `requires: { engine: 2 }` and is in `index-v2.txt` only | ES Kasivoti (own seniority + bonus once per period) |
| `adif: { SAT_NAME: sat, PROP_MODE: "=SAT" }` | extra ADIF fields of the ADIF export: a received field's value or a fixed `=text` | DXSATELLIT ADIF fields |
| `export: { text: "{date:10} {time:4} {call:13} {nr:-4}" }` | the layout of File → Export → Text ve formátu závodu (see [import-export.md](import-export.md)) | `CabrilloString`, generic output |
| `callHistory: cwops_members.yml` | the club's member list (a `MEMBERS` list in `multipliers/`) merged into the call history while the contest is open (see [call-history.md](call-history.md#a-contests-member-list)); older versions ignore the key | Associated Files call history |
| received field `split: true` | a value `A/B/C` (a station on a county line) logs one QSO per part; a shorter part takes the first part's leading characters (`ORDES/JEF` = `ORDES` + `ORJEF`) | 7QP county line |
| `period: { startWeekday: SAT, startTime: "1200" }` | the New contest dialog proposes the next such date as the start (unless the saved start is still running) | `StartOfContest` |
| `period: { durationHours: 2, durationMinutes: 90 }` | a contest that does not last whole hours (0600-0730 UTC): `durationMinutes` is the exact length and wins over `durationHours` for the New contest end, whether a saved start is still running, the goal editor's hours (a started hour counts) and the editor summary. Versions without the key ignore it and use `durationHours`, so a published definition gives both, the hours rounded up (the check warns when they do not match). The length does not decide whether a QSO scores — use `workable: { timeBetween: "1730-1759" }` for that | `StartOfContest` / `EndOfContest` |

**Free-form exchange** (`freeForm: true`, ARRL Sweepstakes): type the exchange into the one box as it is heard, e.g.
`123 A 72 OH`, `A 123 OH 72` or `123A 72OH`. Each word goes to the first field it fits that is still empty: fields
with a shape of their own (a number, a report, a zone, a locator or a `validation`) first, free text fields last;
a word mixing digits and letters is split (`123A` = `123` + `A`). A word typed again corrects the earlier value
(`123 A 72 OH 73` → check 73), and a callsign in the box (`K1ABC`) is logged instead of the call field's. The
interpretation is shown above the box (`nr 123 · prec A · ck 72 · sec OH`, `?` = a word that fits nowhere). Give
the serial before the check when both are numbers.

A received or sent field of type `IOTA` is written to Cabrillo with the dash (`EU123` → `EU-123`).

Points taken from an exchange value (`Exchange, *`) are `value: { expr: "nr" }`; points for a filled field
(`IsMisc`) are a rule with `when: { fieldPresent: misc }`.

Full examples are in the built-in definitions (`contest-data/contests/` — CQ WW,
WPX, IARU, OK-OM DX...); it is best to **duplicate** one and edit it.

## Built-in definitions

The published `contest-data/` holds 607 definitions, each listed under its own name (each file's `metadata.description` says
what is simplified against the official rules; `dx`, `dx-serial`, `dxpedition`, `dx-satellite`, `vhf-dx` and `vhf-serial` are the generic logs of N1MM DX, DXSERIAL, DXPEDITION, DXSATELLIT, VHFDX and VHFSERIAL): 10-10 International QSO Party (all modes), 10-10 International QSO Party — Phone, 10-10 International Sprint (10 October), 13 Colonies Special Event, 4 States QRP Group Second Sunday Sprint, 7QP + Indiana + New England + Delaware QSO Parties (combined, IN7QPNE), 7th Call Area QSO Party (7QP), 9A Activity Contest, 9A DX Contest (Croatian DX Contest), 9KCC 15 m Contest, A1CLUB Weekly Contest, Aegean RTTY Contest, Africa All Mode International DX Contest, AGB Party Contest, AGCW Handtastenparty, AGCW Happy New Year Contest, AGCW QRP Contest, AGCW QRP/QRP Party, AGCW VHF/UHF-Contest, AGCW YL-CW Party, AGCW-NTC Friendship QSO Party, Alabama QSO Party (AQP), Alessandro Volta RTTY DX Contest, All Asian DX Contest — CW, All Asian DX Contest — Phone, All Austrian 160 m Contest, All Austrian Exercise AOEE 80/40 m (Not- und Katastrophenfunk Übung), All JA Contest, AM Rally, AM-Testen, Antique Wireless Association CW Activity Day, ANZAC Day Contest, ARAM Six Meters Contest, Araucária VHF Contest, Argentina National 7 MHz Contest, ARI 40/80, ARI International DX Contest, ARI Sections Contest, Arizona QSO Party (AZQP), Arkansas QSO Party (ARQP), Arktika Cup, Arktika Cup Digital, ARRL 10 GHz and Up Contest, ARRL 10-Meter Contest, ARRL 160-Meter Contest, ARRL 222 MHz and Up Distance Contest, ARRL Field Day, ARRL International DX Contest — CW, ARRL International DX Contest — CW (W/VE and DX), ARRL International DX Contest — SSB, ARRL International DX Contest — SSB (W/VE and DX), ARRL International EME Contest, ARRL January VHF Contest, ARRL June VHF Contest, ARRL November Sweepstakes — CW, ARRL November Sweepstakes — SSB, ARRL Rookie Roundup — CW, ARRL Rookie Roundup — RTTY, ARRL Rookie Roundup — SSB, ARRL RTTY Roundup, ARRL September VHF Contest, Asia-Pacific Sprint, Asiatic Russia Championship, Atlantic Canada QSO Party (ACQP), AWA CW Activity Day, Balkan HF Contest, Baltic Contest, Baltic Open VUSHF Championship, BARTG HF RTTY Contest, BARTG RTTY Sprint (January), BARTG Sprint PSK63 Contest, Batalha Naval do Riachuelo Contest (CBNR), Batavia FT8 Contest, BCC QSO Party, Belgian Data Modes WW RTTY, Bill Windle QSO Party (BWQP), Black Sea Cup International (BSCC), Bogor Old and New Contest, Border Guard Day Contest, Brazil Independence Day Contest, British Columbia QSO Party (BCQP), Bucuresti Contest (FT4), Bucuresti HF Contest, Bunkers on the Air (UK BOTA) Activation, California QSO Party (CQP), Canadian Prairies QSO Party (CPQP), Casual HF Operation, Casual VHF Operation, Casual VHF Operation (Grid), CAV Contest, CBJ-DX Contest (Batalha do Jenipapo), CCF Joulu Sprint, Chile WPX Contest (DX stations), Cimrmanův Utajený Contest (CUC), CIS DX PSK Contest, Colorado QSO Party (COQP), Commonwealth Contest (BERU), Concurso CW/Brasil, Concurso Marechal Rondon, Concurso Nacional CW (CNCW), Concurso Nacional de Sufijos, Concurso Nacional Fonia, CQ 160-Meter Contest — CW, CQ 160-Meter Contest — SSB, CQ Bande Basse Italia (CQBBI), CQ Vojvodina, CQ World Wide VHF Contest — Digital, CQ World Wide VHF Contest — SSB/CW/FM, CQ WPX Contest — CW, CQ WPX Contest — SSB, CQ WW DX Contest — CW, CQ WW DX Contest — SSB, CQ WW RTTY DX Contest, CQ WW RTTY WPX Contest, CQ-M International DX Contest, CQ-WE (Western Electric) Contest, CQMM DX (CQ Manchester Mineira DX) Contest, Croatian Activity Contest, CT QRP Club Contest, CVA DX Contest, CWops CW Open, CWops CWT (mini-CWT), DARC 10m Contest, DARC Ausbildungscontest, DARC Christmas Contest (XMAS), DARC Easter Contest, DARC FT4 Contest, DARC RTTY Short Contest, DARC VHF/UHF/SHF Contest, DARC YL Contest, Day of the Radio (Radio Day) VHF Contest, Delaware QSO Party (DEQP), DIG QSO Party HF — CW, DIG QSO Party HF — SSB, DIG QSO Party VHF, DIG Short Contest (Spring / Anniversary) — CW, DIG Short Contest (Spring / Anniversary) — SSB, DIG-R Activity Day, DL RTC Party, DL-DX RTTY Contest, DMC RTTY Contest, DTC German Telegraphy Contest, DX — volné logování, DXPEDITION — DXpedition log, DXSATELLIT — satellite log, DXSERIAL — generic serial number contest, Dzień Dziecka (Children's Day) Contest, E7 6 m Cup, E7 Activity Contest, EA PSK63 Contest, EA RTTY Contest (EARTTY), EA-QRP CW Contest, EPC PSK63 QSO Party, EPC Ukraine DX Contest, EPC WW DX Contest, ES Open Championship, ES ULL-KV, Estonian HF Cup (ES LL-KV), Estonian HF Field Day (ES LL-Välipäev), Estonian Key Contest (ES Kasivoti), EU PSK DX Contest, EU Sprint — CW, EU Sprint — SSB, EU V/U/SHF Contest, EU V/U/SHF Contest with grid multiplier, EUCW 160m CW party, EURASIA HF Championship, European HF Championship, European Union DX Contest (EUDX), Farroupilha Contest VHF, Farroupilha HF Contest, Feld Hell Club Sprint, FIRAC HF Contest, FISTS Sprint, Florida QSO Party (FQP), FOC Marathon, FOC Old School Classic 1960s QSO Party, FRAPR 10 m Contest, GACW WWSA CW DX Contest, Georgia QSO Party (GQP), HA-DX Contest, HA3NS Sprint Memorial Contest, HAM Spirit Contest, HamCation QSO Party, Hamvention QSO Party, Hawaii QSO Party (HIQP), Hawaii QSO Party (HIQP) — Hawaii stations, Hessen Contest KW, Hessen Contest UKW, HF Kup SRRS, His Majesty The King of Spain Contest — CW, His Majesty The King of Spain Contest — SSB, Hlavní závod VRK (VRK Main Contest), Holický pohár (Holice Cup), Hrvatski radioamaterski kup (HRK), HSC CW Contest, HSW Contest (DARC districts H, S, W), Hungarian HF Championship (RH-OB) - CW and SSB, Hungarian HF Championship (RH-OB) - SSB, Hungarian VHF Championship (URH-OB) - CW, Hungarian VHF Championship (URH-OB) - CW and SSB, Hungarian VHF Championship (URH-OB) - SSB, Hungarian Youth Contest HF (IFI), IAC - Italian Activity Contest (VHF and up), IAFA Day Contest, IARU HF Championship, IARU Region 1 50 MHz Contest (CW/SSB), IARU Region 1 50 MHz Contest - F8SH Memorial, IARU Region 1 Field Day — CW, IARU Region 1 Field Day — SSB, IARU Region 1 Marconi Memorial CW Contest, IARU Region 1 UHF Contest (432 MHz), IARU Region 1 UHF/Microwave Contest (1.3-10 GHz), IARU Region 1 VHF Contest (144 MHz), ICWC Medium Speed Test, Idaho QSO Party (IDQP), IG-RY World Wide RTTY Contest, Illinois QSO Party (ILQP), Indiana QSO Party (INQP), INORC Contest, International FT Challenge, International Naval Contest (INC), Iowa QSO Party (IAQP), IPARC Contest, IRTS 2 Metres Counties Contest, IRTS HF Counties Contest, Istra Open Contest, Jakarta DX Contest, Jamboree on the Air / Jamboree on the Internet (JOTA-JOTI), Japan International DX Contest — CW, Japan International DX Contest — Phone, JARL / JARTS WW RTTY Contest, JLRS Hina 33 Contest, K.S. Sainio Memorial Contest, K1USN Slow Speed Test, Kalakukko, Kansas QSO Party (KSQP), KCJ Contest, KCJ Top Band Contest, Kentucky QSO Party (KYQP), Kesäkisa, Kirov Region Cup, KT Kup Srbije, Kup Jadrana, KV Provozní aktiv (KVPA), KV Prvenstvo ZRS, LABRE DX Contest, LABRE QRS-10 Contest, LABRE-RS Digi Contest, Latvian 80 m Contest (4 May), Latvian Republic Proclamation Contest (18 November), Letní QRP závod na VKV (ČAV Summer VHF QRP Contest), Lithuanian Ultrashort Wave Championship, Louisiana QSO Party (LAQP), Lubelski Lipiec 1980, LY VHF/UHF/SHF Contest, Lynx DX Group Vertical 4 Seasons CW Contest, LZ 2 Meters FM Open Contest, LZ DX Contest, LZ DX VHF/UHF/SHF Contest, LZ HF Championship, LZ HF Field Contest, LZ HF Field Contest (40 m), LZ International Six Meters Contest, LZ MILARA Contest, LZ Vasil Levski Contest, LZ VHF Field Day, Maidenhead Mayhem, Maine QSO Party (MEQP), Makrothen RTTY Contest, Maratona QRS-10, Marconi Club ARI Loano QSO Party Day, Marconi Club ARI Loano Slow CW QSO Party, Marconi Memorial Contest (144 MHz CW), Martinský telegrafní závod (VRK St. Martin CW Contest), Maryland-DC QSO Party (MDQP), Masonic Lodges on the Air (MLOTA), Mechanical Key Party, Memoriál OK1WC (MWC), Mexico RTTY International Contest, Michigan QRP Labor Day CW Sprint, Michigan QSO Party (MiQP), Minnesota QSO Party (MNQP), Mississippi QSO Party (MSQP), Mississippi QSO Party (MSQP) — Mississippi stations, Missouri QSO Party (MOQP), Montana QSO Party (MTQP), Moscow Cup CW, Moscow HF Championship, MRAI - DL6RAI Memorial Contest, NAQCC CW Sprint, Naranja CW Contest, Nauryz DX Contest, NCCC FT4 Sprint, NCCC Sprint (NS), Nebraska QSO Party (NEQP), Nevada QSO Party (NVQP), HF class, New England QSO Party (NEQP), New Hampshire QSO Party (NHQP), New Jersey QSO Party (NJQP), New Mexico QSO Party (NMQP), New York QSO Party (NYQP), Nordic Activity Contest (NAC) — 1296 MHz, Nordic Activity Contest (NAC) — 144 MHz, Nordic Activity Contest (NAC) — 432 MHz, Nordic Activity Contest (NAC) — 50 MHz, Nordic Activity Contest (NAC) — Microwave, North American QSO Party — CW, North American QSO Party — RTTY, North American QSO Party — SSB, North American Sprint — CW, North American Sprint — SSB, North Carolina QSO Party (NCQP), North Dakota QSO Party (NDQP), Novi Beograd Contest, NRAU NAC 10m Contest, NRAU-Baltic Contest — CW, NRAU-Baltic Contest — SSB, NRRL Fylkestest, NRRL MGM Weekend, NRRL Månedstest, NRRL National Field Day - HF, NRRL National Field Day - VHF/UHF, NRRL Telefonitest, NRRL Vintertest, NTC Anniversary Party, NTC QSO Party, NZART Memorial Contest, Oceania DX Contest — CW, Oceania DX Contest — Phone, October 23 Youth Contest - VHF (HA VHF IFI), Ohio QSO Party (OhQP), OK CW závod (OM CW preteky), OK DX RTTY Contest, OK QRP závod — Memoriál OK1AIJ (OK QRP Contest), OK SSB závod (OM SSB preteky), OK-OM DX Contest — CW, OK-OM DX Contest — SSB, Oklahoma QSO Party (OKQP), Old New Year Contest, OM Activity, Ontario QSO Party (OQP), Open Ukraine RTTY Championship, ORARI DX Contest (DX stations), ORARI DX Contest (YB stations), Original QRP Contest, PA-Beker Contest, PACC Contest, PACCdigi Contest, Parks on the Air (POTA) Activation, PEARS HF DX Contest, Pennsylvania QSO Party (PAQP), PGA-DIGI, PGA-TEST, PODXS 160 Meter Great Pumpkin Sprint, PODXS 31 Flavors Contest, PODXS 40 Meter Firecracker Sprint, PODXS 80 Meter Jay Hudak Memorial Sprint, PODXS PSKFest, PODXS Saint Patrick's Day Contest, PODXS Three Day Weekend Contest, PODXS Triple Play Low Band Sprint, PODXS Valentine Sprint, Polar Radioman Contest, Polish QRP Contest — Memorial SP9DT, Polní den na VKV (III. subregionální závod), Polska WW BPSK63 Contest, POPOV Memorial Contest, Portugal Day Contest, Preteky k výročiu SNP - Memoriál OM6SA (SNP Anniversary Contest), PRO CW Contest, PRO Digi Contest (PDC), Puskás Kupa URH, QRP ARCI Holiday Spirits Homebrew Sprint, QRP Fox Hunt, QRP HF RTTY Contest, Quebec QSO Party (QCQP), R3A Cup Digi (RTTY Cup MSK TIME), R3R Wolf Hunt, RAC Canada Day Contest, RAC Canada Winter Contest, RAEM International Contest, RCC Cup, RCC Field Day, RCWC Mini-test, RCWC Retro Radio Contest, RCWC RPX Contest, RDA Contest (Russian Districts Award), Real-Time Contest (RTC), REF 160 m Contest, REF Contest (Coupe du REF) — CW, REF Contest (Coupe du REF) — SSB, REF DDFM 50 MHz Contest, REF THF Contest (Championnat de France THF), Rencontres UFT, RH-OB CW, Rheinland-Pfalz Aktivitätsabend 2 m, Rheinland-Pfalz Aktivitätsabend 70 cm, Rheinland-Pfalz Aktivitätsabend 80/10 m, RSGB 1.8 MHz Contest, RSGB 144/432MHz Low Power Contests, RSGB 144MHz May Contest, RSGB 50MHz Trophy Contest, RSGB 80m Autumn Series — CW, RSGB 80m Autumn Series — Data, RSGB 80m Autumn Series — SSB, RSGB 80m Club Championship — CW, RSGB 80m Club Championship — Data, RSGB 80m Club Championship — SSB, RSGB AFS Contest — CW, RSGB AFS Contest — Data, RSGB AFS Contest — SSB, RSGB Club Calls (AFS 160), RSGB CW Field Day, RSGB FT4 Contest, RSGB FT4 International Activity Day, RSGB Hope QSO Party, RSGB Hope QSO Party (FT4), RSGB International DX Contest, RSGB International Low Power Contest, RSGB IOTA Contest, RSGB RoLo Contest, RSGB SSB Field Day, RSGB UK Activity Contests (UKAC VHF/UHF/SHF), RSGB VHF Christmas Cumulatives, RSGB VHF Contest (M1), RSGB VHF Contest (M4), RSGB VHF National Field Day, RT3A Sprint Memorial Contest, RTTYops Weekend Sprint, RTTYops Weeksprint, Russian 160m DX Contest - RU3AX Memorial, Russian Championship CW, Russian Championship SSB, Russian Cup CW, Russian Cup SSB, Russian DX Contest, Russian Radio Team Championship (RRTC), Russian WW Digital Contest, Russian WW MultiMode Contest, Russian WW PSK Contest, Russian WW RTTY Contest, Russian YL/OM Contest, Rybnik Contest (Zawody Rybnickie), SA Sprint, Samuel Morse Memorial Contest, Saratov Oblast Cup (Volzhskie Dali), SARL 40 m Club Sprint, SARL 80 m Club Sprint, SARL 80m QSO Party, SARL HF Contest, SARL Poor Old Pensioners Sprint, SARL Top Band QSO Party, SARL YL QSO Party, SARL Youth QSO Party, SARTG New Year RTTY Contest, SARTG WW RTTY Contest, Scandinavian Activity Contest — CW, Scandinavian Activity Contest — SSB, SCC RTTY Championship, School Club Roundup, Schwaben Contest - HF, Schwaben Contest - VHF/UHF, Scottish DX Contest, SCRY RTTYops WW DX RTTY Contest, SCWC Club Anniversary Contest (KT SCWC), Sea-Pac QSO Party, Silent Key Memorial Contest, SKCC QSO Party, SKCC Straight Key Sprint (SKS), SKCC Straight Key Sprint Europe (SKSE), SKCC Weekend Sprintathon (WES), SL-Testen, Solar Eclipse QSO Party, South America 10m Contest, South America Integration Contest CW (SACW), South Carolina QSO Party (SCQP), South Dakota QSO Party (SDQP), South East VHF Sprints, SP DX Contest, SP DX RTTY Contest, SP-OTC Contest (Zawody SPOTC), Spanish Municipalities Contest (CME), Spring Polar Sprint, Sprint VGE, SRR Digital Cup, SSA Jultest, SSA Månadstest (MT) - CW, SSA Månadstest (MT) - SSB, SSA Portabeltest (SMP), SSB liga, Stew Perry Topband Challenge, Swiss Activity Contest, TA VHF UHF Contest, TA World-Wide DX Contest (CW), TA World-Wide DX Contest (RTTY), TA WW DX Contest, TARA RTTY Melee Contest, Telegrafní závod s ručními klíči (VRK Straight Key Contest), Telephone Pioneers QSO Party (TPQSO), Ten-Meter RTTY Contest, Tennessee QSO Party (TNQP), Tesla Memorial HF CW Contest, Tesla Memorial VHF/UHF/SHF Contest, Texas QSO Party (TQP), Tisza Cup, Trans-Tasman Low Bands Contest, TRC DIGI Contest, TRC DX Contest, Triathlon DX Contest, Tuesday's Telegraphy Contest by SPCWC, Two Capitals Contest, U-QRQ-C Contest, UA1DZ Memorial Cup, UA1DZ Memorial Cup (St. Petersburg and Leningrad Oblast), UA2 QSO Party, UBA DX Contest — CW, UBA DX Contest — SSB, UBA ON Contest — HF, UBA ON Contest — VHF, UBA PSK63 Prefix Contest, UBA Spring Contest, UCC Contest, UCG Open Championship, Udmurtia Open Championship, UK DX BPSK63 Contest, UK/EI DX Contest, UKEICC 80m Contest, UKEICC 80m Summer Series, Ukrainian DX Classic RTTY Contest, Ukrainian DX Contest, Ukrainian DX DIGI Contest, Ukrainian Radio Sport Team Championship, UKSMG 50 MHz Winter Marathon, UKSMG Summer Es Contest, UN DX Contest, Ural Cup (Grechko Memorial), URC DX RTTY Contest, USKA Christmas Contest, USKA Field Day, USKA Helvetia Contest, Vermont QSO Party (VTQP), Veteran Contest (YUOTC), VHF Kup SRRS, VHF-UHF FT8 Activity Contest, VHFDX — VHF/UHF general logging, VHFSERIAL — generic VHF/UHF serial contest, Vidovdan Contest, Viitosten syysottelu, Virginia QSO Party (VAQP), VK Shires Contest, VKV Provozní aktiv (OK Activity Contest VHF-UHF-SHF), VU International DX Contest, WAE DX Contest — CW, WAE DX Contest — RTTY, WAE DX Contest — SSB, Wake-Up! QRP Sprint, Washington Salmon Run, Wednesday mini-contest, Weekly Phone Test (Phone Fray), Weekly RTTY Test, West Virginia QSO Party (WVQP), WIA Australia Day Contest, WIA Remembrance Day Contest, Winter Field Day, Wisconsin QSO Party (WIQP), Worked All Germany (WAG) Contest, Worked All Provinces of China DX Contest (WAPC), World Time Zone Challenge, World Wide Argentina DX Contest, World Wide Award Event (WWA), World Wide Digi DX Contest, World Wide Holyland Contest, World Wide Iron Ham Contest, Worldwide Flora and Fauna (WWFF) Activation, Worldwide Sideband Activity Contest, WRTC 2014, WRTC 2018, WRTC 2022, WRTC 2026, WW PMC Contest, WWFF Green Party, YB DX Contest RTTY, YB DX Contest SSB, YBDXPI FT8 Contest, YBDXPI SSB Contest, YL-OM Contest (Hungary), YLRL DX/NA-YL Anniversary Contest, YLRL YL-OM Contest, YO DX HF Contest, YO International PSK31 Contest, YOTA Contest, YU DX HF Contest, YU KT Maraton, YU UKT Aktiviti, Yuri Gagarin Cup (HF), Yuri Gagarin Cup (Satellite), Zagreb FM Contest, Zimní QRP závod na VKV (ČAV Winter VHF QRP Contest), Zimski KV Kup, ZS1 QSO Party, ZS2 QSO Party, ZS3 QSO Party, ZS4 QSO Party, ZS5 QSO Party, Šumadija Kup, Šumadija Kup PSK.

The call areas of the SARL HF Contest need no key of their own: nine multiplier bindings on the call with the open `open_codes` set, each with a fixed `value` (`1` ... `9`) and a condition `when: { expr: "matches(call, '^(ZS|ZR|ZU)1')" }`, count one multiplier per area and band, and `total: "qsoPoints + 2 * multTotal"` gives the 2 points for each area on each band. The bonus for a station worked on all three bands is not modelled.

Some of the definitions were written after N1MM+ user defined contest (UDC) files, for example the SKCC Straight Key Sprint Europe, the NAQCC CW Sprint, the VHF-UHF FT8 Activity Contest, the NCCC FT4 Sprint and the Wake-Up! QRP Sprint. Their `metadata.description` states the rules as defined (points, multipliers, dupes) and what is not scored; for another UDC file use **Importovat UDC…** (see below).

The multipliers by headquarters (HQ) stations of WRTC 2014, 2018, 2022 and 2026 and the Black Sea Cup International need no key of their own: a multiplier binding on the exchange field with the open `iaru_hq` set (or `bscc_members`) counts the HQ abbreviation, and `when: { expr: "matches(exch, '^[0-9]+$')" }` keeps the DXCC country multiplier to the stations that send an ITU zone, so an HQ station is no country.

Two algorithm sets key on the worked call itself: `worked_calls` (every station is a multiplier, e.g. the OK/OL
stations in OK DX RTTY) and `last_letters` (the last character of the call, the OK1WC memorial).

## Importing an N1MM UDC file

**"Importovat UDC…"** (Import UDC...) converts an N1MM+ user defined contest (`.udc`) into a definition and opens
it as a new, unsaved file. The names, mode, bands, dupe rule (`DupeType`, `DupeQSOMinutesAgo`, `DupeSqlString`),
the exchange from `CabrilloString` (also `Last2L` / `LastCallSuff`), up to three multipliers with their scope and
country restrictions, `PointsPerContact` (fixed, band, mode, continent, country, own country, filled fields,
`Exchange, *`), the point multipliers by time, band, mode, continent and country, `PowerMult`, bonus calls, sessions,
per-band numbering, `IsWorkable`, the usual start and the minimum off time are mapped. Everything that has no
equivalent is listed in `# UDC:` comments at the top — review them, adjust the definition and save it. A
multiplier over a section list the app does not know gets an open set (`<id>_<list>`) in `multipliers/`; replace
it with the real list (Import counties) when you have one.

## Converting DXLog.net contest files

The command line tool `mcl-dxlog` converts DXLog.net contest definition files (the `KEY=VALUE` `.txt` files of
DXLog's `Contest` directory) into draft definitions, one file or whole directories at a time:

```bash
swift run mcl-dxlog <file|directory>... --out <directory> [--contest-data contest-data] [--cty cty.dat]
```

It writes `contests/<id>.yaml` (the id is the file name in lowercase), the multiplier sets it generates to
`multipliers/` (an inline `[MULTIPLIERS START]` list becomes a set `dxlog_<id>` with a `KEY,Name` values file),
`summary.tsv` (file, id, `ok` / `partial` / `fail`, number of unsupported constructs, errors) and `constructs.tsv`
(the unsupported constructs by the number of files). Every draft is checked like the editor does; `--contest-data`
gives the known sets, and with `--cty` any DXCC regex of the file is matched against the country file's prefixes and
three sample QSOs are scored.

Mapped: name, rules link, bands, modes, duration, periods with a fixed start, minimum off time, serial numbering,
`DOUBLE_QSO`, the received fields (also the per-country type `DXCC:regex=MULT;!DXCC:regex=NR`, which becomes station
classes), the sent fields and Cabrillo order from `CABRILLO_LINE`, up to three multipliers (`DXCC`, `WPX`, `CQZONE`,
`ITUZONE`, `HQ`, `CUSTOM`, `FIELD`, `CALLSIGN`, `LASTLETTER`; the count scope, `…_EXCEPTION=…;NONE`,
`…_BAND_BONUS`), `POINTS_FIELD_BAND_MODE` in order as `FIRST_MATCH` rules (own / worked country, same or other
continent, continent, `/MM`, band, mode, hour of the day, received-field regexes, `!` negation), `POINTS_BAND_BONUS`,
`POINTS_TYPE=QRB` and a plain `SCORE_TOTAL_FX`. A DXCC multiplier uses `cqww_countries` only when the file's comment
says WAE, otherwise `dxcc_entities` (DXLog itself counts the WAE list unless `DXCC_DB_USE_ARRL_LIST=YES`). What
cannot be mapped — `FX(…)` expressions, conditions on the own station's setup (`CONFIG->EXCHANGE`, `CONFIG->CLASS`),
call regexes, periods — is listed in `# TODO(dxlog):` comments at the top, and a point rule that cannot be translated
stays as a comment at its place. Review a draft, copy it with its sets into the contest data directory and open it in
the editor.

## Updating definitions from the internet

Equivalent of N1MM **Check for updated contest definitions**. Menu **"Nástroje →
Aktualizovat definice z internetu"** (Tools → Update definitions from the
internet):

- downloads the index (`index-v2.txt`, see below) and the files listed in it from the published
  [`contest-data`](https://github.com/ok1xoe/MacContestLogger/tree/main/contest-data)
  directory (contest definitions, multiplier sets, band plan, digital
  frequencies) into the contest data directory from Settings,
- adds new files and updates changed ones — it **does not overwrite locally
  modified files** (it recognizes them by the hash from the last download in
  `.update-manifest.properties`),
- it does not write a definition that fails the editor's check,
- deletes a file you downloaded earlier when the published **full index** (`index-v2.txt`) no longer lists it (for
  example a duplicate definition that was removed), but only when your copy still matches the hash from the last
  download; a file you edited stays, and the log and the summary say so. Nothing is deleted when the app had to
  fall back to `index.txt` or the index is empty, and files outside the contest data directory are never touched,
- after downloading it reloads the definitions; the status line shows a summary,
  the messages window the details.

While it runs, a window **"Aktualizace definic závodů"** (Update of contest definitions) shows a live log of what
the update is doing: the index being downloaded, every file as it is downloaded and checked, and the outcome of
each one (new, updated, unchanged, local changes kept, error), with a progress bar. When the update ends the window
shows the counts (new, updated, unchanged, kept, errors, and, when there were any, removed and outdated files
with local edits kept); a failure, such as no network or a missing index, is written to the log as well.
While the update runs, **Zrušit** (Cancel) stops it: the downloading ends at the next file, nothing is stored (the
files and the manifest of downloaded hashes stay as they were) and the window says that the update was cancelled.
Every update begins with the step "Zahazuji data z mezipaměti…" (discarding cached data): whatever the downloader
kept from earlier downloads (cached responses, open connections) is dropped, so everything is fetched again.
The update works in two phases. First the whole set of files is downloaded; nothing is written to disk during
that phase, so **Zrušit** (or closing the window) there leaves the files and the manifest untouched. Only when
every file has arrived are they checked and stored, and the manifest of hashes is saved, in one uninterruptible local
phase; a cancel pressed at that point comes too late and the update finishes. (If a file cannot be written the update
fails and the manifest is not saved, though files written before the error stay.)
**Zavřít** (Close) is always available; closing the window while the update runs cancels it. The window has the
usual font stepper. The same window opens from the **Aktualizovat definice z internetu** buttons of the contest
calendar; the one in a contest's detail downloads only that contest's definition and the files it needs (its
multiplier sets, their value lists and its member list).

To return a modified file to the published version, simply delete it and run the
update again.

### The two indexes

The published directory carries two lists of files:

- `index-v2.txt` lists **every** published file. The app downloads it first.
- `index.txt` lists only the files that v0.9.0-rc1 and rc2 can load. Those versions
  read only `index.txt`, know only the `wpx` multiplier set algorithm, and stop
  loading the remaining multiplier sets at the first set they cannot load. The
  sets `last_letters` and `worked_calls` (algorithms `lastLetter`, `callsign`)
  and the contests that use them (EA QRP CW, OK DX RTTY, OK1WC Memorial,
  Russian YL-OM) are therefore listed only in `index-v2.txt`, and so are the
  definitions that use the condition `workedMaritimeMobile` (CQ WW CW, SSB and RTTY,
  OK-OM DX CW and SSB) or `receivedEqualsSent` (OK CW, OK SSB): those versions would ignore it and apply the rule to every QSO.
  SSB liga uses a multiplier's `includeOwn`: those versions would ignore it and score one multiplier too few.
  SNP Anniversary Contest uses `exchange.stages`: those versions would send the stage-1 exchange all contest long.
  The contests with a break between two periods that use `inPeriods` (the QSO parties, Makrothen RTTY, CNCW, URE Municipalities, RSGB Low Power) are listed only in `index-v2.txt`: those versions would score QSOs made in the break.
  Kalakukko and Viitosten syysottelu use `period.sessions.minutesByMode` (and the other contests with periods by the clock `inPeriods` and `resetMultipliers`): those versions would give the RTTY part periods of one hour, so they are in `index-v2.txt` only.
  The Russian Championship (SSB and CW), the Asiatic Russia Championship and the Alessandro Volta RTTY DX Contest use `pointsTable`: those versions would give their QSOs no points, so they are in `index-v2.txt` only.
  UA1DZ Memorial Cup uses `perKm.workedLocator`: those versions would measure the distance to the RDA code of a St. Petersburg station, so it is in `index-v2.txt` only.
  ES Kasivoti uses `sessionsWorked` and `sent.<id>` in its total: those versions would leave out the station's own seniority points, so it is in `index-v2.txt` only.
  VKV Provozní aktiv uses `includeOwn` and `scoring.perBandScore`: those versions would score it differently, so it is in `index-v2.txt` only.
  Most of the definitions converted from DXLog.net contest files (MCL-218, MCL-221) use a newer key (a field's `normalize`,
  a multiplier's `key`, `sentMatches`, `callMatches`...), the worked_calls set, or a multiplier set that lists other
  spellings of a code in a YAML values file, so they are listed only in `index-v2.txt` too; the others are in both lists.
  The definitions that list the band `4m` (the RSGB VHF contests, the EU VHF/UHF/SHF contests and others) are listed only in `index-v2.txt` as well.

A definition that uses one of the keys added after v0.9.0-rc1 (`workedMaritimeMobile`, `receivedEqualsSent`, `sameAsOwnPrefixArea`,
`callMatches`, `ownCallMatches`, `sentMatches`, `ownCategoryMatches`, a multiplier's `countsAs`, `key` or `includeOwn`, a field's
`normalize`, the sessions' `resetDupes`, the exchange's `stages`, the condition `modeGroup`, the dupe's `byModeGroup` and `noConsecutiveModeGroup`, the condition `inPeriods`, the sessions' `minutesByMode`, the `perKm` key `workedLocator`, a point value's `pointsTable`) or lists the band `4m` (70 MHz, unknown to those versions) declares `requires: { engine: 2 }` at the top. An app that knows a lower level of the definition
language refuses such a definition (the editor shows why) instead of scoring it wrongly.

When `index-v2.txt` cannot be downloaded (for example an older copy of
`contest-data` served from elsewhere), the app falls back to `index.txt`.
A new file that every version can load goes into both lists; a file that needs a
newer app goes only into `index-v2.txt` (the tests check both lists against the
directory).
