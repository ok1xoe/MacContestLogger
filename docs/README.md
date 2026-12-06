# MacContestLogger user guide

The pages below follow the order of the application: first steps, windows, operating, network, data.
Window names and menu labels are quoted as they appear in the (Czech) user interface.

The whole guide is also available as one PDF (contents, bookmarks, page numbers) and as one self-contained HTML
file (all images inside; open it in a browser, adjust it if you like and print or export it to PDF), in English and
in Czech ([docs/cs](cs/README.md)): every release has `MacContestLogger-manual.pdf` and `MacContestLogger-manual.html`
(English) and `MacContestLogger-manual-cs.pdf` and `MacContestLogger-manual-cs.html` (Czech) attached, and
**Nápověda → Stáhnout nejnovější PDF manuál…** or **Stáhnout nejnovější HTML manuál…** in the application downloads
the latest one in the language of the application (Czech for Czech, English otherwise).

Some screenshots were taken in the earlier Java version of the application; the current native macOS version looks
slightly different, but the controls and their meaning are the same.

## Getting started

- [Getting started](zaciname.md)
- [Settings (Configurer)](settings.md)
- [Radio does not connect](radio-troubleshooting.md)
- [Entry window](entry-window.md)
- [Entry window keyboard shortcuts](keyboard-shortcuts.md)
- [Text commands in the callsign field](text-commands.md)
- [ESM – Enter Sends Message](esm.md)
- [Run / S&P](run-sp.md)
- [Call stacking](call-stacking.md)

## Windows

- [Log window (QSO overview)](log-window.md)
- [Score window](score-window.md)
- [Multiplier windows](multipliers-window.md)
- [Map](map.md)
- [Statistics](statistics.md)
- [Waterfall and receiver audio](waterfall.md)
- [Spectrum display and spectrum sources](spectrum.md)
- [Propagation forecast](propagation.md)
- [Skeds](skeds.md)

## Operating

- [CW keyer](cw-keyer.md)
- [Voice keyer (DVK) for SSB](voice-keyer.md)
- [Digital modes](digital-modes.md)
- [WSJT-X and JTDX](wsjtx.md)
- [SO2V — two entry windows on one rig](so2v.md)
- [Antennas and band decoder](antennas.md)
- [Callsign check](call-check.md)
- [Call history](call-history.md)
- [QTC (WAE DX Contest)](qtc.md)
- [TOUR, QSO parties (rover, county line, bonus stations) and spots](qso-party.md)
- [Online scoreboard](scoreboard.md)

## Network and multi-operator

- [DX cluster](dx-cluster.md)
- [Available window](available-window.md)
- [Multi-op and the network](multi-op.md)
- [Network logbook for multiple operators: a guide](network-logbook-guide.md)
- [Connecting WSJT-X ⇄ RUMlogNG ⇄ MacContestLogger over UDP](interop-udp-setup.md)

## Data and extensions

- [Import and export](import-export.md)
- [DXCC data and Club Log](dxcc-data.md)
- [Contest calendar](contest-calendar.md)
- [Contest definition editor](definition-editor.md)
- [Contest lists](contest-lists.md)
- [Scripts and plugins](scripting.md)
- [Plugin windows](plugin-windows.md)

## Tools

- [mcl-scorecheck: verifying scores against claimed results](scorecheck.md)

## Design

- [Contest server: design](contest-server.md)

## Reference files

- [cluster-mosquitto.conf](cluster-mosquitto.conf) and [cluster-aclfile](cluster-aclfile): sample Mosquitto broker configuration for the network logbook
