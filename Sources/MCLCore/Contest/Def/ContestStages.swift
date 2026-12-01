import Foundation

/// Contest stages with their own sent exchange (`exchange.stages`, MCL-210).
///
/// A stage is a session of `period.sessions` counted from the start of the contest (stage 1 = the first session).
/// Only the sent fields differ between stages; the received fields, the multipliers and the dupe check are those of
/// the definition (they already run per session).
extension ContestDefinition {

    /// The number (1-based) of the stage a moment belongs to; `nil` when the definition has no usable
    /// `period.sessions`. The stage follows from the UTC time of day: the sessions follow each other from their
    /// `start`, and the contest runs its `period` from there. A moment before the start counts as stage 1, one after
    /// the end as the last stage the contest has.
    public func stageNumber(at date: Date) -> Int? {
        guard let sessions = period?.sessions,
              let tour = Tour.parse((sessions.start ?? "") + "/" + (sessions.minutes.map { String($0) } ?? ""))
        else { return nil }
        let minute = Int(JavaMath.floorDiv(Tour.epochSecond(of: date), 60))
        var sinceStart = (minute - tour.startMinute) % 1_440
        if sinceStart < 0 { sinceStart += 1_440 }
        var offset = sinceStart
        if let length = period?.lengthSeconds.map({ Int($0 / 60) }), length > 0 {
            if sinceStart >= length {
                // Outside the contest: the half of the day after the end counts as the end, the rest as the start.
                offset = (sinceStart - length) < (1_440 - length) / 2 ? length - 1 : 0
            }
        } else if sinceStart > 720 {
            offset = 0
        }
        return offset / tour.durationMinutes + 1
    }

    /// The sent fields of a stage: the `stages` entry with the greatest `stage` not above it, otherwise
    /// `exchange.sent`.
    public func sentFields(stage: Int) -> [ExchangeField?]? {
        var best: ExchangeStage?
        for case let entry? in exchange?.stages ?? [] {
            guard let number = entry.stage, number <= stage, entry.sent != nil else { continue }
            if number > (best?.stage ?? 0) { best = entry }
        }
        return best?.sent ?? exchange?.sent
    }

    /// The definition as it stands at a moment: `exchange.sent` replaced by the sent fields of the stage the moment
    /// is in. The same definition when it has no `stages` (every other contest is unchanged).
    public func resolved(at date: Date?) -> ContestDefinition {
        guard let date, let stages = exchange?.stages, !stages.isEmpty, let stage = stageNumber(at: date) else {
            return self
        }
        var copy = self
        copy.exchange?.sent = sentFields(stage: stage)
        return copy
    }

    /// Every sent field the definition can send in any stage, each id once (the setup of a contest asks for all of
    /// them at once).
    public var allSentFields: [ExchangeField?] {
        var out: [ExchangeField?] = exchange?.sent ?? []
        var seen = Set(out.compactMap { $0?.id })
        for case let stage? in exchange?.stages ?? [] {
            for case let field? in stage.sent ?? [] {
                guard let id = field.id, seen.insert(id).inserted else { continue }
                out.append(field)
            }
        }
        return out
    }
}
