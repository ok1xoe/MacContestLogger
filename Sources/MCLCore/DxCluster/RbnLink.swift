/// Link to a station's spots on the Reverse Beacon Network (Java `dxcluster.RbnLink`) — „Zobrazit RBN spoty této
/// stanice" of the Info window. The old `dxsd1/dxsd1.php?c=…&t=dx` page now redirects to `main.php` and drops the
/// call, so the link uses `main.php` with the options its own script reads from the address (MCL-29):
/// `spotted_call` = who hears this station, `rows` = how many spots it shows (one of the page's 5, 10, 15, 20, 25,
/// 30, 40, 50, 100).
public enum RbnLink {

    private static let base = "https://www.reversebeacon.net/main.php"

    /// The row counts the Info window offers (N1MM's 25 / 50 / 100).
    public static let rowOptions: [Int] = [25, 50, 100]

    /// The counts the page accepts.
    static let pageRows: [Int] = [5, 10, 15, 20, 25, 30, 40, 50, 100]

    /// URL of the given station's spots with `rows` rows (a count the page does not offer becomes the nearest lower
    /// one, at least 5); `nil` without a callsign (Java `isBlank`). The callsign is trimmed with Java `trim()`,
    /// uppercased and encoded like `URLEncoder` (`OK1K/P` → `OK1K%2FP`).
    public static func spotsOfStation(_ call: String?, rows: Int = 25) -> String? {
        guard let call, !JavaText.isBlank(call) else { return nil }
        let encoded = JavaUrlEncoder.encode(JavaText.trim(call).uppercased())
        let shown: Int = pageRows.last { $0 <= rows } ?? pageRows[0]
        return base + "?rows=" + String(shown) + "&spotted_call=" + encoded
    }
}
