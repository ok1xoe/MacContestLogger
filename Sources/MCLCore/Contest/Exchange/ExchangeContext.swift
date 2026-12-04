/// Context for deriving default values of the sent exchange. Port of Java
/// `exchange/ExchangeContext.java` (`record`).
///
/// - `mode`: current mode (RST default 599/59); `nil` → `599`
/// - `nextSerial`: the next serial number to send (Java `int`)
/// - `station`: "my station" values for `FROM_STATION` fields, id → value. A Java `Map`
///   (`HashMap`/`Map.of()`): keys by UTF-16, a `nil` key and a `nil` value are possible.
///   Java `station == null` (an NPE for `FROM_STATION`) is not allowed by the type — a deliberate
///   divergence from Java v1.1.1.
/// - `roverQth`: my current county (`ROVER_QTH` field; rover / county line), otherwise `""`
public struct ExchangeContext: Sendable {
    public let mode: Mode?
    public let nextSerial: Int32
    public let station: JavaLinkedMap<String>
    public let roverQth: String?
    /// The call of the previous QSO (a `DERIVED` field with `derive: lastCall2L` / `lastCallSuffix`, Swift-only), `nil` = none.
    public let lastCall: String?
    /// The received exchange of the previous QSO by field id, upper case (a `DERIVED` field with `lastReceived`,
    /// Swift-only); empty = none.
    public let lastReceived: [String: String]

    /// Java canonical constructor; without `roverQth` it is the Java three-parameter one (`""`).
    public init(mode: Mode?, nextSerial: Int32, station: JavaLinkedMap<String>, roverQth: String? = "",
                lastCall: String? = nil, lastReceived: [String: String] = [:]) {
        self.lastReceived = lastReceived
        self.mode = mode
        self.nextSerial = nextSerial
        self.station = station
        self.roverQth = roverQth
        self.lastCall = lastCall
    }

    /// Java `ExchangeContext.of(mode, nextSerial)` — an empty station (`Map.of()`).
    public static func of(_ mode: Mode?, _ nextSerial: Int32) -> ExchangeContext {
        ExchangeContext(mode: mode, nextSerial: nextSerial, station: JavaLinkedMap())
    }
}
