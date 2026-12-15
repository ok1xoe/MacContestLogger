import Foundation
import Testing
@testable import MCLCore

/// The core of Kotlin `ui/I18n` (`use`, `available`, `tr`) carried over into `Translator` and
/// the divergences for non-string values and of a format crash (a deliberate divergence from Java v1.1.1).
@Suite struct TranslatorTests {

    private static func w(_ dir: String, _ name: String, _ json: String) throws {
        try LanguageCatalogTests.write(dir, name, json)
    }

    @Test func withoutTranslationCzechStays() {
        let tr: Translator = Translator.use(nil, in: nil as String?)
        #expect(tr == .source)
        #expect(tr.translate("Skóre") == "Skóre")
        #expect(tr.translate("Neznámý text") == "Neznámý text")
    }

    @Test func useLoadsTheFileOfTheWantedCode() throws {
        try LanguageCatalogTests.withTemporaryDirectory { dir in
            try Self.w(dir, "lang_fr.json", "{\"_name\":\"Français\",\"Skóre\":\"Score\",\"Bod\":1}")
            try Self.w(dir, "lang_cs.json", "{\"Skóre\":\"nikdy\"}")
            // A language the app does not ship: the file alone (a shipped one adds its keys, see below).
            let en: Translator = Translator.use("fr", in: dir)
            #expect(en.language == "fr")
            #expect(en.translate("Skóre") == "Score")
            #expect(en.translate("Chybí") == "Chybí")
            // Decision 9: a non-string is omitted (Java: `ClassCastException` in `tr()`), key = original.
            #expect(en.translate("Bod") == "Bod")
            // `cs` is always the source, even when `lang_cs.json` is present; an unknown and a blank code (Kotlin `isBlank` and NBSP) = Czech.
            #expect(Translator.use("cs", in: dir) == .source)
            #expect(Translator.use("xx", in: dir) == .source)
            #expect(Translator.use(" \u{a0}", in: dir) == .source)
            #expect(Translator.use("FR", in: dir) == .source)
            let available: [LanguageCatalog.Language] = en.available(in: dir)
            #expect(available.map(\.code) == ["cs", "cs", "fr"])
            #expect(available[0] == LanguageCatalog.Language(code: "cs", label: "Čeština", file: nil))
        }
    }

    /// MCL-168: the `language` directory keeps the copy unpacked by an older version; keys added to the app since then
    /// come from the shipped language, a key of the file still wins, and a language the app does not ship is the
    /// file alone.
    @Test func anOldLanguageFileGetsTheShippedKeys() throws {
        try LanguageCatalogTests.withTemporaryDirectory { dir in
            try Self.w(dir, "lang_en.json", "{\"_name\":\"English\",\"Zrušit\":\"Abort\"}")
            try Self.w(dir, "lang_xx.json", "{\"Zrušit\":\"Xx\"}")
            let en: Translator = Translator.use("en", in: dir)
            #expect(en.translate("Zrušit") == "Abort")
            #expect(en.translate("Nastavení") == "Settings")
            #expect(en.translate("Chybí") == "Chybí")
            let xx: Translator = Translator.use("xx", in: dir)
            #expect(xx.translate("Zrušit") == "Xx")
            #expect(xx.translate("Nastavení") == "Nastavení")
        }
    }

    @Test func nonStringNameFallsBackToCode() throws {
        // Java: `list` throws `ClassCastException` (the Settings and the start crash); Swift label = the code in uppercase.
        try LanguageCatalogTests.withTemporaryDirectory { dir in
            try Self.w(dir, "lang_xy.json", "{\"_name\":5,\"Skóre\":\"Wynik\"}")
            #expect(LanguageCatalog.list(dir) == [LanguageCatalog.Language(
                code: "xy", label: "XY", file: dir + "/lang_xy.json")])
        }
    }

    @Test func keysCompareByUtf16Units() throws {
        // NFC and NFD `é` are two keys in Java; the translation of an NFD key is not used for NFC text in the code.
        try LanguageCatalogTests.withTemporaryDirectory { dir in
            try Self.w(dir, "lang_fr.json", "{\"Kan\u{e1}l\":\"Channel\",\"Mo\u{301}d\":\"Mode\"}")
            let en: Translator = Translator.use("fr", in: dir)
            #expect(en.translate("Kan\u{e1}l") == "Channel")
            #expect(en.translate("M\u{f3}d") == "M\u{f3}d")
            #expect(en.translations.count == 2)
        }
    }

    @Test func formatsTranslationLikeKotlin() {
        let en = Translator(language: "en", translations: LanguageCatalog.Translations([
            JavaStringKey("Frekvence %.1f kHz označena v bandmapě"): "Frequency %.1f kHz marked in the bandmap",
            JavaStringKey("%s z %s"): "%2$s: %1$s",
            JavaStringKey("Vadný %s"): "Broken %d",
            JavaStringKey("Chybí %s"): "Missing %s %s",
            JavaStringKey("Procenta %s"): "100% sure %s",
        ]))
        #expect(en.translate("Frekvence %.1f kHz označena v bandmapě", [3525.25]) ==
            "Frequency 3525.3 kHz marked in the bandmap")
        #expect(en.translate("Frekvence %.1f kHz označena v bandmapě", [3525.25], decimalSeparator: ",") ==
            "Frequency 3525,3 kHz marked in the bandmap")
        #expect(en.translate("%s z %s", ["a", "b"]) == "b: a")
        #expect(en.translate("Nepřeloženo %s", [.string(nil)]) == "Nepřeloženo null")
        // Java: an exception → a UI crash; Swift: the formatted Czech original.
        #expect(en.translate("Vadný %s", ["x"]) == "Vadný x")
        #expect(en.translate("Chybí %s", ["x"]) == "Chybí x")
        #expect(en.translate("Procenta %s", ["x"]) == "Procenta x")
        // Not even the original works → the original without formatting.
        #expect(Translator.source.translate("%d bodů", ["x"]) == "%d bodů")
        #expect(Translator.format("%d bodů", ["x"]) == nil)
    }

    /// The labels of the built-in `menu.json`.
    private static func menuLabels() throws -> Set<String> {
        var menu = ""
        try LanguageCatalogTests.withTemporaryDirectory { dir in
            let file: URL = try #require(try MenuConfigStore.writeBuiltIn(dataDir: URL(fileURLWithPath: dir),
                overwrite: true))
            menu = String(decoding: try Data(contentsOf: file), as: UTF8.self)
        }
        let regex = try NSRegularExpression(pattern: "\"label\"\\s*:\\s*\"([^\"]+)\"")
        let range = NSRange(menu.startIndex..., in: menu)
        return Set(regex.matches(in: menu, range: range).compactMap { match in
            Range(match.range(at: 1), in: menu).map { String(menu[$0]) }
        })
    }

    private static func bundled(_ code: String) throws -> LanguageCatalog.Translations {
        let bytes: [UInt8] = try #require(LanguageCatalog.bundledBytes(code))
        return LanguageCatalog.Translations(try #require(LanguageJsonReader.read(bytes)))
    }

    /// Kotlin `I18nTest.menuFullyTranslated` (both resources are in the core): every label
    /// of the built-in `menu.json` with Czech diacritics has a translation in the shipped English — and, in the
    /// Swift version, in the shipped German too.
    @Test(arguments: ["en", "de"]) func menuFullyTranslated(_ code: String) throws {
        let diacritics: Set<Character> = Set("áčďéěíňóřšťúůýžÁČĎÉĚÍŇÓŘŠŤÚŮÝŽ")
        let czech: [String] = try Self.menuLabels().filter { $0.contains(where: diacritics.contains) }.sorted()
        let translations = try Self.bundled(code)
        #expect(!czech.isEmpty)
        #expect(czech.filter { translations[$0] == nil }.isEmpty, "translation missing")
    }

    /// The 20 `menu.json` labels Java v1.1.1 left out of its language files (already English, so English
    /// is the key itself) are in the shipped English and German, so every menu label is a key of both.
    @Test(arguments: ["en", "de"]) func everyMenuLabelIsAKey(_ code: String) throws {
        let translations = try Self.bundled(code)
        let missing: [String] = try Self.menuLabels().filter { translations[$0] == nil }.sorted()
        #expect(missing.isEmpty, "missing: \(missing)")
        #expect(try Self.bundled("en")["Export Cabrillo…"] == "Export Cabrillo…")
        #expect(try Self.bundled("de")["Function Keys"] == "Funktionstasten")
    }

    @Test func bundledEnglishIsComplete() throws {
        let bytes: [UInt8] = try #require(LanguageCatalog.bundledBytes("en"))
        let map = LanguageCatalog.Translations(try #require(LanguageJsonReader.read(bytes)))
        // Java v1.1.1 ships 1,006 entries; the Swift file adds 61 keys of the Swift UI and the 20
        // `menu.json` labels Java leaves out and 1 key of the post-port QO-100
        // tooltip line (a deliberate divergence from Java v1.1.1) and 2 accessibility labels of the SCP and N+1 rows (section 73) and
        // 2 Settings labels of the SCP and N+1 switches (section 73) and
        // 12 keys of the manual callbook lookups and 1 key of the missing-frequency spot status and
        // 1 accessibility label of the DX Cluster window parallel switch and 1 Settings Apply button and
        // 16 keys of the Club Log DXCC update and 16 keys of the DX cluster spot filter and
        // 80 keys of the window plugins and 19 keys of the new menu bar (File, Edit, Tools, Help and their items) and
        // 3 keys of File → Open recent and
        // 20 keys of copying a contest to another database and rescoring the last N hours and
        // 35 keys of assigning a call to a country, the ADIF export by date and the call history export and clearing and
        // 15 keys of the 3830 score post and
        // 38 keys of recording, playing, choosing and deleting SSB voice messages in Settings and
        // 4 keys of the VFO A/B dupesheets, their suffix order and the outdated country table warning and
        // 26 keys of the N1MM call history features and
        // 20 keys of the Check window, its right-click menu, the call field's mark and the View menu and
        // 4 keys of the band map's wheel, band segment and orientation menu items and
        // 19 keys of the band map's spot removal, band plan editing and US licence class lines and
        // 18 keys of the band map's call-frame, spot tooltip, tuning tolerances and callsign search and
        // 27 keys of the band map's top bar, programmable buttons, filter widths and Telnet filter items and
        // 17 keys of the DX Cluster window's options, button macros and button sets and
        // 7 keys of the cluster list import and export, saved spots and randomized spot frequencies and
        // 16 keys of the spot filter's spotter prefixes and call areas, call history / worked, beacon and busted spot options, preferred spotters and the blacklist switch, import and clear and
        // 10 keys of the spot comment, Spot all S&P QSOs and special calls and
        // 11 keys of the cluster queries about a station and the spot history and
        // 9 keys of the filter width and CW reverse keys, the secondary CW speed step and the rotator keys' N1MM defaults and
        // 5 keys of the wipe-other-window and last-CQ-frequency keys and SH/DX in the call field and
        // 10 keys of the Run/Mult and pass frequency keys and
        // 11 keys of the {END}, rig, antenna, CAT and Telnet macros and
        // 13 keys of the function key files (.mc load, save and clipboard, the contest's associated files, the operators' own files, the F-key buttons' right click and hover text) and
        // 13 keys of the ESM key assignments, partial calls, the call / exchange separator, F-key stacking and the CQ repeat's maximum duration and
        // 9 keys of the two-radio, audio, OTRSP, contest swap and needed-QSO macros and
        // 11 keys of the audio setup (level meter, test tone, message level, radio 2 output) and the advanced voicing of serial numbers and
        // 2 keys of File → Export → Function Keys and
        // 19 keys of the log window's row actions, view options, deleted QSOs and the edit dialog's arrows and
        // 5 keys of the log window's previous QSOs pane and the rates at a QSO and
        // 14 keys of the Statistics window's dimensions, its graph, the dupes switch and its copy, save and print and
        // 15 keys of the Multipliers window's bands displayed, expected multipliers and right-click menu and
        // 13 keys of the Move Multipliers window's spotted stations view and
        // 12 keys of the Grayline layers, spot count and clearing, the MULT/RUN indicator and the contest goal file and
        // 5 keys of the transaction file recovery and
        // 3 keys of the Spots, Lookup and All QSOs broadcast and the shared receive port and
        // 3 keys of the ADIF export from all contests, the text export by band and the Cabrillo copy to supercheckpartial.com and
        // the free-form exchange and
        // the QSO party setup and
        // the log extras and
        // 12 keys of the multi-op station table and
        // 27 keys of the network tools and
        // 5 keys of the multi-user macros and the log's multi-op columns and
        // 8 keys of the TX lockouts and
        // 4 keys of the broker discovery and
        // 25 keys of the Available window's columns, summary panel, focus-radio filter, row marks, rotator and other-radio items and the Alt+A keys and
        // the colours, fonts and skins and
        // the window layouts, the settings backups, the data folder and the digital radio mode and
        // 37 keys of the program menu items (update check, country list, diagnostics, contest rules) and
        // the simulator's QSB/QRM and the VoiceOver announcements and
        // the SO2R foci, swap and menu texts and
        // the SO2R automation texts and
        // the other-radio texts and
        // the sub receiver texts and
        // the radio 2 audio texts and
        // the second Available window and
        // the Multipliers window's modes shown and
        // the cluster list chooser and
        // 27 keys of the built-in RTTY modem and
        // the built-in modem's mode status and
        // 6 keys of the modem profiles and
        // the empty modem profile and
        // 7 keys of the multi-channel receiver and
        // 5 keys of the built-in FSK and
        // 1 key of 2BSIQ and
        // 6 keys of grabbing the focus and snapping windows and
        // 20 keys of two keyboards and
        // 2 keys of the combined contest's part scores and
        // 13 keys of the PDF manual download and
        // 5 keys of the Tailscale cluster search and
        // 9 keys of the HTML manual download and
        // 217 keys of the English UI audit (texts that still showed in Czech) and
        // 20 keys of the window layout gallery and
        // 12 keys of the running rigctld search and
        // 56 keys of the core's CAT, keyer, sound, rotator, cluster, MQTT and session error messages and
        // 2 keys of the serial line from Hamlib and
        // 221 keys of the YAML, contest definition, multiplier set, expression, band plan, regex and DXCC error messages and
        // 52 keys of the audio input, log database, Cabrillo/ADIF import, menu, SCP, keying and port error messages and
        // 2 keys of the RBN spot count and the spot overload report and
        // 1 keys of the CAT connect at start and
        // 15 keys of the CAT connection test and
        // 4 keys of the CAT diagnostics and
        // 13 keys of the first-run radio guide and
        // 2 keys of the radio troubleshooting link and
        // 2 keys of the call history mismatch warning in the entry window and
        // 3 keys of the contest length in minutes (editor summary and check) and
        // 5 keys of the sent exchange per contest stage (editor summary and check) and
        // 38 keys of the contest calendar window, its check, alerts and menu item and
        // 17 keys of the definition update window (live log, progress, summary) and
        // 4 keys of the removal of definitions that left the index and
        // 3 keys of cancelling the definition update and
        // 1 key of the discard-cache step of the definition update and
        // 3 keys of viewing a definition from the calendar and the blocked switch in the definition editor and
        // 2 keys of the SO2R controller protocol choice (OTRSP or microHAM) and
        // 7 keys of the spectrum sources (demo band, source span, peak hold, source messages) and
        // 9 keys of the Icom scope source (its serial port, speed, CI-V address and radio presets) and
        // 3 keys of the SpyServer spectrum source and
        // 11 keys of the App Store (sandboxed) build.
        #expect(map.count == 3_279)
        let german = try Self.bundled("de")
        #expect(german.count == 3_279)
        #expect(map["_name"] == "English")
        #expect(map["Čeština"] != nil)
        #expect(LanguageCatalog.bundledBytes("xx") == nil)
    }
}
