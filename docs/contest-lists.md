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
  goes to UserText.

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

`--columns` names the columns of `csv`, `eq` and `tsv` input. Lines starting with `#` are skipped. A file that is not
UTF-8 is read as Windows-1250.
