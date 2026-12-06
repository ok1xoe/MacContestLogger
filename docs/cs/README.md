# Uživatelská příručka MacContestLogger

Stránky níže sledují pořadí aplikace: první kroky, okna, provoz, síť, data.
Názvy oken a položky menu jsou uvedené tak, jak se zobrazují v uživatelském rozhraní aplikace.
Anglická verze příručky je v [../README.md](../README.md).

Celá příručka je k dispozici také jako jedno PDF (obsah, záložky, čísla stran) a jako jeden samostatný HTML
soubor (všechny obrázky uvnitř; otevřete ho v prohlížeči, případně upravte a vytiskněte nebo exportujte do PDF): každé vydání
má přiložené `MacContestLogger-manual.pdf` a `MacContestLogger-manual.html` a **Nápověda → Stáhnout nejnovější
PDF manuál…** nebo **Stáhnout nejnovější HTML manuál…** v aplikaci stáhne ten nejnovější.

Snímky obrazovky ukazují české uživatelské rozhraní aplikace, takže odpovídají této české verzi příručky. Pořízené byly
v dřívější javové verzi aplikace; současná nativní verze pro macOS vypadá trochu jinak, ale ovládací prvky a jejich význam jsou stejné.

## Začínáme

- [Začínáme](zaciname.md)
- [Nastavení (Configurer)](settings.md)
- [Rádio se nepřipojí](radio-troubleshooting.md)
- [Zadávací okno](entry-window.md)
- [Klávesové zkratky zadávacího okna](keyboard-shortcuts.md)
- [Textové příkazy v poli volačky](text-commands.md)
- [ESM – Enter Sends Message](esm.md)
- [Run / S&P](run-sp.md)
- [Zásobník volaček (call stacking)](call-stacking.md)

## Okna

- [Okno deníku (Přehled spojení)](log-window.md)
- [Okno skóre](score-window.md)
- [Okna násobičů](multipliers-window.md)
- [Mapa](map.md)
- [Statistiky](statistics.md)
- [Vodopád a audio přijímače](waterfall.md)
- [Zobrazení spektra a zdroje spektra](spectrum.md)
- [Předpověď šíření](propagation.md)
- [Skedy](skeds.md)

## Provoz

- [CW klíč](cw-keyer.md)
- [Hlasový klíč (DVK) pro SSB](voice-keyer.md)
- [Digitální módy](digital-modes.md)
- [WSJT-X a JTDX](wsjtx.md)
- [SO2V — dvě zadávací okna na jednom rigu](so2v.md)
- [Antény a band decoder](antennas.md)
- [Kontrola volacích značek](call-check.md)
- [Call history](call-history.md)
- [QTC (WAE DX Contest)](qtc.md)
- [TOUR, QSO party (rover, county line, bonusové stanice) a spoty](qso-party.md)
- [Online scoreboard](scoreboard.md)

## Síť a více operátorů

- [DX cluster](dx-cluster.md)
- [Okno Dostupné multiplikátory](available-window.md)
- [Multi-op a síť](multi-op.md)
- [Síťový deník pro více operátorů: průvodce](network-logbook-guide.md)
- [Propojení WSJT-X ⇄ RUMlogNG ⇄ MacContestLogger přes UDP](interop-udp-setup.md)

## Data a rozšíření

- [Import a export](import-export.md)
- [Data DXCC a Club Log](dxcc-data.md)
- [Kalendář závodů](contest-calendar.md)
- [Editor definic závodů](definition-editor.md)
- [Kontrolní seznamy závodů](contest-lists.md)
- [Skripty a pluginy](scripting.md)
- [Okna pluginů](plugin-windows.md)

## Nástroje

- [mcl-scorecheck: ověření skóre proti deklarovaným výsledkům](scorecheck.md)

## Návrh

- [Server závodů: návrh](contest-server.md)

## Referenční soubory

- [cluster-mosquitto.conf](../cluster-mosquitto.conf) a [cluster-aclfile](../cluster-aclfile): ukázková konfigurace brokeru Mosquitto pro síťový deník
