# Contest server: design

This page describes the planned **contest server**: the service from which MacContestLogger takes its calendar of
contests, updates of contest definitions and control lists. It is a design document for contributors; nothing in
the application uses it yet. The data model described here exists as the `MCLContestCalendar` library in the
package; the crawler and the client in the application are follow-up work (see [Work split](#work-split)).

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

## Sources and their terms

| Source | What it gives | Basis for use | Status |
|---|---|---|---|
| Organisers' own pages | Rules, dates, lists | Public rules pages read politely, link and attribution | Primary source |
| WA7BNM Contest Calendar | Dates and links of most HF/VHF contests | Only with a written agreement with the owner | Not used until agreed |
| A Russian contest calendar | Russian and regional contests | Only after its terms are checked; ask the owner | Not chosen yet |
| Maintainer entries | Corrections and decisions | Our own work | Top priority |

### WA7BNM Contest Calendar

The WA7BNM Contest Calendar (contestcalendar.com, by Bruce Horn, WA7BNM) is the most complete calendar of contests.
Its terms of use (the `terms.php` page of the site, read in December 2026) say:

- the site's pages may not be copied into another web site;
- **no software robot, spider or other automated means** may access, monitor or copy the site's content, except as
  the terms allow or with written authorization of the owner;
- an ICS feed may be loaded into a calendar application **for personal use**;
- an RSS feed may be shown as a limited calendar on a club or other non-profit web site, labelled
  "WA7BNM Contest Calendar" and linking to the site;
- a subset of the data **may be available in XML or JSON to contest software authors**, at the owner's discretion and
  under a written agreement;
- links to the site are allowed when labelled "WA7BNM Contest Calendar".

Consequences for this design:

- The crawler **does not read contestcalendar.com** in any form (pages, RSS or ICS) until there is a written
  agreement. Polling the RSS or ICS feed to build our calendar is neither personal use nor a display on a club web
  site.
- The right route is the one the terms offer: **ask the owner for the data agreement** for contest software. If it is
  granted, it becomes the `wa7bnm` source with the attribution the agreement requires, at the rate it allows; the
  agreement's date and scope go into the source's `terms` field.
- Without the agreement, the application may still **link** to the WA7BNM calendar, labelled
  "WA7BNM Contest Calendar".

### Russian contest calendar

The ticket names "a Russian contest calendar" without naming it; candidates are the calendar of the cqcontest.ru
portal and the calendar of the Russian national society (SRR). Their terms were **not checked** for this document.
Until they are, the same conservative rule applies: no automated access, ask the owner, use only what is offered
for reuse, with attribution.

### Organisers' own pages

The rules page of a contest is the authority for its dates and rules, so it is the primary source. The crawler:

- reads only the rules pages and list files named in the calendar (no crawling of whole sites);
- honours `robots.txt`, sends a descriptive `User-Agent` with a contact address, waits at least a few seconds
  between requests to one host and uses conditional requests (`If-None-Match`, `If-Modified-Since`);
- stores only the **SHA-256 of the rules document** and the facts the calendar needs (dates, bands, modes, a
  short summary in our own words), not copies of the rules;
- links every event to its rules and names the organiser.

### General rules for any source

- Each source is listed in the calendar with its `terms` (the basis for using it: a permission, a licence, the
  organiser's public page) and its `attribution` label. Validation refuses a source without them.
- Dates are facts, but a collection of them can be protected (in the EU by the database right), so a third-party
  calendar is never copied wholesale without permission.
- If a source's owner objects, its adapter is switched off and its entries leave the calendar in the next crawl.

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

The priority order is: maintainer entries, organisers' pages, then the third-party calendars that may be used.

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

## Licence and attribution

- The calendar file is published with the repository (GPL-3.0) as far as it is our work: the structure, the
  summaries in our own words, the merge.
- Dates and links of contests are facts taken from the organisers' rules, each linked and attributed.
- Third-party calendar data enters only under its owner's terms; each source carries its `terms` and `attribution`,
  and the application shows the attribution wherever it shows entries of that source.

## Work split

**MCL-180 (this ticket)** — design and model:

- this document;
- the `MCLContestCalendar` library: the model, canonical JSON with `schemaVersion`, merge with conflicts, validation,
  change detection, tests on synthetic data only.

**MCL-181 — crawler:**

- the `mcl-calendar` executable over `MCLContestCalendar`: source adapters (organisers' pages first; a third-party
  calendar only with a written agreement), each tested on saved samples;
- the list of sources and their terms, and the per-event crawl configuration (rules URL, list URLs) in
  `contest-data/calendar/`;
- rules hashing, list download and conversion to the common list format (`mcl-lists`);
- polite fetching: `robots.txt`, rate limit per host, conditional requests, descriptive `User-Agent`;
- the scheduled workflow that opens a pull request with the change summary, conflicts and rules changes;
- the first `calendar/calendar.json`, reviewed by hand.

**MCL-182 — API and client in MCL:**

- download of `calendar/calendar.json` (ETag, at most daily, off with `MCL_INERT_NETWORK`);
- a calendar window: upcoming contests by date, filters by band and mode, the rules link, opening the matching
  definition, attribution of sources;
- offering the definition and list update when a calendar event names a definition or list newer than the local
  one;
- alerts when the dates or rules of a contest the user follows or has a log for changed (from `CalendarChanges`).
