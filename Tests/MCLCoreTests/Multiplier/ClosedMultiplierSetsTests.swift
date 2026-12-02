import Foundation
import Testing
@testable import MCLCore

/// The published multiplier sets declared `closed: true` (MCL-212, after MCL-208): an unknown value is flagged but
/// is no multiplier. A set is closed only when its list is complete; this pins which ones are, so closing or
/// reopening a set is always a deliberate change.
@Suite struct ClosedMultiplierSetsTests {

    /// Sets with a complete official list (administrative divisions, the lists printed in the rules).
    static let closed: Set<String> = [
        "ok_om_districts",
        "arrl_sections", "cqp_counties", "ea_provinces", "fqp_counties", "ha_counties", "hb_cantons",
        "inqp_counties", "ja_prefectures", "lz_districts", "miqp_counties", "miqp_mults", "na_areas",
        "neqp_counties", "nyqp_counties", "ohqp_counties", "ohqp_mults", "pa_provinces", "paqp_counties",
        "ref_departments", "sevenqp_counties", "sp_provinces", "txqp_counties", "ukei_districts", "ur_oblasts",
        "xe_call_areas", "xe_states", "xe_states_fmre", "yo_counties", "yu_counties",
    ]

    /// Sets with a list that stays open on purpose: organiser-maintained or changing lists.
    static let open: Set<String> = [
        "it_provinces", "iaru_hq", "rda_districts", "rda_oblasts", "kda_districts", "sp_poviats", "nrau_regions",
        "pa_qsl_regions", "pt_districts", "hr_counties",
    ]

    static func registry() throws -> MultiplierSetRegistry {
        let dir = PublishedContestDataTests.root.appendingPathComponent("multipliers")
        return try MultiplierSetRegistry(dxcc: DxccMultiplierSetTests.Lookup()).loadDir(dir)
    }

    @Test func exactlyTheListedSetsAreClosed() throws {
        let registry = try Self.registry()
        for id in Self.closed {
            #expect(try !registry.get(id).countsUnknownValues, "\(id) should be closed")
        }
        for id in Self.open {
            #expect(try registry.get(id).countsUnknownValues, "\(id) should stay open")
        }
        #expect(Self.closed.isDisjoint(with: Self.open))
    }

    /// Every closed set accepts every value of its own list and rejects a made-up one.
    @Test func closedSetsAcceptTheirListAndRejectABogusValue() throws {
        let registry = try Self.registry()
        for id in Self.closed.sorted() {
            let set = try registry.get(id)
            #expect(set.enumerable && !set.values.isEmpty, "\(id)")
            for value in set.values {
                guard let key = value.key else { continue }
                #expect(set.isExpected(key), "\(id): \(key)")
                // the key typed as-is resolves to a key of the list
                let resolution = set.normalize(key)
                #expect(resolution.status == .valid && set.isExpected(resolution.key), "\(id): \(key)")
            }
            #expect(!set.isExpected("QQQQQ"), "\(id)")
            #expect(!set.isExpected(set.normalize("QQQQQ").key), "\(id): bogus value")
            #expect(!set.countsUnknownValues, "\(id)")
        }
    }

    /// An unknown value of a closed set is flagged but does not count, in a contest that really uses the set.
    @Test func aBogusCountyIsNoMultiplierInTheContest() throws {
        let registry = try Self.registry()
        let def = try ExchangeMeasuredTests.definition("""
            schemaVersion: 1
            id: closed-published
            exchange:
              received:
                - { id: qth, type: TEXT, required: true }
            multipliers:
              - { id: counties, set: txqp_counties, from: qth, scope: ONCE }
            """)
        let dxcc = try DxccResolver.fromData(DxccTestFixture.data())
        let factory = QsoContextFactory(definition: def, dxcc: dxcc, exchange: ExchangeEngine(), myCall: "OK1XOE")
        var s = MultiplierEvaluatorTests.Session(definition: def, factory: factory,
                                                 evaluator: MultiplierEvaluator(registry: registry))
        let bogus = try s.log("K1ABC", "80m", "CW", JavaLinkedMap([("qth", "ZZZZ")]))
        #expect(bogus.map(\.state) == [.unknownAccepted])
        #expect(bogus.map(\.countsAsMultiplier) == [false])
        let real = try s.log("K1DEF", "80m", "CW", JavaLinkedMap([("qth", "HARR")]))
        #expect(real.map(\.state) == [.knownNewMultiplier])
        #expect(real.map(\.countsAsMultiplier) == [true])
    }
}
