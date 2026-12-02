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
kalendář se to dozví, takže se závod z definice dá vytvořit.

Definici s chybami lze uložit (rozpracovaná práce), ale aplikace
ji při načítání přeskočí — v seznamu závodů se neobjeví, dokud chyby
neopravíte. Na jiný soubor lze přepnout jen bez neuložených změn.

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
- **set** násobiče = id sady v `<data>/multipliers/` (seznam je
  dole v pravém panelu).

### Další pravidla (obdoby N1MM UDC)

| Klíč | Co dělá | N1MM UDC |
|---|---|---|
| `when: { workedMaritimeMobile: true }` | podmínka, která platí, když značka protistanice končí na `/MM` (např. námořní mobilní stanice nemá násobič země: `when: { not: { workedMaritimeMobile: true } }` u násobiče) | — |
| `when: { receivedEqualsSent: { field: district, sent: out } }` | podmínka, která platí, když se přijaté pole shoduje s mou odeslanou hodnotou pole `out` (z odeslané výměny spojení). Vlastní okres pak není násobič: `when: { not: { receivedEqualsSent: … } }` u násobiče | — |
| `when: { callMatches: "RI1AN.*" }`, `when: { ownCallMatches: ".*/P" }` | podmínka, která platí, když značka protistanice / moje značka celá odpovídá regulárnímu výrazu (velkými písmeny) | — |
| `when: { sentMatches: { field: exch, regex: "DX" } }` | podmínka, která platí, když moje odeslaná hodnota pole celá odpovídá regulárnímu výrazu (např. jiné body pro stanici, která posílá `DX`) | — |
| `when: { ownCategoryMatches: { field: POWER, regex: "QRP\|LOW" } }` | podmínka, která platí, když moje kategorie v nastavení závodu (`POWER`, `OVERLAY`, `STATION`…, klíče Cabrilla `CATEGORY-`) celá odpovídá regulárnímu výrazu | — |
| `when: { prefixAreaMatches: "SM\\.0" }`, `ownPrefixAreaMatches` | podmínka na prefixovou oblast protistanice / moji: hlavní prefix DXCC, `.` a číslice oblasti (`SM.0`, `EA.7`, `OH0.0`) | — |
| `when: { distanceMatches: { field: grid, expr: "km > 500 && km <= 2500" } }`; `perKm: { field: grid, factor: 1, formula: "1 + floor(km / 500)" }` | podmínka na vzdálenost k lokátoru protistanice a body jako vzorec vzdálenosti (`km`) | — |
| `when: { timeBetween: "2200-0559" }` | podmínka, která platí pro QSO v tomto okně UTC (obě minuty včetně, může přecházet přes půlnoc) | `PointsMultAtTimeGMT` |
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
| `period.sessions: { …, resetDupes: false }` | stanice spojená v dřívějším sezení zůstává opakovaným spojením (výchozí je, že se v každém sezení pracuje znovu); se `start: "0000", minutes: 1440` jsou sezení dny UTC | — |
| `exchange: { stages: [ { stage: 2, sent: [ … ] } ] }` | jiná odesílaná výměna od pozdější fáze. Fáze je sezení z `period.sessions` počítané od začátku závodu (fáze 1 = první sezení, proto je `period.sessions` povinné): od fáze `stage` do další položky stanice posílá pole z `sent` té položky místo `exchange.sent`, které zůstává fází 1. Položka musí mít stejně polí jako `exchange.sent` (uložená odeslaná výměna se čte podle pořadí a `cabrillo.sentOrder` uvádí id z `exchange.sent`); přijatá pole jsou pro všechny fáze stejná. Nastavení závodu se ptá na pole všech fází najednou (pole `FROM_STATION` s různými id) a od začátku další fáze se podle ní samy řídí záhlaví zadávacího okna, CW výměna (`{EXCH}`) i odeslaná výměna uložená u každého spojení; čas před začátkem počítá jako fáze 1, čas po konci jako poslední fáze. Používá ji SNP Anniversary Contest (PSČ + iniciály, potom okres + rok narození) | — |
| `numbering: { perBand: true }` | pořadové číslo běží na každém pásmu zvlášť; s `multiOpOnly: true` jen v kategorii s více vysílači (`MULTI-OP` s `UNLIMITED` / `DISTRIBUTED`) | `QsoNumbersByBand 1` / `2` |
| `workable: { continentIs: EU }` | koho lze pracovat (libovolná podmínka); QSO mimo se zapíše s varováním a nemá body ani násobiče | `IsWorkable` |
| přijaté pole `prefill: [ { when: { entityIn: [223] }, value: "400" }, { value: "100" } ]` | mezerník při opuštění pole volačky vloží do pole, dokud je prázdné, hodnotu prvního pravidla, jehož podmínka platí pro pracovanou stanici (pravidlo bez `when` platí vždy); napsaná hodnota se nikdy nenahradí. Definice ARRL DX (W/VE a DX) to používají pro výchozí výkon DX stanice (100 W; 200 W UA/UA2/UA9/UK/UN/UR; 400 W G/GM/GI/GD/GW; 500 W I/IS) | výchozí výkon ARRL DX |
| odesílané pole `source: DERIVED` s `derive: lastCall2L` / `lastCallSuffix` | pošlou se poslední dvě písmena / sufix volačky předchozího QSO (cokoli za `/` se ignoruje) | `Last2L`, `LastCallSuff` |
| `exchange: { freeForm: true, … }` | zadávací okno má jedno pole výměny místo pole pro každou položku; slova se k polím přiřadí podle tvaru v libovolném pořadí (viz níže) | výměna Sweepstakes |
| `inState: { sections: [EB, LAX, SCV] }` + podmínka `inState: true` | domácí stanice QSO party: moje sekce ARRL (údaje stanice) je v seznamu; nový deník řekne, zda se počítáte jako domácí, nebo vnější stanice | in-state / out-of-state u QSO party |
| podmínka `fieldMatches: { field: qth, regex: "^[A-Z]{4}$" }` | přijaté pole odpovídá regulárnímu výrazu (např. kód okresu, ne státu) | `IsWorkable`, testy sekcí |
| hodnota sady `FIXED` s `attributes: { countsAs: CA }` | jiný zápis téhož násobiče, ne samostatná hodnota (kalifornský okres se počítá jako CA) | násobiče států u QSO party |
| sada `FIXED` s `closed: true` | seznam sady je úplný: hodnota mimo něj (překlep jako okres `QQQ`) se dál označí jako neznámá, ale nepočítá se jako násobič; bez klíče se neznámá hodnota označí a počítá. Uzavřené jsou okresy OK/OM a sady s úplným oficiálním seznamem (sekce ARRL/RAC, seznamy okresů a států QSO party, státy USA a provincie Kanady, národní seznamy EA, HA, HB, JA, LZ, PA, REF, SP, UR, UKEI, XE, YO a YU); seznamy spravované pořadatelem (RDA, KDA, polské powiaty, NRAU-Baltic, PA-Beker, Portugal Day, 9A) a sady společností IARU HQ a italských provincií zůstávají otevřené. Starší verze klíč ignorují a neznámou hodnotu započítají | — |
| `scoring.parts: [ { id: in, label: "Indiana", when: …, multipliers: [inCounties], total: "qsoPoints * multTotal", powerFactor: { QRP: 3 } } ]` | více závodů hodnocených z jednoho deníku: každá část bere body a QSO odpovídající jejímu `when`, součet vlastních vazeb násobičů (`multTotal`; k dispozici je i každé `mult.<id>`) a vlastní vzorec (výchozí `qsoPoints * multTotal`) a výkonový faktor; skóre je součet částí a okno Skóre je vypisuje. Verze bez tohoto klíče ho ignorují a použijí `scoring.total`, takže `total` ponechte jako rozumnou zálohu | spojené QSO party ve stejném víkendu (`IN7QPNE`) |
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

Zveřejněná složka `contest-data/` obsahuje 219 definic (`metadata.description` každého souboru říká,
co je oproti oficiálním pravidlům zjednodušeno; `dx`, `dx-serial`, `dxpedition`, `dx-satellite`, `vhf-dx` a `vhf-serial` jsou obecné deníky N1MM DX, DXSERIAL, DXPEDITION, DXSATELLIT, VHFDX a VHFSERIAL): 10-10 International QSO Party — Phone, 10-10 International Sprint (10 October), 9A DX Contest (Croatian DX Contest), A1Club Weekly Wednesday Test (AWT), AGB Party Contest, AGCW Happy New Year Contest, AGCW QRP Contest, AGCW VHF/UHF Contest, All Asian DX Contest — CW, All Asian DX Contest — Phone, ARI 40/80 Contest, ARI International DX Contest, ARRL 10 GHz and Up Contest, ARRL 10-Meter Contest, ARRL 160-Meter Contest, ARRL 222 MHz and Up Distance Contest, ARRL Field Day, ARRL International DX Contest — CW, ARRL International DX Contest — CW (W/VE and DX), ARRL International DX Contest — SSB, ARRL International DX Contest — SSB (W/VE and DX), ARRL International EME Contest, ARRL January VHF Contest, ARRL June VHF Contest, ARRL November Sweepstakes — CW, ARRL November Sweepstakes — SSB, ARRL Rookie Roundup — CW, ARRL Rookie Roundup — RTTY, ARRL Rookie Roundup — SSB, ARRL RTTY Roundup, ARRL September VHF Contest, Baltic Contest, BARTG HF RTTY Contest, BARTG RTTY Sprint (January), California QSO Party (CQP), Cimrmanův Utajený Contest (CUC), Commonwealth Contest (BERU), CQ 160-Meter Contest — CW, CQ 160-Meter Contest — SSB, CQ World Wide VHF Contest — Digital, CQ World Wide VHF Contest — SSB/CW/FM, CQ WPX Contest — CW, CQ WPX Contest — SSB, CQ WW DX Contest — CW, CQ WW DX Contest — SSB, CQ WW RTTY DX Contest, CQ WW RTTY WPX Contest, CQ-M International DX Contest, CWops CW Open, CWops CWT (mini-CWT), DARC 10m Contest, DARC Ausbildungscontest (training contest), DARC Christmas Contest (XMAS), DIG QSO Party HF — CW, DIG QSO Party HF — SSB, DIG QSO Party VHF, DIG Short Contest (Spring / Anniversary) — CW, DIG Short Contest (Spring / Anniversary) — SSB, DX — volné logování, DXPEDITION — DXpedition log, DXSATELLIT — satellite log, EA PSK63 Contest, EA RTTY Contest (EARTTY), EA-QRP CW Contest, EU PSK DX Contest, EU Sprint — CW, EU Sprint — SSB, EUCW 160 m CW Party, European HF Championship, Feld Hell Club Sprint, Florida QSO Party (FQP), FOC Old School Classic 1960s QSO Party, GACW WWSA CW DX Contest, HA-DX Contest, His Majesty The King of Spain Contest — CW, His Majesty The King of Spain Contest — SSB, Hlavní závod VRK (VRK Main Contest), Holický pohár (Holice Cup), HSC CW Contest, IARU HF Championship, IARU Region 1 50 MHz Contest (CW/SSB), IARU Region 1 Field Day — CW, IARU Region 1 Field Day — SSB, IARU Region 1 UHF Contest (432 MHz), IARU Region 1 UHF/Microwave Contest (1.3-10 GHz), IARU Region 1 VHF Contest (144 MHz), ICWC Medium Speed Test, INORC Contest, International FT Challenge, International Naval Contest (INC), IRTS HF Counties Contest, Japan International DX Contest — CW, Japan International DX Contest — Phone, JARL / JARTS WW RTTY Contest, K1USN Slow Speed Test, KV Provozní aktiv (KVPA), Letní QRP závod na VKV (ČAV Summer VHF QRP Contest), LZ 2 Meters FM Open Contest, LZ DX Contest, LZ International Six Meters Contest, Makrothen RTTY Contest, Marconi Club ARI Loano QSO Party Day, Marconi Memorial Contest (144 MHz CW), Martinský telegrafní závod (VRK St. Martin CW Contest), Memoriál OK1WC (MWC), Mexico RTTY International Contest, Michigan QRP Labor Day CW Sprint, Michigan QSO Party (MiQP), NCCC Sprint, Nordic Activity Contest (NAC) — 1296 MHz, Nordic Activity Contest (NAC) — 144 MHz, Nordic Activity Contest (NAC) — 432 MHz, Nordic Activity Contest (NAC) — 50 MHz, New England QSO Party (NEQP), New York QSO Party (NYQP), North American QSO Party — CW, North American QSO Party — RTTY, North American QSO Party — SSB, North American Sprint — CW, North American Sprint — SSB, NRAU NAC 10 m Contest, NRAU-Baltic Contest — CW, NRAU-Baltic Contest — SSB, NTC QSO Party, Oceania DX Contest — CW, Oceania DX Contest — Phone, Ohio QSO Party (OhQP), OK CW závod (OM CW preteky), OK DX RTTY Contest, OK QRP závod — Memoriál OK1AIJ (OK QRP Contest), OK SSB závod (OM SSB preteky), OK-OM DX Contest — CW, OK-OM DX Contest — SSB, Original QRP Contest, PA-Beker Contest, PACC Contest, Pennsylvania QSO Party (PAQP), PODXS 070 Club PSKFest, PODXS 070 Club Triple Play Low Band Sprint, Polní den na VKV (III. subregionální závod), Portugal Day Contest, Preteky k výročiu SNP - Memoriál OM6SA (SNP Anniversary Contest), PRO CW Contest, QRP ARCI Holiday Spirits Homebrew Sprint, RAC Canada Winter Contest, RAEM International Contest, RDA Contest (Russian Districts Award), REF Contest (Coupe du REF) — CW, REF Contest (Coupe du REF) — SSB, REF DDFM 50 MHz Contest, RSGB 1.8 MHz Contest, RSGB 80m Autumn Series — CW, RSGB 80m Autumn Series — Data, RSGB 80m Autumn Series — SSB, RSGB 80m Club Championship — CW, RSGB 80m Club Championship — Data, RSGB 80m Club Championship — SSB, RSGB AFS Contest — CW, RSGB AFS Contest — Data, RSGB AFS Contest — SSB, RSGB Club Calls (AFS 160), RSGB International Low Power Contest, RSGB IOTA Contest, Russian 160m DX Contest - RU3AX Memorial, Russian DX Contest, Russian WW RTTY Contest, Russian YL/OM Contest, SARTG New Year RTTY Contest, Scandinavian Activity Contest — CW, Scandinavian Activity Contest — SSB, SCC RTTY Championship, School Club Roundup, SKCC QSO Party, SKCC Straight Key Sprint (SKS), SKCC Weekend Sprintathon (WES), SP DX Contest, SP DX RTTY Contest, Spanish Municipalities Contest (CME), SSB liga, Stew Perry Topband Challenge, Telegrafní závod s ručními klíči (VRK Straight Key Contest), Texas QSO Party (TQP), TRC Digi Contest, Tuesday's Telegraphy Contest (SPCWC), UBA DX Contest — CW, UBA DX Contest — SSB, UBA ON Contest — HF, UBA ON Contest — VHF, UBA PSK63 Prefix Contest, UBA Spring Contest, UK/EI DX Contest, Ukrainian DX Contest, UKSMG Summer Es Contest, UN DX Contest, USKA Helvetia Contest, VKV Provozní aktiv (OK Activity Contest VHF-UHF-SHF), WAE DX Contest — CW, WAE DX Contest — RTTY, WAE DX Contest — SSB, Wednesday Mini-Test, Weekly Phone Test (Phone Fray), Weekly RTTY Test, Winter Field Day, Worked All Germany (WAG) Contest, World Wide Digi DX Contest, World Wide Holyland Contest, Worldwide Sideband Activity Contest (WWSAC), WW PMC Contest, YO DX HF Contest, YOTA Contest, YU DX HF Contest, Zimní QRP závod na VKV (ČAV Winter VHF QRP Contest).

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
- po stažení znovu načte definice; stavový řádek ukáže souhrn,
  okno zpráv podrobnosti.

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
  ignorovaly a napočítaly o jeden násobič méně. VKV Provozní aktiv používá `includeOwn` také, ale v `index.txt`
  zůstává: bez klíče ho tyto verze počítají přesně jako dřív (bez vlastního čtverce).
  SNP Anniversary Contest používá `exchange.stages`: tyto verze by po celý závod posílaly výměnu první fáze.

Definice, která používá některý z klíčů přidaných po v0.9.0-rc1 (`workedMaritimeMobile`, `receivedEqualsSent`,
`callMatches`, `ownCallMatches`, `sentMatches`, `ownCategoryMatches`, u násobiče `countsAs`, `key` či `includeOwn`, u pole `normalize`, u sezení
`resetDupes`, u výměny `stages`), uvádí nahoře `requires: { engine: 2 }`. Aplikace, která zná nižší úroveň jazyka definic, takovou
definici odmítne (editor ukáže proč), místo aby ji počítala špatně.

Když `index-v2.txt` nejde stáhnout (například starší kopie
`contest-data` poskytovaná odjinud), aplikace se vrátí k `index.txt`.
Nový soubor, který umí načíst každá verze, patří do obou seznamů; soubor, který potřebuje
novější aplikaci, jen do `index-v2.txt` (testy kontrolují oba seznamy proti
složce).
