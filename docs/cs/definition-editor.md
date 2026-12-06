# Editor definic závodů

![Editor definic — YAML závodu, kontrola a náhled](../img/definition-editor.png)

Obdoba N1MM+ **UDC Editor**
([The UDC Editor](https://n1mmwp.hamdocs.com/appendices/udc-editor/#The_UDC_Editor)).
Závody jsou deklarativní YAML v datové složce závodů („Nastavení → Závod →
Nastavení dat závodů…“); editor
je upravuje přímo v aplikaci.

Otevření: **„Nástroje → Editor definic…“**

## Okno

| Část | Co dělá |
|---|---|
| **Závody** (vlevo) | definice z `<data>/contests/*.yaml`; klik otevře soubor |
| **„Nový ze šablony…“** | zeptá se na id (= název souboru, malá písmena, číslice, `-`, `_`) a vloží platnou šablonu: RST + pořadové číslo, 1 bod za QSO, násobiče DXCC po pásmech |
| **„Duplikovat…“** | kopie otevřené definice pod novým id — nejrychlejší cesta k variantě existujícího závodu |
| **text** (uprostřed) | definice YAML, neproporcionální písmo |
| **Kontrola** (vpravo) | živě během psaní: syntaxe YAML (s řádkem a sloupcem), neznámé klíče, validátor definic, **odkazy na neexistující sady násobičů**, nesoulad `id` s názvem souboru. ✖ chyba, ⚠ varování |
| **Náhled** | název, pásma, módy, délka, pole výměny, násobiče, vzorec skóre, dupe, název pro Cabrillo |
| **„Uložit“** | atomicky zapíše soubor (nejdřív do dočasného, pak přesun) |
| **„Uložit a přenačíst závody“** | navíc znovu načte definice, aby šel závod hned vybrat v okně Nový závod |
| **„Zahodit změny“** | vrátí text do uloženého stavu |

Editor může otevřít i kalendář závodů: u závodu bez definice **Otevřít definici závodu** založí novou definici z obecné
definice, které pravidla odpovídají (viz [Kalendář závodů](contest-calendar.md)). Po uložení se definice přenačtou a
kalendář se to dozví, takže se závod z definice dá vytvořit. U závodu, který definici už má, ji editor otevře tlačítko
**Zobrazit / upravit definici**.

Definici s chybami lze uložit (rozpracovaná práce), ale aplikace
ji při načítání přeskočí — v seznamu závodů se neobjeví, dokud chyby
neopravíte. Na jiný soubor lze přepnout jen bez neuložených změn; jinak patička uvede neuloženou definici (počítá se i nová
definice založená z kalendáře, protože ještě není uložená) a že ji můžete uložit tlačítkem **Uložit** nebo změny zahodit
tlačítkem **Zahodit změny**.

## Jazyk definic ve zkratce

```yaml
schemaVersion: 1
id: my-contest                 # = název souboru
metadata: { name: "Můj závod", organizer: "", officialUrl: "" }
period: { durationHours: 24 }  # bez period = bez konce; 90 min: durationHours: 2, durationMinutes: 90; sezení: sessions: { start: "1200", minutes: 30 }
bands: [80m, 40m, 20m]
modes: [CW, SSB]
exchange:
  sent:     [ { id: rst, type: RST, source: AUTO_RST }, { id: nr, type: SERIAL, source: AUTO_SERIAL } ]
  received: [ { id: rst, type: RST, required: true },   { id: nr, type: SERIAL, required: true } ]
scoring:
  qsoPoints: { mode: FIRST_MATCH, default: 1 }   # pravidla `rules:` s podmínkami when
  total: "qsoPoints * multTotal"
multipliers:
  - { id: countries, set: dxcc_entities, from: callsign, scope: PER_BAND }
dupe: { scope: PER_BAND_MODE, dupeWorthZero: true }
cabrillo: { contestName: MY-CONTEST, sentOrder: [rst, nr], receivedOrder: [rst, nr] }
ui: { entryOrder: [call, rst, nr], logColumns: [time, call, band, mode, rst, nr] }
```

- **type** pole: `RST RS SERIAL INTEGER TEXT LOCATOR CQ_ZONE ITU_ZONE DXCC PREFIX HQ
  NATIONAL STATE PROVINCE DISTRICT IOTA QTC`.
- **source** odesílaného pole: `MANUAL AUTO_RST AUTO_SERIAL FROM_STATION DERIVED ROVER_QTH`.
- **scope** násobičů a dupe: `PER_BAND PER_BAND_MODE PER_MODE ONCE`.
  `dupe: { scope: PER_BAND_MODE, byModeGroup: true }` počítá skupinu módů místo módu (`CW`, `PHONE` = SSB, AM, FM, `DIGI` = RTTY, PSK, FT8 a ostatní datové módy; RTTY a PSK jsou jedna skupina). `noConsecutiveModeGroup: true` v `dupe` navíc označí spojení za dupe, když předchozí zapsané spojení bylo se stejnou stanicí na stejném pásmu v jiné skupině módů (CQ-WE: stejnou stanici nelze volat po sobě na jednom pásmu v různých kategoriích); spojení s neznámým módem se netýká.
- **set** násobiče = id sady v `<data>/multipliers/` (seznam je
  dole v pravém panelu).

### Další pravidla (obdoby N1MM UDC)

| Klíč | Co dělá | N1MM UDC |
|---|---|---|
| `when: { workedMaritimeMobile: true }` | podmínka, která platí, když značka protistanice končí na `/MM` (např. námořní mobilní stanice nemá násobič země: `when: { not: { workedMaritimeMobile: true } }` u násobiče) | — |
| `when: { receivedEqualsSent: { field: district, sent: out } }` | podmínka, která platí, když se přijaté pole shoduje s mou odeslanou hodnotou pole `out` (z odeslané výměny spojení). Vlastní okres pak není násobič: `when: { not: { receivedEqualsSent: … } }` u násobiče | — |
| `when: { modeGroup: CW }` (`PHONE`, `DIGI`) | podmínka, která platí, když je mód spojení ve skupině. S `byModeGroup: true` v `dupe` a jedním násobičem na skupinu (`scope: ONCE`, `when: { modeGroup: … }`) spolu se `scoring.parts` počítá každou skupinu zvlášť (CQ-WE) | — |
| `when: { callMatches: "RI1AN.*" }`, `when: { ownCallMatches: ".*/P" }` | podmínka, která platí, když značka protistanice / moje značka celá odpovídá regulárnímu výrazu (velkými písmeny) | — |
| `when: { sentMatches: { field: exch, regex: "DX" } }` | podmínka, která platí, když moje odeslaná hodnota pole celá odpovídá regulárnímu výrazu (např. jiné body pro stanici, která posílá `DX`) | — |
| `when: { ownCategoryMatches: { field: POWER, regex: "QRP\|LOW" } }` | podmínka, která platí, když moje kategorie v nastavení závodu (`POWER`, `OVERLAY`, `STATION`…, klíče Cabrilla `CATEGORY-`) celá odpovídá regulárnímu výrazu | — |
| `when: { prefixAreaMatches: "SM\\.0" }`, `ownPrefixAreaMatches` | podmínka na prefixovou oblast protistanice / moji: hlavní prefix DXCC, `.` a číslice oblasti (`SM.0`, `EA.7`, `OH0.0`) | — |
| `when: { sameAsOwnPrefixArea: true }` | podmínka, která platí, když je protistanice v mé vlastní prefixové oblasti (stejný hlavní prefix DXCC a číslice oblasti jako moje značka). Vlastní volací okres pak není násobič: `when: { not: { sameAsOwnPrefixArea: true } }` u násobiče (CNCW) | — |
| `when: { distanceMatches: { field: grid, expr: "km > 500 && km <= 2500" } }`; `perKm: { field: grid, factor: 1, formula: "1 + floor(km / 500)" }` | podmínka na vzdálenost k lokátoru protistanice a body jako vzorec vzdálenosti (`km`; vzorec zná `log10(x)`, desítkový logaritmus: `10 * log10(km)` jsou body UA1DZ). `perKm: { workedLocator: KO59, … }` měří vzdálenost k tomuto pevnému lokátoru místo přijatého pole (UA1DZ počítá každou stanici ze Sankt-Petěrburgu a Leningradské oblasti v `KO59`; její výměna je kód RDA, ne lokátor). Vyžaduje `requires: { engine: 2 }` | — |
| `when: { timeBetween: "2200-0559" }` | podmínka, která platí pro QSO v tomto okně UTC (obě minuty včetně, může přecházet přes půlnoc) | `PointsMultAtTimeGMT` |
| `when: { inPeriods: ["SAT 1600-SUN 0359", "SUN 1300-SUN 2159"] }` | podmínka, která platí pro QSO uvnitř některého z těchto provozních období v UTC (den v týdnu a `HHMM` na obou koncích, obě minuty včetně, období končící v 04:00 se tedy píše `0359`; období může přecházet přes konec týdne). Pro závod s přestávkou mezi dvěma obdobími (QSO party, Makrothen RTTY, RSGB Low Power): dát do `workable` (`workable: { inPeriods: [ … ] }`, nebo do `allOf` spolu s pravidlem stanice), takže QSO z přestávky se zapíše, ale nedostane body, násobiče ani bonusy, stejně jako nepracovatelná stanice. Kalendář už nese jeden interval na období; `period` dál určuje rozpětí od prvního začátku po poslední konec pro dialog Nový závod. Vyžaduje `requires: { engine: 2 }` | — |
| `value: { pointsTable: { own: zone, field: zone, columns: "1 2 3", rows: { "1": "11 12 13", "2": "12 11 12", "3": "13 12 11" } } }` | body za spojení z tabulky: řádek je moje vlastní hodnota odesílaného pole `own` (moje zóna), sloupec hodnota přijatého pole `field` u protistanice; `columns` vypisuje hodnoty protistanice, každý řádek má jedno celé číslo na sloupec (oddělená mezerami), hodnota, která v tabulce není, dává 0 bodů. Sloupce se nesmí opakovat a každý řádek musí být stejně dlouhý jako `columns`, editor to kontroluje. Vyžaduje `requires: { engine: 2 }` | Mistrovství Ruska (RUCH), Asiatic Russia Championship, Alessandro Volta RTTY DX Contest |
| `qsoPoints.factors: [ { when: …, factor: 2 } ]` | body QSO se násobí faktorem každé položky, jejíž podmínka platí (čas, pásmo, mód, kontinent, země…) | `PointsMultAtTime…`, `PointsMultByBand/Mode/Continent/Country` |
| `scoring.powerFactor: { HIGH: 1, LOW: 2, QRP: 4 }` | výsledné skóre se násobí faktorem výkonové kategorie zvolené v nastavení závodu (jako klíče fungují i `HP`/`LP`); neuvedená kategorie = ×1 | `PowerMult` |
| `when: { not: { ownDxcc: true } }` u násobiče | násobič se počítá jen u QSO splňujících podmínku — např. ne pro vlastní zemi, jen pro některé země (`dxccIn`) nebo kontinenty | `DoNotCountMeAsMult`, `CountMultOnlyFor`, `DoNotCountMultOnlyFor` |
| `countsAs: <id>` a `value: DX` u násobiče | výjimka násobiče: druhá vazba s vlastním `when`, sadou a zdrojem (nebo pevnou hodnotou `value`), která se počítá do násobiče `<id>` — např. státy USA a jednou `DX` za všechny ostatní stanice | — |
| `includeOwn: out` u násobiče | moje vlastní hodnota odesílaného pole `out` (můj okres, můj lokátorový čtverec… z odeslané výměny spojení) se vždy počítá jako násobič: vloží ji první QSO v každém rozsahu násobiče (jednou / na pásmo / na druh provozu), počítá se do skóre i do počtu násobičů a QSO s touto hodnotou není nový násobič. Prázdná hodnota nebo hodnota, kterou sada nepřijme (okres mimo uzavřený seznam OK/OM), nepřidá nic. Používá ji SSB liga (vlastní okres) a VKV Provozní aktiv (vlastní čtverec na každém pásmu) | — |
| `key: "left(value, 4)"` u násobiče | hodnota násobiče se spočítá výrazem nad zdrojem (`value` = pole, nebo značka u `from: callsign`; `call` = značka protistanice; `dxcc`, `continent` a `prefixArea` protistanice). Textové funkce: `left(x, n)`, `right(x, n)`, `skip(x, n)`, `pad(x, n)` (nuly zleva), `upper(x)`, `lastLetter(x)`, `digits(x)`, `concat(a, b)`, `callArea(x)` (první číslice za prefixem) | — |
| `normalize: "pad(value, 3)"` u přijatého pole | zadaná hodnota se před kontrolou a bodováním přepíše výrazem (`value`, `call`); `pad` doplňuje jen čísla, `alias(value, 'NF=NL;LB=NL')` nahradí celé hodnoty podle tabulky | — |
| `dupe: { none: true }` | žádná kontrola dupe, stanici lze pracovat libovolněkrát | `DupeType 4` |
| `dupe: { reworkMinutes: 30 }` | stejnou stanici (v rámci `scope`) lze znovu pracovat 30 minut po posledním započítaném QSO | `DupeQSOMinutesAgo` |
| `dupe: { byField: qth }` | přijaté pole je součástí dupe: mobilní stanice nebo rover v jiném okrese / čtverci je nová stanice | `DupeSqlString` |
| `period.sessions: { start: "1200", minutes: 60, resetMultipliers: true }` | v každém sezení se násobiče počítají znovu | `ResetMultsEverySession` |
| `period.sessions: { …, resetDupes: false }` | stanice spojená v dřívějším sezení zůstává opakovaným spojením (výchozí je, že se v každém sezení pracuje znovu); se `start: "0000", minutes: 2400` jsou sezení dny UTC (délka se čte jako hhmm, 24 hodin je tedy `2400`; `1440` by bylo 14 hodin 40 minut) | — |
| `period.sessions: { …, minutesByMode: { RTTY: 15 } }` | sezení některých módů mají vlastní délku (počítaná od stejného `start`; ostatní módy mají `minutes`): klíčem je mód (`RTTY`) nebo skupina módů (`CW`, `PHONE`, `DIGI`), mód má přednost; délka je 5 až 999 minut. Kontrola dupů se řídí módem každého QSO (i `resetMultipliers`, jehož čísla sezení jsou pak podle délky módu, proto ho používejte s násobiči podle módu). Příkaz `TOUR` operátora nastaví jednu délku pro všechny módy. Používají ho Kalakukko a Viitosten syysottelu (hodinová období pro SSB a CW, kratší pro RTTY). Období podle hodin s přestávkou mezi nimi vlastní klíč nepotřebují: stačí sezení, které každé období pokryje jednou, `inPeriods` ve `workable` a `resetMultipliers` (NRRL Telefonitest, NRRL Vintertest, Russian Cup). Vyžaduje `requires: { engine: 2 }` | — |
| `exchange: { stages: [ { stage: 2, sent: [ … ] } ] }` | jiná odesílaná výměna od pozdější fáze. Fáze je sezení z `period.sessions` počítané od začátku závodu (fáze 1 = první sezení, proto je `period.sessions` povinné): od fáze `stage` do další položky stanice posílá pole z `sent` té položky místo `exchange.sent`, které zůstává fází 1. Položka musí mít stejně polí jako `exchange.sent` (uložená odeslaná výměna se čte podle pořadí a `cabrillo.sentOrder` uvádí id z `exchange.sent`); přijatá pole jsou pro všechny fáze stejná. Nastavení závodu se ptá na pole všech fází najednou (pole `FROM_STATION` s různými id) a od začátku další fáze se podle ní samy řídí záhlaví zadávacího okna, CW výměna (`{EXCH}`) i odeslaná výměna uložená u každého spojení; čas před začátkem počítá jako fáze 1, čas po konci jako poslední fáze. Používá ji SNP Anniversary Contest (PSČ + iniciály, potom okres + rok narození) | — |
| `numbering: { perBand: true }` | pořadové číslo běží na každém pásmu zvlášť; s `multiOpOnly: true` jen v kategorii s více vysílači (`MULTI-OP` s `UNLIMITED` / `DISTRIBUTED`) | `QsoNumbersByBand 1` / `2` |
| `numbering: { perMode: true }` | pořadové číslo běží na každém módu zvlášť (CW a SSB začínají každý prvním číslem); lze kombinovat s `perBand: true`, pak je řadou každá dvojice pásmo a mód. Používá IPARC Contest | — |
| `workable: { continentIs: EU }` | koho lze pracovat (libovolná podmínka); QSO mimo se zapíše s varováním a nemá body ani násobiče | `IsWorkable` |
| přijaté pole `prefill: [ { when: { entityIn: [223] }, value: "400" }, { value: "100" } ]` | mezerník při opuštění pole volačky vloží do pole, dokud je prázdné, hodnotu prvního pravidla, jehož podmínka platí pro pracovanou stanici (pravidlo bez `when` platí vždy); napsaná hodnota se nikdy nenahradí. Definice ARRL DX (W/VE a DX) to používají pro výchozí výkon DX stanice (100 W; 200 W UA/UA2/UA9/UK/UN/UR; 400 W G/GM/GI/GD/GW; 500 W I/IS) | výchozí výkon ARRL DX |
| odesílané pole `source: DERIVED` s `derive: lastCall2L` / `lastCallSuffix` | pošlou se poslední dvě písmena / sufix volačky předchozího QSO (cokoli za `/` se ignoruje) | `Last2L`, `LastCallSuff` |
| odesílané pole `source: DERIVED` s `lastReceived: prev` | pošle se hodnota, kterou mělo předchozí QSO deníku v přijatém poli `prev` (přijatá výměna toho QSO se čte podle pořadí, proto musí mít hodnotu každé přijaté pole); v prvním QSO a když se předchozí nedá přečíst, pošle se hodnota z nastavení závodu pro id tohoto odesílaného pole, a nastavení se na ni proto ptá. Vyžaduje `requires: { engine: 2 }`. Používá ho NRRL Fylkestest (kód kraje přijatý v předchozím spojení) | — |
| `exchange: { freeForm: true, … }` | zadávací okno má jedno pole výměny místo pole pro každou položku; slova se k polím přiřadí podle tvaru v libovolném pořadí (viz níže) | výměna Sweepstakes |
| `inState: { sections: [EB, LAX, SCV] }` + podmínka `inState: true` | domácí stanice QSO party: moje sekce ARRL (údaje stanice) je v seznamu; nový deník řekne, zda se počítáte jako domácí, nebo vnější stanice | in-state / out-of-state u QSO party |
| podmínka `fieldMatches: { field: qth, regex: "^[A-Z]{4}$" }` | přijaté pole odpovídá regulárnímu výrazu (např. kód okresu, ne státu); např. UK DX BPSK63 nepočítá násobič za číslo DXDA `0000` mobilních stanic: `when: { not: { fieldMatches: { field: exch, regex: "^0+$" } } }` u násobiče | `IsWorkable`, testy sekcí |
| hodnota sady `FIXED` s `attributes: { countsAs: CA }` | jiný zápis téhož násobiče, ne samostatná hodnota (kalifornský okres se počítá jako CA) | násobiče států u QSO party |
| sada `FIXED` s `closed: true` | seznam sady je úplný: hodnota mimo něj (překlep jako okres `QQQ`) se dál označí jako neznámá, ale nepočítá se jako násobič; bez klíče se neznámá hodnota označí a počítá. Uzavřené jsou okresy OK/OM a sady s úplným oficiálním seznamem (sekce ARRL/RAC, seznamy okresů a států QSO party, státy USA a provincie Kanady, národní seznamy EA, HA, HB, JA, LZ, PA, REF, SP, UR, UKEI, XE, YO a YU); seznamy spravované pořadatelem (RDA, KDA, polské powiaty, NRAU-Baltic, PA-Beker, Portugal Day, 9A) a sady společností IARU HQ a italských provincií zůstávají otevřené. Starší verze klíč ignorují a neznámou hodnotu započítají | — |
| `scoring.parts: [ { id: in, label: "Indiana", when: …, multipliers: [inCounties], total: "qsoPoints * multTotal", powerFactor: { QRP: 3 } } ]` | více závodů hodnocených z jednoho deníku: každá část bere body a QSO odpovídající jejímu `when`, součet vlastních vazeb násobičů (`multTotal`; k dispozici je i každé `mult.<id>`) a vlastní vzorec (výchozí `qsoPoints * multTotal`) a výkonový faktor; skóre je součet částí a okno Skóre je vypisuje. Verze bez tohoto klíče ho ignorují a použijí `scoring.total`, takže `total` ponechte jako rozumnou zálohu. Porovnání ve vzorci je 1 nebo 0, bonus za část s dostatkem spojení tedy zní `"qsoPoints * multTotal + 100 * (qsoCount >= 5)"` (`qsoCount` počítá všechna spojení části včetně dupe) | spojené QSO party ve stejném víkendu (`IN7QPNE`), CQ-WE |
| `scoring: { perBandScore: true, total: "qsoPoints * multTotal" }` | skóre po pásmech: `total` se vyhodnotí pro každé pásmo z jeho vlastních `qsoPoints`, `qsoCount` a násobičů (`multTotal`, každé `mult.<id>`) a skóre je součet přes pásma (okno Skóre vypíše pásma jako části). V pásmu se počítají jen násobiče s pásmem v rozsahu (`PER_BAND`, `PER_BAND_MODE`); `bonusPoints` a `qtcPoints` jsou ve vzorci pásma 0 a do součtu se přičtou jednou. S `scoring.parts` se ignoruje. Verze bez klíče násobí součet bodů všech pásem součtem všech násobičů, proto definice potřebuje `requires: { engine: 2 }` | Balkan HF, AGCW QRP/QRP Party, IPARC, VKV Provozní aktiv |
| `scoring.total: "qsoPoints + sessionsWorked * sent.staz"` | dvě další proměnné ve vzorci součtu (i u částí a pásem): `sessionsWorked` je počet sezení z `period.sessions` s alespoň jedním spojením (včetně dupů; bez `sessions` 0) a `sent.<id>` je vlastní odesílaná hodnota pole (z posledního spojení; text se čte jako číslo, prázdný 0), takže lze vlastní hodnotu přičíst jednou za každou odpracovanou periodu. Verze bez nich obě čtou jako 0, proto definice potřebuje `requires: { engine: 2 }` a je jen v `index-v2.txt` | ES Kasivoti (vlastní senioritu + bonus za každou periodu) |
| `adif: { SAT_NAME: sat, PROP_MODE: "=SAT" }` | další pole ADIF exportu: hodnota přijatého pole nebo pevný `=text` | pole ADIF DXSATELLIT |
| `export: { text: "{date:10} {time:4} {call:13} {nr:-4}" }` | rozvržení Soubor → Export → Text ve formátu závodu (viz [import-export.md](import-export.md)) | `CabrilloString`, obecný výstup |
| `callHistory: cwops_members.yml` | seznam členů klubu (seznam `MEMBERS` v `multipliers/`) přimíchaný do call history, dokud je závod otevřený (viz [call-history.md](call-history.md#seznam-členů-závodu)); starší verze klíč ignorují | call history z Associated Files |
| přijaté pole `split: true` | hodnota `A/B/C` (stanice na hranici okresů) zapíše jedno QSO za každou část; kratší část převezme úvodní znaky první části (`ORDES/JEF` = `ORDES` + `ORJEF`) | county line 7QP |
| `period: { startWeekday: SAT, startTime: "1200" }` | dialog Nový závod navrhne jako začátek nejbližší takové datum (ledaže závod od uloženého začátku ještě běží) | `StartOfContest` |
| `period: { durationHours: 2, durationMinutes: 90 }` | závod, který netrvá celé hodiny (0600-0730 UTC): `durationMinutes` je přesná délka a má přednost před `durationHours` pro konec v dialogu Nový závod, pro to, zda závod od uloženého začátku ještě běží, pro hodiny editoru cílů (započatá hodina se počítá) a pro souhrn v editoru. Verze bez tohoto klíče ho přeskočí a použijí `durationHours`, proto zveřejněná definice uvádí obojí, hodiny zaokrouhlené nahoru (kontrola upozorní, když nesouhlasí). Délka nerozhoduje o tom, zda spojení boduje — k tomu slouží `workable: { timeBetween: "1730-1759" }` | `StartOfContest` / `EndOfContest` |

**Volná výměna** (`freeForm: true`, ARRL Sweepstakes): napište výměnu do jednoho pole tak, jak ji slyšíte, např.
`123 A 72 OH`, `A 123 OH 72` nebo `123A 72OH`. Každé slovo jde do prvního pole, do kterého se hodí a které je ještě prázdné: napřed
pole s vlastním tvarem (číslo, report, zóna, lokátor nebo `validation`), volná textová pole nakonec;
slovo mísící číslice a písmena se rozdělí (`123A` = `123` + `A`). Znovu napsané slovo opraví dřívější hodnotu
(`123 A 72 OH 73` → check 73) a volačka v poli (`K1ABC`) se zapíše místo volačky z pole volačky.
Výklad se ukazuje nad polem (`nr 123 · prec A · ck 72 · sec OH`, `?` = slovo, které se nehodí nikam). Pořadové
číslo uvádějte před check, když jsou obě čísla.

Přijaté nebo odesílané pole typu `IOTA` se do Cabrilla zapisuje s pomlčkou (`EU123` → `EU-123`).

Body převzaté z hodnoty výměny (`Exchange, *`) jsou `value: { expr: "nr" }`; body za vyplněné pole
(`IsMisc`) jsou pravidlo s `when: { fieldPresent: misc }`.

Úplné příklady jsou ve vestavěných definicích (`contest-data/contests/` — CQ WW,
WPX, IARU, OK-OM DX...); nejlepší je jednu **duplikovat** a upravit.

## Vestavěné definice

Zveřejněná složka `contest-data/` obsahuje 607 definic, každou pod jejím názvem (`metadata.description` každého souboru říká,
co je oproti oficiálním pravidlům zjednodušeno; `dx`, `dx-serial`, `dxpedition`, `dx-satellite`, `vhf-dx` a `vhf-serial` jsou obecné deníky N1MM DX, DXSERIAL, DXPEDITION, DXSATELLIT, VHFDX a VHFSERIAL): 10-10 International QSO Party (all modes), 10-10 International QSO Party — Phone, 10-10 International Sprint (10 October), 13 Colonies Special Event, 4 States QRP Group Second Sunday Sprint, 7QP + Indiana + New England + Delaware QSO Parties (combined, IN7QPNE), 7th Call Area QSO Party (7QP), 9A Activity Contest, 9A DX Contest (Croatian DX Contest), 9KCC 15 m Contest, A1CLUB Weekly Contest, Aegean RTTY Contest, Africa All Mode International DX Contest, AGB Party Contest, AGCW Handtastenparty, AGCW Happy New Year Contest, AGCW QRP Contest, AGCW QRP/QRP Party, AGCW VHF/UHF-Contest, AGCW YL-CW Party, AGCW-NTC Friendship QSO Party, Alabama QSO Party (AQP), Alessandro Volta RTTY DX Contest, All Asian DX Contest — CW, All Asian DX Contest — Phone, All Austrian 160 m Contest, All Austrian Exercise AOEE 80/40 m (Not- und Katastrophenfunk Übung), All JA Contest, AM Rally, AM-Testen, Antique Wireless Association CW Activity Day, ANZAC Day Contest, ARAM Six Meters Contest, Araucária VHF Contest, Argentina National 7 MHz Contest, ARI 40/80, ARI International DX Contest, ARI Sections Contest, Arizona QSO Party (AZQP), Arkansas QSO Party (ARQP), Arktika Cup, Arktika Cup Digital, ARRL 10 GHz and Up Contest, ARRL 10-Meter Contest, ARRL 160-Meter Contest, ARRL 222 MHz and Up Distance Contest, ARRL Field Day, ARRL International DX Contest — CW, ARRL International DX Contest — CW (W/VE and DX), ARRL International DX Contest — SSB, ARRL International DX Contest — SSB (W/VE and DX), ARRL International EME Contest, ARRL January VHF Contest, ARRL June VHF Contest, ARRL November Sweepstakes — CW, ARRL November Sweepstakes — SSB, ARRL Rookie Roundup — CW, ARRL Rookie Roundup — RTTY, ARRL Rookie Roundup — SSB, ARRL RTTY Roundup, ARRL September VHF Contest, Asia-Pacific Sprint, Asiatic Russia Championship, Atlantic Canada QSO Party (ACQP), AWA CW Activity Day, Balkan HF Contest, Baltic Contest, Baltic Open VUSHF Championship, BARTG HF RTTY Contest, BARTG RTTY Sprint (January), BARTG Sprint PSK63 Contest, Batalha Naval do Riachuelo Contest (CBNR), Batavia FT8 Contest, BCC QSO Party, Belgian Data Modes WW RTTY, Bill Windle QSO Party (BWQP), Black Sea Cup International (BSCC), Bogor Old and New Contest, Border Guard Day Contest, Brazil Independence Day Contest, British Columbia QSO Party (BCQP), Bucuresti Contest (FT4), Bucuresti HF Contest, Bunkers on the Air (UK BOTA) Activation, California QSO Party (CQP), Canadian Prairies QSO Party (CPQP), Casual HF Operation, Casual VHF Operation, Casual VHF Operation (Grid), CAV Contest, CBJ-DX Contest (Batalha do Jenipapo), CCF Joulu Sprint, Chile WPX Contest (DX stations), Cimrmanův Utajený Contest (CUC), CIS DX PSK Contest, Colorado QSO Party (COQP), Commonwealth Contest (BERU), Concurso CW/Brasil, Concurso Marechal Rondon, Concurso Nacional CW (CNCW), Concurso Nacional de Sufijos, Concurso Nacional Fonia, CQ 160-Meter Contest — CW, CQ 160-Meter Contest — SSB, CQ Bande Basse Italia (CQBBI), CQ Vojvodina, CQ World Wide VHF Contest — Digital, CQ World Wide VHF Contest — SSB/CW/FM, CQ WPX Contest — CW, CQ WPX Contest — SSB, CQ WW DX Contest — CW, CQ WW DX Contest — SSB, CQ WW RTTY DX Contest, CQ WW RTTY WPX Contest, CQ-M International DX Contest, CQ-WE (Western Electric) Contest, CQMM DX (CQ Manchester Mineira DX) Contest, Croatian Activity Contest, CT QRP Club Contest, CVA DX Contest, CWops CW Open, CWops CWT (mini-CWT), DARC 10m Contest, DARC Ausbildungscontest, DARC Christmas Contest (XMAS), DARC Easter Contest, DARC FT4 Contest, DARC RTTY Short Contest, DARC VHF/UHF/SHF Contest, DARC YL Contest, Day of the Radio (Radio Day) VHF Contest, Delaware QSO Party (DEQP), DIG QSO Party HF — CW, DIG QSO Party HF — SSB, DIG QSO Party VHF, DIG Short Contest (Spring / Anniversary) — CW, DIG Short Contest (Spring / Anniversary) — SSB, DIG-R Activity Day, DL RTC Party, DL-DX RTTY Contest, DMC RTTY Contest, DTC German Telegraphy Contest, DX — volné logování, DXPEDITION — DXpedition log, DXSATELLIT — satellite log, DXSERIAL — generic serial number contest, Dzień Dziecka (Children's Day) Contest, E7 6 m Cup, E7 Activity Contest, EA PSK63 Contest, EA RTTY Contest (EARTTY), EA-QRP CW Contest, EPC PSK63 QSO Party, EPC Ukraine DX Contest, EPC WW DX Contest, ES Open Championship, ES ULL-KV, Estonian HF Cup (ES LL-KV), Estonian HF Field Day (ES LL-Välipäev), Estonian Key Contest (ES Kasivoti), EU PSK DX Contest, EU Sprint — CW, EU Sprint — SSB, EU V/U/SHF Contest, EU V/U/SHF Contest with grid multiplier, EUCW 160m CW party, EURASIA HF Championship, European HF Championship, European Union DX Contest (EUDX), Farroupilha Contest VHF, Farroupilha HF Contest, Feld Hell Club Sprint, FIRAC HF Contest, FISTS Sprint, Florida QSO Party (FQP), FOC Marathon, FOC Old School Classic 1960s QSO Party, FRAPR 10 m Contest, GACW WWSA CW DX Contest, Georgia QSO Party (GQP), HA-DX Contest, HA3NS Sprint Memorial Contest, HAM Spirit Contest, HamCation QSO Party, Hamvention QSO Party, Hawaii QSO Party (HIQP), Hawaii QSO Party (HIQP) — Hawaii stations, Hessen Contest KW, Hessen Contest UKW, HF Kup SRRS, His Majesty The King of Spain Contest — CW, His Majesty The King of Spain Contest — SSB, Hlavní závod VRK (VRK Main Contest), Holický pohár (Holice Cup), Hrvatski radioamaterski kup (HRK), HSC CW Contest, HSW Contest (DARC districts H, S, W), Hungarian HF Championship (RH-OB) - CW and SSB, Hungarian HF Championship (RH-OB) - SSB, Hungarian VHF Championship (URH-OB) - CW, Hungarian VHF Championship (URH-OB) - CW and SSB, Hungarian VHF Championship (URH-OB) - SSB, Hungarian Youth Contest HF (IFI), IAC - Italian Activity Contest (VHF and up), IAFA Day Contest, IARU HF Championship, IARU Region 1 50 MHz Contest (CW/SSB), IARU Region 1 50 MHz Contest - F8SH Memorial, IARU Region 1 Field Day — CW, IARU Region 1 Field Day — SSB, IARU Region 1 Marconi Memorial CW Contest, IARU Region 1 UHF Contest (432 MHz), IARU Region 1 UHF/Microwave Contest (1.3-10 GHz), IARU Region 1 VHF Contest (144 MHz), ICWC Medium Speed Test, Idaho QSO Party (IDQP), IG-RY World Wide RTTY Contest, Illinois QSO Party (ILQP), Indiana QSO Party (INQP), INORC Contest, International FT Challenge, International Naval Contest (INC), Iowa QSO Party (IAQP), IPARC Contest, IRTS 2 Metres Counties Contest, IRTS HF Counties Contest, Istra Open Contest, Jakarta DX Contest, Jamboree on the Air / Jamboree on the Internet (JOTA-JOTI), Japan International DX Contest — CW, Japan International DX Contest — Phone, JARL / JARTS WW RTTY Contest, JLRS Hina 33 Contest, K.S. Sainio Memorial Contest, K1USN Slow Speed Test, Kalakukko, Kansas QSO Party (KSQP), KCJ Contest, KCJ Top Band Contest, Kentucky QSO Party (KYQP), Kesäkisa, Kirov Region Cup, KT Kup Srbije, Kup Jadrana, KV Provozní aktiv (KVPA), KV Prvenstvo ZRS, LABRE DX Contest, LABRE QRS-10 Contest, LABRE-RS Digi Contest, Latvian 80 m Contest (4 May), Latvian Republic Proclamation Contest (18 November), Letní QRP závod na VKV (ČAV Summer VHF QRP Contest), Lithuanian Ultrashort Wave Championship, Louisiana QSO Party (LAQP), Lubelski Lipiec 1980, LY VHF/UHF/SHF Contest, Lynx DX Group Vertical 4 Seasons CW Contest, LZ 2 Meters FM Open Contest, LZ DX Contest, LZ DX VHF/UHF/SHF Contest, LZ HF Championship, LZ HF Field Contest, LZ HF Field Contest (40 m), LZ International Six Meters Contest, LZ MILARA Contest, LZ Vasil Levski Contest, LZ VHF Field Day, Maidenhead Mayhem, Maine QSO Party (MEQP), Makrothen RTTY Contest, Maratona QRS-10, Marconi Club ARI Loano QSO Party Day, Marconi Club ARI Loano Slow CW QSO Party, Marconi Memorial Contest (144 MHz CW), Martinský telegrafní závod (VRK St. Martin CW Contest), Maryland-DC QSO Party (MDQP), Masonic Lodges on the Air (MLOTA), Mechanical Key Party, Memoriál OK1WC (MWC), Mexico RTTY International Contest, Michigan QRP Labor Day CW Sprint, Michigan QSO Party (MiQP), Minnesota QSO Party (MNQP), Mississippi QSO Party (MSQP), Mississippi QSO Party (MSQP) — Mississippi stations, Missouri QSO Party (MOQP), Montana QSO Party (MTQP), Moscow Cup CW, Moscow HF Championship, MRAI - DL6RAI Memorial Contest, NAQCC CW Sprint, Naranja CW Contest, Nauryz DX Contest, NCCC FT4 Sprint, NCCC Sprint (NS), Nebraska QSO Party (NEQP), Nevada QSO Party (NVQP), HF class, New England QSO Party (NEQP), New Hampshire QSO Party (NHQP), New Jersey QSO Party (NJQP), New Mexico QSO Party (NMQP), New York QSO Party (NYQP), Nordic Activity Contest (NAC) — 1296 MHz, Nordic Activity Contest (NAC) — 144 MHz, Nordic Activity Contest (NAC) — 432 MHz, Nordic Activity Contest (NAC) — 50 MHz, Nordic Activity Contest (NAC) — Microwave, North American QSO Party — CW, North American QSO Party — RTTY, North American QSO Party — SSB, North American Sprint — CW, North American Sprint — SSB, North Carolina QSO Party (NCQP), North Dakota QSO Party (NDQP), Novi Beograd Contest, NRAU NAC 10m Contest, NRAU-Baltic Contest — CW, NRAU-Baltic Contest — SSB, NRRL Fylkestest, NRRL MGM Weekend, NRRL Månedstest, NRRL National Field Day - HF, NRRL National Field Day - VHF/UHF, NRRL Telefonitest, NRRL Vintertest, NTC Anniversary Party, NTC QSO Party, NZART Memorial Contest, Oceania DX Contest — CW, Oceania DX Contest — Phone, October 23 Youth Contest - VHF (HA VHF IFI), Ohio QSO Party (OhQP), OK CW závod (OM CW preteky), OK DX RTTY Contest, OK QRP závod — Memoriál OK1AIJ (OK QRP Contest), OK SSB závod (OM SSB preteky), OK-OM DX Contest — CW, OK-OM DX Contest — SSB, Oklahoma QSO Party (OKQP), Old New Year Contest, OM Activity, Ontario QSO Party (OQP), Open Ukraine RTTY Championship, ORARI DX Contest (DX stations), ORARI DX Contest (YB stations), Original QRP Contest, PA-Beker Contest, PACC Contest, PACCdigi Contest, Parks on the Air (POTA) Activation, PEARS HF DX Contest, Pennsylvania QSO Party (PAQP), PGA-DIGI, PGA-TEST, PODXS 160 Meter Great Pumpkin Sprint, PODXS 31 Flavors Contest, PODXS 40 Meter Firecracker Sprint, PODXS 80 Meter Jay Hudak Memorial Sprint, PODXS PSKFest, PODXS Saint Patrick's Day Contest, PODXS Three Day Weekend Contest, PODXS Triple Play Low Band Sprint, PODXS Valentine Sprint, Polar Radioman Contest, Polish QRP Contest — Memorial SP9DT, Polní den na VKV (III. subregionální závod), Polska WW BPSK63 Contest, POPOV Memorial Contest, Portugal Day Contest, Preteky k výročiu SNP - Memoriál OM6SA (SNP Anniversary Contest), PRO CW Contest, PRO Digi Contest (PDC), Puskás Kupa URH, QRP ARCI Holiday Spirits Homebrew Sprint, QRP Fox Hunt, QRP HF RTTY Contest, Quebec QSO Party (QCQP), R3A Cup Digi (RTTY Cup MSK TIME), R3R Wolf Hunt, RAC Canada Day Contest, RAC Canada Winter Contest, RAEM International Contest, RCC Cup, RCC Field Day, RCWC Mini-test, RCWC Retro Radio Contest, RCWC RPX Contest, RDA Contest (Russian Districts Award), Real-Time Contest (RTC), REF 160 m Contest, REF Contest (Coupe du REF) — CW, REF Contest (Coupe du REF) — SSB, REF DDFM 50 MHz Contest, REF THF Contest (Championnat de France THF), Rencontres UFT, RH-OB CW, Rheinland-Pfalz Aktivitätsabend 2 m, Rheinland-Pfalz Aktivitätsabend 70 cm, Rheinland-Pfalz Aktivitätsabend 80/10 m, RSGB 1.8 MHz Contest, RSGB 144/432MHz Low Power Contests, RSGB 144MHz May Contest, RSGB 50MHz Trophy Contest, RSGB 80m Autumn Series — CW, RSGB 80m Autumn Series — Data, RSGB 80m Autumn Series — SSB, RSGB 80m Club Championship — CW, RSGB 80m Club Championship — Data, RSGB 80m Club Championship — SSB, RSGB AFS Contest — CW, RSGB AFS Contest — Data, RSGB AFS Contest — SSB, RSGB Club Calls (AFS 160), RSGB CW Field Day, RSGB FT4 Contest, RSGB FT4 International Activity Day, RSGB Hope QSO Party, RSGB Hope QSO Party (FT4), RSGB International DX Contest, RSGB International Low Power Contest, RSGB IOTA Contest, RSGB RoLo Contest, RSGB SSB Field Day, RSGB UK Activity Contests (UKAC VHF/UHF/SHF), RSGB VHF Christmas Cumulatives, RSGB VHF Contest (M1), RSGB VHF Contest (M4), RSGB VHF National Field Day, RT3A Sprint Memorial Contest, RTTYops Weekend Sprint, RTTYops Weeksprint, Russian 160m DX Contest - RU3AX Memorial, Russian Championship CW, Russian Championship SSB, Russian Cup CW, Russian Cup SSB, Russian DX Contest, Russian Radio Team Championship (RRTC), Russian WW Digital Contest, Russian WW MultiMode Contest, Russian WW PSK Contest, Russian WW RTTY Contest, Russian YL/OM Contest, Rybnik Contest (Zawody Rybnickie), SA Sprint, Samuel Morse Memorial Contest, Saratov Oblast Cup (Volzhskie Dali), SARL 40 m Club Sprint, SARL 80 m Club Sprint, SARL 80m QSO Party, SARL HF Contest, SARL Poor Old Pensioners Sprint, SARL Top Band QSO Party, SARL YL QSO Party, SARL Youth QSO Party, SARTG New Year RTTY Contest, SARTG WW RTTY Contest, Scandinavian Activity Contest — CW, Scandinavian Activity Contest — SSB, SCC RTTY Championship, School Club Roundup, Schwaben Contest - HF, Schwaben Contest - VHF/UHF, Scottish DX Contest, SCRY RTTYops WW DX RTTY Contest, SCWC Club Anniversary Contest (KT SCWC), Sea-Pac QSO Party, Silent Key Memorial Contest, SKCC QSO Party, SKCC Straight Key Sprint (SKS), SKCC Straight Key Sprint Europe (SKSE), SKCC Weekend Sprintathon (WES), SL-Testen, Solar Eclipse QSO Party, South America 10m Contest, South America Integration Contest CW (SACW), South Carolina QSO Party (SCQP), South Dakota QSO Party (SDQP), South East VHF Sprints, SP DX Contest, SP DX RTTY Contest, SP-OTC Contest (Zawody SPOTC), Spanish Municipalities Contest (CME), Spring Polar Sprint, Sprint VGE, SRR Digital Cup, SSA Jultest, SSA Månadstest (MT) - CW, SSA Månadstest (MT) - SSB, SSA Portabeltest (SMP), SSB liga, Stew Perry Topband Challenge, Swiss Activity Contest, TA VHF UHF Contest, TA World-Wide DX Contest (CW), TA World-Wide DX Contest (RTTY), TA WW DX Contest, TARA RTTY Melee Contest, Telegrafní závod s ručními klíči (VRK Straight Key Contest), Telephone Pioneers QSO Party (TPQSO), Ten-Meter RTTY Contest, Tennessee QSO Party (TNQP), Tesla Memorial HF CW Contest, Tesla Memorial VHF/UHF/SHF Contest, Texas QSO Party (TQP), Tisza Cup, Trans-Tasman Low Bands Contest, TRC DIGI Contest, TRC DX Contest, Triathlon DX Contest, Tuesday's Telegraphy Contest by SPCWC, Two Capitals Contest, U-QRQ-C Contest, UA1DZ Memorial Cup, UA1DZ Memorial Cup (St. Petersburg and Leningrad Oblast), UA2 QSO Party, UBA DX Contest — CW, UBA DX Contest — SSB, UBA ON Contest — HF, UBA ON Contest — VHF, UBA PSK63 Prefix Contest, UBA Spring Contest, UCC Contest, UCG Open Championship, Udmurtia Open Championship, UK DX BPSK63 Contest, UK/EI DX Contest, UKEICC 80m Contest, UKEICC 80m Summer Series, Ukrainian DX Classic RTTY Contest, Ukrainian DX Contest, Ukrainian DX DIGI Contest, Ukrainian Radio Sport Team Championship, UKSMG 50 MHz Winter Marathon, UKSMG Summer Es Contest, UN DX Contest, Ural Cup (Grechko Memorial), URC DX RTTY Contest, USKA Christmas Contest, USKA Field Day, USKA Helvetia Contest, Vermont QSO Party (VTQP), Veteran Contest (YUOTC), VHF Kup SRRS, VHF-UHF FT8 Activity Contest, VHFDX — VHF/UHF general logging, VHFSERIAL — generic VHF/UHF serial contest, Vidovdan Contest, Viitosten syysottelu, Virginia QSO Party (VAQP), VK Shires Contest, VKV Provozní aktiv (OK Activity Contest VHF-UHF-SHF), VU International DX Contest, WAE DX Contest — CW, WAE DX Contest — RTTY, WAE DX Contest — SSB, Wake-Up! QRP Sprint, Washington Salmon Run, Wednesday mini-contest, Weekly Phone Test (Phone Fray), Weekly RTTY Test, West Virginia QSO Party (WVQP), WIA Australia Day Contest, WIA Remembrance Day Contest, Winter Field Day, Wisconsin QSO Party (WIQP), Worked All Germany (WAG) Contest, Worked All Provinces of China DX Contest (WAPC), World Time Zone Challenge, World Wide Argentina DX Contest, World Wide Award Event (WWA), World Wide Digi DX Contest, World Wide Holyland Contest, World Wide Iron Ham Contest, Worldwide Flora and Fauna (WWFF) Activation, Worldwide Sideband Activity Contest, WRTC 2014, WRTC 2018, WRTC 2022, WRTC 2026, WW PMC Contest, WWFF Green Party, YB DX Contest RTTY, YB DX Contest SSB, YBDXPI FT8 Contest, YBDXPI SSB Contest, YL-OM Contest (Hungary), YLRL DX/NA-YL Anniversary Contest, YLRL YL-OM Contest, YO DX HF Contest, YO International PSK31 Contest, YOTA Contest, YU DX HF Contest, YU KT Maraton, YU UKT Aktiviti, Yuri Gagarin Cup (HF), Yuri Gagarin Cup (Satellite), Zagreb FM Contest, Zimní QRP závod na VKV (ČAV Winter VHF QRP Contest), Zimski KV Kup, ZS1 QSO Party, ZS2 QSO Party, ZS3 QSO Party, ZS4 QSO Party, ZS5 QSO Party, Šumadija Kup, Šumadija Kup PSK.

Oblasti volací značky SARL HF Contestu nepotřebují vlastní klíč: devět vazeb násobiče na volačku s otevřenou sadou `open_codes`, každá s pevnou hodnotou `value` (`1` ... `9`) a podmínkou `when: { expr: "matches(call, '^(ZS|ZR|ZU)1')" }`, počítá jeden násobič za oblast a pásmo a `total: "qsoPoints + 2 * multTotal"` dává 2 body za každou oblast na každém pásmu. Bonus za stanici spojenou na všech třech pásmech modelován není.

Část definic vznikla podle uživatelských závodů N1MM+ (soubory UDC), například SKCC Straight Key Sprint Europe, NAQCC CW Sprint, VHF-UHF FT8 Activity Contest, NCCC FT4 Sprint a Wake-Up! QRP Sprint. Jejich `metadata.description` uvádí pravidla tak, jak jsou definována (body, násobiče, dupy), a co se nepočítá; pro další soubor UDC použijte **Importovat UDC…** (viz níže).

Násobiče podle stanic centrál (HQ) závodů WRTC 2014, 2018, 2022 a 2026 a Black Sea Cup International nepotřebují vlastní klíč: vazba násobiče na pole výměny s otevřenou sadou `iaru_hq` (nebo `bscc_members`) počítá zkratku HQ a `when: { expr: "matches(exch, '^[0-9]+$')" }` omezuje násobič zemí DXCC na stanice, které posílají ITU zónu, takže HQ stanice není zemí.

Dvě sady s algoritmem vycházejí ze samotné pracované volačky: `worked_calls` (každá stanice je násobič, např. stanice OK/OL
v OK DX RTTY) a `last_letters` (poslední znak volačky, memoriál OK1WC).

## Import souboru N1MM UDC

**„Importovat UDC…“** převede uživatelský závod N1MM+ (`.udc`) na definici a otevře
ji jako nový, neuložený soubor. Převádějí se názvy, mód, pásma, pravidlo dupe (`DupeType`, `DupeQSOMinutesAgo`, `DupeSqlString`),
výměna z `CabrilloString` (i `Last2L` / `LastCallSuff`), až tři násobiče s jejich rozsahem a
omezením na země, `PointsPerContact` (pevné, pásmo, mód, kontinent, země, vlastní země, vyplněná pole,
`Exchange, *`), násobení bodů podle času, pásma, módu, kontinentu a země, `PowerMult`, bonusové volačky, sezení,
číslování po pásmech, `IsWorkable`, obvyklý začátek a minimální přestávka. Vše, co nemá
obdobu, je vypsáno v komentářích `# UDC:` nahoře — projděte je, upravte definici a uložte ji.
Násobič nad seznamem sekcí, který aplikace nezná, dostane otevřenou sadu (`<id>_<list>`) v `multipliers/`; nahraďte
ji skutečným seznamem (Importovat okresy…), až ho budete mít.

## Převod souborů závodů DXLog.net

Nástroj příkazové řádky `mcl-dxlog` převádí definice závodů DXLog.net (soubory `.txt` s řádky `KEY=VALUE` z adresáře
`Contest` programu DXLog) na koncepty definic, po jednom souboru i celé adresáře:

```bash
swift run mcl-dxlog <soubor|adresář>... --out <adresář> [--contest-data contest-data] [--cty cty.dat]
```

Zapíše `contests/<id>.yaml` (id = název souboru malými písmeny), vygenerované sady násobičů do `multipliers/`
(vložený seznam `[MULTIPLIERS START]` se stane sadou `dxlog_<id>` se souborem hodnot `KEY,Název`), `summary.tsv`
(soubor, id, `ok` / `partial` / `fail`, počet nepřevedených konstrukcí, chyby) a `constructs.tsv` (nepřevedené
konstrukce podle počtu souborů). Každý koncept se zkontroluje jako v editoru; `--contest-data` dodá známé sady a s
`--cty` se každý regex DXCC ze souboru porovná s prefixy souboru zemí a spočítají se tři vzorová spojení.

Převádí se: název, odkaz na pravidla, pásma, módy, délka, periody s pevným začátkem, minimální přestávka, číslování,
`DOUBLE_QSO`, přijímaná pole (i typ podle země `DXCC:regex=MULT;!DXCC:regex=NR`, ze kterého se stanou třídy stanic),
odesílaná pole a pořadí Cabrilla z `CABRILLO_LINE`, až tři násobiče (`DXCC`, `WPX`, `CQZONE`, `ITUZONE`, `HQ`,
`CUSTOM`, `FIELD`, `CALLSIGN`, `LASTLETTER`; rozsah počítání, `…_EXCEPTION=…;NONE`, `…_BAND_BONUS`),
`POINTS_FIELD_BAND_MODE` v pořadí jako pravidla `FIRST_MATCH` (vlastní / pracovaná země, stejný či jiný kontinent,
kontinent, `/MM`, pásmo, mód, hodina, regexy přijatých polí, negace `!`), `POINTS_BAND_BONUS`, `POINTS_TYPE=QRB` a
jednoduchý `SCORE_TOTAL_FX`. Násobič DXCC použije `cqww_countries` jen tehdy, když komentář v souboru zmiňuje WAE,
jinak `dxcc_entities` (DXLog sám počítá seznam WAE, pokud není `DXCC_DB_USE_ARRL_LIST=YES`). Co převést nejde —
výrazy `FX(…)`, podmínky na nastavení vlastní stanice (`CONFIG->EXCHANGE`, `CONFIG->CLASS`), regexy volaček, periody —
je vypsáno v komentářích `# TODO(dxlog):` nahoře a nepřevedené bodové pravidlo zůstane jako komentář na svém místě.
Koncept projděte, zkopírujte i s jeho sadami do adresáře dat závodů a otevřete v editoru.

## Aktualizace definic z internetu

Obdoba N1MM **Check for updated contest definitions**. Menu **„Nástroje →
Aktualizovat definice z internetu“**:

- stáhne index (`index-v2.txt`, viz níže) a soubory v něm uvedené ze zveřejněné
  složky [`contest-data`](https://github.com/ok1xoe/MacContestLogger/tree/main/contest-data)
  (definice závodů, sady násobičů, bandplán, digitální
  frekvence) do datové složky závodů z Nastavení,
- přidá nové soubory a aktualizuje změněné — **nepřepíše lokálně
  upravené soubory** (pozná je podle hashe z posledního stažení v
  `.update-manifest.properties`),
- nezapíše definici, která neprojde kontrolou editoru,
- smaže dříve stažený soubor, který už **úplný index** (`index-v2.txt`) neuvádí (například duplicitní definici,
  která byla odstraněna), ale jen když vaše kopie stále odpovídá hashi z posledního stažení; upravený soubor
  zůstane a výpis i souhrn to uvedou. Nic se nemaže, když aplikace musela sáhnout po `index.txt` nebo je index
  prázdný, a soubory mimo datovou složku závodů se nikdy nedotknou,
- po stažení znovu načte definice; stavový řádek ukáže souhrn,
  okno zpráv podrobnosti.

Během aktualizace se otevře okno **„Aktualizace definic závodů“** s výpisem toho, co se právě děje: stahování
indexu, každý soubor při stažení a kontrole a výsledek u každého (nový, aktualizovaný, beze změny, ponechané
lokální úpravy, chyba), s ukazatelem průběhu. Po skončení okno ukáže souhrn (nové, aktualizované, beze změny,
ponechané, chyby a případně odstraněné a zastaralé soubory s ponechanými úpravami); selhání, třeba bez sítě nebo při chybějícím indexu, se zapíše do výpisu také.
Během aktualizace ji tlačítko **Zrušit** zastaví: stahování skončí u dalšího souboru, nic se neuloží (soubory i
seznam hashů stažených souborů zůstanou, jak byly) a okno napíše, že aktualizace byla zrušena. Každá aktualizace začíná krokem „Zahazuji data z mezipaměti…“: zahodí se vše, co si stahování pamatuje z dřívějších
stažení (uložené odpovědi, otevřená spojení), takže se vše stáhne znovu.
Aktualizace má dvě fáze. Nejdřív se stáhne celá sada souborů; během této fáze se na disk nic nezapisuje, takže
**Zrušit** (nebo zavření okna) nechá soubory i seznam hashů beze změny. Teprve když dorazí všechny soubory, zkontrolují
se a uloží a zapíše se seznam hashů, a to najednou v jedné nepřerušitelné místní fázi; zrušení v tom okamžiku už přijde
pozdě a aktualizace doběhne. (Nejde-li soubor zapsat, aktualizace selže a seznam hashů se neuloží, soubory zapsané
před chybou ale zůstanou.)
Tlačítko **Zavřít**
je dostupné vždy; zavření okna za běhu aktualizaci zruší. Okno má obvyklý přepínač velikosti písma. Stejné okno se
otevře z tlačítek **Aktualizovat definice z internetu** v kalendáři závodů; tlačítko v detailu závodu stáhne jen
definici tohoto závodu a soubory, které potřebuje (jeho sady násobičů, jejich seznamy hodnot a seznam členů).

Chcete-li upravený soubor vrátit na zveřejněnou verzi, prostě ho smažte a spusťte
aktualizaci znovu.

### Dva indexy

Zveřejněná složka nese dva seznamy souborů:

- `index-v2.txt` uvádí **všechny** zveřejněné soubory. Aplikace ho stahuje jako první.
- `index.txt` uvádí jen soubory, které umí načíst v0.9.0-rc1 a rc2. Tyto verze
  čtou jen `index.txt`, znají jen algoritmus sady násobičů `wpx` a načítání
  zbývajících sad násobičů zastaví u první sady, kterou načíst nedokážou.
  Sady `last_letters` a `worked_calls` (algoritmy `lastLetter`, `callsign`)
  a závody, které je používají (EA QRP CW, OK DX RTTY, OK1WC Memorial,
  Russian YL-OM), jsou proto uvedené jen v `index-v2.txt`, stejně jako definice s podmínkou
  `workedMaritimeMobile` (CQ WW CW, SSB a RTTY, OK-OM DX CW a SSB) nebo `receivedEqualsSent` (OK CW, OK SSB): tyto verze by ji
  ignorovaly a pravidlo by platilo pro každé QSO. SSB liga používá u násobiče `includeOwn`: tyto verze by klíč
  ignorovaly a napočítaly o jeden násobič méně. VKV Provozní aktiv používá `includeOwn` a `scoring.perBandScore`:
  tyto verze by ho počítaly jinak, proto je jen v `index-v2.txt`.
  SNP Anniversary Contest používá `exchange.stages`: tyto verze by po celý závod posílaly výměnu první fáze.
  Závody s přestávkou mezi dvěma obdobími, které používají `inPeriods` (QSO party, Makrothen RTTY, CNCW, URE Municipalities, RSGB Low Power), jsou jen v `index-v2.txt`: tyto verze by bodovaly QSO z přestávky.
  Kalakukko a Viitosten syysottelu používají `period.sessions.minutesByMode` (ostatní závody s obdobími podle hodin `inPeriods` a `resetMultipliers`): tyto verze by dávaly části RTTY hodinová období, proto jsou jen v `index-v2.txt`.
  UA1DZ Memorial Cup používá `perKm.workedLocator`: tyto verze by měřily vzdálenost ke kódu RDA stanice ze Sankt-Petěrburgu, proto je jen v `index-v2.txt`.
  ES Kasivoti používá ve vzorci součtu `sessionsWorked` a `sent.<id>`: tyto verze by vynechaly body za vlastní senioritu, proto je jen v `index-v2.txt`.
  Většina definic převedených ze souborů závodů DXLog.net (MCL-218, MCL-221) používá novější klíč (`normalize` pole, `key` násobiče,
  `sentMatches`, `callMatches`...), sadu worked_calls nebo sadu násobičů, která v souboru hodnot (YAML) uvádí jiné zápisy kódu,
  takže jsou také jen v `index-v2.txt`; ostatní jsou v obou seznamech.
  Mistrovství Ruska (SSB a CW), Asiatic Russia Championship a Alessandro Volta RTTY DX Contest používají `pointsTable`: tyto verze by jim za spojení nepřidělily žádné body, takže jsou jen v `index-v2.txt`.
  Definice, které uvádějí pásmo `4m` (závody RSGB VHF, evropské závody VKV/UKV/SHF a další), jsou také jen v `index-v2.txt`.

Definice, která používá některý z klíčů přidaných po v0.9.0-rc1 (`workedMaritimeMobile`, `receivedEqualsSent`, `sameAsOwnPrefixArea`,
`callMatches`, `ownCallMatches`, `sentMatches`, `ownCategoryMatches`, u násobiče `countsAs`, `key` či `includeOwn`, u pole `normalize`, u sezení
`resetDupes`, u výměny `stages`, podmínka `modeGroup`, u dupe `byModeGroup` a `noConsecutiveModeGroup`, podmínka `inPeriods`, u sezení `minutesByMode`, u `perKm` klíč `workedLocator`, u hodnoty bodů `pointsTable`) nebo uvádí pásmo `4m` (70 MHz, které tyto verze neznají), uvádí nahoře `requires: { engine: 2 }`. Aplikace, která zná nižší úroveň jazyka definic, takovou
definici odmítne (editor ukáže proč), místo aby ji počítala špatně.

Když `index-v2.txt` nejde stáhnout (například starší kopie
`contest-data` poskytovaná odjinud), aplikace se vrátí k `index.txt`.
Nový soubor, který umí načíst každá verze, patří do obou seznamů; soubor, který potřebuje
novější aplikaci, jen do `index-v2.txt` (testy kontrolují oba seznamy proti
složce).
