# Server závodů: návrh

Tato stránka popisuje plánovaný **server závodů**: službu, ze které MacContestLogger bere kalendář závodů, aktualizace
definic závodů a kontrolní seznamy. Je to návrhový dokument pro přispěvatele; aplikace ho zatím nepoužívá. Datový
model popsaný níže existuje v balíčku jako knihovna `MCLContestCalendar` a crawler jako nástroj `mcl-calendar` (viz
[Crawler](#crawler-mcl-calendar)); klient v aplikaci je navazující práce (viz [Rozdělení práce](#rozdělení-práce)).

## Cíle

- Jeden **kalendář** radioamatérských závodů v jednom datovém modelu bez ohledu na to, z jakého zdroje záznam pochází.
- U každého konání závodu: název, pořadatel, termín v UTC, odkaz na podmínky a jejich verze, kód (exchange),
  násobiče, kategorie, definice závodu, která ho loguje, a jeho kontrolní seznamy.
- **Pravidelné procházení zdrojů**, které zachytí nové závody, změněné termíny a změněné podmínky a stáhne kontrolní
  seznamy tam, kde je pořadatelé zveřejňují (ve [společném formátu seznamů](contest-lists.md)).
- **Rozhraní pro aplikaci**: okno kalendáře, aktualizace definic a seznamů, upozornění na změnu podmínek závodu.
- **K uživatelům se nic nedostane bez kontroly.** Procházení změny jen navrhuje; schvaluje je člověk.

## Architektura

Server není běžící program. Je to plánovaná úloha, která zapisuje statické soubory; ty se kontrolují a zveřejňují
stejně jako dnes definice závodů.

1. **Procházení (plánovaná úloha).** Workflow GitHub Actions spouští crawler jednou týdně (a na vyžádání). Každý zdroj
   má adaptér, který převede to, co zdroj zveřejňuje, na záznamy kalendáře (`ContestEvent`). Adaptéry pracují nad
   staženými bajty, takže každý se testuje offline na uložených vzorcích.
2. **Sloučení.** Záznamy všech zdrojů se sjednotí (`CalendarMerge`): jedna událost na jedno konání závodu, všechny
   zdroje zůstanou uvedené, rozpory se vypíšou.
3. **Kontrola.** Kalendář se zkontroluje (`ContestCalendar.problems()`). Chyba úlohu zastaví.
4. **Porovnání.** Nový kalendář se porovná se zveřejněným (`CalendarChanges`): přidané, odebrané a změněné události
   a události, jejichž podmínky se změnily.
5. **Návrh.** Když se cokoli změnilo, úloha otevře pull request do `contest-data/`. Jeho popis vypíše změny, rozpory
   mezi zdroji a události se změněnými podmínkami (každá je signál, že definice závodu možná potřebuje úpravu).
6. **Kontrola a zveřejnění.** Správce porovná pull request s podmínkami pořadatelů, opraví, co je špatně, a sloučí ho.
   Sloučení je zveřejnění: aplikace čte `contest-data/` z větve `main`, stejně jako dnešní aktualizace definic.

Crawler nikdy nepushuje do `main` a nikdy neupravuje definici závodu. Změněný dokument podmínek jen vztyčí příznak;
definice se mění ručně ve vlastním pull requestu.

## Zdroje

| Zdroj (id) | Co dává | Jak se čte | Uvedení zdroje |
|---|---|---|---|
| Vlastní stránky pořadatelů (`organiser`) | Podmínky, jejich verze a hash, seznamy | Při každém procházení stránky podmínek a soubory seznamů uvedené v `sources.json` | Contest organisers |
| Kalendář UA9QCQ (`ua9qcq`) | Ruské a regionální závody: termíny, pásma, druhy provozu, odkazy na podmínky | Při každém procházení stránka kalendáře | UA9QCQ contest calendar |
| Kalendář WA7BNM (`wa7bnm`) | První sada termínů kalendáře | Jednou, z exportovaného souboru (`mcl-calendar seed`) | WA7BNM Contest Calendar |
| Záznamy správce (`maintainer`) | Opravy a rozhodnutí | Ručně, v pull requestu | — |

### Počáteční naplnění

První kalendář se jednorázově naplní z exportu kalendáře uloženého do souboru (iCalendar, RSS nebo HTML tabulka)
příkazem `mcl-calendar seed` (viz [Jednorázové naplnění kalendáře](#jednorázové-naplnění-kalendáře)); naplnění není
součástí plánované úlohy a nic nestahuje. Jeho záznamy nesou zdroj `wa7bnm` s označením „WA7BNM Contest Calendar“
a zůstávají v kalendáři i při dalším procházení; crawler k nim doplní podmínky pořadatelů a záznamy kalendáře UA9QCQ.

### Kalendář UA9QCQ

Kalendář závodů UA9QCQ uvádí ruské a regionální závody. Crawler čte jeho stránku jednou týdně se stejně ohleduplným
stahováním jako každý jiný požadavek a každý záznam zapíše se zdrojem `ua9qcq`.

### Vlastní stránky pořadatelů

Stránka podmínek závodu je autoritou pro jeho termín i podmínky, proto je hlavním zdrojem. Crawler:

- čte jen stránky podmínek a soubory seznamů uvedené v `contest-data/calendar/sources.json` (žádné procházení
  celých webů);
- ukládá jen **SHA-256 dokumentu podmínek**, den, kdy ho poprvé uviděl, a verzi, kterou uvádí pořadatel, ne kopie
  podmínek; údaje, které kalendář potřebuje (termíny, pásma, druhy provozu, krátké shrnutí vlastními slovy), dávají
  kalendářové zdroje a správce;
- každou událost propojí s jejími podmínkami a uvede pořadatele.

### Každý zdroj

- Každý zdroj je v kalendáři uvedený s krátkým popisem (`terms`: co je to za zdroj a jak se čte) a označením
  `attribution`. Kontrola odmítne zdroj bez nich.
- Adaptér se vypne odebráním jeho zdroje ze `sources.json`; jeho záznamy pak z kalendáře odejdou, jak vypadnou
  z okna nebo je nahradí jiné zdroje.

## Datový model

Model je knihovna `MCLContestCalendar` (jen Foundation, aby ji mohl sdílet crawler i aplikace). Zveřejněný soubor je
`calendar.json`:

```json
{
  "schemaVersion" : 1,
  "generatedAt" : "2026-12-01T06:00:00Z",
  "sources" : [
    {
      "id" : "organiser",
      "name" : "Organisers' own pages",
      "url" : "https://github.com/ok1xoe/MacContestLogger",
      "terms" : "Public rules pages, read politely, linked and attributed.",
      "attribution" : "Contest organisers"
    }
  ],
  "events" : [
    {
      "id" : "example-dx-cw-20261128",
      "name" : "Example DX Contest, CW",
      "organiser" : "Example Radio Club",
      "sponsor" : "Example Magazine",
      "intervals" : [ { "start" : "2026-11-28T00:00:00Z", "end" : "2026-11-30T00:00:00Z" } ],
      "recurrence" : { "frequency" : "annual", "month" : 11, "weekday" : "SAT", "ordinal" : -1,
                       "fullWeekend" : true, "startTime" : "0000", "durationMinutes" : 2880,
                       "text" : "Last full weekend of November" },
      "modes" : [ "CW" ],
      "bands" : [ "10m", "15m", "160m", "20m", "40m", "80m" ],
      "categories" : [ "SO-AB-HIGH", "SO-AB-LOW" ],
      "exchange" : "RST + zone",
      "multipliers" : "Zones and countries per band",
      "rules" : { "url" : "https://example.org/rules", "version" : "2026",
                  "sha256" : "…64 hex digits…", "checkedOn" : "2026-11-01" },
      "definitionId" : "example-dx-cw",
      "lists" : [ { "id" : "example_zones", "kind" : "CODES", "url" : "https://example.org/zones.yml" } ],
      "sources" : [ { "source" : "organiser", "url" : "https://example.org/rules", "retrievedOn" : "2026-11-01" } ]
    }
  ]
}
```

(Skutečný soubor má jeden klíč na řádek; příklad je zhuštěný.)

| Pole | Význam |
|---|---|
| `id` | Stabilní slug konání: normalizovaný název a den začátku v UTC (`cq-ww-dx-cw-20261128`) |
| `name`, `organiser`, `sponsor` | Jak je uvádějí podmínky |
| `intervals` | Provozní doby v UTC, začátek včetně, konec bez; u závodu v etapách jich je víc |
| `recurrence` | Jak se závod opakuje (`once`, `weekly`, `monthly`, `annual`, `irregular`; měsíc, den v týdnu, n-tý nebo poslední, celý víkend, začátek, délka, znění zdroje). Jen informace: termíny jsou vždy v `intervals` |
| `modes`, `bands` | Názvy jako v definicích závodů (`CW`, `SSB`, `FT8`; `160m`, `2m`, `70cm`) |
| `categories` | Soutěžní kategorie, jak je pojmenovávají podmínky |
| `exchange`, `multipliers` | Krátké shrnutí vlastními slovy |
| `rules` | Odkaz na podmínky, verze pořadatele, SHA-256 dokumentu, den kontroly |
| `definitionId` | Definice v `contest-data/contests/`, která závod loguje |
| `lists` | Kontrolní seznamy (`CODES` nebo `MEMBERS`) ve společném formátu seznamů, s hashem, je-li znám |
| `sources` | Všechny zdroje, ze kterých událost pochází: id zdroje, vlastní id ve zdroji, stránka, den načtení |

### Stabilní JSON

- `encoded()` zapisuje kanonické bajty: seřazené klíče, seřazené seznamy bez duplicit, události podle začátku a id,
  koncový nový řádek. Stejný obsah dá stejné bajty, takže procházení, které nic nového nenajde, nic nezmění, a diff
  pull requestu ukazuje přesně to, co se změnilo.
- Časy se zapisují jako `yyyy-MM-ddTHH:mm:ssZ`; cokoli jiného (místní čas, posun) se při čtení odmítne.
- Chybějící hodnoty a prázdné seznamy se vynechávají; `intervals` a `sources` se zapisují vždy.

### Verze schématu

- `schemaVersion` se kontroluje dřív, než se čte cokoli dalšího. Čtenář novější verzi odmítne se srozumitelnou
  chybou, místo aby hádal.
- Přidání nepovinného pole verzi **nemění**: čtenáři klíče, které neznají, přeskočí.
- Odebrání nebo přejmenování pole či změna jeho významu verzi **zvýší**. Producent pak zveřejňuje i starou verzi
  (`calendar.json` pro verzi 1, `calendar-v2.json` pro verzi 2) tak dlouho, dokud ji čtou vydané aplikace, stejně
  jako to u definic dělají `index.txt` a `index-v2.txt`.

### Slučování zdrojů

`CalendarMerge.merge(events, priority:)`:

- Dva záznamy jsou **totéž konání**, když se jejich intervaly překrývají (pouhé dotknutí konců se nepočítá) a buď oba
  odkazují na stejnou definici závodu, nebo žádný neodkazuje na jinou a jejich **normalizované názvy** jsou shodné.
- Normalizovaný název je v latince (azbuka přepsaná), bez diakritiky, malými písmeny, bez interpunkce, letopočtů,
  pořadových čísel a výplňových slov (`the`, `contest`, `annual`, `and`), `world wide` a `worldwide` jako `ww`:
  „The 57th CQ World Wide DX Contest, CW 2026“ a „CQ WW DX CW“ jsou totéž.
- Záznamy se dvěma různými definicemi se nikdy nesloučí; CW a SSB víkend téhož roku zůstanou oddělené, protože se
  liší jejich názvy.
- Jednotlivá hodnota (název, pořadatel, termín, podmínky, definice…) se vezme z nejautoritativnějšího záznamu, který
  ji má, podle pořadí id zdrojů v `priority`. Seznamy se sjednotí. Všechny `SourceRef` zůstanou.
- Kde se záznamy rozcházejí v **termínu**, **podmínkách** (URL, verze, hash) nebo **definici**, nahlásí se rozpor
  s hodnotou každého zdroje. Rozpory jdou do pull requestu ke kontrole.
- Sloučená událost si ponechá id svého nejautoritativnějšího záznamu, takže jakmile má správce pro událost vlastní
  záznam, její id se už nemění.
- Výsledek nezávisí na pořadí vstupu.

Pořadí priority (`priority` v `sources.json`): záznamy správce, stránky pořadatelů, kalendář UA9QCQ, počáteční
naplnění.

### Kontrola

`ContestCalendar.problems()` hlásí chyby (kalendář se nezveřejní) a varování (jdou do kontroly):

- chyby: nepodporovaná `schemaVersion`; zdroj bez slug id, názvu, http(s) URL, `terms` nebo označení; duplicitní id;
  událost bez slug id, názvu, termínu nebo zdroje; interval, který končí dřív, než začne; překrývající se intervaly
  jedné události; nemožné hodnoty opakování; URL podmínek nebo seznamu, které není http(s); hash, který není SHA-256;
  den, který není `yyyy-MM-dd`; událost odkazující na zdroj, který kalendář neuvádí;
- varování: interval delší než 16 dní; druh provozu nebo pásmo, které definice závodů neznají.

## Změny podmínek a kontrola před zveřejněním

- Každá událost nese **verzi** podmínek tak, jak ji uvádí pořadatel, a **SHA-256** dokumentu podmínek. Pořadatel ne
  vždy změní číslo verze; hash zachytí jakoukoli změnu.
- Procházení, které najde jiný hash, událost v pull requestu označí („podmínky se změnily“) s odkazem na podmínky
  a definicí závodu podle `definitionId`.
- Správce si nové podmínky přečte. Pokud se změnilo bodování, kód nebo násobiče, upraví definici závodu ve vlastním
  pull requestu. Pull request kalendáře jen aktualizuje hash a den kontroly.
- Nic se nezveřejňuje automaticky: žádné sloučení bez kontroly a crawler nemá právo pushovat do `main`.
- Aplikace se o změně dozví až po sloučení a pak může uživatele upozornit (viz [Rozdělení práce](#rozdělení-práce)).

## Rozhraní pro aplikaci

Rozhraní tvoří statické soubory ve zveřejněném `contest-data/` (stejné místo a stejný přenos jako aktualizace definic;
surové soubory z větve `main`):

| Soubor | Obsah |
|---|---|
| `calendar/calendar.json` | Kalendář: události od jednoho měsíce zpět po třináct měsíců dopředu |
| `index-v2.txt` a soubory v něm uvedené | Definice závodů, sady násobičů, seznamy (beze změny) |
| `multipliers/<seznam>.yml` | Kontrolní seznamy ve společném formátu seznamů (beze změny) |

- Aplikace se ptá s `If-None-Match` (ETag) a stahuje jen při změně souboru, nejvýš jednou denně nebo na žádost
  uživatele.
- Změny si klient spočítá sám (`CalendarChanges.between` uloženým a novým kalendářem), takže zvláštní koncový bod
  pro změny není potřeba.
- `calendar/` není uvedený v `index.txt` ani `index-v2.txt`: vydané verze by stahovaly soubor, který nepoužívají.

Kdyby byl někdy potřeba běžící server (vyhledávání, odběry podle uživatele), servíroval by stejný JSON:

| Požadavek | Odpověď |
|---|---|
| `GET /v1/calendar?from=2026-12-01&to=2027-01-01` | `calendar.json` zúžený na události překrývající okno |
| `GET /v1/events/{id}` | `{ "schemaVersion": 1, "event": { … } }` |
| `GET /v1/changes?since=2026-11-01` | `{ "added": [ … ], "removed": [ … ], "changed": [ { "id": …, "fields": [ … ] } ] }` |

## Hosting

**Doporučení: statické soubory v repozitáři, generované plánovanou úlohou a zveřejněné sloučením zkontrolovaného pull
requestu.** Servírované z `main` (jako dnes definice); GitHub Pages nebo příloha vydání je mohou později zrcadlit,
pokud bude potřeba CDN nebo stálá adresa mimo repozitář.

Proč ne běžící server:

- **Kontrola je vestavěná.** Pull request je ten schvalovací krok, na který se ptají otevřené otázky; server by
  potřeboval vlastní schvalování, účty a záznam o změnách.
- **Nic k provozování.** Žádný stroj, databáze, certifikáty, hlídání dostupnosti ani náklady; GitHub soubory
  servíruje s cachováním a ETagy.
- **Bezpečnost.** Na požadavky neběží žádný kód, takže není co napadnout; crawler běží v krátké úloze bez jiného
  tajemství než tokenu, kterým otevírá pull requesty.
- **Historie a návrat.** Každý zveřejněný stav je commit; špatnou změnu lze vrátit jako jakoukoli jinou.
- **Stejná cesta jako dnes.** Aplikace už stahuje `contest-data/` z `main`; kalendář přidává soubor, ne protokol.
- **Velikost dat.** Rok závodů je několik stovek událostí, hluboko pod megabajtem JSON.

Cenou je zpoždění: změna se k uživatelům dostane po týdenním procházení a kontrole, což odpovídá podmínkám závodů
zveřejňovaným týdny až měsíce předem. Závod zrušený na poslední chvíli lze kdykoli vyřešit ručním pull requestem.

Crawler bude v tomto repozitáři (sdílí model i CI) jako spustitelný cíl s vlastním plánovaným workflow. Přístup do
sítě je omezený na tento workflow; testy používají jen uložené vzorky.

## Crawler (`mcl-calendar`)

Crawler je spustitelný program `mcl-calendar` nad knihovnou `MCLCalendarCrawler` (adaptéry, ohleduplné stahování,
průběh procházení) a `MCLContestCalendar` (model). Jeho soubory jsou v `contest-data/calendar/`:

| Soubor | Obsah |
|---|---|
| `sources.json` | Zdroje, jejich priorita při slučování a stránky podmínek a seznamy pořadatelů (udržuje se ručně) |
| `calendar.json` | Zveřejněný kalendář (zapisuje ho procházení a naplnění) |
| `staged-lists/<id>.yml` | Seznamy stažené od pořadatelů, převedené do společného formátu, ke kontrole |
| `fetch-state.json` | `ETag` a `Last-Modified` každé adresy pro podmíněné požadavky dalšího procházení |

### Příkazy

```bash
swift run mcl-calendar crawl [--data contest-data/calendar] [--summary summary.md] [--dry-run]
swift run mcl-calendar seed <export.ics|.rss|.html> [--source wa7bnm] [--dry-run]
swift run mcl-calendar check [calendar.json]
```

- `crawl` přečte všechny zdroje, sloučí je, zkontroluje podmínky a seznamy pořadatelů, ověří výsledek a zapíše
  soubory výše. Vypíše souhrn změn (Markdown): přidané, odebrané a změněné události, události se změněnými
  podmínkami (s odkazem na podmínky a definicí ke kontrole), rozpory při slučování, připravené seznamy, varování
  kontroly a poznámky ke stahování; plánovaný workflow ho použije jako popis pull requestu. Kalendář s chybou se
  nezapíše (návratový kód 1).
- `seed` jednou naimportuje export kalendáře z místního souboru (viz níže).
- `check` zkontroluje soubor kalendáře a řekne, zda je v kanonickém tvaru (při chybě návratový kód 1).
- `--now <yyyy-MM-dd>` nastaví den běhu (pro zopakování procházení); `MCL_INERT_NETWORK=1` síť vypne.

### `sources.json`

Příklad je v [anglické verzi](../contest-server.md#sourcesjson); pole:

- `sources[].adapter`: `organiser` (položky `organisers`), `ua9qcq` (jeho `pages`, při každém procházení) nebo
  `seed` (nikdy se nestahuje; plní ho `mcl-calendar seed`). Jejich `name`, `url`, `terms` a `attribution` se zapíšou
  do kalendáře.
- `organisers[]`: jeden závod, jehož podmínky se kontrolují. Platí pro každou událost v okně, která uvádí jeho
  `definitionId` nebo jejíž normalizovaný název se shoduje s `name` nebo některým z `aliases`; taková událost dostane
  odkaz na podmínky, hash a verzi, definici, pořadatele a seznamy. Položka bez odpovídající události se nestahuje.
- `lists[]`: zveřejněný seznam. `from` je `yaml` (už ve společném formátu) nebo formát `mcl-lists convert` (`csv`,
  `n1mm`, `eq`, `tsv`) s jeho volbami (`columns`, `delimiter`, `skip`, `select`). Převedený seznam se uloží do
  `staged-lists/<id>.yml` (přepíše se jen při změně položek) a položka `lists` události nese jeho SHA-256.
  Zveřejnění připraveného seznamu v `contest-data/multipliers/` je samostatný, kontrolovaný krok.

### Co procházení dělá

1. Přečte každou stránku `ua9qcq`. Záznamy stránky, kterou se nepodařilo přečíst (chyba, `robots.txt`,
   `304 Not Modified`) nebo která najednou nedá žádný záznam (změněné rozvržení), se převezmou ze zveřejněného
   kalendáře, takže nedostupný zdroj kalendář nikdy nevyprázdní. Záznamy zdrojů, které se neprocházejí (naplnění,
   záznamy správce), zůstávají vždy.
2. Sloučí záznamy pomocí `CalendarMerge` podle pořadí `priority` a vyřadí události mimo okno (výchozí 31 dní zpět,
   400 dní dopředu).
3. Pro každou položku `organisers` s odpovídající událostí stáhne dokument podmínek a zapíše jeho SHA-256, verzi,
   kterou uvádí (`Version 2.1`, `Rev. 3`, `Last updated 2026-03-01`, `Редакция от …`), a den, kdy se hash objevil
   poprvé (`checkedOn`). U HTML stránky se hash počítá z viditelného textu se sloučenými mezerami, takže změněný
   skript, počítadlo nebo vzhled není změnou podmínek; ostatní dokumenty (PDF) se hashují bajt po bajtu. Stáhne
   a připraví seznamy.
4. Ověří kalendář a porovná ho se zveřejněným (`CalendarChanges`).
5. Zapíše soubory. Nezměněná událost si ponechá své dny a `generatedAt` se mění jen s obsahem, takže procházení,
   které nic nového nenajde, zapíše stejné bajty.

### Ohleduplné stahování

Veškerý přístup k síti jde přes `PoliteFetcher` s jediným transportem pro skutečné požadavky, který používá jen
spustitelný program (testy používají falešný transport a uložené vzorky, nikdy síť):

- `robots.txt` každého serveru se čte jednou za procházení; vlastní skupina crawleru (`MacContestLogger-calendar`)
  má přednost před `*`, rozhoduje nejdelší odpovídající pravidlo. Chybějící soubor (4xx) povoluje vše; chyba
  serveru nebo nedostupný soubor server pro dané procházení zakáže.
- Mezi dvěma požadavky na jeden server nejméně `minimumIntervalSeconds` (výchozí 5, zveřejněná konfigurace 10),
  včetně `robots.txt`.
- Podmíněné požadavky s `If-None-Match` / `If-Modified-Since` z `fetch-state.json`.
- `User-Agent: MacContestLogger-calendar (+https://github.com/ok1xoe/MacContestLogger)`, časový limit 30 sekund,
  nejvýš 8 MB na dokument.
- Žádné opakování: neúspěšný požadavek se uvede v souhrnu a procházení pokračuje; po odpovědi `429` nebo `5xx`
  se server do konce procházení nechá být.
- Stahují se jen adresy ze `sources.json`; odkazy se nesledují.

### Plánovaný workflow

`.github/workflows/calendar-crawl.yml` běží každé pondělí (a na vyžádání ze záložky Actions). Sestaví
`mcl-calendar`, spustí `crawl` na výchozí větvi a když se změnil `calendar.json` nebo připravený seznam, commitne
změny `contest-data/calendar/` do větve `bot/calendar-update` a otevře pull request (nebo aktualizuje otevřený)
se souhrnem změn jako popisem. Nikdy nepushuje do `main`; zveřejnění je sloučení toho pull requestu po kontrole.
Workflow potřebuje v nastavení repozitáře volbu „Allow GitHub Actions to create and approve pull requests“. Pull
request otevřený tokenem workflow sám nespustí CI; spustí ho zavření a znovuotevření (nebo push opravy).

### Jednorázové naplnění kalendáře

Naplnění se spouští ručně, jednou, ze souboru uloženého předem; nic se nestahuje:

```bash
swift run mcl-calendar seed ~/Downloads/contests.ics --dry-run   # nejdřív si prohlédnout souhrn
swift run mcl-calendar seed ~/Downloads/contests.ics             # zapsat contest-data/calendar/calendar.json
swift run mcl-calendar check
```

- Formát se pozná z obsahu: iCalendar (`VEVENT` se `SUMMARY`, `DTSTART`, `DTEND` nebo `DURATION`; časy v UTC,
  plovoucí, s `TZID` i celodenní), RSS, jehož položky uvádějí časy jako `0000Z, Nov 28 to 2400Z, Nov 29` nebo
  `1900Z-2030Z, Dec 2` (několik spojených `and`), nebo HTML tabulka s odkazem nesoucím název závodu a časy ve stejném
  tvaru. Data bez roku dostanou rok nejbližší datu kanálu nebo dni běhu.
- Záznamy se zapíší se zdrojem `wa7bnm` (označení „WA7BNM Contest Calendar“; jiný nakonfigurovaný zdroj přes
  `--source`) a sloučí se se stávajícím kalendářem; řádky, které nejdou přečíst, uvede souhrn.
- Výsledek commitnout ve vlastním pull requestu; další procházení doplní podmínky pořadatelů a záznamy UA9QCQ.

## Licence a uvádění zdrojů

- Soubor kalendáře se zveřejňuje s repozitářem (GPL-3.0), pokud jde o naši práci: strukturu, shrnutí vlastními slovy,
  sloučení.
- Termíny a odkazy závodů jsou fakta převzatá z podmínek pořadatelů, každé s odkazem a uvedením zdroje.
- Každý zdroj nese své `attribution` a aplikace ho uvádí všude, kde zobrazuje jeho záznamy.

## Rozdělení práce

**MCL-180 (tento tiket)** — návrh a model:

- tento dokument;
- knihovna `MCLContestCalendar`: model, kanonický JSON se `schemaVersion`, slučování s rozpory, kontrola, zjišťování
  změn, testy jen na syntetických datech.

**MCL-181 — crawler** (viz [Crawler](#crawler-mcl-calendar)):

- spustitelný program `mcl-calendar` nad `MCLContestCalendar` (`crawl`, `seed`, `check`): adaptéry pro stránky
  pořadatelů, kalendář UA9QCQ a export pro počáteční naplnění, každý testovaný na uložených vzorcích;
- seznam zdrojů a konfigurace procházení jednotlivých závodů (URL podmínek, URL seznamů)
  v `contest-data/calendar/sources.json`;
- hashování podmínek, stahování seznamů a jejich převod do společného formátu (`mcl-lists convert`);
- ohleduplné stahování: `robots.txt`, omezení četnosti na server, podmíněné požadavky, popisný `User-Agent`;
- plánovaný workflow, který otevře pull request se souhrnem změn, rozpory a změnami podmínek;
- první `calendar/calendar.json` vznikne naplněním a prvním procházením, zkontrolovaný v jejich pull requestech.

**MCL-182 — API a klient v MCL:**

- stahování `calendar/calendar.json` (ETag, nejvýš denně, vypnuté s `MCL_INERT_NETWORK`);
- okno kalendáře: nadcházející závody podle data, filtry podle pásma a druhu provozu, odkaz na podmínky, otevření
  odpovídající definice, uvedení zdrojů;
- nabídka aktualizace definice a seznamu, když událost kalendáře odkazuje na novější definici nebo seznam, než je
  místní;
- upozornění, když se změní termín nebo podmínky závodu, který uživatel sleduje nebo pro který má deník
  (z `CalendarChanges`).
