# Server závodů: návrh

Tato stránka popisuje plánovaný **server závodů**: službu, ze které MacContestLogger bere kalendář závodů, aktualizace
definic závodů a kontrolní seznamy. Je to návrhový dokument pro přispěvatele; aplikace ho zatím nepoužívá. Datový
model popsaný níže existuje v balíčku jako knihovna `MCLContestCalendar`; crawler a klient v aplikaci jsou navazující
práce (viz [Rozdělení práce](#rozdělení-práce)).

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

## Zdroje a jejich podmínky

| Zdroj | Co dává | Na jakém základě | Stav |
|---|---|---|---|
| Vlastní stránky pořadatelů | Podmínky, termíny, seznamy | Veřejné stránky podmínek čtené ohleduplně, s odkazem a uvedením zdroje | Hlavní zdroj |
| WA7BNM Contest Calendar | Termíny a odkazy většiny KV/VKV závodů | Jen s písemnou dohodou s vlastníkem | Nepoužívá se, dokud není dohoda |
| Ruský kalendář závodů | Ruské a regionální závody | Až po prověření jeho podmínek; požádat vlastníka | Zatím nevybrán |
| Záznamy správce | Opravy a rozhodnutí | Vlastní práce | Nejvyšší priorita |

### WA7BNM Contest Calendar

WA7BNM Contest Calendar (contestcalendar.com, Bruce Horn, WA7BNM) je nejúplnější kalendář závodů. Jeho podmínky
užití (stránka `terms.php` webu, přečtená v prosinci 2026) říkají:

- stránky webu se nesmí kopírovat do jiného webu;
- obsah webu **nesmí procházet, sledovat ani kopírovat žádný softwarový robot, spider ani jiný automatický
  prostředek**, kromě toho, co podmínky výslovně dovolují, nebo s písemným svolením vlastníka;
- ICS feed lze načíst do kalendářové aplikace **pro osobní potřebu**;
- RSS feed lze zobrazit jako omezený kalendář na webu klubu nebo jiné neziskové organizace, označený
  „WA7BNM Contest Calendar“ a s odkazem na web;
- část dat **může být autorům závodního softwaru dostupná v XML nebo JSON**, podle uvážení vlastníka a na základě
  písemné dohody;
- odkazy na web jsou dovolené, když jsou označené „WA7BNM Contest Calendar“.

Důsledky pro tento návrh:

- Crawler **nečte contestcalendar.com** v žádné podobě (stránky, RSS ani ICS), dokud nebude písemná dohoda.
  Stahování RSS nebo ICS pro sestavení našeho kalendáře není osobní potřeba ani zobrazení na webu klubu.
- Správná cesta je ta, kterou podmínky nabízejí: **požádat vlastníka o dohodu o datech** pro závodní software. Pokud ji
  udělí, stane se z ní zdroj `wa7bnm` s uvedením zdroje a četností, které dohoda požaduje; datum a rozsah dohody se
  zapíšou do pole `terms` zdroje.
- Bez dohody smí aplikace na kalendář WA7BNM jen **odkazovat**, s označením „WA7BNM Contest Calendar“.

### Ruský kalendář závodů

Tiket uvádí „ruský kalendář závodů“, aniž by ho jmenoval; kandidáty jsou kalendář portálu cqcontest.ru a kalendář
ruské národní organizace (SRR). Jejich podmínky pro tento dokument **prověřené nejsou**. Dokud nebudou, platí stejné
opatrné pravidlo: žádný automatický přístup, požádat vlastníka, používat jen to, co je nabídnuté k dalšímu použití,
s uvedením zdroje.

### Vlastní stránky pořadatelů

Stránka podmínek závodu je autoritou pro jeho termín i podmínky, proto je hlavním zdrojem. Crawler:

- čte jen stránky podmínek a soubory seznamů uvedené v kalendáři (žádné procházení celých webů);
- respektuje `robots.txt`, posílá popisný `User-Agent` s kontaktní adresou, mezi požadavky na jeden server čeká
  alespoň několik sekund a používá podmíněné požadavky (`If-None-Match`, `If-Modified-Since`);
- ukládá jen **SHA-256 dokumentu podmínek** a údaje, které kalendář potřebuje (termíny, pásma, druhy provozu,
  krátké shrnutí vlastními slovy), ne kopie podmínek;
- každou událost propojí s jejími podmínkami a uvede pořadatele.

### Obecná pravidla pro každý zdroj

- Každý zdroj je v kalendáři uvedený se svými `terms` (základ pro jeho použití: svolení, licence, veřejná stránka
  pořadatele) a označením `attribution`. Kontrola odmítne zdroj bez nich.
- Termíny jsou fakta, ale jejich sbírka může být chráněná (v EU zvláštním právem pořizovatele databáze), takže
  kalendář třetí strany se bez svolení nikdy nekopíruje vcelku.
- Pokud vlastník zdroje nesouhlasí, jeho adaptér se vypne a jeho záznamy z kalendáře zmizí při dalším procházení.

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

Pořadí priority: záznamy správce, stránky pořadatelů, potom kalendáře třetích stran, které se smějí používat.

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

## Licence a uvádění zdrojů

- Soubor kalendáře se zveřejňuje s repozitářem (GPL-3.0), pokud jde o naši práci: strukturu, shrnutí vlastními slovy,
  sloučení.
- Termíny a odkazy závodů jsou fakta převzatá z podmínek pořadatelů, každé s odkazem a uvedením zdroje.
- Data kalendářů třetích stran se přebírají jen za podmínek jejich vlastníků; každý zdroj nese své `terms`
  a `attribution` a aplikace uvádí zdroj všude, kde zobrazuje jeho záznamy.

## Rozdělení práce

**MCL-180 (tento tiket)** — návrh a model:

- tento dokument;
- knihovna `MCLContestCalendar`: model, kanonický JSON se `schemaVersion`, slučování s rozpory, kontrola, zjišťování
  změn, testy jen na syntetických datech.

**MCL-181 — crawler:**

- spustitelný cíl `mcl-calendar` nad `MCLContestCalendar`: adaptéry zdrojů (nejdřív stránky pořadatelů; kalendář
  třetí strany jen s písemnou dohodou), každý testovaný na uložených vzorcích;
- seznam zdrojů a jejich podmínek a konfigurace procházení jednotlivých událostí (URL podmínek, URL seznamů)
  v `contest-data/calendar/`;
- hashování podmínek, stahování seznamů a jejich převod do společného formátu (`mcl-lists`);
- ohleduplné stahování: `robots.txt`, omezení četnosti na server, podmíněné požadavky, popisný `User-Agent`;
- plánovaný workflow, který otevře pull request se souhrnem změn, rozpory a změnami podmínek;
- první `calendar/calendar.json`, zkontrolovaný ručně.

**MCL-182 — API a klient v MCL:**

- stahování `calendar/calendar.json` (ETag, nejvýš denně, vypnuté s `MCL_INERT_NETWORK`);
- okno kalendáře: nadcházející závody podle data, filtry podle pásma a druhu provozu, odkaz na podmínky, otevření
  odpovídající definice, uvedení zdrojů;
- nabídka aktualizace definice a seznamu, když událost kalendáře odkazuje na novější definici nebo seznam, než je
  místní;
- upozornění, když se změní termín nebo podmínky závodu, který uživatel sleduje nebo pro který má deník
  (z `CalendarChanges`).
