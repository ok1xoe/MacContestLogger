import Foundation

/// The code-built default menu tree — a fallback and the source of default labels.
/// A pure factory (not a data type): the item order and exact texts must match,
/// because the user recognizes their menu by them — taken over from Java
/// item by item, without changing the order.
public enum DefaultMenu {

    private static let labels: [String: String] = [
        "file": "Soubor",
        "file.openRecent": "Otevřít nedávné",
        "file.copyContest": "Zkopírovat závod do jiné databáze…",
        "contest.rescoreHours": "Přepočítat posledních N hodin…",
        "settings.exportAdifRange": "ADIF podle data…",
        "callhistory.exportN1mm": "Call history (N1MM)…",
        "callhistory.exportCsv": "Call history (CSV)…",
        "fkeys.export": "Function Keys (.mc)…",
        "callhistory.clear": "Vymazat call history…",
        "callhistory.import": "Importovat call history…",
        "settings.callHistoryLookup": "Zapnout dohledávání v call history",
        "settings.exchangeAbbreviations": "Zkratky výměny…",
        "tools.addCallToCountry": "Přiřadit volačku k zemi…",
        "tools.tuneBeacon": "Naladit maják NCDXF pro pásmo",
        "file.post3830": "Odeslat výsledek na 3830…",
        "file.import": "Import",
        "file.export": "Export",
        "edit": "Úpravy",
        "edit.wipe": "Vymazat pole (nevratně)",
        "edit.wipeUndo": "Vymazat / vrátit pole",
        "edit.incrementNr": "Číslo ve výměně +1",
        "edit.note": "Poznámka k QSO",
        "edit.find": "Najít volačku v deníku",
        "edit.deleteLast": "Smazat poslední QSO",
        "view": "Zobrazení",
        "view.unmatchedMark": "Zobrazovat ? u neznámých volaček",
        "window.check": "Check",
        "tools": "Nástroje",
        "beacons.load": "Načíst soubor majáků…",
        "layout.save": "Uložit rozložení oken…",
        "layout.restore": "Obnovit rozložení oken…",
        "layout.gather": "Přesunout ztracená okna na hlavní obrazovku",
        "help": "Nápověda",
        "help.docs": "Dokumentace",
        "help.shortcuts": "Klávesové zkratky",
        "help.commands": "Textové příkazy",
        "help.report": "Nahlásit chybu…",
        "help.dataFolder": "Otevřít datovou složku",
        "view.qrz": "Hledat volačku na QRZ.com",
        "view.google": "Hledat volačku na Google",
        "tools.importCountryFile": "Importovat seznam zemí ze souboru…",
        "tools.removeCountryFile": "Odstranit importovaný seznam zemí",
        "tools.programLogging": "Logování běhu programu (diagnostika)",
        "tools.diagnosticsFolder": "Otevřít složku diagnostiky",
        "tools.checkVersion": "Zkontrolovat novou verzi programu…",
        "tools.checkVersionAtStart": "Kontrolovat novou verzi při spuštění",
        "tools.pdfManual": "Stáhnout nejnovější PDF manuál…",
        "help.pdfManual": "Stáhnout nejnovější PDF manuál…",
        "help.htmlManual": "Stáhnout nejnovější HTML manuál…",
        "help.contestRules": "Pravidla závodu",
        "help.contestCalendar": "Kalendář závodů (WA7BNM)",
        "help.errorLog": "Zobrazit chybový log",
        "help.checkUpdates": "Zkontrolovat aktualizace…",
        "settings.announcements": "Hlášení pro nevidomé (VoiceOver)",
        "settings.keys": "Klávesy…",
        "settings.autoSend": "Práh AutoSend (CW)…",
        "settings.grabFocus": "Převzít fokus od jiných aplikací při ladění rádia",
        "settings.snapWindows": "Přichytávat okna k okrajům",
        "settings.so2r": "SO2R",
        "so2r.voice1": "Hlasové zprávy rádia 1",
        "so2r.voice2": "Hlasové zprávy rádia 2",
        "so2r.voice1.both": "Oba kanály",
        "so2r.voice1.left": "Jen levý kanál",
        "so2r.voice1.right": "Jen pravý kanál",
        "so2r.voice2.both": "Oba kanály",
        "so2r.voice2.left": "Jen levý kanál",
        "so2r.voice2.right": "Jen pravý kanál",
        "so2r.dueling": "Dueling CQ",
        "so2r.duelingTime": "Pauza Dueling CQ (ms)…",
        "so2r.focusOther": "FocusOther — fokus na druhé rádio",
        "so2r.focusOtherAlways": "FocusOther: vždy přepnout",
        "so2r.ctrlFx": "Makro {CTRLFx}",
        "so2r.stereoMacros": "Makra stereo / OTRSP RX",
        "so2r.so2vRepeat": "SO2V: zápis do okna VFO B ukončí opakované CQ",
        "so2r.twoKeyboards": "Dvě klávesnice (každá ovládá jedno okno)",
        "so2r.keyboards": "Dvě klávesnice: přiřazení…",
        "so2r.swapTail": "Čas po vysílání při přepnutí rádia (ms)…",
        "so2r.swapLead": "Předstih při přepnutí rádia (ms)…",
        "so2r.winkeyer2": "Winkeyer: rádio 2 na druhém výstupu (KEY OUT 2)",
        "settings": "Nastavení",
        "settings.open": "Nastavení…",
        "settings.import": "Import QSO (ADIF/Cabrillo)…",
        "settings.export": "Export ADIF…",
        "settings.exportCabrillo": "Export Cabrillo…",
        "settings.downloadScp": "Stáhnout master.scp",
        "settings.exportEdi": "Export EDI (VKV)…",
        "settings.merge": "Sloučit deník…",
        "file.recoverJournal": "Obnovit QSO z transakčního souboru…",
        "settings.print": "Tisk deníku…",
        "settings.profiles": "Profily nastavení…",
        "settings.exportOther": "Export CSV, text a souhrn…",
        "settings.exportByBand": "Text podle pásma…",
        "settings.exportFormatted": "Text ve formátu závodu…",
        "contest": "Závod",
        "contest.new": "Nový závod…",
        "contest.open": "Otevřít závod…",
        "contest.setup": "Nastavení závodu…",
        "contest.rescore": "Přepočítat skóre",
        "contest.calendar": "Kalendář závodů…",
        "contest.postcontest": "Dodatečné zadání (papírový deník)",
        "contest.editor": "Editor definic…",
        "contest.record": "Nahrávat závod (zap / vyp)",
        "contest.updateDefinitions": "Aktualizovat definice z internetu",
        "contest.updateCallHistory": "Aktualizovat call history z deníku",
        "contest.none": "Žádný (volné logování)",
        "database": "Databáze",
        "database.new": "Nová databáze…",
        "database.open": "Otevřít databázi…",
        "window": "Okno",
        "window.log": "Přehled spojení",
        "window.catlog": "CAT log",
        "window.dxcluster": "DX Cluster",
        "window.bandmap": "Bandmapa",
        "window.hamqthlog": "HamQTH log",
        "window.skeds": "Skedy",
        "window.score": "Skóre",
        "window.movemults": "Přesun násobičů",
        "window.dupesheet": "Dupesheet",
        "window.dupesheet2": "Dupesheet VFO B",
        "window.waterfall": "Vodopád",
        "window.waterfall2": "Vodopád 2 (rádio 2)",
        "window.rotator": "Rotátor",
        "window.statistics": "Statistiky",
        "window.dxccmap": "Mapa DXCC a šedá linie",
        "window.qtc": "QTC (WAE)",
        "window.propagation": "Předpověď šíření",
        "window.bandnotes": "Poznámky k pásmům",
        "window.cwkeyboard": "CW z klávesnice",
        "window.cwreader": "CW Reader",
        "window.cwreader2": "CW Reader 2 (rádio 2)",
        "window.availmult2": "Dostupné multiplikátory 2 (rádio 2)",
        "window.simulator": "Simulátor pileupu",
        "window.wsjtxdecodes": "WSJT-X dekódy",
        "window.netstatus": "Stav sítě",
        "window.chat": "Chat",
        "window.partner": "Partner",
        "buffer": "Nezařazené",
        "tab.hardware": "Hardware",
        "tab.function-keys": "Function Keys",
        "tab.keys": "Klávesy",
        "tab.digital-modes": "Digital Modes",
        "tab.other": "Other",
        "tab.winkey": "CW klíč",
        "tab.mode-control": "Mode Control",
        "tab.antennas": "Antennas",
        "tab.score-reporting": "Score Reporting",
        "tab.broadcast": "Broadcast Data",
        "tab.wsjt": "WSJT/JTDX",
        "tab.audio": "Audio",
        "tab.station": "Stanice",
        "tab.contest": "Závod",
        "tab.cluster": "Cluster",
        "tab.dxcluster": "DX Cluster",
        "tab.online_logs": "Online callbooks",
        "tab.bandplan": "Bandplán",
        "tab.digifreq": "Digi frekvence",
        "tab.map": "Mapa",
        "tab.plugins": "Pluginy",
    ]

    /// Default label for the given `id`, or `nil` when the definition does not know it.
    public static func labelFor(_ id: String) -> String? {
        labels[id]
    }

    private static func leaf(_ id: String) -> MenuNode {
        MenuNode(id: id, label: nil, state: .enable, children: [])
    }

    private static func node(_ id: String, _ children: [MenuNode]) -> MenuNode {
        MenuNode(id: id, label: nil, state: .enable, children: children)
    }

    /// Default menu tree.
    public static func tree() -> MenuConfig {
        let settingsOpen = node("settings.open", [
            leaf("tab.hardware"), leaf("tab.function-keys"), leaf("tab.keys"), leaf("tab.digital-modes"),
            leaf("tab.other"), leaf("tab.winkey"), leaf("tab.mode-control"),
            leaf("tab.antennas"), leaf("tab.score-reporting"), leaf("tab.broadcast"),
            leaf("tab.wsjt"), leaf("tab.audio"), leaf("tab.station"),
            leaf("tab.contest"), leaf("tab.cluster"), leaf("tab.dxcluster"), leaf("tab.online_logs"),
            leaf("tab.bandplan"), leaf("tab.digifreq"), leaf("tab.map"), leaf("tab.plugins"),
        ])
        let file = node("file", [
            leaf("contest.new"), leaf("contest.open"), leaf("contest.setup"), leaf("file.openRecent"), leaf("sep.file.1"),
            leaf("database.new"), leaf("database.open"), leaf("file.copyContest"), leaf("sep.file.2"),
            node("file.import", [
                leaf("settings.import"), leaf("settings.merge"), leaf("callhistory.import"), leaf("file.recoverJournal"),
            ]),
            node("file.export", [
                leaf("settings.export"), leaf("settings.exportAdifRange"), leaf("settings.exportCabrillo"),
                leaf("settings.exportEdi"), leaf("settings.exportOther"), leaf("settings.exportByBand"),
                leaf("settings.exportFormatted"),
                leaf("callhistory.exportN1mm"),
                leaf("callhistory.exportCsv"), leaf("fkeys.export"),
            ]),
            leaf("sep.file.3"), leaf("file.post3830"), leaf("settings.print"),
        ])
        let edit = node("edit", [
            leaf("edit.wipe"), leaf("edit.wipeUndo"), leaf("edit.incrementNr"), leaf("edit.note"),
            leaf("edit.find"), leaf("edit.deleteLast"),
        ])
        let view = node("view", [leaf("view.unmatchedMark"), leaf("view.qrz"), leaf("view.google")])
        let contest = node("contest", [
            leaf("contest.calendar"), leaf("contest.postcontest"), leaf("contest.record"), leaf("contest.none"),
        ])
        let tools = node("tools", [
            leaf("contest.rescore"), leaf("contest.rescoreHours"), leaf("database.refillDxcc"), leaf("tools.addCallToCountry"),
            leaf("tools.tuneBeacon"), leaf("sep.tools.1"),
            leaf("settings.downloadScp"), leaf("contest.updateDefinitions"), leaf("database.updateClubLogDxcc"),
            leaf("tools.importCountryFile"), leaf("tools.removeCountryFile"),
            leaf("contest.updateCallHistory"), leaf("callhistory.clear"), leaf("beacons.load"),
            leaf("layout.save"), leaf("layout.restore"), leaf("sep.tools.2"),
            leaf("contest.editor"), leaf("sep.tools.3"), leaf("tools.programLogging"), leaf("tools.diagnosticsFolder"),
            leaf("tools.checkVersion"), leaf("tools.checkVersionAtStart"), leaf("tools.pdfManual"),
        ])
        let settings = node("settings", [
            settingsOpen, leaf("settings.keys"), leaf("settings.profiles"), leaf("sep.settings.1"),
            leaf("settings.callHistoryLookup"), leaf("settings.exchangeAbbreviations"), leaf("settings.announcements"),
            leaf("settings.autoSend"), leaf("settings.grabFocus"), leaf("settings.snapWindows"),
            node("settings.so2r", [
                leaf("so2r.dueling"), leaf("so2r.duelingTime"), leaf("so2r.focusOther"), leaf("so2r.focusOtherAlways"),
                leaf("so2r.ctrlFx"), leaf("so2r.stereoMacros"), leaf("so2r.swapTail"), leaf("so2r.swapLead"),
                leaf("so2r.winkeyer2"), leaf("so2r.so2vRepeat"), leaf("so2r.twoKeyboards"), leaf("so2r.keyboards"),
                node("so2r.voice1", [leaf("so2r.voice1.both"), leaf("so2r.voice1.left"), leaf("so2r.voice1.right")]),
                node("so2r.voice2", [leaf("so2r.voice2.both"), leaf("so2r.voice2.left"), leaf("so2r.voice2.right")]),
            ]),
        ])
        let help = node("help", [
            leaf("help.docs"), leaf("help.shortcuts"), leaf("help.commands"), leaf("help.contestRules"),
            leaf("help.contestCalendar"), leaf("sep.help.1"), leaf("help.report"), leaf("help.errorLog"),
            leaf("help.dataFolder"), leaf("help.checkUpdates"), leaf("help.pdfManual"),
            leaf("help.htmlManual"),
        ])
        let window = node("window", [
            leaf("window.log"),
            leaf("window.catlog"), leaf("window.dxcluster"), leaf("window.bandmap"), leaf("window.check"),
            leaf("window.hamqthlog"), leaf("window.skeds"), leaf("window.score"), leaf("window.movemults"),
            leaf("window.dupesheet"), leaf("window.dupesheet2"), leaf("window.waterfall"), leaf("window.waterfall2"),
            leaf("window.rotator"),
            leaf("window.statistics"), leaf("window.dxccmap"), leaf("window.qtc"), leaf("window.propagation"),
            leaf("window.bandnotes"), leaf("window.cwkeyboard"), leaf("window.cwreader"), leaf("window.cwreader2"),
            leaf("window.simulator"), leaf("window.wsjtxdecodes"), leaf("window.netstatus"),
            leaf("window.chat"), leaf("window.partner"), leaf("layout.gather"),
        ])
        let buffer = MenuNode(id: "buffer", label: nil, state: .hidden, children: [])

        var cfg = MenuConfig()
        cfg.menu = [file, edit, view, contest, tools, settings, window, help, buffer]
        return cfg
    }
}
