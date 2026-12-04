# Contest lists

Many contests need a **control list**:

- **Codes with names**, such as the districts of the OK-OM DX Contest (`APA` = Praha 1). These are the values of a
  multiplier set.
- **Calls with a number or code**, such as a club's member numbers or the district of each OK/OM call. These
  pre-fill the exchange as a [call history](call-history.md).

Both kinds use one YAML format, which is easy to edit by hand and to compare between versions. The `mcl-lists` tool
converts the files organisers publish into it.

## The format

```yaml
schemaVersion: 1
id: ok_om_districts
type: CODES                 # CODES (codes with names) or MEMBERS (calls with a number or code)
metadata:
  name: "OK-OM DX districts"
  source: "http://okomdx.crk.cz/index.php?page=CW-rules-english"
  updated: 2026-11-30
  # contests: [agcw-qrp]    # MEMBERS: the contests the list is the call history of
columns: [code, name]       # MEMBERS: [call, nr] and any further columns (name, qth…)
entries:
  - [APA, Praha 1]
  - [APB, Praha 2]
```

- One row per entry. The first column is the key (`code` or `call`). A row may leave out its trailing columns.
- A row may also be written as a mapping (`- { code: APA, name: Praha 1 }`). Comments (`#`) are allowed.
- Quote a value that starts with a zero, contains a comma, or looks like a number or `yes`/`no` (`"007"`).
- Defaults when `columns` is missing: `[code, name]` for `CODES` and `[call, nr]` for `MEMBERS`.
- **Other spellings of a code:** add an `aliases` column to a `CODES` list. It holds the other spellings,
  separated by spaces (`columns: [code, name, aliases]`, `- [NK, Norwich, NR]`). A QSO with `NR` counts as the
  multiplier `NK`. `mcl-lists check` reports an alias that is also another code or alias.

## Where a list is used

- **A multiplier set:** `valuesFile: <list>.yml` in the set's YAML reads a `CODES` list. The key is the first column,
  the label is `name`, and the other columns become attributes. CSV files (`KEY,Name`) keep working. A set using a
  YAML list is published only in `index-v2.txt`: v0.9.0-rc1 reads every values file as CSV.
- **The source of a published CSV set:** each CSV values file in `contest-data/multipliers/` has its source in
  `contest-data/lists/<set id>.yml`, with the list's name, description and source. The sets keep reading the CSV, so
  v0.9.0-rc1 still gets them. The lists are not in an index, and the updater does not download them. To change the
  values, edit the list and write the CSV again with `mcl-lists export --to csv`. A test checks that each CSV holds
  the same values as its list (a CSV row without a label counts as named by its code).
- **A call history:** a `MEMBERS` list chosen as a call history file (Settings → Contest → Call history, or a
  contest's own file). `call` becomes the call. `nr` becomes Exch1, or the second column when no column is an
  exchange. `name`, `state`, `sect`, `loc`, `cqzone` and similar columns map to N1MM's columns, and any other column
  goes to UserText. A field is not filled with a value its `validation.regex` rejects, so a member number in Exch1
  goes to the member field and not to a class field such as `QRP`.
- **The call history of particular contests (a list you make yourself):** `metadata.contests: [agcw-qrp,
  agcw-happy-new-year]` names the contests a `MEMBERS` list belongs to. The logger reads them as N1MM's `#CONTEST` lines: opening one of those contests turns the
  call history lookup on, and opening another contest turns it off (see
  [Associating a file with contests](call-history.md#associating-a-file-with-contests-contest-lines)).
- **A contest's member list (shipped with the contest data):** a definition names a `MEMBERS` list in `contest-data/multipliers/` with
  `callHistory: <list>.yml`. While the contest is open, the list is merged into the call history like an additional
  file (see [call history](call-history.md#a-contests-member-list)), so a member's number fills the exchange. The
  in-app update downloads the list with the definitions.
  A shipped list does not need `metadata.contests`: the definition already names it.

## The AGCW member list

The AGCW QRP Contest and the AGCW Happy New Year Contest give a multiplier for each AGCW member worked, and members
send their membership number. The club publishes its members at <https://www.agcw.de/wp-content/persist/Mitglieder.csv>
(semicolon-separated, UTF-8, columns `AGCW#;RUFZ;VORNAME`). The call and number of each member (no names) ship with
the contest data as `multipliers/agcw_member_list.yml`, and both definitions name it in `callHistory`, so after a
call is typed the member number fills the `mbr` field with no setup. The rows of listeners (`SWL-…`) and repeated
calls are left out. To make a newer list yourself, download the file and convert it:

```bash
curl -L -o Mitglieder.csv https://www.agcw.de/wp-content/persist/Mitglieder.csv
swift run mcl-lists convert --type MEMBERS --from csv Mitglieder.csv --id agcw_members --skip 1 \
    --delimiter ';' --columns nr,call,- --contests agcw-qrp,agcw-happy-new-year \
    --name "AGCW-DL members" --source "https://www.agcw.de/wp-content/persist/Mitglieder.csv" -o agcw_members.yml
```

`--columns nr,call,-` reads the number and the call and leaves out the first names. Then choose `agcw_members.yml` as
the contest's own call history file (**Nový závod → Call history závodu**, or **Přiřadit závodu…** in Settings →
Contest → Call history). `mcl-lists check` reports the `SWL-…` rows of listeners; they do no harm.

## Club member lists

A published member list holds **only the call and the member number** (`columns: [call, nr]`), never names or places.
The lists below ship in `contest-data/multipliers/` and the definitions name them in `callHistory`, so the member
number is filled in after a call is typed, and the in-app update downloads the lists with the definitions. Where there
is no published file to make a list from (VRK), the command below makes a local copy, which you choose as an
additional call history file (Settings → Contest → Call history).

| Club | Contests | In `contest-data/` | Make it yourself |
|---|---|---|---|
| CWops | CWT (`cwops-cwt`) | `multipliers/cwops_members.yml` | see below |
| DIG | DIG QSO Party HF and VHF, DIG Short Contests (`dig-qso-party-hf-cw`, `dig-qso-party-hf-ssb`, `dig-qso-party-vhf`, `dig-short-cw`, `dig-short-ssb`) | `multipliers/dig_member_list.yml` | [see below](#the-dig-member-list) |
| AGCW-DL | AGCW QRP Contest, Happy New Year (`agcw-qrp`, `agcw-happy-new-year`) | `multipliers/agcw_member_list.yml` | [see above](#the-agcw-member-list) |
| SKCC | Weekend Sprintathon (WES), Straight Key Sprint (SKS), Straight Key Sprint Europe (SKSE), QSO Party (`skcc-wes`, `skcc-sks`, `skcc-skse`, `skcc-qso-party`) | `multipliers/skcc_member_list.yml` | [see below](#the-skcc-and-feld-hell-lists) |
| Feld Hell Club | Feld Hell Sprints (`feld-hell-sprint`) | `multipliers/feldhell_member_list.yml` | [see below](#the-skcc-and-feld-hell-lists) |
| VRK Brno | Hlavní závod VRK, Martinský telegrafní závod, straight key contest | no | [see below](#the-vrk-member-list) |
| OK QRP klub | OK QRP závod – Memoriál OK1AIJ (`ok-qrp`) | `multipliers/okqrp_member_list.yml` | [see below](#the-ok-qrp-club-member-list) |
| European PSK Club | EPC PSK63 QSO Party (`epc-psk63-qso-party`) | `multipliers/epc_member_list.yml`, `multipliers/epc_numbers.csv` | [see below](#the-epc-member-list) |

The published lists were made on 2 December 2026 from the files named in each list's `metadata.source`.

```bash
# CWops: the roster on https://cwops.org/membership/member-roster-2/ as CSV (header row Callsign, Number)
curl -L -o cwops.csv "https://docs.google.com/spreadsheets/d/1Ew8b1WAorFRCixGRsr031atxmS0SsycvmOczS_fDqzc/export?format=csv"
swift run mcl-lists convert --type MEMBERS --from csv cwops.csv --select "Callsign=call,Number=nr" --id cwops_members \
    --name "CWops member numbers" --source "https://cwops.org/membership/member-roster-2/" --updated 2026-11-30 \
    -o contest-data/multipliers/cwops_members.yml
# SKCC: https://www.skccgroup.com/search/skcclist.txt, `|`-separated (skccnr|call|name|city|state|ccnr|mbrdate);
# the number keeps its C/T/S suffix, a former call is marked /SK or /EX
curl -L -o skcclist.txt https://www.skccgroup.com/search/skcclist.txt
swift run mcl-lists convert --type MEMBERS --from csv --delimiter '|' skcclist.txt --select "call,skccnr=nr" \
    --id skcc_members --name "SKCC member numbers" --source "https://www.skccgroup.com/search/skcclist.txt" -o skcc_members.yml
# Feld Hell Club: the member list linked from https://sites.google.com/site/feldhellclub/Home/membership, as CSV
curl -L -o feldhell.csv "https://docs.google.com/spreadsheets/d/1gJ-gCte2VM9wuDnregBrsnHtxBxk_Umr9RdoxqYu8QE/export?format=csv"
swift run mcl-lists convert --type MEMBERS --from csv feldhell.csv --select "CALLSIGN=call,FHC#=nr" \
    --id feldhell_members --name "Feld Hell Club member numbers" -o feldhell_members.yml
```

### The SKCC and Feld Hell lists

The contest definitions (`skcc-wes`, `skcc-sks`, `skcc-skse`, `skcc-qso-party`, `feld-hell-sprint`) score correctly
without any list: they recognise a member by the number typed in the exchange. The lists
`multipliers/skcc_member_list.yml` and `multipliers/feldhell_member_list.yml` only **fill in the member number** after
you type a call; the definitions name them in `callHistory`, so this works after the in-app update with nothing to
set up. The SKCC number keeps its C/T/S suffix (`1234T`, `77C`). The Feld Hell number is written as it is sent, without
the `FH` prefix and leading zeros (`FH0042` is `42`). Rows of silent keys (the SKCC calls with an `/SK` or `/EX`
suffix, the Feld Hell rows with a date in the `SK` column) and repeated calls are left out.

To make a newer list yourself:

1. Download the roster (the `curl` lines above), or save the club's page as CSV.
2. Convert it. `--clean` is for hand-kept rosters: a cell with several calls (`OS2AD (ON2AD, OO2AD …)`) becomes one
   row per call with the same number, and a cell with no call (`RESERVED`, blank) leaves the row out. Without it, a
   dirty row stays as it is and `mcl-lists check` reports it. The SKCC file is machine-made, so it needs no cleaning.

   ```bash
   swift run mcl-lists convert --type MEMBERS --from csv --delimiter '|' skcclist.txt --select "call,skccnr=nr" \
       --id skcc_members --contests skcc-wes,skcc-sks,skcc-skse,skcc-qso-party --name "SKCC member numbers" -o skcc_members.yml
   swift run mcl-lists convert --type MEMBERS --from csv feldhell.csv --select "CALLSIGN=call,FHC#=nr" --clean \
       --id feldhell_members --contests feld-hell-sprint --name "Feld Hell Club member numbers" -o feldhell_members.yml
   perl -pi -e 's/, FH0*(\d+)\]$/, "$1"]/' feldhell_members.yml
   swift run mcl-lists check skcc_members.yml feldhell_members.yml
   ```

   The `perl` line turns the Feld Hell numbers (`FH0042`) into the number that is sent (`42`), which the exchange
   check accepts.

3. Choose the file as the contest's call history: **Nový závod → Call history závodu** for the contest, or
   **Přiřadit závodu…** in Settings → Contest → Call history. With `--contests` the list is turned on in those
   contests only (see [call history](call-history.md#associating-a-file-with-contests-contest-lines)).
4. Run the conversion again when you want newer data; the file is replaced.

`mcl-lists check` still reports a call that appears under two numbers and a call with a `/SK` or `/EX` suffix (a
former call); keep or delete those rows as you like.

### The VRK member list

The three contests of the Veterán Radio Klub (VRK) Brno — Hlavní závod VRK, Martinský telegrafní závod and the
straight key contest — recognise a member by the received exchange itself (`VRK` + member number, typed as one word:
`VRK023`), so they score correctly without any list. The club keeps its roster as a spreadsheet for its members and
publishes no file, so there is no list in `contest-data/`. To have the member numbers filled in after a call is typed, export the roster as CSV
(columns `čl. číslo`, `Call`, `pozn.`) and convert it to calls and numbers, then put `VRK` and three digits in front of
each number:

```bash
swift run mcl-lists convert --type MEMBERS --from csv vrk.csv --select "Call=call,čl. číslo=nr" --id vrk_roster \
    --contests vrk-main,vrk-martinsky,vrk-straight-key --name "VRK member numbers" -o vrk_roster.yml
perl -pi -e 's/, "(\d+)"\]$/sprintf(", \"VRK%03d\"]", $1)/e' vrk_roster.yml
swift run mcl-lists check vrk_roster.yml
```

Choose `vrk_roster.yml` as the contest's own call history file (**Nový závod → Call history závodu**); the number
then fills the `exch` field. The note column (`†`, `x` for a cancelled membership) is left out, so delete those rows
by hand if you do not want them prefilled; a row with two calls is reported by `mcl-lists check`.

### The DIG member list

The contests of the Diplom Interessen Gruppe (DIG) — the DIG QSO Party HF (CW and SSB), the DIG QSO Party VHF and the
DIG Short Contests — recognise a member by the number in the `mbr` field (leave it empty for a non-member), so they
score correctly without any list; leading zeros do not matter (`0042` is member 42). The club's list
(<https://diplom-interessen-gruppe.info/fileadmin/downloads/DIGLISTE.csv>) also holds names and other details;
only the call and the number ship, as `multipliers/dig_member_list.yml`, which the five definitions name in
`callHistory`, so the number is filled in after a call is typed. The rows of listeners (`SWL DL` and similar), a row
without a call and repeated calls are left out. To make a newer list yourself, download the file and keep only the
number and the call. The file has no header row and 16 comma-separated columns; the third is the DIG number and the
fourth the call:

```bash
curl -L -o DIGLISTE.csv https://diplom-interessen-gruppe.info/fileadmin/downloads/DIGLISTE.csv
swift run mcl-lists convert --type MEMBERS --from csv DIGLISTE.csv --id dig_members \
    --columns -,-,nr,call,-,-,-,-,-,-,-,-,-,-,-,- \
    --contests dig-qso-party-hf-cw,dig-qso-party-hf-ssb,dig-qso-party-vhf,dig-short-cw,dig-short-ssb \
    --name "DIG member numbers" --source "https://diplom-interessen-gruppe.info/fileadmin/downloads/DIGLISTE.csv" \
    -o dig_members.yml
swift run mcl-lists check dig_members.yml
```

Choose `dig_members.yml` as the contest's own call history file (**Nový závod → Call history závodu**); the number
then fills the `mbr` field. `mcl-lists check` reports the rows of listeners (`SWL DL` and similar) and the calls that
appear under more than one number; delete them by hand if you do not want them prefilled.

### The OK QRP club member list

The OK QRP contest (Memoriál OK1AIJ) recognises a member by the member number in the received exchange (its own
field `nr`, typed as `012`, not `FCR/012`), so it scores correctly without any list. The club publishes its roster on
[okqrp.fud.cz/members.html](http://okqrp.fud.cz/members.html) with names; only the call and the number ship, as
`multipliers/okqrp_member_list.yml`, which the definition names in `callHistory`, so the number is filled in after a
call is typed. A call listed twice (two numbers) keeps its first row. To make a newer list yourself, download the
page, take the roster rows (number, call and name separated by tabs), convert them to calls and numbers without the
names and pad each number to three digits:

```bash
curl -sL http://okqrp.fud.cz/members.html | iconv -f windows-1250 -t utf-8 | grep -E $'^[0-9]+\t' > okqrp.tsv
swift run mcl-lists convert --type MEMBERS --from tsv okqrp.tsv --columns nr,call,- --id okqrp_members \
    --contests ok-qrp --name "OK QRP club member numbers" -o okqrp_members.yml
perl -pi -e 's/, "(\d+)"\]$/sprintf(", \"%03d\"]", $1)/e' okqrp_members.yml
swift run mcl-lists check okqrp_members.yml
```

Choose `okqrp_members.yml` as the contest's own call history file (**Nový závod → Call history závodu**); the number
then fills the `nr` field. The roster includes inactive members; a call listed twice (two numbers) is reported by
`mcl-lists check`, so delete the extra row by hand.

### The EPC member list

The EPC PSK63 QSO Party is open to EPC members only, and both stations exchange the five-digit EPC number. The club
publishes the register on [epcqso.com/epc-members-list](https://epcqso.com/epc-members-list/) (EPC number and call
sign, silent keys marked). Two files ship with the contest data, both made from it on 4 December 2026:

- `multipliers/epc_member_list.yml`, a call history that fills the number after a call is typed (a slashed zero in a
  call is written `0`; silent keys and repeated calls are left out);
- `multipliers/epc_numbers.csv` with `epc_numbers.yaml`, a closed set of every issued number. The definition counts a
  multiplier only for a number on it; a number that is not on the list is flagged as unknown and the QSO still scores
  its points. A short number is padded to five digits (`123` is `00123`).

The pairing of a number with a call is not checked, and a member who joined after the snapshot is flagged until the
list is updated. The classes of the contest are not scored by the definition: the 12 hour classes (the 12 highest-scoring
UTC clock hours count) are scored as a 24 hour entry, and the youth (YM) multi-operator classes change no points. The
current rules name no SWL class.

## `mcl-lists`

```bash
# a CSV list (KEY,Name) → CODES
swift run mcl-lists convert --type CODES --from csv districts.csv --id ok_om_districts \
    --name "OK-OM DX districts" --description "District codes" --source "http://okomdx.crk.cz/" -o ok_om_districts.yml
# a CALL=CODE database (the OK-OM DX database, DXLog database files) → MEMBERS
swift run mcl-lists convert --type MEMBERS --from eq OK-OM_db.txt --id okom_calls --columns call,district -o okom_calls.yml
# an N1MM call history file → MEMBERS (the !!Order!! line names the columns; Exch1 becomes nr)
swift run mcl-lists convert --type MEMBERS --from n1mm AGCW.txt --id agcw_members -o agcw_members.yml
# back to CSV (the values file of a set) or N1MM call history
swift run mcl-lists export --to csv contest-data/lists/lz_districts.yml -o contest-data/multipliers/lz_districts.csv
swift run mcl-lists export --to n1mm okom_calls.yml -o okom_calls.txt
# check: empty or repeated keys, calls that do not look like calls
swift run mcl-lists check ok_om_districts.yml okom_calls.yml
```

Input formats of `convert --from`:

| Format | Lines |
|---|---|
| `csv` | `KEY,Name,…` (quotes `"…"` allowed) |
| `n1mm` | N1MM call history: `!!Order!!,Call,…` then the rows (`,` or `;`) |
| `eq` | `CALL=CODE` |
| `tsv` | tab-separated columns |

`--columns` names the columns of `csv`, `eq` and `tsv` input. A column named `-` is left out, and the key column
(`code` or `call`) comes first in the list wherever it is in the input. `--delimiter <char>` sets the separator of
`csv` and `tsv` input (`';'`, `'|'`, `tab`). `--skip <n>` skips the first `n` lines, such as a header row.
`--contests <id,…>` writes `metadata.contests`. Lines starting with `#` are skipped, and so is a byte order mark. A file that is not
UTF-8 is read as Windows-1250.

- A quoted `csv` cell may span several lines (a spreadsheet export).
- `--select Header=column,…` reads a file with a header row: the first row holding all the named headers (case and
  extra spaces do not matter) is the header, the rows above it are skipped, and only those columns are kept, in the
  given order and under the given names (`--select "Callsign=call,Number=nr"`; a bare `call` keeps its name). Use
  it to leave out names and addresses.
- A row repeated word for word is kept once.
- `--clean` (`MEMBERS`): reads the key column as free text and keeps only the calls in it: `OS2AD (ON2AD, OO2AD …)`
  gives three rows with the same other columns, `RESERVED`, `n/a` and blank cells give none.

## The EU PSK areas list (EU PSK DX Contest)

The EU Area codes of the European PSK Club (`EU.OM.PM`, sent as `EUOMPM`) are listed in the club's
[euareas.xls](https://eupsk.club/documents/euareas.xls). The published set `eu_psk_areas` holds edition 5-01 of the
list (updated 6 January 2026, 7,516 areas): `multipliers/eu_psk_areas.csv` is its values file, and the source list in
the common format is `lists/eu_psk_areas.yml` (columns `code`, `name`). The code is written without dots, in
capitals. The set is enumerable, so the expected codes and the area names are known, and a code that is not in the
list (a newer area) still counts when it is 2-8 letters or digits.

For a newer edition build the set yourself:

1. Download `euareas.xls` and open it in Excel or Numbers. Choose the sheet **Europe** (header cells `Prefix`,
   `EPC Name`, `Native Name`, coordinates, `EPC Code`) and export it as **CSV**. The tool reads no `.xls` file.
2. Convert it:

   ```bash
   swift run mcl-lists epc-areas Europe.csv
   ```

   A CSV with `;` between the cells (a Czech or German export) needs `--delimiter ';'`. The code is written without
   dots, in capitals (`EUOMPM`), with `name` (EPC Name) and `prefix` as the other columns. A row without a valid code
   (2-6 letters or digits) or with a repeated one is left out and listed. Seven and a half thousand areas convert and
   load in under a second.
3. The command writes two files into `~/Library/Application Support/MacContestLogger/local-multipliers/`
   (`MCL_DATA_DIR` or `--out-dir <folder>` choose another folder): `eu_psk_areas.yml` (the list, format as
   above) and `eu_psk_areas.yaml` (the set, `enumerable: true`). Restart the logger, or reopen the contest.

The folder `local-multipliers` holds your own multiplier sets. The logger reads it after the published sets, so a
set with the same id replaces the published one; the update of contest data never touches it. Delete the two files to
return to the published set.
