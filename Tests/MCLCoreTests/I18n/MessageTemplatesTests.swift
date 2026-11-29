import Testing
@testable import MCLCore

/// A finished Czech text of the core (an error message) shown in the UI language: matched against the keys with
/// placeholders, the most specific template wins, the captured values (a nested cause too) are translated first.
@Suite struct MessageTemplatesTests {

    static func translator(_ entries: [String: String]) -> Translator {
        Translator(language: "en", translations: LanguageCatalog.Translations(
            Dictionary(uniqueKeysWithValues: entries.map { (JavaStringKey($0.key), $0.value) })))
    }

    static let english = translator([
        "Nelze se připojit k rigctld na %s": "Cannot connect to rigctld at %s",
        "rigctld odmítl %s: %s": "rigctld refused %s: %s",
        "nastavení frekvence": "setting the frequency",
        "rigctld ukončil spojení": "rigctld closed the connection",
        "Sezení musí trvat aspoň %s minut": "A session must last at least %s minutes",
        "QSO %d z %s": "QSO %d of %s",
        "%s: %s": "%s: %s",
        "Profil: %s": "Profile: %s",
    ])

    @Test func aTemplateCoversTheWholeText() {
        let t = Self.english
        #expect(t.translateMessage("Nelze se připojit k rigctld na localhost:4532")
                == "Cannot connect to rigctld at localhost:4532")
        #expect(t.translateMessage("Sezení musí trvat aspoň 30 minut") == "A session must last at least 30 minutes")
        #expect(t.translateMessage("rigctld ukončil spojení") == "rigctld closed the connection")
    }

    /// The captured values are translated too (the refused action), and a cause after `": "` is.
    @Test func nestedPartsAreTranslated() {
        let t = Self.english
        #expect(t.translateMessage("rigctld odmítl nastavení frekvence: RPRT -1")
                == "rigctld refused setting the frequency: RPRT -1")
        #expect(t.translateMessage("Profil: rigctld ukončil spojení") == "Profile: rigctld closed the connection")
        // No template for the head: the cause is still translated.
        #expect(t.translateMessage("OK1ABC: rigctld ukončil spojení") == "OK1ABC: rigctld closed the connection")
    }

    @Test func numbersMustBeNumbersAndUnknownTextsStay() {
        let t = Self.english
        #expect(t.translateMessage("QSO 12 z 40") == "QSO 12 of 40")
        #expect(t.translateMessage("QSO dvanáct z 40") == "QSO dvanáct z 40")
        #expect(t.translateMessage("Něco úplně jiného") == "Něco úplně jiného")
        // `%s: %s` has too little fixed text to be a template.
        #expect(MessageTemplates.template("%s: %s") == nil)
        #expect(Translator.source.translateMessage("rigctld ukončil spojení") == "rigctld ukončil spojení")
    }

    /// The UI paths: an argument `.message`, a runtime message of the status line.
    @Test func messagesTranslateWhereTheyAreShown() {
        let t = Self.english
        #expect(t.translate("Profil: %s", [.message("rigctld ukončil spojení")])
                == "Profile: rigctld closed the connection")
        #expect(ContestMessage.runtime("rigctld ukončil spojení").text(t) == "rigctld closed the connection")
        #expect(ContestMessage.runtime("rigctld ukončil spojení").czech == "rigctld ukončil spojení")
        #expect(ContestMessage.verbatim("rigctld ukončil spojení").text(t) == "rigctld ukončil spojení")
    }

    /// The shipped English covers the CAT texts.
    @Test func theShippedEnglishTranslatesTheCatErrors() throws {
        let bytes = try #require(LanguageCatalog.bundledBytes("en"))
        let t = Translator(language: "en",
                           translations: LanguageCatalog.Translations(try #require(LanguageJsonReader.read(bytes))))
        #expect(t.translateMessage("Nelze se připojit k rigctld na localhost:4532")
                == "Cannot connect to rigctld at localhost:4532")
        #expect(t.translateMessage("rigctld odmítl zaklíčování (PTT): RPRT -9") == "rigctld refused keying (PTT): RPRT -9")
        #expect(t.translateMessage("Zvukové zařízení není dostupné: nepodporovaný formát 8000 Hz")
                == "The sound device is not available: unsupported format 8000 Hz")
    }

    /// Part 2: the YAML, contest definition and DXCC errors, from the real producers.
    @Test func theShippedEnglishTranslatesDefinitionErrors() throws {
        let bytes = try #require(LanguageCatalog.bundledBytes("en"))
        let t = Translator(language: "en",
                           translations: LanguageCatalog.Translations(try #require(LanguageJsonReader.read(bytes))))
        let yaml = YamlError(message: "neuzavřené uvozovky", line: 3, column: 7).description
        #expect(t.translateMessage(yaml) == "YAML error (line 3, column 7): unclosed quotes")
        let type = YamlError(kind: .type, message: "„x\" není celé číslo", line: 1, column: 4).description
        #expect(t.translateMessage(type) == "Wrong value type in YAML (line 1, column 4): “x” is not an integer")
        #expect(t.translateMessage(ContestDefinitionError.emptyDefinition.description) == "the definition is empty")
        #expect(t.translateMessage("multiplier 'zones' odkazuje na neexistující sadu 'cq_zones'")
                == "the multiplier 'zones' refers to the missing set 'cq_zones'")
        #expect(t.translateMessage("Nelze načíst definici závodu: definice je prázdná")
                == "Cannot load the contest definition: the definition is empty")
        #expect(t.translateMessage("za klíčem „name“ chybí dvojtečka") == "the colon after the key “name” is missing")
        // Czech stays Czech.
        #expect(Translator.source.translateMessage(yaml) == yaml)
    }

    /// Part 3: the audio input, the log database, imports, the menu file, SCP, keying and ports.
    @Test func theShippedEnglishTranslatesTheRemainingErrors() throws {
        let bytes = try #require(LanguageCatalog.bundledBytes("en"))
        let t = Translator(language: "en",
                           translations: LanguageCatalog.Translations(try #require(LanguageJsonReader.read(bytes))))
        #expect(t.translateMessage("Zvukový vstup není dostupný: nelze nastavit zvukový vstup: formát zařízení (OSStatus -50)")
                == "The sound input is not available: cannot set up the sound input: device format (OSStatus -50)")
        #expect(t.translateMessage("Nelze otevřít deník: /tmp/x.db (disk I/O error)")
                == "Cannot open the log: /tmp/x.db (disk I/O error)")
        #expect(t.translateMessage("Nelze načíst Cabrillo: chybí hlavička CONTEST")
                == "Cannot load the Cabrillo file: the CONTEST header is missing")
        #expect(t.translateMessage("Stažený soubor nevypadá jako master.scp (12 volaček, 400 jiných řádků) — ponechávám původní")
                == "The downloaded file does not look like master.scp (12 calls, 400 other lines) — keeping the old one")
        #expect(t.translateMessage("rigctld odmítl výběr VFO B: RPRT -11") == "rigctld refused selecting VFO B: RPRT -11")
    }
}
