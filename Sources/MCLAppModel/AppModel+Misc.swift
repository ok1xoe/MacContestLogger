import Foundation
import MCLCore

extension AppModel {

    /// The program's own services: the error and diagnostics log in `<data>/diagnostics` (the app's
    /// `ProgramLog.shared`; `MCL_DIAGNOSTICS=1` turns program execution logging on from the start) and the update
    /// check, which at start runs only when the user opted in, and the VoiceOver announcements (off by default).
    static func wireMisc(_ model: AppModel, environment: Environment) {
        if let log = environment.programLog {
            log.setDirectory(model.dataDir.appendingPathComponent(ProgramLog.folderName))
            if environment.diagnosticsAtStart {
                log.setEnabled(true)
            }
        }
        model.updates = UpdateCheckModel(config: model.config, status: model.status, network: environment.network,
                                         appVersion: environment.appVersion, features: environment.features)
        model.updates.checkAtStartIfEnabled()
        if let folder = environment.unavailableDataDir {
            model.status.show("Zvolená datová složka není dostupná, používá se výchozí: %s", .string(folder))
        }
        model.connectCatAtStartIfEnabled()
        wireContestCalendar(model, environment: environment)
        let announcements = AnnouncementsModel(config: model.config, language: model.language,
                                               post: environment.announce)
        model.announcements = announcements
        for entry in [model.entry, model.vfoB.entry] {
            entry.announce = { [weak announcements] event in announcements?.note(event) }
        }
        model.rig.onSplitChanged = { [weak announcements] on in
            announcements?.note(.split(on: on))
        }
    }

    /// The contest calendar: its download port (none under `MCL_INERT_NETWORK`), the definitions it can create a
    /// contest from and the ones it follows, the new-contest window, the definition update and the browser; then the
    /// stored copy and the daily check.
    static func wireContestCalendar(_ model: AppModel, environment: Environment) {
        let calendar = ContestCalendarModel(config: model.config, status: model.status, language: model.language,
                                            messages: model.messages, dataDir: model.dataDir,
                                            transport: environment.network.contestCalendar, now: environment.now)
        calendar.knownDefinitions = { [weak contest = model.contest] in
            _ = contest?.dataRevision
            return Set(contest?.runtime.available.compactMap(\.id) ?? [])
        }
        calendar.followedDefinitions = { [weak contest = model.contest] in
            await contest?.followedDefinitionIds() ?? []
        }
        calendar.onCreateContest = { [weak dialogs = model.dialogs] id, start, end in
            dialogs?.openNewContest(definitionId: id, start: start, end: end)
        }
        calendar.definitionNames = { [weak contest = model.contest] in
            _ = contest?.dataRevision
            return Dictionary((contest?.runtime.available ?? []).compactMap { definition in
                definition.id.map { ($0, definition.metadata?.name ?? $0) }
            }, uniquingKeysWith: { first, _ in first })
        }
        calendar.onOpenDefinitionEditor = { [weak editor = model.definitionEditor, weak windows = model.windows] request in
            windows?.setOpen("defeditor", true)
            Task { await editor?.startFromCalendar(request) }
        }
        calendar.onViewDefinition = { [weak editor = model.definitionEditor, weak windows = model.windows] id in
            windows?.setOpen("defeditor", true)
            Task { await editor?.openFromCalendar(id) }
        }
        model.definitionEditor.onCalendarDefinitionSaved = { [weak calendar] name, id in
            calendar?.linkDefinition(eventName: name, id: id)
        }
        calendar.onUpdateDefinitions = { [weak dataTools = model.dataTools] in
            dataTools?.updateDefinitions()
        }
        calendar.onUpdateDefinition = { [weak dataTools = model.dataTools] id in
            dataTools?.updateDefinitions(contest: id)
        }
        calendar.openUrl = { [weak callbook = model.callbook] url in
            callbook?.openUrl(url)
        }
        model.contestCalendar = calendar
        calendar.startIfEnabled()
    }

    /// MCL-148: CAT connects at start when it was connected at the last quit and the option is on (Settings →
    /// Hardware → Set); rig 2 too in SO2R. Before, CAT stayed off until the TRX button was pressed.
    public func connectCatAtStartIfEnabled() {
        guard config.config.catAutoConnect, config.config.catConnectedAtQuit else { return }
        let vfos: [Int] = rig.vfo.so2r ? [0, 1] : [0]
        for vfo in vfos where !rig.connected(vfo: vfo) {
            rig.toggle(vfo: vfo)
        }
    }
}
