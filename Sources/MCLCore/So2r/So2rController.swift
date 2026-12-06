/// What the SO2R switching of the app needs from a controller box: which rig transmits, what the headphones
/// carry, the BCD output for the antenna switch, and a raw command as written in a macro. `Otrsp` and
/// `MicroHamSo2r` are the two implementations; Settings → SO2R picks one (`So2rSetup.Controller`).
public protocol So2rController: AnyObject, Sendable {
    /// Transmit on rig 1 or 2.
    func tx(_ radio: Int32) throws(JavaIllegalArgumentError)
    /// Listen to rig `radio`; stereo = both rigs, one in each ear.
    func rx(_ radio: Int32, stereo: Bool) throws(JavaIllegalArgumentError)
    /// Focus on a rig: transmit and listen.
    func focus(_ radio: Int32, stereo: Bool) throws(JavaIllegalArgumentError)
    /// A command of the device as written.
    func raw(_ command: String)
    /// BCD value (0-15) for the antenna switch / band decoder of rig `radio`.
    func aux(_ radio: Int32, value: Int32) throws(JavaIllegalArgumentError)
    func close()
}

extension Otrsp: So2rController {}
