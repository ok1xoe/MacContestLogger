import Foundation

/// Evaluates a `Condition` over a `QsoContext`. Port of Java `engine/ConditionEvaluator.java`.
///
/// Several filled-in predicates in one condition = their AND in Java order (`allOf`,
/// `anyOf`, `not`, then the predicates up to `expr`); the first unmet one ends it, so an expression
/// error shows only if it is reached. An empty condition and `nil` = true.
///
/// Java `null` semantics are copied (baseline 5.3): an `allOf: [~]` element is true,
/// `anyOf: [~, …]` is thereby satisfied, `anyOf: []` is ignored, `dxccIn`/`bandIn: [~]` match
/// only a `nil` value, `fieldEquals.value: ~` does not match. Texts are compared by UTF-16
/// (`continentIs`, `workedClass`, `dxccIn`, `bandIn` are case-sensitive, `mode`
/// and `fieldEquals` are not). An expression error (`ExpressionError`) propagates as in Java.
///
/// Recursion over the levels of `not`/`allOf`/`anyOf` has no limit of its own (Java has none either):
/// at most 13 levels come from a definition, the YAML reader allows no more (`YamlParser.maxNestingDepth`).
/// The recursive function holds only the combinators, the predicates and the expression are in a separate function,
/// so the frame of one level stays small even in a debug build (an expression at the limit takes ~340 KB
/// of the 512 KB thread; guarded by `ConditionEvaluatorTests`).
public enum ConditionEvaluator {

    public static func eval(_ condition: ContestDefinition.Condition?,
                            _ context: QsoContext) throws(ExpressionError) -> Bool {
        guard let condition else { return true }
        if let allOf = condition.allOf {
            for sub in allOf {
                if try !eval(sub, context) {
                    return false
                }
            }
        }
        if let anyOf = condition.anyOf, !anyOf.isEmpty {
            var any = false
            for sub in anyOf {
                if try eval(sub, context) {
                    any = true
                    break
                }
            }
            if !any {
                return false
            }
        }
        if let not = condition.not, try eval(not, context) {
            return false
        }
        return try predicates(condition, context)
    }

    /// Predicates of one condition (without combinators), in Java order.
    @inline(never)
    private static func predicates(_ c: ContestDefinition.Condition,
                                   _ ctx: QsoContext) throws(ExpressionError) -> Bool {
        // ownDxcc and sameDxcc both compare with ctx.ownDxcc (an alias in Java).
        if let wanted = c.ownDxcc, wanted != ctx.ownDxcc {
            return false
        }
        if let wanted = c.sameDxcc, wanted != ctx.ownDxcc {
            return false
        }
        if let wanted = c.sameContinent, wanted != ctx.sameContinent {
            return false
        }
        if let wanted = c.otherContinent, wanted != ctx.otherContinent {
            return false
        }
        if let wanted = c.continentIs, !JavaText.equals(wanted, ctx.workedContinent) {
            return false
        }
        if let wanted = c.ownContinentIs, !JavaText.equals(wanted, ctx.ownContinent) {
            return false
        }
        if let wanted = c.workedClass, !JavaText.equals(wanted, ctx.workedClass) {
            return false
        }
        if let list = c.dxccIn {
            guard let worked = ctx.workedEntity, contains(list, worked.countryCode) else {
                return false
            }
        }
        if let list = c.bandIn, !contains(list, ctx.band) {
            return false
        }
        if let wanted = c.modeGroup, !JavaChar.equalsIgnoreCase(wanted, ModeGroup.name(ctx.mode)) {
            return false
        }
        if let wanted = c.mode, !JavaChar.equalsIgnoreCase(wanted, ctx.mode) {
            return false
        }
        if let fieldEquals = c.fieldEquals {
            guard let value = ctx.fieldCanonical(fieldEquals.field),
                  JavaChar.equalsIgnoreCase(value, fieldEquals.value) else {
                return false
            }
        }
        if let id = c.fieldPresent, !ctx.fieldPresent(id) {
            return false
        }
        if let wanted = c.bonusStation, wanted != ctx.bonusStation {
            return false
        }
        // NaN == 0 is false → NaN satisfies the condition (as in Java).
        if let expr = c.expr, try Expression.eval(expr, ctx.expressionVariables) == 0 {
            return false
        }
        if let window = c.timeBetween, !inWindow(window, ctx.date ?? Date()) {
            return false
        }
        if let periods = c.inPeriods, !inPeriods(periods, ctx.date ?? Date()) {
            return false
        }
        if let list = c.ownDxccIn {
            guard let own = ctx.ownEntity, contains(list, own.countryCode) else {
                return false
            }
        }
        if let list = c.entityIn {
            guard let code = ctx.workedEntity?.adifDxcc, list.contains(Int(code)) else { return false }
        }
        if let list = c.ownEntityIn {
            guard let code = ctx.ownEntity?.adifDxcc, list.contains(Int(code)) else { return false }
        }
        if let wanted = c.inState, wanted != ctx.ownInState {
            return false
        }
        if let wanted = c.workedMaritimeMobile, wanted != isMaritimeMobile(ctx.call) {
            return false
        }
        if let equals = c.receivedEqualsSent {
            guard let received = ctx.fieldCanonical(equals.field), let sentId = equals.sent,
                  let sent = ctx.sent[sentId],
                  !JavaText.isBlank(received), JavaText.trim(received).uppercased() == sent else {
                return false
            }
        }
        if let regex = c.callMatches, !wholeMatch(regex, ctx.call) {
            return false
        }
        if let regex = c.ownCallMatches, !wholeMatch(regex, ctx.ownCall) {
            return false
        }
        if let regex = c.prefixAreaMatches, !wholeMatch(regex, prefixArea(ctx.workedEntity, ctx.call)) {
            return false
        }
        if let regex = c.ownPrefixAreaMatches, !wholeMatch(regex, prefixArea(ctx.ownEntity, ctx.ownCall)) {
            return false
        }
        if let wanted = c.sameAsOwnPrefixArea {
            let worked = prefixArea(ctx.workedEntity, ctx.call)
            let same = worked != nil && worked == prefixArea(ctx.ownEntity, ctx.ownCall)
            if wanted != same { return false }
        }
        if let distance = c.distanceMatches {
            let km = Maidenhead.distanceKm(ctx.ownGrid, ctx.fieldCanonical(distance.field))
            var variables = JavaLinkedMap<ExpressionValue>()
            variables.put("km", .number(km))
            guard km >= 0, let expr = distance.expr, (try? Expression.eval(expr, variables)).map({ $0 != 0 }) == true else {
                return false
            }
        }
        if let matches = c.ownCategoryMatches {
            guard let regex = matches.regex, let key = matches.field,
                  wholeMatch(regex, ctx.ownCategory[key.uppercased()]) else {
                return false
            }
        }
        if let matches = c.sentMatches {
            guard let regex = matches.regex, let id = matches.field, wholeMatch(regex, ctx.sent[id]) else {
                return false
            }
        }
        if let matches = c.fieldMatches {
            guard let regex = matches.regex, let pattern = try? JavaRegexCache.shared.regex(regex),
                  let value = ctx.fieldCanonical(matches.field), pattern.matches(JavaText.trim(value).uppercased()) else {
                return false
            }
        }
        return true
    }

    /// `timeBetween: "HHMM-HHMM"` (UTC, both ends included; a window ending before it starts wraps midnight). An
    /// unreadable window never matches.
    /// The prefix area (DXLog `PFX_AREA`, MCL-202): the entity's main prefix, `.` and the call area digit — the first
    /// digit after the call's first character (`SM0ABC` → `SM.0`, `OH0DX` → `OH0.0`); `nil` without an entity or a
    /// digit.
    public static func prefixArea(_ entity: DxccEntity?, _ call: String?) -> String? {
        guard let prefix = entity?.primaryPrefix ?? entity?.countryCode, let call else { return nil }
        let base = Expression.callBaseOf(JavaText.trim(call).uppercased())
        guard let digit = base.dropFirst().first(where: { $0.isASCII && $0.isNumber }) else { return nil }
        return prefix.uppercased() + "." + String(digit)
    }

    /// The value (trimmed, upper-cased) matches the regex as a whole; `nil`, blank or a bad regex never match.
    static func wholeMatch(_ regex: String, _ value: String?) -> Bool {
        guard let value, !JavaText.isBlank(value), let pattern = try? JavaRegexCache.shared.regex(regex) else {
            return false
        }
        return pattern.matches(JavaText.trim(value).uppercased())
    }

    /// A maritime mobile call: it ends with `/MM` (any case, surrounding spaces ignored).
    static func isMaritimeMobile(_ call: String?) -> Bool {
        guard let call else { return false }
        return JavaText.trim(call).uppercased().hasSuffix("/MM")
    }

    /// `inPeriods`: the moment is in one of the weekday windows `"SAT 1600-SUN 0359"` (UTC, both minutes included;
    /// a window whose end is before its start wraps the end of the week). Unreadable windows never match.
    static func inPeriods(_ windows: [String?], _ date: Date) -> Bool {
        let seconds = Int64(date.timeIntervalSince1970.rounded(.down))
        let day: Int64 = 86_400
        let epochDay = (seconds - (((seconds % day) + day) % day)) / day
        let weekday = Int(((epochDay + 3) % 7 + 7) % 7)  // 1970-01-01 was a Thursday; Monday = 0
        let minute = Int(((seconds % day) + day) % day / 60)
        let now = weekday * 1_440 + minute
        for case let window? in windows {
            guard let (from, to) = parseWeekWindow(window) else { continue }
            if from <= to ? (from...to).contains(now) : (now >= from || now <= to) { return true }
        }
        return false
    }

    /// `"SAT 1600-SUN 0359"` → minutes of the week (Monday 00:00 = 0); `nil` when the text is not that.
    public static func parseWeekWindow(_ window: String) -> (Int, Int)? {
        let parts = window.split(separator: "-").map { $0.trimmingCharacters(in: .whitespaces) }
        guard parts.count == 2, let from = weekMinute(parts[0]), let to = weekMinute(parts[1]) else { return nil }
        return (from, to)
    }

    private static func weekMinute(_ text: String) -> Int? {
        let words = text.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
        let days = ["MON", "TUE", "WED", "THU", "FRI", "SAT", "SUN"]
        guard words.count == 2, let day = days.firstIndex(of: words[0].uppercased()),
              let minute = minuteOfDay(words[1]) else { return nil }
        return day * 1_440 + minute
    }

    static func inWindow(_ window: String, _ date: Date) -> Bool {
        guard let (from, to) = parseWindow(window) else { return false }
        let seconds = Int64(date.timeIntervalSince1970.rounded(.down))
        let day: Int64 = 86_400
        let minute = Int(((seconds % day) + day) % day / 60)
        return from <= to ? (from...to).contains(minute) : (minute >= from || minute <= to)
    }

    /// `"HHMM-HHMM"` → minutes of the day; `nil` when the text is not that.
    public static func parseWindow(_ window: String) -> (Int, Int)? {
        let parts = window.split(separator: "-").map { $0.trimmingCharacters(in: .whitespaces) }
        guard parts.count == 2, let from = minuteOfDay(parts[0]), let to = minuteOfDay(parts[1]) else { return nil }
        return (from, to)
    }

    private static func minuteOfDay(_ text: String) -> Int? {
        guard text.count == 4, text.allSatisfy({ $0.isASCII && $0.isNumber }), let value = Int(text) else { return nil }
        let hours = value / 100
        let minutes = value % 100
        guard hours < 24, minutes < 60 else { return nil }
        return hours * 60 + minutes
    }

    /// Java `List.contains(o)`: `nil` looks for a `nil` element, otherwise `o.equals(element)` by UTF-16.
    private static func contains(_ list: [String?], _ value: String?) -> Bool {
        guard let value else {
            return list.contains { $0 == nil }
        }
        return list.contains { JavaText.equals(value, $0) }
    }
}
