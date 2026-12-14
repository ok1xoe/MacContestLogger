import Foundation
import MCLCore

/// The first-run radio guide (MCL-149): the radio, its port and the connection test in one window. It opens once at
/// start while no rig is set up yet (hamlib's dummy model and no serial port), and from Settings → Hardware.
extension AppModel {

    public static let rigGuideWindowId = "rigGuide"

    /// The guide is due at start: never shown, and the rig is still the default (dummy model, no port, the app starts
    /// rigctld).
    public var rigGuideDueAtStart: Bool {
        let rig: RigConfig = config.config.rig
        return !config.config.rigGuideShown && rig.model == 1 && KotlinStrings.isBlank(rig.device)
            && rig.mode == .launchDaemon
    }

    /// Opens the guide (and remembers that it was shown, so it does not come back at the next start).
    public func openRigGuide() {
        if !config.config.rigGuideShown {
            config.config.rigGuideShown = true
            config.saveSilently()
        }
        windows.setOpen(Self.rigGuideWindowId, true)
        settingsTools.openRigSheet()
    }

    /// The guide of a build that cannot start `rigctld`: rig 1 connects to the running one at `host:port`. The rig
    /// model stays when one was set, otherwise it is hamlib's „NET rigctl".
    public func applyRunningRigctld(host: String, port: Int) {
        let current: RigConfig = config.config.rig
        let model: HamlibRigModel = current.model > 2
            ? HamlibRigModel(number: current.model, mfg: "", model: current.modelLabel)
            : HamlibRigModel(number: 2, mfg: "Hamlib", model: "NET rigctl")
        var rig: RigConfig = current
        if current.model <= 2 {
            rig.model = model.number
            rig.modelLabel = model.description
        }
        rig.mode = .connectRunning
        rig.host = host
        rig.port = port
        config.config.rig = rig
        config.save(failureKey: "Uložení nastavení selhalo: %s")
        self.rig.reconnect(disconnectFirst: self.rig.connected(vfo: 0))
    }

    /// The guide's choice: rig 1 gets the model, the serial port and hamlib's line (or connects to a running
    /// rigctld at `host:port`), the config is saved and CAT (re)connects.
    public func applyRigGuide(model: HamlibRigModel, device: String, line: HamlibRigCaps.SerialLine?,
                              runningAt: (host: String, port: Int)? = nil) {
        var rig: RigConfig = config.config.rig
        rig.model = model.number
        rig.modelLabel = model.description
        if let runningAt {
            rig.mode = .connectRunning
            rig.host = runningAt.host
            rig.port = runningAt.port
        } else {
            rig.mode = .launchDaemon
            rig.device = device
            if let line {
                rig.baud = line.defaultBaud
                rig.dataBits = line.dataBits
                rig.parity = line.parity
                rig.stopBits = line.stopBits
                rig.flowControl = line.flow
            }
        }
        config.config.rig = rig
        config.save(failureKey: "Uložení nastavení selhalo: %s")
        self.rig.reconnect(disconnectFirst: self.rig.connected(vfo: 0))
    }
}
