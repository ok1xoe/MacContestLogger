# Kontrolní seznamy závodů

Řada závodů potřebuje **kontrolní seznam**:

- **Kódy s názvy**, třeba okresy OK-OM DX Contestu (`APA` = Praha 1). Jsou to hodnoty sady násobičů.
- **Značky s číslem nebo kódem**, třeba členská čísla klubu nebo okres každé značky OK/OM. Předvyplňují výměnu jako
  [call history](call-history.md).

Oba druhy mají jeden formát YAML, který se snadno upravuje ručně a dobře se porovnávají jeho verze. Nástroj
`mcl-lists` do něj převádí soubory, které zveřejňují pořadatelé.

## Formát

```yaml
schemaVersion: 1
id: ok_om_districts
type: CODES                 # CODES (kódy s názvy) nebo MEMBERS (značky s číslem nebo kódem)
metadata:
  name: "OK-OM DX districts"
  source: "http://okomdx.crk.cz/index.php?page=CW-rules-english"
  updated: 2026-11-30
  # contests: [agcw-qrp]    # MEMBERS: závody, jejichž call history seznam je
columns: [code, name]       # MEMBERS: [call, nr] a případně další sloupce (name, qth…)
entries:
  - [APA, Praha 1]
  - [APB, Praha 2]
```

- Jeden řádek = jedna položka. První sloupec je klíč (`code` nebo `call`). Řádek může vynechat sloupce na konci.
- Řádek lze zapsat i jako mapu (`- { code: APA, name: Praha 1 }`). Komentáře (`#`) jsou povolené.
- Hodnotu, která začíná nulou, obsahuje čárku nebo vypadá jako číslo či `yes`/`no`, dejte do uvozovek (`"007"`).
- Bez `columns` platí `[code, name]` pro `CODES` a `[call, nr]` pro `MEMBERS`.
- **Jiné zápisy kódu:** seznam `CODES` může mít sloupec `aliases` s dalšími zápisy kódu oddělenými mezerou
  (`columns: [code, name, aliases]`, `- [NK, Norwich, NR]`). Spojení s `NR` se počítá jako násobič `NK`.
  `mcl-lists check` ohlásí alias, který je zároveň jiným kódem nebo aliasem.

## Kde se seznam použije

- **Sada násobičů:** `valuesFile: <seznam>.yml` v YAML sady načte seznam `CODES`. Klíč je první sloupec, popisek
  `name` a ostatní sloupce jsou atributy. Soubory CSV (`KLÍČ,Název`) fungují dál. Sada se seznamem YAML se zveřejňuje
  jen v `index-v2.txt`, protože v0.9.0-rc1 čte každý soubor hodnot jako CSV.
- **Zdroj zveřejněné sady CSV:** každý soubor hodnot CSV v `contest-data/multipliers/` má zdroj v
  `contest-data/lists/<id sady>.yml` s názvem, popisem a zdrojem seznamu. Sady dál čtou CSV, takže je v0.9.0-rc1
  dostává i nadále. Seznamy nejsou v žádném indexu a aktualizace je nestahuje. Hodnoty se mění v seznamu a CSV se
  z něj znovu zapíše příkazem `mcl-lists export --to csv`. Test hlídá, že každé CSV obsahuje stejné hodnoty jako jeho
  seznam (řádek CSV bez popisku se počítá jako pojmenovaný svým kódem).
- **Call history:** seznam `MEMBERS` vybraný jako soubor call history (Nastavení → Závod → Call history, nebo vlastní
  soubor závodu). `call` je značka. `nr` jde do Exch1, a když žádný sloupec není výměna, jde tam druhý sloupec.
  `name`, `state`, `sect`, `loc`, `cqzone` a podobné sloupce odpovídají sloupcům N1MM a každý další jde do UserText.
  Pole se nevyplní hodnotou, kterou jeho `validation.regex` odmítne, takže členské číslo z Exch1 jde do pole člena,
  a ne do pole třídy, jako je `QRP`.
- **Call history určitých závodů (vlastní seznam):** `metadata.contests: [agcw-qrp, agcw-happy-new-year]` pojmenuje závody, ke kterým
  seznam `MEMBERS` patří. Logger je čte jako řádky `#CONTEST` z N1MM: otevření některého z těchto závodů dohledávání
  v call history zapne a otevření jiného závodu ho vypne (viz
  [Přiřazení souboru k závodům](call-history.md#přiřazení-souboru-k-závodům-řádky-contest)).
- **Seznam členů závodu (dodaný s daty závodů):** definice jmenuje seznam `MEMBERS` v `contest-data/multipliers/` klíčem
  `callHistory: <seznam>.yml`. Dokud je závod otevřený, seznam se přimíchá do call history jako další soubor (viz
  [call history](call-history.md#seznam-členů-závodu)), takže číslo člena vyplní výměnu. Aktualizace v aplikaci
  seznam stáhne spolu s definicemi.
  Dodaný seznam nepotřebuje `metadata.contests`: jmenuje ho už definice.

## Seznam členů AGCW

AGCW QRP Contest a AGCW Happy New Year Contest dávají násobič za každého spojeného člena AGCW a členové posílají své
členské číslo. Klub zveřejňuje své členy na <https://www.agcw.de/wp-content/persist/Mitglieder.csv> (oddělené
středníkem, UTF-8, sloupce `AGCW#;RUFZ;VORNAME`). Značka a číslo každého člena (bez jmen) jsou součástí dat závodů jako
`multipliers/agcw_member_list.yml` a obě definice ho jmenují v `callHistory`, takže po zadání značky se číslo člena
vyplní do pole `mbr` bez jakéhokoli nastavení. Řádky posluchačů (`SWL-…`) a opakované značky jsou vynechané. Novější
seznam si uděláte sami: soubor stáhněte a převeďte:

```bash
curl -L -o Mitglieder.csv https://www.agcw.de/wp-content/persist/Mitglieder.csv
swift run mcl-lists convert --type MEMBERS --from csv Mitglieder.csv --id agcw_members --skip 1 \
    --delimiter ';' --columns nr,call,- --contests agcw-qrp,agcw-happy-new-year \
    --name "AGCW-DL members" --source "https://www.agcw.de/wp-content/persist/Mitglieder.csv" -o agcw_members.yml
```

`--columns nr,call,-` načte číslo a značku a křestní jména vynechá. Pak `agcw_members.yml` vyberte jako vlastní soubor
call history závodu (**Nový závod → Call history závodu** nebo **Přiřadit závodu…** v Nastavení → Závod → Call
history). `mcl-lists check` ohlásí řádky posluchačů `SWL-…`; nevadí.

## Seznamy členů klubů

Zveřejněný seznam členů obsahuje **jen značku a členské číslo** (`columns: [call, nr]`), nikdy jména ani místa.
Seznamy níže jsou v `contest-data/multipliers/` a definice je jmenují v `callHistory`, takže se po zadání značky vyplní
členské číslo a aktualizace v aplikaci je stáhne spolu s definicemi. Kde není zveřejněný soubor, z něhož by se seznam
dal vyrobit (VRK), uděláte si příkazem níže vlastní kopii a vyberete ji jako další soubor call history (Nastavení →
Závod → Call history).

| Klub | Závody | V `contest-data/` | Vlastní kopie |
|---|---|---|---|
| CWops | CWT (`cwops-cwt`) | `multipliers/cwops_members.yml` | viz níže |
| DIG | DIG QSO Party HF a VHF, DIG Short Contests (`dig-qso-party-hf-cw`, `dig-qso-party-hf-ssb`, `dig-qso-party-vhf`, `dig-short-cw`, `dig-short-ssb`) | `multipliers/dig_member_list.yml` | [viz níže](#seznam-členů-dig) |
| AGCW-DL | AGCW QRP Contest, Happy New Year (`agcw-qrp`, `agcw-happy-new-year`) | `multipliers/agcw_member_list.yml` | [viz výše](#seznam-členů-agcw) |
| SKCC | Weekend Sprintathon (WES), Straight Key Sprint (SKS), Straight Key Sprint Europe (SKSE), QSO Party (`skcc-wes`, `skcc-sks`, `skcc-skse`, `skcc-qso-party`) | `multipliers/skcc_member_list.yml` | [viz níže](#seznamy-skcc-a-feld-hell) |
| Feld Hell Club | Feld Hell Sprints (`feld-hell-sprint`) | `multipliers/feldhell_member_list.yml` | [viz níže](#seznamy-skcc-a-feld-hell) |
| VRK Brno | Hlavní závod VRK, Martinský telegrafní závod, závod s ručními klíči | ne | [viz níže](#seznam-členů-vrk) |
| OK QRP klub | OK QRP závod – Memoriál OK1AIJ (`ok-qrp`) | `multipliers/okqrp_member_list.yml` | [viz níže](#seznam-členů-ok-qrp-klubu) |
| European PSK Club | EPC PSK63 QSO Party (`epc-psk63-qso-party`) | `multipliers/epc_member_list.yml`, `multipliers/epc_numbers.csv` | [viz níže](#seznam-členů-epc) |

Zveřejněné seznamy vznikly 2. prosince 2026 ze souborů uvedených v `metadata.source` každého seznamu.

Příkazy (`curl` a `mcl-lists convert`) jsou v [anglické stránce](../contest-lists.md#club-member-lists): CWops
`--select "Callsign=call,Number=nr"`; SKCC a Feld Hell viz následující oddíl.

### Seznamy SKCC a Feld Hell

Definice závodů (`skcc-wes`, `skcc-sks`, `skcc-skse`, `skcc-qso-party`, `feld-hell-sprint`) se bez seznamu počítají
správně: člena poznají podle čísla zadaného ve výměně. Seznamy `multipliers/skcc_member_list.yml` a
`multipliers/feldhell_member_list.yml` jen **předvyplní členské číslo** po zadání značky; definice je jmenují v
`callHistory`, takže to po aktualizaci v aplikaci funguje bez nastavování. Číslo SKCC si nechává příponu C/T/S (`1234T`,
`77C`). Číslo Feld Hell je zapsané tak, jak se posílá, bez předpony `FH` a úvodních nul (`FH0042` je `42`). Řádky
zesnulých (značky SKCC s příponou `/SK` nebo `/EX`, řádky Feld Hell s datem ve sloupci `SK`) a opakované značky jsou
vynechané.

Novější seznam si uděláte sami:

1. Stáhněte seznam (řádky `curl` v [anglické stránce](../contest-lists.md#club-member-lists)) nebo uložte stránku
   klubu jako CSV.
2. Převeďte ho. `--clean` je pro ručně vedené seznamy: buňka s více značkami (`OS2AD (ON2AD, OO2AD …)`) se rozdělí na
   řádek pro každou značku se stejným číslem a buňka bez značky (`RESERVED`, prázdná) řádek vyřadí. Bez něj zůstane
   špinavý řádek, jak je, a ohlásí ho `mcl-lists check`. Soubor SKCC je strojový, čištění nepotřebuje.

   ```bash
   swift run mcl-lists convert --type MEMBERS --from csv --delimiter '|' skcclist.txt --select "call,skccnr=nr" \
       --id skcc_members --contests skcc-wes,skcc-sks,skcc-skse,skcc-qso-party --name "SKCC member numbers" -o skcc_members.yml
   swift run mcl-lists convert --type MEMBERS --from csv feldhell.csv --select "CALLSIGN=call,FHC#=nr" --clean \
       --id feldhell_members --contests feld-hell-sprint --name "Feld Hell Club member numbers" -o feldhell_members.yml
   perl -pi -e 's/, FH0*(\d+)\]$/, "$1"]/' feldhell_members.yml
   swift run mcl-lists check skcc_members.yml feldhell_members.yml
   ```

   Řádek s `perl` změní čísla Feld Hell (`FH0042`) na číslo, které se posílá (`42`) a které kontrola výměny přijme.

3. Soubor vyberte jako call history závodu: **Nový závod → Call history závodu**, nebo **Přiřadit závodu…** v
   Nastavení → Závod → Call history. S `--contests` se seznam zapne jen v těchto závodech (viz
   [call history](call-history.md)).
4. Chcete-li novější data, převod zopakujte; soubor se přepíše.

`mcl-lists check` dál ohlásí značku pod dvěma čísly a značku s příponou `/SK` nebo `/EX` (bývalá značka); řádky
nechte, nebo smažte.

### Seznam členů VRK

Tři závody Veterán Radio Klubu (VRK) Brno — Hlavní závod VRK, Martinský telegrafní závod a Telegrafní závod s ručními
klíči — poznají člena přímo z přijatého kódu (`VRK` + členské číslo, zapsané jako jedno slovo: `VRK023`), takže se
správně počítají i bez seznamu. Klub vede seznam členů jako tabulku pro své členy a žádný soubor nezveřejňuje, takže v `contest-data/` seznam není. Aby se
členské číslo vyplnilo po zadání značky, vyexportujte tabulku jako CSV (sloupce `čl. číslo`, `Call`, `pozn.`),
převeďte ji na značky a čísla a před každé číslo doplňte `VRK` a tři číslice:

```bash
swift run mcl-lists convert --type MEMBERS --from csv vrk.csv --select "Call=call,čl. číslo=nr" --id vrk_roster \
    --contests vrk-main,vrk-martinsky,vrk-straight-key --name "VRK member numbers" -o vrk_roster.yml
perl -pi -e 's/, "(\d+)"\]$/sprintf(", \"VRK%03d\"]", $1)/e' vrk_roster.yml
swift run mcl-lists check vrk_roster.yml
```

`vrk_roster.yml` vyberte jako vlastní soubor call history závodu (**Nový závod → Call history závodu**); číslo pak
vyplní pole `exch`. Sloupec poznámek (`†`, `x` = zrušené členství) se vynechá, takže tyto řádky případně smažte ručně;
řádek se dvěma značkami ohlásí `mcl-lists check`.

### Seznam členů DIG

Závody Diplom Interessen Gruppe (DIG) — DIG QSO Party HF (CW a SSB), DIG QSO Party VHF a DIG Short Contests — poznají
člena podle čísla v poli `mbr` (u nečlena zůstane prázdné), takže se správně počítají i bez seznamu; na úvodních
nulách nezáleží (`0042` je člen 42). Seznam klubu
(<https://diplom-interessen-gruppe.info/fileadmin/downloads/DIGLISTE.csv>) obsahuje i jména a další údaje;
dodává se jen značka a číslo jako `multipliers/dig_member_list.yml`, který pět definic jmenuje v `callHistory`, takže
se číslo vyplní po zadání značky. Řádky posluchačů (`SWL DL` apod.), řádek bez značky a opakované značky jsou
vynechané. Novější seznam si uděláte sami: stáhněte soubor a nechte z něj jen číslo a značku. Soubor nemá řádek záhlaví a má 16 sloupců oddělených čárkou; třetí je číslo DIG a čtvrtý značka:

```bash
curl -L -o DIGLISTE.csv https://diplom-interessen-gruppe.info/fileadmin/downloads/DIGLISTE.csv
swift run mcl-lists convert --type MEMBERS --from csv DIGLISTE.csv --id dig_members \
    --columns -,-,nr,call,-,-,-,-,-,-,-,-,-,-,-,- \
    --contests dig-qso-party-hf-cw,dig-qso-party-hf-ssb,dig-qso-party-vhf,dig-short-cw,dig-short-ssb \
    --name "DIG member numbers" --source "https://diplom-interessen-gruppe.info/fileadmin/downloads/DIGLISTE.csv" \
    -o dig_members.yml
swift run mcl-lists check dig_members.yml
```

`dig_members.yml` vyberte jako vlastní soubor call history závodu (**Nový závod → Call history závodu**); číslo pak
vyplní pole `mbr`. `mcl-lists check` ohlásí řádky posluchačů (`SWL DL` apod.) a značky, které jsou pod více čísly;
pokud je nechcete předvyplňovat, smažte je ručně.

### Seznam členů OK QRP klubu

OK QRP závod – Memoriál OK1AIJ pozná člena podle členského čísla v přijatém kódu (vlastní pole `nr`, zapisuje se
`012`, ne `FCR/012`), takže se správně počítá i bez seznamu. Seznam členů zveřejňuje klub na
[okqrp.fud.cz/members.html](http://okqrp.fud.cz/members.html) se jmény; dodává se jen značka a číslo jako
`multipliers/okqrp_member_list.yml`, který definice jmenuje v `callHistory`, takže se číslo vyplní po zadání značky.
Značka uvedená dvakrát (dvě čísla) si nechá první řádek. Novější seznam si uděláte sami: stáhněte stránku, vyberte z ní
řádky seznamu (číslo, značka a jméno oddělené tabulátorem), převeďte je bez jmen na značky a čísla a čísla doplňte na
tři číslice:

```bash
curl -sL http://okqrp.fud.cz/members.html | iconv -f windows-1250 -t utf-8 | grep -E $'^[0-9]+\t' > okqrp.tsv
swift run mcl-lists convert --type MEMBERS --from tsv okqrp.tsv --columns nr,call,- --id okqrp_members \
    --contests ok-qrp --name "OK QRP club member numbers" -o okqrp_members.yml
perl -pi -e 's/, "(\d+)"\]$/sprintf(", \"%03d\"]", $1)/e' okqrp_members.yml
swift run mcl-lists check okqrp_members.yml
```

`okqrp_members.yml` vyberte jako vlastní soubor call history závodu (**Nový závod → Call history závodu**); číslo pak
vyplní pole `nr`. Seznam obsahuje i neaktivní členy; značku uvedenou dvakrát (dvě čísla) ohlásí `mcl-lists check`,
nadbytečný řádek smažte ručně.

### Seznam členů EPC

EPC PSK63 QSO Party je jen pro členy EPC a obě stanice si vyměňují pětimístné číslo EPC. Klub zveřejňuje seznam na
[epcqso.com/epc-members-list](https://epcqso.com/epc-members-list/) (číslo EPC a značka, silent keys jsou označené).
S daty závodu se dodávají dva soubory vytvořené z něj 4. prosince 2026:

- `multipliers/epc_member_list.yml`, call history, který po zadání značky vyplní číslo (přeškrtnutá nula ve značce se
  zapisuje jako `0`; silent keys a opakované značky jsou vynechány);
- `multipliers/epc_numbers.csv` s `epc_numbers.yaml`, uzavřená množina všech vydaných čísel. Definice počítá násobič
  jen pro číslo, které v ní je; číslo mimo seznam se označí jako neznámé a QSO si body zachová. Krátké číslo se doplní
  na pět číslic (`123` je `00123`).

Přiřazení čísla ke značce se nekontroluje a člen, který vstoupil po vytvoření seznamu, je označen, dokud se seznam
neaktualizuje. Kategorie závodu definice nepočítá: 12hodinové třídy (počítá se 12 nejlépe hodnocených hodin UTC) se
počítají jako 24hodinový deník a třídy mládeže (YM) pro více operátorů body nemění. Platná pravidla třídu SWL
neuvádějí.

## `mcl-lists`

```bash
# seznam CSV (KLÍČ,Název) → CODES
swift run mcl-lists convert --type CODES --from csv okresy.csv --id ok_om_districts \
    --name "OK-OM DX districts" --description "District codes" --source "http://okomdx.crk.cz/" -o ok_om_districts.yml
# databáze ZNAČKA=KÓD (databáze OK-OM DX, databáze DXLog) → MEMBERS
swift run mcl-lists convert --type MEMBERS --from eq OK-OM_db.txt --id okom_calls --columns call,district -o okom_calls.yml
# soubor call history N1MM → MEMBERS (řádek !!Order!! pojmenuje sloupce; Exch1 se stane nr)
swift run mcl-lists convert --type MEMBERS --from n1mm AGCW.txt --id agcw_members -o agcw_members.yml
# zpět do CSV nebo call history N1MM
swift run mcl-lists export --to csv contest-data/lists/lz_districts.yml -o contest-data/multipliers/lz_districts.csv
swift run mcl-lists export --to n1mm okom_calls.yml -o okom_calls.txt
# kontrola: prázdné nebo opakované klíče, značky, které nevypadají jako značky
swift run mcl-lists check ok_om_districts.yml okom_calls.yml
```

Vstupní formáty `convert --from`:

| Formát | Řádky |
|---|---|
| `csv` | `KLÍČ,Název,…` (uvozovky `"…"` povolené) |
| `n1mm` | call history N1MM: `!!Order!!,Call,…` a pak řádky (`,` nebo `;`) |
| `eq` | `ZNAČKA=KÓD` |
| `tsv` | sloupce oddělené tabulátorem |

`--columns` pojmenuje sloupce vstupu `csv`, `eq` a `tsv`. Sloupec pojmenovaný `-` se vynechá a klíčový sloupec
(`code` nebo `call`) je v seznamu první, ať je ve vstupu kdekoli. `--delimiter <znak>` nastaví oddělovač vstupu `csv`
a `tsv` (`';'`, `'|'`, `tab`). `--skip <n>` přeskočí prvních `n` řádků, například záhlaví. `--contests <id,…>` zapíše
`metadata.contests`. Řádky začínající `#` se přeskočí, stejně jako značka pořadí bajtů (BOM). Soubor, který není
v UTF-8, se čte jako Windows-1250.

- Buňka vstupu `csv` v uvozovkách může mít víc řádků (export z tabulky).
- `--select Hlavička=sloupec,…` čte soubor s řádkem hlaviček: hlavičkou je první řádek, který obsahuje všechny
  jmenované hlavičky (na velikosti písmen a mezerách nezáleží), řádky nad ním se přeskočí a zůstanou jen tyto
  sloupce v daném pořadí a pod danými jmény (`--select "Callsign=call,Number=nr"`; samotné `call` si jméno nechá).
  Tak se vynechají jména a adresy.
- Řádek opakovaný slovo od slova zůstane jednou.
- `--clean` (`MEMBERS`): čte klíčový sloupec jako volný text a nechá jen značky v něm: `OS2AD (ON2AD, OO2AD …)` dá tři
  řádky se stejnými ostatními sloupci, `RESERVED`, `n/a` a prázdné buňky žádný.

## Seznam oblastí EU PSK (EU PSK DX Contest)

Kódy oblastí EU Area Evropského PSK klubu (`EU.OM.PM`, odesílané jako `EUOMPM`) jsou v klubovém souboru
[euareas.xls](https://eupsk.club/documents/euareas.xls). Zveřejněná sada `eu_psk_areas` obsahuje vydání 5-01 seznamu
(aktualizace 6. ledna 2026, 7 516 oblastí): `multipliers/eu_psk_areas.csv` je její soubor hodnot a zdrojový seznam ve
společném formátu je `lists/eu_psk_areas.yml` (sloupce `code`, `name`). Kód se zapisuje bez teček velkými
písmeny. Sada je vyjmenovatelná, takže jsou známé očekávané kódy i názvy oblastí, a kód, který v seznamu není (novější
oblast), se počítá dál, pokud má 2-8 písmen nebo číslic.

Pro novější vydání sestavte sadu u sebe:

1. Stáhněte `euareas.xls` a otevřete ho v Excelu nebo Numbers. Vyberte list **Europe** (záhlaví `Prefix`, `EPC Name`,
   `Native Name`, souřadnice, `EPC Code`) a exportujte ho jako **CSV**. Nástroj `.xls` nečte.
2. Převeďte ho:

   ```bash
   swift run mcl-lists epc-areas Europe.csv
   ```

   CSV se `;` mezi buňkami (český nebo německý export) potřebuje `--delimiter ';'`. Kód se zapíše bez teček
   velkými písmeny (`EUOMPM`) a dalšími sloupci jsou `name` (EPC Name) a `prefix`. Řádek bez platného kódu (2-6
   písmen nebo číslic) nebo s opakovaným kódem se vynechá a vypíše. Sedm a půl tisíce oblastí se převede a načte
   za méně než vteřinu.
3. Příkaz zapíše dva soubory do `~/Library/Application Support/MacContestLogger/local-multipliers/` (jinou složku
   zvolí `MCL_DATA_DIR` nebo `--out-dir <složka>`): `eu_psk_areas.yml` (seznam, formát viz výše) a
   `eu_psk_areas.yaml` (sada, `enumerable: true`). Restartujte program, nebo znovu otevřete závod.

Složka `local-multipliers` obsahuje vaše vlastní sady násobičů. Program ji čte po zveřejněných sadách, takže sada se
stejným id nahradí zveřejněnou; aktualizace dat závodů se jí nedotkne. Smažte oba soubory a vrátíte se ke zveřejněné
sadě.
