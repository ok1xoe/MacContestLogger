import Foundation
import Testing
@testable import MCLCore

/// The repository-root `contest-data/` is what `DefinitionUpdater.defaultBase` serves to users. The fixture corpus is
/// the frozen subset the Java parity references were measured over: every fixture file is published byte-identical,
/// and the definitions and sets added after the port are checked here instead (the index lists every file, each
/// definition passes the definition editor's check against the published sets and scores a QSO without an engine
/// error). `index-v2.txt` lists every file; `index.txt` only what the released v0.9.0-rc1 can load (see
/// `rc1Incompatible`).
@Suite struct PublishedContestDataTests {

    @Test func rootContestDataMatchesFixtureCorpus() throws {
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let published = repoRoot.appendingPathComponent("contest-data")
        guard FileManager.default.fileExists(atPath: published.path) else { return }  // source tree not available
        let fixture = try ContestDataLayoutTests.contestDataRoot()

        let publishedFiles = try ContestDataLayoutTests.relativeFiles(under: published)
        let fixtureFiles = try ContestDataLayoutTests.relativeFiles(under: fixture)
        #expect(Set(fixtureFiles).isSubset(of: Set(publishedFiles)))
        // The indexes list the published files (more than the fixture's); the index tests below check them.
        for path in publishedFiles where fixtureFiles.contains(path) && !path.hasPrefix("index") {
            var a = try Data(contentsOf: published.appendingPathComponent(path))
            let b = try Data(contentsOf: fixture.appendingPathComponent(path))
            if Self.replacedAfterPort.contains(path) || Self.rescoredAfterPort.contains(path) {
                // A placeholder replaced by the real data, or a definition rewritten to the current contest rules
                // since; each is checked by its own test.
                continue
            }
            if Self.waeCountriesAfterPort.contains(path) {
                // CQ WW counts the WAE entities besides DXCC (MCL-174): only the countries line names the new set,
                // and the definition declares the language level of `workedMaritimeMobile` (MCL-201).
                var text = String(decoding: a, as: UTF8.self)
                text = text.replacingOccurrences(of: Self.requiresLine, with: "")
                #expect(text.components(separatedBy: Self.waeCountriesLine).count == 2,
                        "\(path): the countries line is expected once")
                a = Data(text.replacingOccurrences(of: Self.waeCountriesLine, with: Self.dxccCountriesLine).utf8)
            }
            if Self.closedAfterPort.contains(path) {
                // The Java definition unchanged, followed only by the `closed: true` line and its comment (MCL-212).
                #expect(a.starts(with: b), "\(path) changed beyond the appended closed key")
                let tail = String(decoding: a.dropFirst(b.count), as: UTF8.self)
                #expect(tail == "\(Self.closedComment)\nclosed: true\n"
                        || tail == "\n\(Self.closedComment)\nclosed: true\n",
                        "\(path): only the closed key may follow")
            } else if Self.openNoteAfterPort.contains(path) {
                // The Java definition unchanged, followed only by the comment saying why the set stays open (MCL-212).
                #expect(a.starts(with: b), "\(path) changed beyond the appended comment")
                let tail = String(decoding: a.dropFirst(b.count), as: UTF8.self)
                #expect(tail.hasPrefix("# Left open on purpose (MCL-212)") && tail.hasSuffix("\n")
                        && tail.filter { $0 == "\n" }.count == 1, "\(path): only the open-set comment may follow")
            } else if Self.operatingAddedAfterPort.contains(path) {
                // The Java definition unchanged, followed only by the `operating` block verified since (MCL-28).
                #expect(a.starts(with: b), "\(path) changed beyond the appended operating block")
                let tail = String(decoding: a.dropFirst(b.count), as: UTF8.self)
                #expect(tail.hasPrefix("operating:\n"), "\(path): only an operating block may follow")
            } else {
                #expect(a == b, "\(path) differs between contest-data/ and the fixture corpus")
            }
        }
    }

    /// The line the definitions using `workedMaritimeMobile` got after the port (MCL-201).
    static let requiresLine: String = "requires: { engine: 2 }   # workedMaritimeMobile (MCL-177)\n"

    /// Fixture definitions published with an `operating` block appended after the port (MCL-28: the rules verified
    /// against the 2026 contest rules). The fixture keeps the Java bytes the parity references were measured over.
    static let operatingAddedAfterPort: Set<String> = [
        "contests/iaru-hf.yaml", "contests/cq-ww-rtty.yaml", "contests/cq-wpx-rtty.yaml", "contests/ww-digi.yaml",
    ]

    /// Fixture multiplier sets published with `closed: true` appended after the port (MCL-212); a closed set is
    /// ignored by versions that do not know the key. The fixture keeps the Java bytes.
    static let closedAfterPort: Set<String> = ["multipliers/na_areas.yaml", "multipliers/sp_provinces.yaml"]
    /// Fixture sets kept open on purpose; the published file only gained a trailing comment saying why (MCL-212).
    static let openNoteAfterPort: Set<String> = ["multipliers/it_provinces.yaml", "multipliers/iaru_hq.yaml"]
    static let closedComment: String =
        "# The list is complete: an unknown value (a typo) is flagged and is no multiplier (MCL-212)."

    /// Fixture files that were placeholders in the Java corpus, published with the real data since (MCL-3: the
    /// OK-OM DX district codes). The fixture keeps the bytes the parity references were measured over.
    static let replacedAfterPort: Set<String> = [
        "multipliers/ok_om_districts.csv", "multipliers/ok_om_districts.yaml",
        // MCL-191: the open set of RDXC oblasts, enumerated from the RDXC list
        "multipliers/rda_oblasts.yaml",
    ]

    /// Fixture definitions published with CQ WW's countries (DXCC + WAE, `cqww_countries`, no country for a /MM
    /// station) instead of the DXCC set (MCL-174, MCL-177); the rest of each file is the Java definition.
    static let waeCountriesAfterPort: Set<String> = [
        "contests/cq-ww-cw.yaml", "contests/cq-ww-ssb.yaml", "contests/cq-ww-rtty.yaml",
    ]
    /// Fixture definitions published rescored to the current rules (MCL-175: OK-OM DX by the 2026 rules, checked by
    /// `OkOmDxScoringTests`); the fixture keeps the Java definition.
    static let rescoredAfterPort: Set<String> = [
        "contests/ok-om-dx-cw.yaml", "contests/ok-om-dx-ssb.yaml",
        // sets with a YAML list as their values file (MCL-179) and the contests that use them
        "multipliers/hr_counties.yaml", "contests/9a-dx.yaml",
        "multipliers/kda_districts.yaml", "contests/un-dx.yaml",
        "multipliers/rda_districts.yaml", "multipliers/rda_oblasts.yaml", "contests/rda-contest.yaml",
        "contests/rdxc.yaml", "contests/russian-160.yaml", "contests/russian-ww-rtty.yaml",
        "multipliers/sp_poviats.yaml", "contests/sp-dx-rtty.yaml",
        "multipliers/xe_states.yaml", "multipliers/xe_states_fmre.yaml", "contests/arrl-10m.yaml",
        "contests/xe-rtty.yaml",
    ]
    static let dxccCountriesLine: String = "{ id: countries, set: dxcc_entities, from: callsign, scope: PER_BAND }"
    static let waeCountriesLine: String =
        "{ id: countries, set: cqww_countries, from: callsign, scope: PER_BAND, "
        + "when: { not: { workedMaritimeMobile: true } } }   # DXCC + WAE (MCL-174); /MM: zone only (MCL-177)"

    /// The names of the published definitions in `docs/definition-editor.md` and its Czech version are kept by hand;
    /// both lists must be the sorted, distinct `metadata.name` values, and the stated count the number of files.
    @Test func documentedDefinitionNamesMatchPublishedDefinitions() throws {
        let contests = Self.root.appendingPathComponent("contests")
        guard FileManager.default.fileExists(atPath: contests.path) else { return }
        let files = try FileManager.default.contentsOfDirectory(atPath: contests.path).filter { $0.hasSuffix(".yaml") }
        var names = Set<String>()
        for file in files {
            let text = try String(contentsOf: contests.appendingPathComponent(file), encoding: .utf8)
            let line = try #require(text.split(separator: "\n").first { $0.hasPrefix("  name: \"") }, "\(file): no name")
            names.insert(String(line.dropFirst("  name: \"".count).dropLast()))
        }
        let expected = names.sorted { ($0.lowercased(), $0) < ($1.lowercased(), $1) }.joined(separator: ", ") + "."
        let docs = Self.root.deletingLastPathComponent().appendingPathComponent("docs")
        for (path, countMarker) in [("definition-editor.md", "holds "), ("cs/definition-editor.md", "obsahuje ")] {
            let text = try String(contentsOf: docs.appendingPathComponent(path), encoding: .utf8)
            let lines = text.components(separatedBy: "\n")
            let list = try #require(lines.first { $0.contains("VHFSERIAL): ") }, "\(path): no list")
            #expect(String(list.components(separatedBy: "VHFSERIAL): ")[1]) == expected, "\(path): the names differ")
            let head = try #require(lines.first { $0.contains(countMarker) && $0.contains("contest-data/") }, "\(path)")
            let afterMarker = head.components(separatedBy: countMarker)[1]
            #expect(Int(afterMarker.prefix { $0.isNumber }) == files.count, "\(path): the count differs")
            #expect(afterMarker.contains("\(names.count) "), "\(path): the distinct-name count differs")
        }
    }

    static var root: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("contest-data")
    }

    static func files(_ dir: String) throws -> [String] {
        let url = root.appendingPathComponent(dir)
        return try FileManager.default.contentsOfDirectory(atPath: url.path)
            .filter { !$0.hasPrefix(".") }.sorted().map { dir + "/" + $0 }
    }

    /// The files of the directory an index may list: the root `*.yaml`, `contests/*` and `multipliers/*`.
    static func presentFiles() throws -> [String] {
        let rootFiles: [String] = try FileManager.default.contentsOfDirectory(atPath: root.path)
            .filter { $0.hasSuffix(".yaml") }
        return (rootFiles + (try files("contests")) + (try files("multipliers"))).sorted()
    }

    /// The entries of an index file, parsed like the updater does.
    static func indexEntries(_ name: String) throws -> [String] {
        let data = try Data(contentsOf: root.appendingPathComponent(name))
        return DefinitionUpdater.indexLines(String(decoding: data, as: UTF8.self))
    }

    /// The files `index.txt` leaves out because the released v0.9.0-rc1 cannot load them (it reads only
    /// `index.txt`). They are listed in `index-v2.txt`, which newer apps read first. Keep in sync with the comment at
    /// the top of `index.txt` and with `docs/definition-editor.md`.
    static let rc1Incompatible: Set<String> = [
        "multipliers/last_letters.yaml", "multipliers/worked_calls.yaml",
        "contests/ea-qrp-cw.yaml", "contests/ok-dx-rtty.yaml", "contests/ok1wc-memorial.yaml",
        "contests/russian-yl-om.yaml",
        // rules with `workedMaritimeMobile` (MCL-177), see `rc1UnknownConditionKeys`
        "contests/cq-ww-cw.yaml", "contests/cq-ww-ssb.yaml", "contests/cq-ww-rtty.yaml",
        "contests/ok-om-dx-cw.yaml", "contests/ok-om-dx-ssb.yaml",
        // sets with a YAML list as their values file (MCL-179) and the contests that use them
        "multipliers/hr_counties.yaml", "contests/9a-dx.yaml",
        "multipliers/kda_districts.yaml", "contests/un-dx.yaml",
        "multipliers/rda_districts.yaml", "multipliers/rda_oblasts.yaml", "contests/rda-contest.yaml",
        "contests/rdxc.yaml", "contests/russian-160.yaml", "contests/russian-ww-rtty.yaml",
        "multipliers/sp_poviats.yaml", "contests/sp-dx-rtty.yaml",
        "multipliers/xe_states.yaml", "multipliers/xe_states_fmre.yaml", "contests/arrl-10m.yaml",
        "contests/xe-rtty.yaml",
        // the own district is no multiplier: `receivedEqualsSent` (MCL-199, MCL-203)
        "contests/ok-cw.yaml", "contests/ok-ssb.yaml",
        // the own district always counts: `includeOwn` (MCL-209; before it `receivedEqualsSent` and `multTotal + 1`)
        "contests/ssb-liga.yaml",
        // the sent exchange changes with the stage: `exchange.stages` (MCL-210)
        "contests/om-snp.yaml",
        // definitions converted for the calendar contests (MCL-216) that use a level-2 key or the worked_calls set
        "contests/a1club-awt.yaml", "contests/agb-party.yaml", "contests/agcw-vhf-uhf.yaml",
        "contests/darc-training.yaml", "contests/eucw-160.yaml", "contests/icwc-mst.yaml", "contests/inorc.yaml",
        "contests/irts-hf-counties.yaml", "contests/marconi-club-qso-party-day.yaml", "contests/nccc-sprint.yaml",
        "contests/nrau-nac-10m.yaml", "contests/ntc-qso-party.yaml", "contests/podxs-pskfest.yaml",
        "contests/podxs-triple-play.yaml", "contests/pro-cw.yaml", "contests/rac-winter.yaml",
        "contests/sartg-new-year-rtty.yaml", "contests/trc-digi.yaml", "contests/tuesdays-telegraphy.yaml",
        "contests/wednesday-mini-test.yaml", "contests/weekly-rtty-test.yaml", "contests/ww-pmc.yaml",
        "contests/yota.yaml",
        // definitions converted from the DXLog.net contest files (MCL-218) that use a level-2 key, and the multiplier
        // sets (with their values files) that list other spellings of a code as a YAML list: rc1 reads CSV only
        "contests/9kcc-15m.yaml", "contests/alabama-qso-party.yaml", "contests/am-testen.yaml",
        "contests/aram-50mhz.yaml", "contests/araucaria-vhf.yaml", "contests/argentina-40m.yaml",
        "contests/arizona-qso-party.yaml", "contests/arkansas-qso-party.yaml", "contests/arktika-cup-digital.yaml",
        "contests/arktika-cup.yaml", "contests/asia-pacific-sprint.yaml", "contests/atlantic-canada-qso-party.yaml",
        "contests/baltic-open-vushf.yaml", "contests/bartg-psk63-sprint.yaml", "contests/bcc-qso-party.yaml",
        "contests/border-guard-day.yaml", "contests/british-columbia-qso-party.yaml",
        "contests/canadian-prairies-qso-party.yaml", "contests/casual-hf.yaml", "contests/ccf-joulusprint.yaml",
        "contests/colorado-qso-party.yaml", "contests/cq-bande-basse-italia.yaml", "contests/cqmm-dx.yaml",
        "contests/darc-easter.yaml", "contests/darc-vus.yaml", "contests/dtc-german-telegraphy.yaml",
        "contests/dzien-dziecka.yaml", "contests/e7-activity.yaml", "contests/epc-ukraine-dx.yaml",
        "contests/epc-ww-dx.yaml", "contests/es-ll-valipaev.yaml", "contests/eurasia-hf-championship.yaml",
        "contests/european-union-dx.yaml", "contests/farroupilha.yaml", "contests/firac-hf.yaml",
        "contests/fists-sprint.yaml", "contests/foc-bw-qso-party.yaml", "contests/georgia-qso-party.yaml",
        "contests/hawaii-qso-party-hawaii-stations.yaml", "contests/hawaii-qso-party.yaml", "contests/hrk.yaml",
        "contests/iafa-day.yaml", "contests/iaru-r1-50mhz-f8sh-memorial.yaml", "contests/idaho-qso-party.yaml",
        "contests/iron-ham.yaml", "contests/irts-vhf-uhf-counties.yaml", "contests/istra-open-contest.yaml",
        "contests/kentucky-qso-party.yaml", "contests/kesakisa.yaml", "contests/kirov-region-cup.yaml",
        "contests/ks-sainio-memorial.yaml", "contests/kt-scwc.yaml", "contests/kup-jadrana.yaml",
        "contests/kv-prvenstvo-zrs.yaml", "contests/labre-dx.yaml", "contests/latvian-80m-contest.yaml",
        "contests/latvian-proclamation-contest.yaml", "contests/lithuanian-ultrashort-wave-championship.yaml",
        "contests/louisiana-qso-party.yaml", "contests/lubelski-lipiec-1980.yaml", "contests/ly-vushf.yaml",
        "contests/lynx-dxg-vertical.yaml", "contests/lz-vasil-levski.yaml", "contests/maidenhead-mayhem.yaml",
        "contests/maine-qso-party.yaml", "contests/marconi-club-slow-cw-qso-party.yaml",
        "contests/marconi-memorial-vhf.yaml", "contests/masonic-lodges-on-the-air.yaml",
        "contests/minnesota-qso-party.yaml", "contests/mississippi-qso-party-mississippi-stations.yaml",
        "contests/montana-qso-party.yaml", "contests/mrai-dl6rai-memorial.yaml",
        "contests/new-jersey-qso-party.yaml", "contests/new-mexico-qso-party.yaml",
        "contests/north-dakota-qso-party.yaml", "contests/nrrl-field-day-hf.yaml", "contests/nrrl-field-day-vhf.yaml",
        "contests/ntc-anniversary-party.yaml", "contests/oklahoma-qso-party.yaml", "contests/ontario-qso-party.yaml",
        "contests/podxs-160m-great-pumpkin-sprint.yaml", "contests/podxs-31-flavors.yaml",
        "contests/podxs-40m-firecracker-sprint.yaml", "contests/podxs-80m-jay-hudak-sprint.yaml",
        "contests/podxs-st-patricks-day.yaml", "contests/podxs-three-day-weekend.yaml",
        "contests/podxs-valentine-sprint.yaml", "contests/polar-radioman.yaml",
        "contests/puskas-kupa-vhf.yaml", "contests/quebec-qso-party.yaml", "contests/r3a-cup-digi.yaml",
        "contests/r3r-wolf-hunt.yaml", "contests/rac-canada-day.yaml", "contests/rcc-field-day.yaml",
        "contests/real-time-contest.yaml", "contests/ref-160m.yaml", "contests/ref-thf.yaml",
        "contests/rencontres-uft.yaml", "contests/rh-ob-mixed.yaml", "contests/rh-ob-ssb.yaml",
        "contests/riachuelo.yaml", "contests/rlp-activity-2m.yaml", "contests/rlp-activity-70cm.yaml",
        "contests/rlp-activity-80-10m.yaml", "contests/rsgb-144-432-low-power.yaml", "contests/rsgb-144mhz-may.yaml",
        "contests/rsgb-50mhz-trophy.yaml", "contests/rsgb-cw-field-day.yaml", "contests/rsgb-international-dx.yaml",
        "contests/rttyops-weekend-sprint.yaml", "contests/saratov-region-cup.yaml", "contests/sarl-yl-qso-party.yaml",
        "contests/sarl-youth-qso-party.yaml", "contests/schwaben-contest-hf.yaml",
        "contests/schwaben-contest-vhf.yaml", "contests/scottish-dx-contest.yaml",
        "contests/silent-key-memorial-contest.yaml", "contests/sl-testen.yaml",
        "contests/solar-eclipse-qso-party.yaml", "contests/south-carolina-qso-party.yaml",
        "contests/south-dakota-qso-party.yaml", "contests/spring-polar-sprint.yaml", "contests/ssa-mt-cw.yaml",
        "contests/ssa-mt-ssb.yaml", "contests/ssa-portabeltest.yaml", "contests/ta-vhf-uhf.yaml",
        "contests/tara-rtty-melee.yaml", "contests/tennessee-qso-party.yaml", "contests/tesla-memorial-hf.yaml",
        "contests/tesla-memorial-vushf.yaml", "contests/trc-dx.yaml", "contests/two-capitals.yaml",
        "contests/u-qrq-c.yaml", "contests/ucc-contest.yaml", "contests/uk-dx-bpsk63.yaml",
        "contests/ukeicc-80m-summer-series.yaml", "contests/ukeicc-80m.yaml",
        "contests/ukrainian-dx-classic-rtty.yaml", "contests/ukrainian-dx-digi.yaml",
        "contests/ukrainian-radio-sport-team-championship.yaml", "contests/ural-cup.yaml",
        "contests/urc-dx-rtty.yaml", "contests/urh-ob-cw.yaml", "contests/urh-ob-mixed.yaml",
        "contests/urh-ob-ssb.yaml", "contests/uska-field-day.yaml", "contests/vermont-qso-party.yaml",
        "contests/vhf-kup-srrs.yaml", "contests/virginia-qso-party.yaml", "contests/vk-shires.yaml",
        "contests/vu-dx.yaml", "contests/wapc-dx.yaml", "contests/west-virginia-qso-party.yaml",
        "contests/wisconsin-qso-party.yaml", "contests/ww-argentina-dx.yaml", "contests/wwff-green-party.yaml",
        "contests/yb-dx-rtty.yaml", "contests/yb-dx-ssb.yaml", "contests/ybdxpi-ssb.yaml",
        "contests/yuri-gagarin-dx-satellite.yaml", "contests/zimski-kv-kup.yaml", "contests/zs1-qso-party.yaml",
        "contests/zs2-qso-party.yaml", "contests/zs3-qso-party.yaml", "contests/zs4-qso-party.yaml",
        "contests/zs5-qso-party.yaml", "multipliers/alabama_qso_party_areas.yaml",
        "multipliers/arizona_qso_party_areas.yaml", "multipliers/atlantic_canada_qso_party_areas_2.yaml",
        "multipliers/bcc_qso_party_areas.yaml", "multipliers/british_columbia_qso_party_areas.yaml",
        "multipliers/canadian_prairies_qso_party_areas_2.yaml", "multipliers/colorado_qso_party_areas.yaml",
        "multipliers/georgia_qso_party_areas_2.yaml", "multipliers/hrk_areas.yaml",
        "multipliers/kentucky_qso_party_areas.yaml", "multipliers/maine_qso_party_areas.yaml",
        "multipliers/montana_qso_party_areas_2.yaml", "multipliers/new_mexico_qso_party_areas.yaml",
        "multipliers/oklahoma_qso_party_areas.yaml", "multipliers/ontario_qso_party_areas.yaml",
        "multipliers/podxs_psk_areas.yaml", "multipliers/south_carolina_qso_party_areas_2.yaml",
        "multipliers/south_dakota_qso_party_areas.yaml", "multipliers/tara_rtty_melee_areas.yaml",
        "multipliers/tennessee_qso_party_areas_2.yaml", "multipliers/vermont_qso_party_areas.yaml",
        "multipliers/west_virginia_qso_party_areas.yaml", "multipliers/wisconsin_qso_party_areas.yaml",
        // definitions translated from the DXLog.net contest files (MCL-221) that use a level-2 key, and the multiplier
        // sets (with their values files) that list other spellings of a code as a YAML list: rc1 reads CSV only
        "contests/13-colonies-special-event.yaml", "contests/aegean-rtty.yaml",
        "contests/agcw-ntc-friendship-qso-party.yaml", "contests/agcw-qrp-qrp-party.yaml",
        "contests/agcw-yl-cw-party.yaml", "contests/all-austrian-160m.yaml", "contests/antique-cw-activity-day.yaml",
        "contests/balkan-hf.yaml", "contests/casual-vhf-grid.yaml", "contests/casual-vhf.yaml",
        "contests/cis-dx-psk.yaml", "contests/cncw.yaml", "contests/concurso-nacional-fonia.yaml",
        "contests/cq-vojvodina.yaml", "contests/cq-we.yaml", "contests/croatian-activity-contest.yaml", "contests/darc-yl-contest.yaml",
        "contests/dl-dx-rtty.yaml", "contests/epc-psk63-qso-party.yaml", "contests/es-open-championship.yaml",
        "contests/es-ull-kv.yaml", "contests/eu-vushf-grid.yaml", "contests/eu-vushf.yaml",
        "contests/farroupilha-vhf.yaml", "contests/foc-marathon.yaml", "contests/hamcation-qso-party.yaml",
        "contests/iac-vhf.yaml", "contests/illinois-qso-party.yaml", "contests/iowa-qso-party.yaml",
        "contests/ham-spirit.yaml", "contests/iparc-contest.yaml", "contests/jota-joti.yaml", "contests/kansas-qso-party.yaml",
        "contests/kt-kup-srbije.yaml", "contests/missouri-qso-party.yaml", "contests/naranja-cw.yaml",
        "contests/nebraska-qso-party.yaml", "contests/nevada-qso-party.yaml", "contests/new-hampshire-qso-party.yaml",
        "contests/north-carolina-qso-party.yaml", "contests/novi-beograd.yaml", "contests/nrrl-manedstest.yaml",
        "contests/nrrl-mgm-weekend.yaml", "contests/oe-not-und-katfunk-uebung.yaml",
        "contests/orari-dx-dx-stations.yaml", "contests/orari-dx-yb-stations.yaml", "contests/pota-activation.yaml",
        "contests/rh-ob-cw.yaml", "contests/rsgb-ssb-field-day.yaml", "contests/rsgb-ukac-vushf.yaml",
        "contests/rsgb-vhf-christmas-cumulatives.yaml", "contests/rsgb-vhf-m1.yaml", "contests/rsgb-vhf-m4.yaml",
        "contests/rus-ww-digi.yaml", "contests/russian-radio-team-championship.yaml", "contests/russian-ww-multimode.yaml",
        "contests/russian-ww-psk.yaml", "contests/sartg-ww-rtty.yaml", "contests/sp-otc.yaml",
        "contests/swiss-activity-contest.yaml", "contests/triathlon-dx.yaml", "contests/uk-bota-activation.yaml",
        "contests/veteran-cw-yu.yaml", "contests/vidovdan.yaml", "contests/washington-state-qso-party.yaml",
        "contests/wwff-activation.yaml", "contests/ylrl-dx-na-yl-anniversary.yaml", "contests/ylrl-yl-om.yaml",
        "contests/yu-kt-maraton.yaml", "contests/zagreb-fm.yaml", "multipliers/iowa_qso_party_areas.yaml",
        "multipliers/kansas_qso_party_areas.yaml", "multipliers/naranja_cw_areas.yaml",
        "multipliers/nebraska_qso_party_areas_2.yaml", "multipliers/nevada_qso_party_areas.yaml",
        "multipliers/ylrl_dx_na_yl_anniversary_areas.yaml",
        // definitions made from the N1MM UDC archive (MCL-220) that need a newer app
        "contests/wake-up-qrp-sprint.yaml",
        "contests/brazil-independence-day-rtty.yaml",
        "contests/om-activity.yaml",
        // the band 4m (70 MHz, MCL-224), which rc1 does not know; the definitions that had to leave it out now list it
        "contests/9a-activity-contest.yaml", "contests/rsgb-vhf-national-field-day.yaml",
        // contests with a break between two periods, scored with `inPeriods` (MCL-231)
        "contests/pennsylvania-qso-party.yaml", "contests/new-england-qso-party.yaml", "contests/texas-qso-party.yaml", "contests/florida-qso-party.yaml", "contests/ure-municipalities.yaml", "contests/makrothen-rtty.yaml", "contests/rsgb-low-power.yaml",
        // definitions translated by hand from the remaining DXLog.net drafts (MCL-226) that use a level-2 key
        // band-by-band scoring `perBandScore` (MCL-233): rc1 would multiply the sums of all bands
        "contests/ok-vhf-activity.yaml",
        "contests/agcw-htp.yaml", "contests/cn-sufijos.yaml", "contests/cvadx.yaml", "contests/ha-yl-om.yaml", "contests/labreqrs.yaml", "contests/rcwc-mini.yaml", "contests/sa10mc.yaml", "contests/sacw.yaml", "contests/tisza.yaml", "contests/vgesprint.yaml",
        // the remaining DXLog.net drafts, reviewed (MCL-257)
        "contests/es-ll-kv.yaml",
        // periods by mode length and by the clock: `period.sessions.minutesByMode`, `inPeriods` (MCL-260)
        "contests/kalakukko.yaml", "contests/nrrl-telefonitest.yaml", "contests/nrrl-vintertest.yaml",
        "contests/russian-cup-cw.yaml", "contests/russian-cup-ssb.yaml", "contests/viitosten-syysottelu.yaml",
        // the SRR Digital Cup, two rounds scored with `inPeriods` (MCL-277)
        "contests/srr-cup.yaml",
        // points by distance with `log10` and `perKm.workedLocator` (MCL-267)
        "contests/ua1dz.yaml", "contests/ua1dz-splo.yaml",
        // points from a table: `pointsTable` (MCL-265)
        "contests/aschamp.yaml", "contests/ruch.yaml", "contests/ruch-cw.yaml", "contests/volta.yaml",
        // the score uses `sessionsWorked` and `sent.<id>` (MCL-269)
        "contests/es-kasivoti.yaml",
        // periods with a break between them by the clock and licence years per period (MCL-275)
        "contests/rttyops-ww.yaml",
        // the code of the previous contact sent again: `lastReceived` (MCL-270)
        "contests/nrrl-fylkestest.yaml",
        // station and power category factors (`ownCategoryMatches`) and dupes by mode group (MCL-282)
        "contests/mdqp.yaml",
        // the rounds by the clock: `inPeriods` with the sessions (MCL-276)
        "contests/ur-open-r.yaml",
        // the October 23 Youth Contest, VHF: `perKm.formula` and `normalize` (MCL-284)
        "contests/ha-vhf-ifi.yaml",
    ]

    /// Condition keys added after rc1 whose rules rc1 would get badly wrong: it ignores an unknown key, so the
    /// condition holds for every QSO (and its `not` for none). A definition using one is left out of `index.txt`.
    /// (The Swift-only keys from before this guard, e.g. `ownEntityIn`, are still published to rc1.)
    static let rc1UnknownConditionKeys: [String] = ContestDefinition.engineLevel2Keys

    /// Bands added after rc1 (MCL-224): rc1 cannot place a QSO on them, so a definition listing one is left out of
    /// `index.txt` and declares `requires: { engine: 2 }`.
    static let rc1UnknownBands: Set<String> = ["4m"]

    /// Definitions that use a level-2 key and still stay in `index.txt`, because v0.9.0-rc1, ignoring the key, scores
    /// them exactly as the version published before the key. None now: VKV Provozní aktiv, which was one, uses
    /// `perBandScore` since MCL-233, and rc1 would score it differently.
    static let rc1ScoresAsBefore: Set<String> = []

    /// Algorithms of `kind: ALGORITHM` sets the released v0.9.0-rc1 builds; any other fails its whole `loadDir`.
    static let rc1Algorithms: Set<String> = ["wpx"]
    /// Providers of `kind: EXTERNAL_DATA` sets the released v0.9.0-rc1 builds (`nil` = the default DXCC).
    static let rc1Providers: Set<String> = ["dxcc-json", "cty"]

    private static func checkWellFormed(_ name: String, _ listed: [String]) throws {
        #expect(Set(listed).count == listed.count, "\(name): no file listed twice")
        for path in listed {
            #expect(DefinitionUpdater.isSafe(path), "\(name): unsafe path \(path)")
            #expect(!path.contains(" "), "\(name): \(path)")
            #expect(FileManager.default.fileExists(atPath: root.appendingPathComponent(path).path),
                    "\(name): \(path) does not exist")
        }
    }

    /// `index-v2.txt` (read first by the app) lists every published file.
    @Test func indexV2ListsEveryFile() throws {
        let listed = try Self.indexEntries("index-v2.txt")
        try Self.checkWellFormed("index-v2.txt", listed)
        #expect(listed.sorted() == (try Self.presentFiles()))
    }

    /// `index.txt` (the only index v0.9.0-rc1 reads) lists every published file except the documented
    /// rc1-incompatible ones.
    @Test func indexListsEveryFileExceptRc1Incompatible() throws {
        let listed = try Self.indexEntries("index.txt")
        try Self.checkWellFormed("index.txt", listed)
        let present = try Self.presentFiles()
        #expect(Self.rc1Incompatible.isSubset(of: Set(present)), "rc1Incompatible names a file that is gone")
        #expect(listed.sorted() == present.filter { !Self.rc1Incompatible.contains($0) })
    }

    /// What v0.9.0-rc1 could not load from the files of an index: a multiplier set with an algorithm or provider it
    /// does not know (which would stop every set after it from loading), and a definition that fails the editor's
    /// check against the sets it could load (or references a set the index does not ship).
    static func rc1Problems(_ listed: [String]) throws -> [String] {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("rc1-index-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir.appendingPathComponent("multipliers"),
                                                withIntermediateDirectories: true)
        var problems: [String] = []
        for path in listed where path.hasPrefix("multipliers/") {
            if path.hasSuffix(".yaml") {
                let definition = try MultiplierSetLoader.loadFile(root.appendingPathComponent(path))
                switch definition.kind {
                case .ALGORITHM?:
                    let type = (definition.algorithm?.type ?? "").lowercased()
                    if !rc1Algorithms.contains(type) {
                        problems.append(path)
                        continue
                    }
                case .EXTERNAL_DATA?:
                    if let type = definition.provider?.type, !rc1Providers.contains(type.lowercased()) {
                        problems.append(path)
                        continue
                    }
                default:
                    break
                }
                // rc1 reads every `valuesFile` as CSV: a list in the common format (MCL-179) would load as garbage.
                if let values = definition.valuesFile?.lowercased(), values.hasSuffix(".yaml") || values.hasSuffix(".yml") {
                    problems.append(path)
                    continue
                }
            }
            try FileManager.default.copyItem(at: root.appendingPathComponent(path),
                                             to: dir.appendingPathComponent(path))
        }
        // What the rc1-loadable sets of the index load to (no file may fail here either).
        _ = try MultiplierSetRegistry(dxcc: try SessionFixture.dxcc()).loadDir(dir.appendingPathComponent("multipliers"))
        let known = DefinitionEditing.knownSets(dir.appendingPathComponent("multipliers"))
        for path in listed where path.hasPrefix("contests/") {
            let url = root.appendingPathComponent(path)
            let text = try String(contentsOf: url, encoding: .utf8)
            let check = DefinitionEditing.check(text, fileId: url.deletingPathExtension().lastPathComponent,
                                                knownSets: known)
            let newKey = Self.rc1UnknownConditionKeys.contains(where: { text.contains($0 + ":") })
            let newBand = try ContestDefinitionLoader.load(Data(text.utf8)).bands?.contains {
                Self.rc1UnknownBands.contains($0 ?? "")
            } ?? false
            if check.hasErrors || newBand || (newKey && !Self.rc1ScoresAsBefore.contains(path)) {
                problems.append(path)
            }
        }
        return problems.sorted()
    }

    /// Guard: every file of `index.txt` must be loadable by v0.9.0-rc1. A set with a newer algorithm (or a
    /// definition using one) belongs only to `index-v2.txt`.
    @Test func indexIsLoadableByRc1() throws {
        #expect(try Self.rc1Problems(try Self.indexEntries("index.txt")) == [])
    }

    /// The guard can turn red: over the complete `index-v2.txt` it finds exactly the files `index.txt` leaves out.
    @Test func rc1GuardFindsTheIncompatibleFiles() throws {
        #expect(try Self.rc1Problems(try Self.indexEntries("index-v2.txt")) == Self.rc1Incompatible.sorted())
    }

    @Test func everyDefinitionPassesTheEditorCheck() throws {
        let known: [String] = DefinitionEditing.knownSets(Self.root.appendingPathComponent("multipliers"))
        let contests: URL = Self.root.appendingPathComponent("contests")
        for name in try Self.files("contests") {
            let url = Self.root.appendingPathComponent(name)
            let id = url.deletingPathExtension().lastPathComponent
            let text = try String(contentsOf: url, encoding: .utf8)
            let check = DefinitionEditing.check(text, fileId: id, knownSets: known)
            let errors = check.issues.filter { $0.severity == .error }.map(\.message)
            #expect(!check.hasErrors, "\(id): \(errors)")
        }
        let catalog = try ContestCatalog.fromDir(contests)
        #expect(catalog.count == (try Self.files("contests")).count)
    }

    @Test func everyDefinitionScoresAQso() throws {
        let dxcc = try SessionFixture.dxcc()
        let registry = try MultiplierSetRegistry(dxcc: dxcc).loadDir(Self.root.appendingPathComponent("multipliers"))
        for definition in try ContestCatalog.fromDir(Self.root.appendingPathComponent("contests")) {
            let session = ContestSession(definition: definition, dxcc: dxcc, registry: registry, myCall: "OK1XOE",
                                         myGrid: "JO70")
            let band: String = definition.bands?.compactMap { $0 }.first ?? "20m"
            let mode: String = definition.modes?.compactMap { $0 }.first ?? "CW"
            var raw = JavaLinkedMap<String>()
            for case let field? in definition.exchange?.received ?? [] {
                raw.put(field.id, Self.sample(field))
            }
            for call in ["DL1ABC", "W1AW", "OK1ABC"] {
                do {
                    _ = try session.log(call: call, band: band, mode: mode, receivedRaw: raw,
                                        at: Date(timeIntervalSince1970: 1_795_867_500))
                } catch {
                    Issue.record("\(definition.id ?? "?") \(call): \(error)")
                }
            }
            do {
                _ = try session.score()
            } catch {
                Issue.record("\(definition.id ?? "?") score: \(error)")
            }
        }
    }

    private static func sample(_ field: ContestDefinition.ExchangeField) -> String {
        switch field.type {
        case .RST: return "599"
        case .RS: return "59"
        case .SERIAL, .INTEGER: return "12"
        case .LOCATOR: return "JO62"
        case .CQ_ZONE: return "14"
        case .ITU_ZONE: return "28"
        default: return "AB"
        }
    }

    /// OK DX RTTY rule 8a: outside OK/OL every OK/OL station is a multiplier on each band; OK stations count DXCC only.
    @Test func okDxRttyCountsOkStations() throws {
        let dxcc = try SessionFixture.dxcc()
        let registry = try MultiplierSetRegistry(dxcc: dxcc).loadDir(Self.root.appendingPathComponent("multipliers"))
        let definition = try ContestDefinitionLoader.loadFile(
            Self.root.appendingPathComponent("contests/ok-dx-rtty.yaml"))
        func score(_ myCall: String) throws -> ScoreState {
            let session = ContestSession(definition: definition, dxcc: dxcc, registry: registry, myCall: myCall)
            for (call, band) in [("OK1ABC", "20m"), ("OK1XYZ", "20m"), ("OK1ABC", "40m"), ("W1AW", "20m")] {
                _ = try session.log(call: call, band: band, mode: "RTTY",
                                    receivedRaw: SessionFixture.raw(("rst", "599"), ("zone", "15")),
                                    at: Date(timeIntervalSince1970: 1_795_867_500))
            }
            return try session.score()
        }
        // DL: OK and US per band (3) + OK1ABC, OK1XYZ on 20 m and OK1ABC on 40 m (3).
        #expect(try score("DL1ABC").multTotal == 6)
        // OK: DXCC only (OK on 20 and 40 m, US on 20 m).
        #expect(try score("OK1XOE").multTotal == 3)
    }

    /// A published definition using a key of `ContestDefinition.engineLevel2Keys` declares `requires: { engine: 2 }`,
    /// so a later app that knows only level 1 would skip it instead of scoring it wrongly (MCL-201).
    @Test func definitionsUsingNewKeysDeclareTheEngineLevel() throws {
        let dir = Self.root.appendingPathComponent("contests")
        var missing: [String] = []
        for name in try FileManager.default.contentsOfDirectory(atPath: dir.path).sorted() where name.hasSuffix(".yaml") {
            let text = try String(contentsOf: dir.appendingPathComponent(name), encoding: .utf8)
            let usesNew = ContestDefinition.engineLevel2Keys.contains { text.contains($0 + ":") }
            let definition = try ContestDefinitionLoader.load(Data(text.utf8))
            if usesNew && definition.requires?.engine != 2 {
                missing.append(name)
            }
        }
        #expect(missing.isEmpty, "\(missing)")
    }

    /// MCL-224: a definition listing a band of `rc1UnknownBands` declares `requires: { engine: 2 }` (an app that knows
    /// only level 1 skips it) and the 4 m definitions the DXLog.net conversion had to leave out now list the band.
    @Test func definitionsWithNewBandsDeclareTheEngineLevel() throws {
        var missing: [String] = []
        var withFourMetres: [String] = []
        for definition in try ContestCatalog.fromDir(Self.root.appendingPathComponent("contests")) {
            guard definition.bands?.contains(where: { Self.rc1UnknownBands.contains($0 ?? "") }) == true else { continue }
            withFourMetres.append(definition.id ?? "?")
            if definition.requires?.engine != 2 { missing.append(definition.id ?? "?") }
        }
        #expect(missing.isEmpty, "\(missing)")
        #expect(Set(withFourMetres).isSuperset(of: ["rsgb-vhf-m4", "rsgb-vhf-national-field-day", "9a-activity-contest"]))
        // The text the conversion left behind is gone.
        for name in try Self.files("contests") {
            let text = try String(contentsOf: Self.root.appendingPathComponent(name), encoding: .utf8)
            #expect(!text.contains("not offered by this definition"), "\(name)")
        }
    }

    /// MCL-211: `period.durationMinutes` is not a level-2 key — v0.9.0-rc1 ignores it and reads `durationHours` as
    /// before, so a definition using it stays in `index.txt` as long as it also gives `durationHours`, the minutes
    /// rounded up to whole hours. The guard turns red for a definition with the minutes alone or with other hours.
    @Test func definitionsWithMinutesGiveRc1TheHoursRoundedUp() throws {
        #expect(!ContestDefinition.engineLevel2Keys.contains("durationMinutes"))
        func problem(_ definition: ContestDefinition) -> Bool {
            guard let minutes = definition.period?.durationMinutes else { return false }
            return minutes <= 0 || definition.period?.durationHours != (minutes + 59) / 60
        }
        var using: [String] = []
        for definition in try ContestCatalog.fromDir(Self.root.appendingPathComponent("contests")) {
            guard definition.period?.durationMinutes != nil else { continue }
            using.append(definition.id ?? "?")
            #expect(!problem(definition), "\(definition.id ?? "?"): durationHours must be the minutes rounded up")
            // What rc1 reads: the same definition without the minutes — the hours rounded up.
            var rc1 = definition
            rc1.period?.durationMinutes = nil
            #expect(rc1.period?.lengthSeconds == Int64(definition.period?.wholeHours ?? 0) * 3_600)
        }
        #expect(Set(using).isSuperset(of: ["cuc", "ok-qrp", "rsgb-80m-cc-cw"]))
        let listed = Set(try Self.indexEntries("index.txt"))
        #expect(listed.isSuperset(of: ["contests/cuc.yaml", "contests/ok-qrp.yaml", "contests/rsgb-80m-cc-cw.yaml"]))
        // The guard can turn red.
        var alone = try ContestDefinitionLoader.loadFile(Self.root.appendingPathComponent("contests/ok-qrp.yaml"))
        alone.period?.durationHours = nil
        #expect(problem(alone))
        alone.period?.durationHours = 1
        #expect(problem(alone))
    }

    /// MCL-195: a definition's `callHistory` names a published `MEMBERS` list that passes `mcl-lists check`, holds
    /// only a call and a number (no names or places of members), and loads as a call history that fills the
    /// contest's exchange field. CWT names the CWops list.
    @Test func memberListsOfDefinitionsArePublished() throws {
        var named: [String: String] = [:]
        for definition in try ContestCatalog.fromDir(Self.root.appendingPathComponent("contests")) {
            guard let name = definition.callHistory else { continue }
            named[definition.id ?? ""] = name
            let url = try #require(ContestDataPaths.contestMemberList(name, root: Self.root), "\(name)")
            let list = try ContestList.parse(String(contentsOf: url, encoding: .utf8))
            #expect(list.type == .MEMBERS, "\(name)")
            #expect(list.columns == ["call", "nr"], "\(name): call and number only")
            #expect(list.problems() == [], "\(name)")
            #expect(list.metadata.source != nil, "\(name): the source is named")
            let history = CallHistory.load(url.path)
            #expect(history.size == list.entries.count, "\(name)")
            let received = (definition.exchange?.received ?? []).compactMap { $0 }
            let first = try #require(list.entries.first)
            #expect(history.prefill(first[0], received).entries.map(\.value) == [first[1].uppercased()], "\(name)")
        }
        #expect(named["cwops-cwt"] == "cwops_members.yml")
    }

    /// A member list name is a plain list file name in `multipliers/`; a path or another file type is not resolved.
    @Test func memberListNamesStayInTheMultipliersDirectory() {
        let root = URL(fileURLWithPath: "/data/contest-data")
        #expect(ContestDataPaths.contestMemberList(" cwops_members.yml ", root: root)?.path
                == "/data/contest-data/multipliers/cwops_members.yml")
        for bad in [nil, "", "../x.yml", "sub/x.yml", "..yml", "members.csv", "/etc/x.yaml"] {
            #expect(ContestDataPaths.contestMemberList(bad, root: root) == nil, "\(bad ?? "nil")")
        }
    }
}
