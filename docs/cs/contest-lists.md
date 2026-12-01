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
středníkem, UTF-8, sloupce `AGCW#;RUFZ;VORNAME`). Seznam není součástí dat závodů. Pro použití jako call history ho
stáhněte a převeďte jen na značky a čísla:

```bash
swift run mcl-lists convert --type MEMBERS --from csv Mitglieder.csv --id agcw_members \
    --delimiter ';' --columns nr,call,- --contests agcw-qrp,agcw-happy-new-year \
    --name "AGCW-DL members" --source "https://www.agcw.de/wp-content/persist/Mitglieder.csv" -o agcw_members.yml
```

`--columns nr,call,-` načte číslo a značku a křestní jména vynechá. Pak `agcw_members.yml` vyberte jako vlastní soubor
call history závodu (**Nový závod → Call history závodu** nebo **Přiřadit závodu…** v Nastavení → Závod → Call
history). Po zadání značky vyplní členské číslo pole `mbr` a ukáže ho i řádek call history. `mcl-lists check` ohlásí
řádky posluchačů `SWL-…`; nevadí.

## Seznamy členů klubů

Zveřejněný seznam členů obsahuje **jen značku a členské číslo** (`columns: [call, nr]`), nikdy jména ani místa.
Do `contest-data/` patří seznam jen tehdy, když ho klub zveřejňuje otevřeně; jinak si příkazem níže uděláte vlastní
kopii a vyberete ji jako další soubor call history (Nastavení → Závod → Call history).

| Klub | Závody | V `contest-data/` | Vlastní kopie |
|---|---|---|---|
| CWops | CWT (`callHistory: cwops_members.yml`) | `multipliers/cwops_members.yml` | viz níže |
| DIG | DIG QSO Party HF a VHF, DIG Short Contests (`dig-qso-party-hf-cw`, `dig-qso-party-hf-ssb`, `dig-qso-party-vhf`, `dig-short-cw`, `dig-short-ssb`) | ne | [viz níže](#seznam-členů-dig) |
| SKCC | Weekend Sprintathon (WES), Straight Key Sprint (SKS), QSO Party (`skcc-wes`, `skcc-sks`, `skcc-qso-party`) | ne | viz níže |
| Feld Hell Club | Feld Hell Sprints (`feld-hell-sprint`) | ne | viz níže |
| VRK Brno | Hlavní závod VRK, Martinský telegrafní závod, závod s ručními klíči | ne | [viz níže](#seznam-členů-vrk) |
| OK QRP klub | OK QRP závod – Memoriál OK1AIJ (`ok-qrp`) | ne | [viz níže](#seznam-členů-ok-qrp-klubu) |

Příkazy (`curl` a `mcl-lists convert`) jsou v [anglické stránce](../contest-lists.md#club-member-lists): CWops
`--select "Callsign=call,Number=nr"`, SKCC `--delimiter '|' --select "call,skccnr=nr"` (číslo si nechá příponu
C/T/S, bývalá značka má /SK nebo /EX), Feld Hell `--select "CALLSIGN=call,FHC#=nr"`. Seznam Feld Hell má pár řádků,
které nejsou jedna značka (`OS2AD (ON2AD, OO2AD …)`, `RESERVED`); `mcl-lists check` je ohlásí.

### Seznam členů VRK

Tři závody Veterán Radio Klubu (VRK) Brno — Hlavní závod VRK, Martinský telegrafní závod a Telegrafní závod s ručními
klíči — poznají člena přímo z přijatého kódu (`VRK` + členské číslo, zapsané jako jedno slovo: `VRK023`), takže se
správně počítají i bez seznamu. Klub vede seznam členů jako tabulku pro své členy; součástí dat závodů není. Aby se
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
(<https://diplom-interessen-gruppe.info/fileadmin/downloads/DIGLISTE.csv>) obsahuje i jména a další osobní údaje,
proto součástí dat závodů není. Aby se členské číslo vyplnilo po zadání značky, stáhněte ho a nechte z něj jen číslo
a značku. Soubor nemá řádek záhlaví a má 16 sloupců oddělených čárkou; třetí je číslo DIG a čtvrtý značka:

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
[okqrp.fud.cz/members.html](http://okqrp.fud.cz/members.html) se jmény, a proto součástí dat závodů není. Aby se
členské číslo vyplnilo po zadání značky, stáhněte stránku, vyberte z ní řádky seznamu (číslo, značka a jméno oddělené
tabulátorem), převeďte je bez jmen na značky a čísla a čísla doplňte na tři číslice:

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
