/// Texts and input rules of the radio tool windows of v1.1.1 (`RotatorWindow.kt`, `CwReaderWindow.kt`,
/// `WaterfallWindow.kt`, `DigitalInterfaceWindow.kt`): what the windows show and how their small input fields filter
/// what is typed. `tr` texts are `EntryStatus.tr` (translated when shown), literals stay as Kotlin writes them.
public enum RadioWindowTexts {

    // MARK: - input fields

    /// Kotlin `text.filter { it.isDigit() }.take(limit)`: Unicode decimal digits (Java `Character.isDigit` per UTF-16
    /// unit), at most `limit` units.
    public static func digits(_ text: String, limit: Int) -> String {
        let kept: [UInt16] = text.utf16.filter { JavaChar.isDigit($0) }
        return JavaChar.string(Array(kept.prefix(Swift.max(0, limit))))
    }

    /// The CW reader's tone field (`CwReaderWindow.kt:83-86`): `pitchText.toIntOrNull()?.takeIf { it in 200..3000 }`.
    public static func readerTone(_ digits: String) -> Int? {
        guard let value = JavaInteger.parseInt(digits), value >= 200, value <= 3000 else { return nil }
        return Int(value)
    }

    /// The rotator's azimuth field (`RotatorWindow.kt:84`): `manual.toDoubleOrNull()` (Java `Double.parseDouble` after
    /// Kotlin's screening — ASCII digits only; the field holds only digits).
    public static func rotatorFieldAzimuth(_ digits: String) -> Double? {
        guard digits.utf16.allSatisfy({ $0 >= 0x30 && $0 <= 0x39 }) else { return nil }
        return JavaDouble.parseDouble(digits)
    }

    // MARK: - rotator

    /// The big azimuth (`RotatorWindow.kt:70`): `az?.let { "${it.toInt()}°" } ?: "—"` (truncation, NaN → 0).
    public static func rotatorAzimuth(_ azimuth: Double?) -> String {
        guard let azimuth else { return "—" }
        return String(JavaMath.d2i(azimuth)) + "°"
    }

    /// The call line (`RotatorWindow.kt:73-76`): `"$call: $target°"`, `"$call: " + tr("azimut neznámý")`, or the
    /// `"Volačka z pole: —"` (translated; Kotlin left it Czech).
    public static func rotatorCallLine(call: String, target: Int?) -> EntryStatus {
        guard !KotlinStrings.isBlank(call) else { return .tr("Volačka z pole: —") }
        let head: EntryStatus = .verbatim(call + ": ")
        guard let target else { return head.appending(.tr("azimut neznámý")) }
        return head.appending(.verbatim(String(target) + "°"))
    }

    // MARK: - CW reader

    /// `"~$wpm WPM"`.
    public static func readerWpm(_ wpm: Int) -> String {
        "~" + String(wpm) + " WPM"
    }

    /// The text shown before anything was decoded.
    public static func readerPlaceholder(_ pitchText: String) -> EntryStatus {
        .tr("Čekám na CW na %s Hz… (zdroj zvuku: Nastavení → Audio → Příjem)", .string(pitchText))
    }

    /// The audio error line (`"Zvuk: $it"`, not translated).
    public static func readerAudioError(_ message: String) -> String {
        "Zvuk: " + message
    }

    // MARK: - waterfall

    /// The hover text (`WaterfallWindow.kt:85-86`): `String.format(Locale.US, "audio %.0f Hz → %.2f kHz", hz,
    /// rfHz / 1000.0)`.
    public static func waterfallHover(audioHz: Double, rfHz: Int64) -> String {
        JavaFormat.format("audio %.0f Hz → %.2f kHz", .double(audioHz), .double(Double(rfHz) / 1000.0))
    }

    /// The info line without hover (`WaterfallWindow.kt:87`): the raw mode (`?` when blank) and the CW pitch.
    public static func waterfallInfo(rawMode: String, pitchHz: Int) -> EntryStatus {
        let mode: String = KotlinStrings.isBlank(rawMode) ? "?" : rawMode
        return .tr("0–3 kHz audia přijímače · mód %s · CW tón %s Hz", .string(mode), .string(String(pitchHz)))
    }

    /// The audio error instead of the info line (`WaterfallWindow.kt:88`).
    public static func waterfallError(_ message: String) -> EntryStatus {
        .tr("Zvukový vstup: %s (Nastavení → Audio → Vstup přijímače)", .string(message))
    }

    /// The spectrum display's stats box (N1MM: the noise floor, the threshold, the signal count and the resolution).
    public static func spectrumStats(floorDb: Double, thresholdDb: Double, signals: Int, hzPerBin: Double)
        -> EntryStatus {
        .tr("šum %s dB · práh +%s dB · signálů %s · %s Hz/bin",
            .string(JavaFormat.format("%.0f", .double(floorDb))),
            .string(JavaFormat.format("%.0f", .double(thresholdDb))),
            .string(String(signals)),
            .string(JavaFormat.format("%.1f", .double(hzPerBin))))
    }

    /// The UDP spectrum receiver could not bind.
    public static func spectrumReceiveError(_ message: String) -> EntryStatus {
        .tr("Příjem spektra (UDP): %s", .string(message))
    }

    /// The hover text of an external spectrum: the frequency on the band.
    public static func spectrumHover(rfHz: Int64) -> String {
        JavaFormat.format("%.2f kHz", .double(Double(rfHz) / 1000.0))
    }

    /// The external source has sent nothing yet (or receiving is off).
    public static func spectrumWaiting(name: String, receiving: Bool) -> EntryStatus {
        guard receiving else {
            return .tr("Příjem spektra přes UDP je vypnutý (Volby spektra → Zdroj a síť)")
        }
        return KotlinStrings.isBlank(name) ? .tr("Čekám na spektrum přes UDP…")
            : .tr("Čekám na spektrum „%s“ přes UDP…", .string(name))
    }

    /// The info line of an external source: its name.
    public static func spectrumExternalInfo(name: String) -> EntryStatus {
        .tr("Spektrum přes UDP: %s", .string(name))
    }

    /// The info line of the generated demo band.
    public static let spectrumDemoInfo: EntryStatus = .tr("Ukázkové pásmo (generované, bez rádia)")

    /// The info line of the Icom radio's scope.
    public static let spectrumIcomInfo: EntryStatus = .tr("Scope Icomu přes CI-V")

    /// The info line of a Flex radio source: its address.
    public static func spectrumFlexInfo(host: String) -> EntryStatus {
        .tr("Flex SmartSDR: %s", .string(host))
    }

    /// The Flex radio has not sent a line yet.
    public static func spectrumFlexWaiting(host: String) -> EntryStatus {
        .tr("Čekám na panadapter rádia Flex (%s)…", .string(host))
    }

    /// A source other than the receiver audio has no line yet.
    public static let spectrumSourceWaiting: EntryStatus = .tr("Čekám na první řádek spektra…")

    /// A spectrum source failed (it could not start, or it lost its connection).
    public static func spectrumSourceError(_ message: String) -> EntryStatus {
        .tr("Zdroj spektra: %s", .string(message))
    }

    /// The CW pitch line is drawn only when the rig's raw mode starts with `CW` (`raw.uppercase().startsWith("CW")`).
    public static func showsPitchLine(rawMode: String) -> Bool {
        JavaText.toUpperCase(rawMode).hasPrefix("CW")
    }

    // MARK: - digital interface

    /// No modem configured (`DigitalInterfaceWindow.kt:81`).
    public static let digitalNoModem = EntryStatus.tr(
        "Modem není nastavený — Nastavení → Digitální módy → Modem pro RTTY / PSK.")

    /// fldigi did not answer (`DigitalInterfaceWindow.kt:103`): `tr("fldigi nedostupné (%s:%s): %s", host, port,
    /// e.message)`.
    public static func fldigiUnavailable(host: String, port: Int, message: String?) -> EntryStatus {
        .tr("fldigi nedostupné (%s:%s): %s", .string(host), .string(String(port)), .string(message ?? "null"))
    }

    /// The modem status (`"${poll.modem} · ${poll.trx}"`).
    public static func digitalStatus(modem: String, trx: String) -> String {
        modem + " · " + trx
    }
}
