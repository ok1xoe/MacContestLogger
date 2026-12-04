# Contest calendar

**Závod → Kalendář závodů…** opens a calendar of the amateur radio contests ahead: their dates in UTC and in your
local time, the organiser, a link to the rules and, when MacContestLogger has a definition for the contest, a button
that prepares a new log for it.

The calendar is published with the contest definitions (`contest-data/calendar/calendar.json` in the project
repository) and reviewed before it is published, the same way as the definitions are (see
[Contest server: design](contest-server.md)). The application keeps the last calendar it downloaded in its data
folder (`contest-calendar/`), so the window works offline too.

## The window

- **Top bar**: the **Kontrolovat kalendář závodů** switch, the **Zkontrolovat nyní** button and the result of the
  last check (or when the calendar was last checked). The font size buttons are on the right, as in every window.
- **Filters**: **Pásmo** (one band or all), **Mód** (one mode or all), **Období** (the next 7, 30, 90 or 365 days,
  or everything ahead) and **Hledat** (a part of the name, the organiser, the event id or the contest definition id;
  letter case and diacritics do not matter).
- **List** (left): the contests that are not over yet, sorted by their start in UTC. Each row shows the name, the UTC
  start (`Z`), the modes and the bands. A contest that is running now stays in the list until it ends.
- **Detail** (right), for the contest chosen in the list:
  - **Termín (UTC)** and **Termín (místní čas, …)**: every operating period, start to end, in UTC and in the time
    zone of your Mac;
  - the organiser, the sponsor, how the contest repeats, bands, modes, a short summary of the exchange and the
    multipliers, and the version of the rules;
  - **Zdroj**: where the entry comes from (for example the contest organisers). It is shown for every contest;
  - **Otevřít pravidla** opens the rules page in the browser;
  - **Vytvořit závod** (see below).

If the window says the calendar is not available yet, no calendar has been published or downloaded so far.

## Creating a contest from the calendar

**Vytvořit závod** opens the usual **Nový závod** window with the contest's definition already chosen and its start
and end (UTC) filled in. Check the categories and the sent exchange and confirm the window as usual.

The button is available only when MacContestLogger has a definition for the contest; otherwise it is greyed out and
its tooltip says so. When the calendar names a definition the application does not have yet, the detail also offers
**Aktualizovat definice z internetu**: it downloads only the definition of this contest and the files it needs
(its multiplier sets, their value lists and its member list) from the published index, not every definition
(**Nástroje → Aktualizovat definice z internetu** and the button of the rules-changed notice still update
everything). A locally edited file is kept. A window shows the live log of the update and its summary, and has a
**Zrušit** (Cancel) button.

A contest that has a definition (a published one, one you have just downloaded, or one you linked to it) also has
**Zobrazit / upravit definici** (View / edit the definition) in its detail. It opens the definition editor with that
existing definition loaded from its file; no new definition is made. If another definition in the editor has unsaved
changes, the editor does not switch, and its footer says which definition is unsaved and that you can save it
(**Uložit**) or discard the changes (**Zahodit změny**).

Many of the weekly and monthly sprints and tests of the calendar have a definition (for example the Weekly RTTY Test,
K1USN Slow Speed Test, NCCC Sprint, Wednesday Mini-Test and PRO CW Contest), as have many national contests.

The calendar tool (`mcl-calendar`) links an event to its definition when the name of the event, compared the way
contest names are compared everywhere (case, punctuation, years and filler words do not matter), is exactly the name of
one published definition. A name that two definitions share links nothing, and an explicit entry of `definitionLinks`
in `sources.json` always wins. So a definition added to `contest-data/contests` is picked up by the next crawl without
editing the links.

### A contest without a definition

For the others, such as the SKCC sprints, the NAQCC sprints and the QRP fox hunts, the detail says that the program
has no definition of this contest yet. When the calendar knows which generic definition the rules correspond to (for
example **DXSERIAL**, RST plus serial number, for most small sprints, or **VHFDX** for contests exchanging locators),
the text names that type. **Vytvořit závod** stays visible and greyed out, and **Otevřít definici závodu** opens the
definition editor with a new, unsaved definition:

- it is made from the generic definition the rules correspond to (the editor's own template when the calendar names
  none), so the exchange and the scoring are a starting point, not the contest's real rules: check them against the
  rules before you use the definition;
- it carries the contest's name, an id made from the name (a free one: `-2`, `-3`… is added when it is taken) and the
  bands and modes the calendar lists for the contest.

Save it with **Uložit** or **Uložit a přenačíst závody**; a definition made from the calendar is always reloaded. From
then on the definition is available in **Nový závod**, and **Vytvořit závod** is active for this contest and for every
later occurrence of it in the calendar. The link between the contest's name and your definition is kept in the
program's settings on this computer (`calendarDefinitionLinks`); a definition the project publishes later for the
same contest takes precedence over it, and a link to a definition you deleted is ignored. The editor refuses to start
a new definition while another one has unsaved changes.

## Alerts when a contest changes

Every check compares the stored calendar with the new one. When the **dates** or the **rules** (their link, version
or the checksum of the rules document) change for a contest you follow, the application tells you:

- a notice at the top of the calendar window (click it to show the contest; the cross hides it);
- a line in the status bar of the main window;
- a line in the program messages of the **Info** window.

You follow a contest when its definition is the one of the open contest or of any contest in the current database.
Changes of contests that are already over are not reported, and the first download (with nothing to compare) raises
no alerts.

When the rules of a followed contest changed, the notice offers **Aktualizovat definice z internetu**: the
maintainers adjust a definition after reading new rules, so a newer definition may be published.

## Settings

- **Kontrolovat kalendář závodů** (in the calendar window, on by default): at start the application asks for a new
  calendar at most once a day. The server is asked with the ETag of the stored copy, so an unchanged calendar is not
  downloaded again. The switch is saved with the other settings.
- **Zkontrolovat nyní** asks at once, also when the switch is off.

A failed check (no connection, a server error, a file that cannot be read) keeps the calendar you already have.
With the `MCL_INERT_NETWORK` environment variable set, nothing is downloaded and the window shows the stored copy.
