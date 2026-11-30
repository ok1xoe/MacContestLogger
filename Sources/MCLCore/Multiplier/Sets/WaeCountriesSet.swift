import Foundation

/// The countries of CQ WW (MCL-174): the DXCC entities plus the WAE entities (`WaeOverlay`: Sicily, Shetland, Bear
/// Island, Vienna Intl Ctr, African Italy, European Turkey), whatever the DXCC source (`dxcc.json` and Club Log have
/// no WAE). A WAE call counts under its WAE entity (key `WAE-<code>`, e.g. `WAE-IT9`), every other call under its
/// DXCC entity as `DxccMultiplierSet` keys it.
public final class WaeCountriesSet: MultiplierSet {

    public let id: String?
    private let base: DxccMultiplierSet
    private let wae: WaeOverlay
    private let waeValues: [MultiplierValue]

    public init(id: String?, resolver: any DxccLookup, wae: WaeOverlay) {
        self.id = id
        self.base = DxccMultiplierSet(id: id, resolver: resolver)
        self.wae = wae
        self.waeValues = wae.entities.compactMap { entity in
            entity.countryCode.map { code in
                MultiplierValue(key: Self.key(code), label: entity.name, attributes: [
                    "countryCode": code,
                    "prefix": entity.primaryPrefix ?? "",
                    "continent": entity.primaryContinent ?? "",
                ])
            }
        }
    }

    /// The key of a WAE entity.
    static func key(_ code: String) -> String {
        "WAE-" + code
    }

    public var enumerable: Bool { true }

    /// The DXCC entities (a source that has WAE entities of its own lists them once, under the WAE keys) and the
    /// WAE entities.
    public var values: [MultiplierValue] {
        base.values.filter { !wae.codes.contains($0.attributes["countryCode"] ?? "") } + waeValues
    }

    public func isExpected(_ key: String?) -> Bool {
        guard let key else { return false }
        return waeValues.contains { $0.key == key } || base.isExpected(key)
    }

    public func normalize(_ rawValue: String?) -> Resolution {
        .unsupported
    }

    public func deriveFromCallsign(_ callsign: String?) -> Resolution {
        if let code = wae.entity(of: callsign)?.countryCode {
            return .valid(Self.key(code))
        }
        return base.deriveFromCallsign(callsign)
    }

    public func deriveFromCallsign(_ callsign: String?, at date: Date?) -> Resolution {
        if let code = wae.entity(of: callsign, at: date)?.countryCode {
            return .valid(Self.key(code))
        }
        return base.deriveFromCallsign(callsign, at: date)
    }
}
