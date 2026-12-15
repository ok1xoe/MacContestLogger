import Foundation
import MCLCore

/// MCL-146: the CAT connection explained instead of only in rigctld's own log. In the CAT log: which rig answered
/// at which frequency once the connection is up, and what to check when the connect fails or the rig never answers
/// (the CAT window's „Test spojení" goes through it step by step). For a rigctld that runs outside the app, the
/// model it reports is compared with the one set in MCL, and a different one is warned about in the status line
/// (the case of 2026-10-24: the daemon set to a TS-590SG, MCL to an FTDX-101D). The CAT status line itself keeps its
/// texts.
extension RigModel {

    /// One rig's snapshot changed from `before` to `after`.
    func diagnose(_ index: Int, before: CatSession.Snapshot, after: CatSession.Snapshot) {
        let rc: RigConfig = rigSettings(index)
        // The first state of a connection: the rig answers.
        if after.connected, before.state == nil, let state = after.state {
            note(language.tr("Připojeno k %s, %s kHz", .string(RigModelMatch.name(ofLabel: rc.modelLabel)),
                             .string(CatStatusLine.khz(state.freqHz))))
            if rc.mode == .connectRunning {
                checkReportedModel(rc)
            }
            return
        }
        // The connect failed (rigctld did not start or does not answer).
        if before.connecting, !after.connecting, !after.connected, !after.lost, after.statusMessage != nil {
            note(features.launchesRigctld
                ? language.tr("CAT se nepřipojil — zkontroluj port, model a rychlost v Nastavení → Hardware → Set; po krocích to ověří Test spojení.")
                : language.tr("CAT se nepřipojil — zkontroluj, že rigctld běží na zadané adrese a portu; po krocích to ověří Test spojení."))
            return
        }
        // Connected, but the rig never answered a single poll: rigctld runs, the rig does not.
        if before.connected, before.state == nil, !after.connected, after.lost {
            note(language.tr("rigctld běží, ale rádio neodpovídá — zkontroluj napájení rádia, kabel, port a rychlost (musí odpovídat menu rádia)."))
        }
    }

    /// A line of advice in the CAT log (its write error is not the user's problem here).
    private func note(_ text: String) {
        try? catLog.info(text)
    }

    /// Reads the model a running rigctld reports over a connection of its own (a reading command only, off the main
    /// thread; the inert hardware reaches nothing) and warns when it is another rig than the one set in MCL.
    private func checkReportedModel(_ rc: RigConfig) {
        let configured: String = RigModelMatch.name(ofLabel: rc.modelLabel)
        // Hamlib's dummy and NET rigctl models are not rigs to compare with.
        guard rc.model > 2, !configured.isEmpty else { return }
        let environment: CatConnectionTest.Environment = catTest
        let host: String = rc.host
        let port: Int = rc.port
        Task { [weak self] in
            let reported: String? = await withCheckedContinuation { continuation in
                let thread = Thread {
                    let link: (any CatConnectionTest.Link)? = try? environment.open(host, port)
                    let model: String? = link?.reportedModel()
                    link?.close()
                    continuation.resume(returning: model)
                }
                thread.name = "mcl.cat-model-check"
                thread.start()
            }
            guard let self, let reported, !RigModelMatch.same(reported: reported, configured: configured) else { return }
            self.status.show("Pozor: rigctld je nastavený na %s, v MCL je %s — sjednoť model (Nastavení → Hardware → Set).",
                             .string(reported), .string(configured))
            self.note(self.language.tr("Pozor: rigctld je nastavený na %s, v MCL je %s — sjednoť model (Nastavení → Hardware → Set).",
                                       .string(reported), .string(configured)))
        }
    }
}
