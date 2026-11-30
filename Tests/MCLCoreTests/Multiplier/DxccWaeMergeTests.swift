import Foundation
import Testing
@testable import MCLCore

/// The DXCC list counts the WAE entities of `cty.dat` under their DXCC entity (MCL-176): Sicily is Italy, Shetland
/// is Scotland. CQ WW's countries (`WaeCountriesSet`) still count them apart.
@Suite struct DxccWaeMergeTests {

    static let cty: String = """
        Italy:                    15:  28:  EU:   42.82:   -12.58:    -1.0:  I:
            I;
        Scotland:                 14:  27:  EU:   56.82:     4.18:     0.0:  GM:
            GM,MM;
        Czech Republic:           15:  28:  EU:   50.00:   -16.00:    -1.0:  OK:
            OK,OL;

        """ + WaeOverlay.builtinText

    let resolver = CtyDxccResolver.fromData(Data(Self.cty.utf8))

    @Test func waeCallsCountUnderTheirDxccEntity() throws {
        let set = DxccMultiplierSet(id: "dxcc", resolver: resolver)
        let italy = try #require(resolver.resolve("I2ABC")).entityCode
        let scotland = try #require(resolver.resolve("GM3ZZZ")).entityCode
        #expect(set.deriveFromCallsign("IT9ABC") == .valid(String(italy)))
        #expect(set.deriveFromCallsign("IH9R") == .valid(String(italy)))       // African Italy
        #expect(set.deriveFromCallsign("GM3ZET", at: Date()) == .valid(String(scotland)))  // Shetland
        #expect(set.deriveFromCallsign("I2ABC") == .valid(String(italy)))
    }

    @Test func listsNoWaeEntity() {
        let set = DxccMultiplierSet(id: "dxcc", resolver: resolver)
        let codes: [String] = set.values.compactMap { $0.attributes["countryCode"] }
        // Sicily, African Italy and Shetland merge; Bear Island, Vienna and European Turkey have no DXCC entity here.
        #expect(codes == ["I", "GM", "OK", "4U1V", "JW/b", "TA1"])
    }

    /// A WAE entity without its DXCC entity in the source stays a value of its own (nothing to merge into).
    @Test func waeWithoutItsDxccEntityStays() {
        let set = DxccMultiplierSet(id: "dxcc", resolver: CtyDxccResolver.fromData(Data(WaeOverlay.builtinText.utf8)))
        #expect(set.values.count == 6)
    }

    @Test func cqWwCountriesStillCountWaeApart() throws {
        let set = WaeCountriesSet(id: "cqww", resolver: resolver, wae: try #require(WaeOverlay.fromCty(Data(Self.cty.utf8))))
        #expect(set.deriveFromCallsign("IT9ABC") == .valid("WAE-IT9"))
        let keys: [String] = set.values.compactMap(\.key)
        #expect(keys.count == 3 + 6)
    }
}
