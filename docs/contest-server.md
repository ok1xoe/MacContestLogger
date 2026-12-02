# Contest server: design

This page describes the planned **contest server**: the service from which MacContestLogger takes its calendar of
contests, updates of contest definitions and control lists. It is a design document for contributors; nothing in
the application uses it yet. The data model described here exists as the `MCLContestCalendar` library in the
package and the crawler as the `mcl-calendar` tool (see [Crawler](#crawler-mcl-calendar)); the client in the
application is follow-up work (see [Work split](#work-split)).

## Goals

- One **calendar** of amateur radio contests in one data model, whatever source an entry came from.
- For each contest occurrence: name, organiser, dates in UTC, rules link and version, exchange, multipliers,
  categories, the contest definition that logs it and its control lists.
- A **periodic crawl** that notices new contests, changed dates and changed rules, and downloads control lists
  where organisers publish them (in the [common list format](contest-lists.md)).
- An **interface for the application**: the calendar window, updates of definitions and lists, alerts when the rules
  of a contest change.
- **Nothing reaches users unreviewed.** A crawl proposes changes; a person approves them.

## Architecture

The server is not a running program. It is a scheduled job that writes static files, reviewed and published like
the contest definitions are today.

1. **Crawl (scheduled job).** A GitHub Actions workflow runs the crawler once a week (and on demand). Each source has
   an adapter that turns what the source publishes into calendar entries (`ContestEvent`). Adapters work on
   downloaded bytes, so every adapter is tested offline on saved samples.
2. **Merge.** Entries of all sources are unified (`CalendarMerge`): one event per contest occurrence, every source
   kept, disagreements listed.
3. **Validate.** The calendar is checked (`ContestCalendar.problems()`). An error stops the job.
4. **Compare.** The new calendar is compared with the published one (`CalendarChanges`): added, removed and changed
   events, and events whose rules changed.
5. **Propose.** When anything changed, the job opens a pull request against `contest-data/`. Its description lists
   the changes, the disagreements between sources and the events whose rules changed (each a hint that a contest
   definition may need an edit).
6. **Review and publish.** The maintainer checks the pull request against the organisers' rules, fixes what is
   wrong and merges it. Merging is publishing: the application reads `contest-data/` from the `main` branch, as the
   in-app definition update does today.

The crawler never pushes to `main` and never edits a contest definition. A changed rules document only raises a
flag; the definition is changed by hand in its own pull request.

## Sources

| Source (id) | What it gives | How it is read | Attribution |
|---|---|---|---|
| Organisers' own pages (`organiser`) | Rules, their version and hash, lists | Each crawl, the rules page and list files named in `sources.json` | Contest organisers |
| UA9QCQ contest calendar (`ua9qcq`) | Russian and regional contests: dates, bands, modes, rules links | Each crawl, the calendar page | UA9QCQ contest calendar |
| WA7BNM Contest Calendar (`wa7bnm`) | The first set of dates of the calendar | Once, from an exported file (`mcl-calendar seed`) | WA7BNM Contest Calendar |
| Maintainer entries (`maintainer`) | Corrections and decisions | By hand, in a pull request | — |

### Seed

The first calendar is seeded once from a calendar export saved as a file (iCalendar, RSS or an HTML table), with
`mcl-calendar seed` (see [Seeding the calendar once](#seeding-the-calendar-once)); the seed is not part of the
scheduled job and never fetches anything. Its entries carry the source `wa7bnm` with the attribution "WA7BNM Contest
Calendar" and stay in the calendar through later crawls; the crawl adds the organisers' rules and the UA9QCQ
calendar's entries to them.

### UA9QCQ contest calendar

The UA9QCQ contest calendar lists Russian and regional contests. The crawler reads its calendar page each week,
with the same polite fetching as every other request, and records each entry with the source `ua9qcq`.

### Organisers' own pages

The rules page of a contest is the authority for its dates and rules, so it is the primary source. The crawler:

- reads only the rules pages and list files named in `contest-data/calendar/sources.json` (no crawling of whole
  sites);
- stores only the **SHA-256 of the rules document**, the day it was first seen and the version the organiser states,
  not copies of the rules; the facts the calendar needs (dates, bands, modes, a short summary in our own words) come
  from the calendar sources and the maintainer;
- links every event to its rules and names the organiser.

### Every source

- Each source is listed in the calendar with a short description (`terms`: what the source is and how it is read)
  and its `attribution` label. Validation refuses a source without them.
- An adapter can be switched off by removing its source from `sources.json`; its entries then leave the calendar
  as they pass out of the window or are replaced by other sources.

## Data model

The model is the `MCLContestCalendar` library (Foundation only, so the crawler and the application can share it).
The published file is `calendar.json`:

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

(The real file has one key per line; the example is compacted.)

| Field | Meaning |
|---|---|
| `id` | Stable slug of the occurrence: normalised name and UTC start day (`cq-ww-dx-cw-20261128`) |
| `name`, `organiser`, `sponsor` | As the rules give them |
| `intervals` | Operating periods in UTC, start inclusive, end exclusive; several for a contest in sessions |
| `recurrence` | How the contest repeats (`once`, `weekly`, `monthly`, `annual`, `irregular`; month, weekday, n-th or last, full weekend, start, duration, the source's wording). Information only: the dates are always in `intervals` |
| `modes`, `bands` | Names as in the contest definitions (`CW`, `SSB`, `FT8`; `160m`, `2m`, `70cm`) |
| `categories` | Entry categories as the rules name them |
| `exchange`, `multipliers` | A short summary in our own words |
| `rules` | Rules URL, the organiser's version, the SHA-256 of the document, the day it was checked |
| `definitionId` | The definition in `contest-data/contests/` that logs the contest |
| `lists` | Control lists (`CODES` or `MEMBERS`) in the common list format, with a hash when known |
| `sources` | Every source the event came from: source id, the source's own id, page, day read |

### Stable JSON

- `encoded()` writes canonical bytes: keys sorted, lists sorted and without duplicates, events ordered by start and
  id, a final newline. Equal content gives equal bytes, so a crawl that finds nothing new changes nothing, and the
  diff of a pull request shows exactly what changed.
- Times are written as `yyyy-MM-ddTHH:mm:ssZ`; anything else (a local time, an offset) is refused when reading.
- Absent values and empty lists are left out; `intervals` and `sources` are always written.

### Schema versions

- `schemaVersion` is checked before anything else is read. A reader refuses a newer version with a clear error
  instead of guessing.
- Adding an optional field **keeps** the version: readers ignore keys they do not know.
- Removing or renaming a field, or changing its meaning, **raises** it. The producer then publishes the old version
  alongside (`calendar.json` for version 1, `calendar-v2.json` for version 2) for as long as released applications
  read the old one, as `index.txt` and `index-v2.txt` do for definitions.

### Merging sources

`CalendarMerge.merge(events, priority:)`:

- Two entries are **the same occurrence** when their intervals overlap (touching ends do not count) and either both
  name the same contest definition, or neither names a different one and their **normalised names** are equal.
- The normalised name is Latin (Cyrillic transliterated), without diacritics, lower case, without punctuation,
  years, ordinals and filler words (`the`, `contest`, `annual`, `and`), with `world wide` and `worldwide` as `ww`:
  "The 57th CQ World Wide DX Contest, CW 2026" and "CQ WW DX CW" are the same.
- Entries naming two different definitions are never merged; the same year's CW and SSB weekends stay apart because
  their names differ.
- A single value (name, organiser, dates, rules, definition…) comes from the most authoritative entry that has it,
  by the `priority` order of source ids. Lists are united. Every `SourceRef` is kept.
- Where entries disagree on the **dates**, the **rules** (URL, version, hash) or the **definition**, a conflict is
  reported with each source's value. Conflicts go into the pull request for review.
- The merged event keeps the id of its most authoritative entry, so once the maintainer has an entry for an event,
  its id no longer changes.
- The result does not depend on the order of the input.

The priority order (`priority` in `sources.json`) is: maintainer entries, organisers' pages, the UA9QCQ calendar,
the seed.

### Validation

`ContestCalendar.problems()` reports errors (the calendar is not published) and warnings (they go into the review):

- errors: unsupported `schemaVersion`; a source without a slug id, a name, an http(s) URL, `terms` or an attribution;
  duplicate ids; an event without a slug id, a name, dates or a source; an interval that ends before it starts;
  overlapping intervals of one event; impossible recurrence values; a rules or list URL that is not http(s); a hash
  that is not a SHA-256; a day that is not `yyyy-MM-dd`; an event naming a source the calendar does not list;
- warnings: an interval longer than 16 days; a mode or band unknown to the contest definitions.

## Rules changes and review before publishing

- Each event carries the **version** of the rules as the organiser states it and the **SHA-256** of the rules
  document. The organiser does not always change a version number; the hash notices any change.
- A crawl that finds another hash marks the event in the pull request ("rules changed"), with the rules link and the
  contest definition named by `definitionId`.
- The maintainer reads the new rules. If scoring, exchange or multipliers changed, the contest definition is edited
  in its own pull request. The calendar pull request only updates the hash and the checked day.
- Nothing is published automatically: no merge without review, and the crawler has no right to push to `main`.
- The application learns about a change only after the merge, and can then alert the user (see
  [Work split](#work-split)).

## Interface for the application

The interface is a set of static files under the published `contest-data/` (the same place and the same transport as
the definition update; raw files from the `main` branch):

| File | Content |
|---|---|
| `calendar/calendar.json` | The calendar: events from one month back to thirteen months ahead |
| `index-v2.txt` and the files it lists | Contest definitions, multiplier sets, lists (unchanged) |
| `multipliers/<list>.yml` | Control lists in the common list format (unchanged) |

- The application asks with `If-None-Match` (ETag) and downloads only when the file changed, at most once a day or
  when the user asks.
- The client computes the changes itself (`CalendarChanges.between` the stored and the new calendar), so no separate
  "changes" endpoint is needed.
- `calendar/` is not listed in `index.txt` or `index-v2.txt`: released versions would download a file they do not use.

If a running server is ever needed (search, per-user subscriptions), it would serve the same JSON:

| Request | Response |
|---|---|
| `GET /v1/calendar?from=2026-12-01&to=2027-01-01` | `calendar.json` filtered to events overlapping the window |
| `GET /v1/events/{id}` | `{ "schemaVersion": 1, "event": { … } }` |
| `GET /v1/changes?since=2026-11-01` | `{ "added": [ … ], "removed": [ … ], "changed": [ { "id": …, "fields": [ … ] } ] }` |

## Hosting

**Recommendation: static files in the repository, generated by a scheduled job, published by merging a reviewed pull
request.** Served from `main` (as the definitions are today); GitHub Pages or a release asset can mirror them later
if a CDN or a stable URL outside the repository is wanted.

Why not a running server:

- **Review is built in.** A pull request is the approval step the open questions ask for; a server would need its own
  approval workflow, accounts and audit trail.
- **Nothing to operate.** No machine, no database, no certificates, no uptime to watch, no cost; GitHub serves the
  files with caching and ETags.
- **Security.** No code runs on requests, so there is nothing to attack; the crawler runs in a short-lived job with
  no secret but the token that opens pull requests.
- **History and rollback.** Every published state is a commit; a bad change is reverted like any other.
- **Same path as today.** The application already downloads `contest-data/` from `main`; the calendar adds a file,
  not a protocol.
- **Data size.** A year of contests is a few hundred events, well under a megabyte of JSON.

The cost is latency: a change reaches users after the weekly crawl and the review, which suits contest rules that
are published weeks or months ahead. A contest cancelled at short notice can be handled by a manual pull request at
any time.

The crawler lives in this repository (it shares the model and the CI), as an executable target with its own
scheduled workflow. Network access is confined to that workflow; tests use saved samples only.

## Crawler (`mcl-calendar`)

The crawler is the `mcl-calendar` executable over the `MCLCalendarCrawler` library (adapters, polite fetching, the
crawl pipeline) and `MCLContestCalendar` (the model). Its files live in `contest-data/calendar/`:

| File | Content |
|---|---|
| `sources.json` | The sources, their merge priority and the organisers' rules pages and lists (maintained by hand) |
| `calendar.json` | The published calendar (written by the crawl and the seed) |
| `staged-lists/<id>.yml` | Lists downloaded from organisers, converted to the common list format, for review |
| `fetch-state.json` | `ETag` and `Last-Modified` of each URL, for the conditional requests of the next crawl |

### Commands

```bash
swift run mcl-calendar crawl [--data contest-data/calendar] [--summary summary.md] [--dry-run]
swift run mcl-calendar seed <export.ics|.rss|.html> [--source wa7bnm] [--dry-run]
swift run mcl-calendar check [calendar.json]
```

- `crawl` reads every source, merges, checks the organisers' rules and lists, validates and writes the files above.
  It prints a change summary (Markdown): added, removed and changed events, events whose rules changed (with the
  rules link and the definition to check), merge conflicts, staged lists, validation warnings and fetch notes; the
  scheduled workflow uses it as the pull request description. A calendar with a validation error is not written
  (exit code 1).
- `seed` imports a calendar export from a local file, once (below).
- `check` validates a calendar file and says whether it is in canonical form (exit code 1 on an error).
- `--now <yyyy-MM-dd>` sets the day of the run (for reproducing a crawl); `MCL_INERT_NETWORK=1` switches the network
  off.

### `sources.json`

```json
{
  "schemaVersion": 1,
  "priority": ["maintainer", "organiser", "ua9qcq", "wa7bnm"],
  "minimumIntervalSeconds": 10,
  "pastDays": 31,
  "futureDays": 400,
  "sources": [
    { "id": "ua9qcq", "name": "UA9QCQ contest calendar", "url": "https://ua9qcq.com/",
      "terms": "Public contest calendar page, read by the scheduled crawl; entries linked and attributed.",
      "attribution": "UA9QCQ contest calendar", "adapter": "ua9qcq", "pages": ["https://ua9qcq.com/"] }
  ],
  "organisers": [
    { "name": "CQ World Wide DX Contest, CW", "aliases": ["CQ WW DX CW"], "definitionId": "cq-ww-cw",
      "organiser": "CQ Magazine", "rules": "https://www.cqww.com/rules.htm",
      "lists": [ { "id": "example_zones", "kind": "CODES", "url": "https://example.org/zones.csv", "from": "csv",
                   "columns": "code,name" } ] }
  ]
}
```

- `sources[].adapter`: `organiser` (the `organisers` entries), `ua9qcq` (its `pages`, each crawl) or `seed` (never
  fetched; filled by `mcl-calendar seed`). Their `name`, `url`, `terms` and `attribution` are written to the
  calendar.
- `organisers[]`: one contest whose rules are checked. It applies to every event in the window that names its
  `definitionId` or whose normalised name equals `name` or one of `aliases`; such an event gets the rules link, the
  hash and version, the definition, the organiser and the lists. An entry without a matching event is not fetched.
- `lists[]`: a published list. `from` is `yaml` (already in the common list format) or an `mcl-lists convert`
  format (`csv`, `n1mm`, `eq`, `tsv`) with its options (`columns`, `delimiter`, `skip`, `select`). The converted
  list is staged in `staged-lists/<id>.yml` (rewritten only when its entries change) and the event's `lists` entry
  carries its SHA-256. Publishing a staged list in `contest-data/multipliers/` is a separate, reviewed step.

### What a crawl does

1. Reads each `ua9qcq` page. Entries of a page that could not be read (an error, `robots.txt`, `304 Not Modified`)
   or that suddenly yields no entries (a changed layout) are kept from the published calendar, so an unreachable
   source never empties the calendar. Entries of sources that are not crawled (the seed, maintainer entries) are
   always kept.
2. Merges the entries with `CalendarMerge` by the `priority` order and drops events outside the window (31 days
   back, 400 days ahead by default).
3. For each `organisers` entry with a matching event: fetches the rules document and records its SHA-256, the
   version it states (`Version 2.1`, `Rev. 3`, `Last updated 2026-03-01`, `Редакция от …`) and the day the hash was
   first seen (`checkedOn`). For an HTML page the hash is taken over its visible text with white space collapsed, so
   a changed script, counter or layout is not a change of the rules; other documents (PDF) are hashed byte for
   byte. Downloads and stages the lists.
4. Validates the calendar and compares it with the published one (`CalendarChanges`).
5. Writes the files. An event that did not change keeps its days, and `generatedAt` changes only with the content,
   so a crawl that finds nothing new writes the same bytes.

### Polite fetching

All network access goes through `PoliteFetcher`, with one transport for real requests used only by the executable
(the tests use a fake transport and saved samples, never the network):

- `robots.txt` of each host is read once per crawl; the crawler's own group (`MacContestLogger-calendar`) wins over
  `*`, the longest matching rule decides. A missing file (4xx) allows everything; a server error or an unreachable
  file disallows the host for that crawl.
- At least `minimumIntervalSeconds` (default 5, the published configuration uses 10) between two requests to one
  host, `robots.txt` included.
- Conditional requests with `If-None-Match` / `If-Modified-Since` from `fetch-state.json`.
- `User-Agent: MacContestLogger-calendar (+https://github.com/ok1xoe/MacContestLogger)`, a 30-second timeout, at most
  8 MB per document.
- No retries: a failed request is reported in the summary and the crawl goes on; after `429` or a `5xx` answer the
  host is left alone for the rest of the crawl.
- Only the URLs in `sources.json` are requested; links are never followed.

### Scheduled workflow

`.github/workflows/calendar-crawl.yml` runs every Monday (and on demand from the Actions tab). It builds
`mcl-calendar`, runs `crawl` on the default branch and, when `calendar.json` or a staged list changed, commits the
`contest-data/calendar/` changes to the branch `bot/calendar-update` and opens a pull request (or updates the open
one) with the change summary as its description. It never pushes to `main`; publishing is merging that pull request
after review. The workflow needs the repository setting "Allow GitHub Actions to create and approve pull requests".
A pull request opened with the workflow's token does not start the CI run by itself; closing and reopening it (or
pushing a review fix to it) does.

### Seeding the calendar once

The seed is run by hand, once, from a file saved beforehand; nothing is fetched:

```bash
swift run mcl-calendar seed ~/Downloads/contests.ics --dry-run   # look at the summary first
swift run mcl-calendar seed ~/Downloads/contests.ics             # write contest-data/calendar/calendar.json
swift run mcl-calendar check
```

- The format is recognised from the content: iCalendar (`VEVENT` with `SUMMARY`, `DTSTART`, `DTEND` or `DURATION`;
  UTC, floating, `TZID` and all-day times), an RSS feed whose items give the times as `0000Z, Nov 28 to 2400Z, Nov 29`
  or `1900Z-2030Z, Dec 2` (several joined by `and`), or an HTML table with a link naming each contest and its times in
  the same form. Dates without a year take the year nearest to the feed's date or the day of the run.
- Entries are recorded under the source `wa7bnm` (attribution "WA7BNM Contest Calendar"; another configured source
  with `--source`) and merged with the existing calendar; rows that cannot be read are listed in the summary.
- Commit the result in its own pull request; the next crawl adds the organisers' rules and the UA9QCQ entries.

## Licence and attribution

- The calendar file is published with the repository (GPL-3.0) as far as it is our work: the structure, the
  summaries in our own words, the merge.
- Dates and links of contests are facts taken from the organisers' rules, each linked and attributed.
- Each source carries its `attribution`, and the application shows it wherever it shows entries of that source.

## Work split

**MCL-180 (this ticket)** — design and model:

- this document;
- the `MCLContestCalendar` library: the model, canonical JSON with `schemaVersion`, merge with conflicts, validation,
  change detection, tests on synthetic data only.

**MCL-181 — crawler** (see [Crawler](#crawler-mcl-calendar)):

- the `mcl-calendar` executable over `MCLContestCalendar` (`crawl`, `seed`, `check`): adapters for the organisers'
  pages, the UA9QCQ calendar and the seed export, each tested on saved samples;
- the list of sources and the per-contest crawl configuration (rules URL, list URLs) in
  `contest-data/calendar/sources.json`;
- rules hashing, list download and conversion to the common list format (`mcl-lists convert`);
- polite fetching: `robots.txt`, rate limit per host, conditional requests, descriptive `User-Agent`;
- the scheduled workflow that opens a pull request with the change summary, conflicts and rules changes;
- the first `calendar/calendar.json` comes from the seed and the first crawl, reviewed in their pull requests.

**MCL-182 — API and client in MCL:**

- download of `calendar/calendar.json` (ETag, at most daily, off with `MCL_INERT_NETWORK`);
- a calendar window: upcoming contests by date, filters by band and mode, the rules link, opening the matching
  definition, attribution of sources;
- offering the definition and list update when a calendar event names a definition or list newer than the local
  one;
- alerts when the dates or rules of a contest the user follows or has a log for changed (from `CalendarChanges`).
