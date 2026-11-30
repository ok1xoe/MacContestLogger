import Foundation

/// The WAE entities (Worked All Europe: Sicily, Shetland, Bear Island, Vienna Intl Ctr, African Italy, European
/// Turkey) for the contests that count them as countries besides the DXCC list (CQ WW, MCL-174). They are the
/// `*`-marked entries of AD1C's `cty.dat`; `dxcc.json` and Club Log's `cty.xml` do not have them, so a contest
/// counting them would lose those multipliers with those sources.
///
/// `fromCty` takes them from a `cty.dat` (the current one, when there is one); `builtin` is an excerpt of `cty.dat`
/// kept in the app for when no `cty.dat` is available (its exact-call lists — Shetland, Bear Island, Vienna — may
/// be out of date).
public struct WaeOverlay: Sendable {

    private let resolver: CtyDxccResolver
    /// The WAE entities' country codes (`IT9`, `GM/s`…, the `cty.dat` primary prefix without the `*`).
    public let codes: Set<String>

    private init(resolver: CtyDxccResolver, codes: Set<String>) {
        self.resolver = resolver
        self.codes = codes
    }

    /// The WAE entities of a `cty.dat`; `nil` when it has none.
    public static func fromCty(_ data: Data) -> WaeOverlay? {
        let text = String(decoding: data, as: UTF8.self)
        var codes: Set<String> = []
        for record in text.split(separator: ";") {
            let parts: [Substring] = record.split(separator: ":", omittingEmptySubsequences: false)
            guard parts.count >= 9 else { continue }
            let primary: String = parts[7].trimmingCharacters(in: .whitespacesAndNewlines)
            if primary.hasPrefix("*") {
                codes.insert(String(primary.dropFirst()))
            }
        }
        guard !codes.isEmpty else { return nil }
        return WaeOverlay(resolver: CtyDxccResolver.fromData(data), codes: codes)
    }

    /// The WAE entity of a call (at a date), `nil` when the call is not in one.
    public func entity(of callsign: String?, at date: Date? = nil) -> DxccEntity? {
        guard let entity = resolver.resolve(callsign, at: date), let code = entity.countryCode,
              codes.contains(code) else { return nil }
        return entity
    }

    /// The WAE entities (for the list of the multipliers one can work).
    public var entities: [DxccEntity] {
        resolver.entities().filter { $0.countryCode.map(codes.contains) ?? false }
    }

    /// The WAE entries of AD1C's `cty.dat` (country-files.com, 2026), used when no `cty.dat` is available.
    public static let builtin: WaeOverlay = {
        // `fromCty` cannot fail on this text: it holds six `*` entries.
        fromCty(Data(builtinText.utf8)) ?? WaeOverlay(resolver: CtyDxccResolver.fromData(Data()), codes: [])
    }()

    static let builtinText: String = """
        Vienna Intl Ctr:          15:  28:  EU:   48.20:   -16.30:    -1.0:  *4U1V:
            =4U0IARU,=4U0R,=4U1A,=4U1VIC,=4U2U,=4UNR,=4Y1A,=C7A;
        Shetland Islands:         14:  27:  EU:   60.50:     1.50:     0.0:  *GM/s:
            =2M0BDR,=2M0BDT,=2M0CPN,=2M0GFC,=2M0SEG,=2M0SPX,=2M0ZET,=GB1DAA,=GB2ELH,
            =GB3LER,=GB3LER/B,=GB4LER,=GM0AVR,=GM0EKM,=GM0GFL,=GM0ILB,=GM0JDB,
            =GM1FGN,=GM1KKI,=GM1ZNR,=GM3WHT,=GM3ZET,=GM4AFF/P,=GM4IPK,=GM4JPI,
            =GM4LBE,=GM4LER,=GM4PXG,=GM4SLV,=GM4WXQ,=GM4ZHL,=GM5E,=GM6RQW,=GM6YQA,
            =GM7AFE,=GM7GWW,=GM8LNH,=GM8MMA,=GM8YEC,=GS2MP,=GS3ZET,=GS7V,=MM0LSM,
            =MM0NQY,=MM0VIK,=MM0XAU,=MM0ZAL,=MM0ZCG,=MM0ZRC,=MM1FEO,=MM1FJM,=MM3VQO,
            =MM5PSL,=MM5YLO,=MM6BDU,=MM6BZQ,=MM6IKB,=MM6IMB,=MM6MFA,=MM6PTE,=MM6SJK,
            =MM6YLO,=MM6ZBG,=MM6ZDW,=MM7CGR,=MM7HBQ,=MM8A,=MS0ZCG,=MS0ZET,=MS5B;
        African Italy:            33:  37:  AF:   35.67:   -12.67:    -1.0:  *IG9:
            IG9,IH9;
        Sicily:                   15:  28:  EU:   37.50:   -14.00:    -1.0:  *IT9:
            IB9,ID9,IE9,IF9,II9,IJ9,IO9,IP9,IQ9,IR9,IT9,IU9,IW9,IY9,=IW0HBY/9;
        Bear Island:              40:  18:  EU:   74.43:   -19.08:    -1.0:  *JW/b:
            =JW5MUA;
        European Turkey:          20:  39:  EU:   41.02:   -28.97:    -2.0:  *TA1:
            TA1,TB1,TC1,YM1,=TA3AC/1,=TA6CQ/1,=TA7H/1,=TC29ATA,=TC29TC;
        """
}
