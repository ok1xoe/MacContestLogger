import Foundation

/// The EU Area list of the European PSK Club as a multiplier set (MCL-192, MCL-227). The published `eu_psk_areas` set
/// carries edition 5-01 of the list; for a newer edition the user saves the sheet "Europe" of `euareas.xls` as CSV and
/// `mcl-lists epc-areas` turns it into a `CODES` list plus a set definition in the local multiplier folder, which
/// overrides the published set.
public enum EpcAreas {

    public static let listFileName: String = "eu_psk_areas.yml"
    public static let setFileName: String = "eu_psk_areas.yaml"
    public static let keyPattern: String = "^[A-Z0-9]{2,6}$"

    /// `<data directory>/local-multipliers`: multiplier sets the user made, read after the published ones.
    public static func localDirectory(dataDir: URL) -> URL {
        dataDir.appendingPathComponent("local-multipliers")
    }

    /// The local folder of the running user (honours `MCL_DATA_DIR`).
    public static func defaultDirectory(
        environment: [String: String] = ProcessInfo.processInfo.environment) -> URL {
        localDirectory(dataDir: AppPaths.resolveDataDir(userHome: FileManager.default.homeDirectoryForCurrentUser,
                                                        environment: environment))
    }

    /// Reads the CSV export of the sheet (header cells `Prefix`, `EPC Name`, `EPC Code`; rows above the header are
    /// skipped). The code is written without dots (`EU.OM.PM` becomes `EUOMPM`); a row whose code is empty or not 2-6
    /// letters/digits is left out and reported in `skipped`.
    public static func convert(_ csv: String, delimiter: Character = ",")
        throws(ContestList.Failure) -> (list: ContestList, skipped: [String]) {
        let raw = try ContestListConverter.convert(
            csv, format: .csv, type: .CODES, id: "eu_psk_areas",
            metadata: .init(name: "EPC EU Areas",
                            description: "EU Area codes of the European PSK Club: the code as sent in the EU PSK DX "
                                + "Contest, written without dots, with the area name and the prefix.",
                            source: "https://eupsk.club/documents/euareas.xls"),
            columns: nil, delimiter: delimiter,
            select: ContestListConverter.Selection.parse("EPC Code=code,EPC Name=name,Prefix=prefix"))
        let pattern = try? NSRegularExpression(pattern: keyPattern)
        var entries: [[String]] = []
        var skipped: [String] = []
        var seen: Set<String> = []
        for (index, row) in raw.entries.enumerated() {
            let code = (row.first ?? "").filter { $0 != "." && !$0.isWhitespace }.uppercased()
            let range = NSRange(code.startIndex..., in: code)
            guard pattern?.firstMatch(in: code, range: range) != nil else {
                skipped.append("row \(index + 1): \"\(row.first ?? "")\" is not an EU Area code")
                continue
            }
            guard seen.insert(code).inserted else {
                skipped.append("row \(index + 1): \(code) is repeated")
                continue
            }
            entries.append(ContestList.trimmed([code] + row.dropFirst()))
        }
        guard !entries.isEmpty else { throw ContestList.Failure("no EU Area code found") }
        return (ContestList(id: raw.id, type: .CODES, metadata: raw.metadata, columns: raw.columns, entries: entries),
                skipped)
    }

    /// The set definition next to the list: the same id as the published set, with the values from the list.
    public static func setYaml() -> String {
        """
        schemaVersion: 1
        id: eu_psk_areas
        kind: FIXED
        keyType: TEXT
        enumerable: true
        metadata:
          name: "EPC EU Areas (local list)"
          description: "Made from the club's euareas.xls with mcl-lists epc-areas."
        validation: { keyPattern: "\(keyPattern)" }
        valuesFile: \(listFileName)

        """
    }
}
