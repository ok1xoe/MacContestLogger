import Foundation
import Testing
@testable import MCLCore

/// The 4 m band (70 MHz, ADIF `4m`, 70.0–70.5 MHz): range, ADIF name, Cabrillo designator, EDI `PBand`, the frequency
/// macro, the N1MM names, the entry window row, the database name, the spot group, the importers and the published
/// definitions that list it.
@Suite struct FourMetreBandTests {

    @Test func rangeAndNames() {
        #expect(Band.m4.adif == "4m")
        #expect(Band.m4.lowHz == 70_000_000 && Band.m4.highHz == 70_500_000)
        #expect(Band.from(frequencyHz: 70_000_000) == .m4 && Band.from(frequencyHz: 70_500_000) == .m4)
        #expect(Band.from(frequencyHz: 70_200_000) == .m4)
        #expect(Band.from(frequencyHz: 69_999_999) == nil && Band.from(frequencyHz: 70_500_001) == nil)
        #expect(Band.from(adif: "4m") == .m4 && Band.from(adif: "4M") == .m4)
        // Not the 4 mm band.
        #expect(Band.from(adif: "4mm") == .mm4)
        #expect(!Band.m4.isMicrowave)
        #expect(!Band.javaV111Cases.contains(.m4))
        #expect(Band.m4.javaName == "M4" && Band(javaName: "M4") == .m4)
        Band.$javaV111Table.withValue(true) {
            #expect(Band.from(frequencyHz: 70_200_000) == nil)
            #expect(Band.from(adif: "4m") == nil)
        }
    }

    /// In frequency order between 6 m and 2 m.
    @Test func sitsBetweenSixAndTwoMetres() {
        let all = Band.allCases
        #expect(all.firstIndex(of: .m4) == (all.firstIndex(of: .m6) ?? 0) + 1)
        #expect(all.firstIndex(of: .m2) == (all.firstIndex(of: .m4) ?? 0) + 1)
        #expect(zip(all, all.dropFirst()).allSatisfy { $0.highHz < $1.lowHz })
    }

    @Test func cabrilloEdiAndMacroNames() throws {
        var q = Qso()
        q.freqHz = 70_200_000
        #expect(CabrilloExporter.frequency(q) == "70")
        #expect(EdiExporter.bandName(.m4) == "70 MHz")
        #expect(MacroFrequency.band(70_200_000) == "70")
        #expect(BroadcastXml.n1mmBand(70_200_000) == "70")
        // The online score XML names 4 m "4", distinct from 70 cm ("70") and from the 4 mm band.
        #expect(BroadcastMapping.n1mmBandName(.m4) == "4")
        #expect(BroadcastMapping.n1mmBandName(.cm70) == "70")
        #expect(ScoreCheck.band("70") == "4m")
        var input = try CabrilloExporterTests.cqww([])
        input.category = CabrilloExporterTests.map(("BAND", "4M"))
        #expect(try CabrilloExporter.export(input).text.contains("CATEGORY-BAND: 70\n"))
    }

    @Test func adifRoundTrip() throws {
        var q = Qso()
        q.timestampUtc = ISO8601DateFormatter().date(from: "2026-06-13T18:00:00Z")
        q.call = "G4ABC"
        q.freqHz = 70_200_000
        q.mode = .ssb
        let adif = AdifWriter().toAdif([q])
        #expect(adif.contains("<BAND:2>4m"))
        let back = try #require(try AdifReader().read(adif).first)
        #expect(back.band == .m4)
        #expect(back.freqHz == 70_200_000)
    }

    @Test func entryRowAndSpotGroup() {
        #expect(BandRows.startKHz(band: .m4, column: .cw) == 70100.0)
        #expect(BandRows.startKHz(band: .m4, column: .ph) == 70200.0)
        #expect(BandRows.startKHz(band: .m4, column: .di) == 70154.0)
        #expect(BandRows.startKHz(band: .m4, column: .ry) == nil)
        #expect(SpotFilter.Group.vhf.bands == [.m6, .m4, .m2, .m125])
    }

    @Test func udcImportKnowsTheBand() {
        let udc = """
            [Contest]
            Name=VHFTEST
            CabrilloName=VHF-TEST
            Mode=BOTH
            DupeType=3
            PointsPerContact = 4M, 2
            PointsMultByBand = 70, 2
            """
        let yaml: String = UdcImport.convert(UdcImport.parse(udc)) { _ in nil }.yaml
        #expect(yaml.contains("bandIn: [4m] }, value: { fixed: 2 }"), "\(yaml)")
        #expect(yaml.contains("bandIn: [4m] }, factor: 2"), "\(yaml)")
    }

    /// The definitions the DXLog.net conversion had to leave 4 m out of list it now, with their scoring unchanged.
    @Test func publishedDefinitionsListTheBand() throws {
        let root = PublishedContestDataTests.root.appendingPathComponent("contests")
        for id in ["rsgb-vhf-m4", "rsgb-vhf-m1", "rsgb-ukac-vushf", "rsgb-vhf-national-field-day",
                   "rsgb-vhf-christmas-cumulatives", "eu-vushf", "eu-vushf-grid", "9a-activity-contest",
                   "casual-vhf", "casual-vhf-grid", "croatian-activity-contest", "es-ull-kv", "iac-vhf",
                   "swiss-activity-contest", "nrrl-mgm-weekend"] {
            let definition = try ContestDefinitionLoader.loadFile(root.appendingPathComponent(id + ".yaml"))
            let bands: [String] = definition.bands?.compactMap { $0 } ?? []
            #expect(bands.firstIndex(of: "4m") == (bands.firstIndex(of: "6m") ?? 0) + 1, "\(id)")
            #expect(definition.requires?.engine == 2, "\(id)")
        }
    }
}
