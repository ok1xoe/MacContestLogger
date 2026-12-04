/// Structural and referential validation of a contest definition. It does not verify the existence of
/// multiplier sets in the registry (that is done by `DefinitionEditing.check`);
/// here the internal consistency of the definition is checked.
///
/// Port of Java `contest/def/ContestValidator.java`. **The order of findings and their
/// texts are a contract** — the definition editor shows them in order and `DefinitionUpdater`
/// reports the first of them. The order is given by the order of checks (id sets are only queried).
public enum ContestValidator {

    public static func validate(_ def: ContestDefinition?) -> ValidationReport {
        var r = ValidationReport()
        guard let def else {
            r.error("definice je null")
            return r
        }
        if def.schemaVersion <= 0 {
            r.error("schemaVersion musí být kladné")
        }
        if let need = def.requires?.engine, need > ContestDefinition.engineLevel {
            r.error("definice vyžaduje novější verzi aplikace (jazyk definic úrovně \(need), "
                    + "tato verze zná \(ContestDefinition.engineLevel))")
        }
        if isBlank(def.id) {
            r.error("chybí id závodu")
        }
        if def.metadata == nil || isBlank(def.metadata?.name) {
            r.warning("chybí metadata.name")
        }
        if let sessions = def.period?.sessions {
            // Java builds the text from `start` and `Integer minutes` (null → "").
            let text = (sessions.start ?? "") + "/" + (sessions.minutes.map { String($0) } ?? "")
            if Tour.parse(text) == nil {
                r.error("period.sessions: start musí být hhmm (UTC) a minutes aspoň \(Tour.minDuration)")
            }
            for pair in sessions.minutesByMode?.pairs ?? [] {
                let minutes = pair.value.map { String($0) } ?? ""
                if Tour.parse((sessions.start ?? "") + "/" + minutes) == nil || (pair.value ?? 0) >= 1_000 {
                    r.error("period.sessions.minutesByMode.\(pair.key): délka musí být 5 až 999 minut")
                }
            }
        }
        if isEmpty(def.bands) {
            r.error("chybí bands")
        }
        if isEmpty(def.modes) {
            r.error("chybí modes")
        }

        let stationClassIds = stationClassIds(def)
        let sentIds = fieldIds(def.exchange?.sent)
        let recvIds = fieldIds(def.exchange?.received)

        validateExchange(def, &r, stationClassIds)
        validateScoring(def, &r)
        validateMultipliers(def, &r, recvIds, stationClassIds)
        validateCabrillo(def, &r, sentIds, recvIds)
        validateStationClasses(def, &r)
        validateParts(def, &r)
        validateDurationMinutes(def, &r)
        validateIncludeOwn(def, &r, sentIds)
        validateStages(def, &r)
        validatePointsTables(def, &r, sentIds, recvIds)
        return r
    }

    /// A `pointsTable` (Swift only, MCL-265; checked last so the Java findings keep their order): `own` is a sent and
    /// `field` a received exchange field, there is at least one column, every row has as many whole numbers as there
    /// are columns, and the columns are distinct.
    private static func validatePointsTables(_ def: ContestDefinition, _ r: inout ValidationReport,
                                             _ sentIds: Set<String>, _ recvIds: Set<String>) {
        var values: [ContestDefinition.PointValue?] = (def.scoring?.qsoPoints?.rules ?? []).map { $0?.value }
        values += (def.scoring?.bonuses ?? []).map { $0?.value }
        for case let table? in values.map({ $0?.pointsTable }) {
            if !sentIds.contains(table.own ?? "") {
                r.error("pointsTable own='\(table.own ?? "null")' není id odesílaného exchange pole")
            }
            if !recvIds.contains(table.field ?? "") {
                r.error("pointsTable field='\(table.field ?? "null")' není id přijatého exchange pole")
            }
            let columns = table.columnKeys
            if columns.isEmpty {
                r.error("pointsTable.columns je prázdné")
            }
            if Set(columns).count != columns.count {
                r.error("pointsTable.columns obsahuje stejnou hodnotu dvakrát")
            }
            if table.rows?.isEmpty ?? true {
                r.error("pointsTable.rows je prázdné")
            }
            for pair in table.rows?.pairs ?? [] {
                guard let numbers = ContestDefinition.PointsTable.numbers(pair.value) else {
                    r.error("pointsTable.rows.\(pair.key): hodnoty musí být celá čísla")
                    continue
                }
                if numbers.count != columns.count {
                    r.error("pointsTable.rows.\(pair.key): \(numbers.count) hodnot, sloupců je \(columns.count)")
                }
            }
        }
    }

    /// `exchange.stages` (Swift only, MCL-210; checked last so the Java findings keep their order): needs
    /// `period.sessions`, every entry has a `stage` number from 2 (stage 1 is `exchange.sent`) used once and a `sent`
    /// list with as many fields as `exchange.sent` (the stored sent exchange is read by position).
    private static func validateStages(_ def: ContestDefinition, _ r: inout ValidationReport) {
        guard let stages = def.exchange?.stages, !stages.isEmpty else { return }
        if def.period?.sessions == nil {
            r.error("exchange.stages vyžaduje period.sessions")
        }
        let baseCount = def.exchange?.sent?.count ?? 0
        var seen = Set<Int>()
        for entry in stages {
            guard let number = entry?.stage, number >= 2 else {
                r.error("exchange.stages: stage musí být celé číslo od 2")
                continue
            }
            if !seen.insert(number).inserted {
                r.error("exchange.stages: duplicitní stage \(number)")
            }
            let sent = entry?.sent ?? []
            if sent.count != baseCount {
                r.error("exchange.stages stage \(number): sent musí mít stejný počet polí jako exchange.sent")
            }
            for field in sent {
                checkField(field, &r, stationClassIds(def), "sent")
            }
        }
    }

    /// A multiplier's `includeOwn` (Swift only, MCL-209; checked last so the Java findings keep their order) names a
    /// sent exchange field.
    private static func validateIncludeOwn(_ def: ContestDefinition, _ r: inout ValidationReport,
                                           _ sentIds: Set<String>) {
        for case let m? in def.multipliers ?? [] {
            guard let own = m.includeOwn else { continue }
            if !sentIds.contains(own) {
                r.error("multiplier '\(m.id ?? "null")' includeOwn='\(own)' není id odesílaného exchange pole")
            }
        }
    }

    /// `period.durationMinutes` (Swift only, MCL-211; checked last so the Java findings keep their order): a positive
    /// length, and `durationHours` next to it, if given, is the minutes rounded up to whole hours — the length an
    /// older app, which ignores the minutes, uses.
    private static func validateDurationMinutes(_ def: ContestDefinition, _ r: inout ValidationReport) {
        guard let minutes = def.period?.durationMinutes else { return }
        if minutes <= 0 {
            r.error("period.durationMinutes musí být kladné")
            return
        }
        let hours: Int = (minutes + 59) / 60
        if let given = def.period?.durationHours, given != hours {
            r.warning("period.durationHours má být \(hours) (durationMinutes zaokrouhlené nahoru na celé hodiny)")
        }
    }

    /// `scoring.parts` (Swift only, checked last so the Java findings keep their order): every part has an id and
    /// refers only to multiplier bindings of the definition; the fallback `total` is required above.
    private static func validateParts(_ def: ContestDefinition, _ r: inout ValidationReport) {
        guard let parts = def.scoring?.parts else { return }
        let bindingIds = Set((def.multipliers ?? []).compactMap { $0?.id })
        var ids = Set<String>()
        for entry in parts {
            guard let part = entry, let id = part.id, !JavaText.isBlank(id) else {
                r.error("scoring.parts obsahuje část bez id")
                continue
            }
            if !ids.insert(id).inserted {
                r.error("duplicitní id části skóre '\(id)'")
            }
            for mult in part.multipliers ?? [] where !(mult.map(bindingIds.contains) ?? false) {
                r.error("část skóre '\(id)' odkazuje na neexistující multiplier '\(mult ?? "null")'")
            }
        }
    }

    private static func validateExchange(_ def: ContestDefinition, _ r: inout ValidationReport,
                                         _ stationClassIds: Set<String>) {
        guard let exchange = def.exchange else {
            r.error("chybí exchange")
            return
        }
        if isEmpty(exchange.received) {
            r.error("exchange.received nesmí být prázdné")
        }
        for f in exchange.sent ?? [] {
            checkField(f, &r, stationClassIds, "sent")
            if let f, let id = f.id, let last = f.lastReceived {
                if f.source != .DERIVED {
                    r.error("pole '\(id)' má lastReceived, ale není source: DERIVED")
                }
                if !(exchange.received ?? []).contains(where: { $0?.id == last }) {
                    r.error("pole '\(id)' má lastReceived '\(last)', které není přijaté pole")
                }
            }
        }
        for f in exchange.received ?? [] {
            checkField(f, &r, stationClassIds, "received")
        }
    }

    private static func checkField(_ field: ContestDefinition.ExchangeField?, _ r: inout ValidationReport,
                                   _ stationClassIds: Set<String>, _ role: String) {
        guard let f = field, let id = f.id, !JavaText.isBlank(id) else {
            r.error("exchange.\(role) obsahuje pole bez id")
            return
        }
        if f.type == nil {
            r.error("pole '\(id)' nemá type")
        }
        if let regex = f.validation?.regex {
            // A syntax error has text identical to Java `getMessage()`; constructs
            // that the adapter does not convert are reported in Czech (a deliberate divergence from Java v1.1.1).
            do {
                _ = try JavaRegex(regex)
            } catch {
                r.error("pole '\(id)' má neplatný regex: \(error.message)")
            }
        }
        if let workedClass = f.appliesWhen?.workedClass, !stationClassIds.contains(workedClass) {
            r.error("pole '\(id)' odkazuje na nedefinovanou stationClass '\(workedClass)'")
        }
    }

    private static func validateScoring(_ def: ContestDefinition, _ r: inout ValidationReport) {
        guard let scoring = def.scoring else {
            r.error("chybí scoring")
            return
        }
        if let qsoPoints = scoring.qsoPoints {
            if qsoPoints.mode == nil {
                r.error("scoring.qsoPoints.mode musí být FIRST_MATCH nebo SUM")
            }
        } else {
            r.error("chybí scoring.qsoPoints")
        }
        if isBlank(scoring.total) {
            r.error("chybí scoring.total (formule)")
        }
    }

    private static func validateMultipliers(_ def: ContestDefinition, _ r: inout ValidationReport,
                                            _ recvIds: Set<String>, _ stationClassIds: Set<String>) {
        var ids = Set<String>()
        for binding in def.multipliers ?? [] {
            guard let m = binding, let id = m.id, !JavaText.isBlank(id) else {
                r.error("multiplier bez id")
                continue
            }
            // Java `HashSet.add` == false: reported on the second and further occurrences,
            // before their own errors.
            if !ids.insert(id).inserted {
                r.error("duplicitní multiplier id '\(id)'")
            }
            if isBlank(m.set) {
                r.error("multiplier '\(id)' nemá set")
            }
            if m.scope == nil {
                r.error("multiplier '\(id)' nemá scope")
            }
            if let target = m.countsAs {
                let others = (def.multipliers ?? []).compactMap { $0?.id }.filter { $0 != id }
                if !others.contains(target) {
                    r.error("multiplier '\(id)' countsAs='\(target)' není id jiného multiplieru")
                }
            }
            if let value = m.value {
                if JavaText.isBlank(value) {
                    r.error("multiplier '\(id)' má prázdné value")
                }
            } else if let from = m.from, !JavaText.isBlank(from) {
                if !JavaChar.equalsIgnoreCase("callsign", from) && !recvIds.contains(from) {
                    r.error("multiplier '\(id)' from='\(from)' není 'callsign' ani id přijatého exchange pole")
                }
            } else {
                r.error("multiplier '\(id)' nemá from")
            }
            if let workedClass = m.appliesWhen?.workedClass, !stationClassIds.contains(workedClass) {
                r.error("multiplier '\(id)' odkazuje na nedefinovanou stationClass '\(workedClass)'")
            }
        }
    }

    private static func validateCabrillo(_ def: ContestDefinition, _ r: inout ValidationReport,
                                         _ sentIds: Set<String>, _ recvIds: Set<String>) {
        guard let cabrillo = def.cabrillo else {
            r.warning("chybí cabrillo (export nebude možný)")
            return
        }
        // `nil` element: Java `HashSet.contains(null)` is false and string concatenation prints „null".
        for id in cabrillo.sentOrder ?? [] where !(id.map(sentIds.contains) ?? false) {
            r.error("cabrillo.sentOrder odkazuje na neexistující sent pole '\(id ?? "null")'")
        }
        for id in cabrillo.receivedOrder ?? [] where !(id.map(recvIds.contains) ?? false) {
            r.error("cabrillo.receivedOrder odkazuje na neexistující received pole '\(id ?? "null")'")
        }
    }

    private static func validateStationClasses(_ def: ContestDefinition, _ r: inout ValidationReport) {
        for sc in def.stationClasses ?? [] where isBlank(sc?.id) {
            r.error("stationClass bez id")
        }
    }

    /// Station class ids; `nil` is not added, `""` is (baseline 7.4).
    private static func stationClassIds(_ def: ContestDefinition) -> Set<String> {
        Set((def.stationClasses ?? []).compactMap { $0?.id })
    }

    /// Exchange field ids; `nil` is not added, `""` is (baseline 7.4).
    private static func fieldIds(_ fields: [ContestDefinition.ExchangeField?]?) -> Set<String> {
        Set((fields ?? []).compactMap { $0?.id })
    }

    private static func isEmpty<T>(_ list: [T]?) -> Bool {
        list?.isEmpty ?? true
    }

    /// Java `s == null || s.isBlank()`.
    private static func isBlank(_ text: String?) -> Bool {
        guard let text else { return true }
        return JavaText.isBlank(text)
    }
}
