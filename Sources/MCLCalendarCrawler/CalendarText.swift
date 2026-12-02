import Foundation

/// Dates, modes and bands as calendar pages write them (English and Russian), turned into the calendar's terms.
enum CalendarText {

    static let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    /// A UTC instant; `nil` for a day that does not exist (31 April). `hour` 24 is midnight of the next day.
    static func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date? {
        guard (1...12).contains(month), (1...31).contains(day), (0...24).contains(hour), (0...59).contains(minute),
              !(hour == 24 && minute != 0) else { return nil }
        let components = DateComponents(calendar: utc, timeZone: utc.timeZone, year: year, month: month, day: day)
        guard components.isValidDate, let midnight = utc.date(from: components) else { return nil }
        return midnight.addingTimeInterval(TimeInterval(hour * 3600 + minute * 60))
    }

    static func year(of date: Date) -> Int { utc.component(.year, from: date) }

    /// The year that puts `month`/`day` nearest to `reference` (a page without years lists the coming months).
    static func nearestYear(month: Int, day: Int, reference: Date) -> Int? {
        let base = year(of: reference)
        let candidates = [base - 1, base, base + 1].compactMap { year in date(year, month, day).map { (year, $0) } }
        return candidates.min { abs($0.1.timeIntervalSince(reference)) < abs($1.1.timeIntervalSince(reference)) }?.0
    }

    /// `jan`…`dec` and the Russian month names in any case (`января`, `Ноябрь`, `дек.`).
    static func month(_ word: String) -> Int? {
        let lower = word.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ". ,"))
        guard lower.count >= 3 else { return nil }
        let stem = String(lower.prefix(3))
        let english = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]
        if let index = english.firstIndex(of: stem) { return index + 1 }
        let russian: [String: Int] = [
            "янв": 1, "фев": 2, "мар": 3, "апр": 4, "май": 5, "мая": 5, "июн": 6, "июл": 7, "авг": 8, "сен": 9,
            "окт": 10, "ноя": 11, "дек": 12,
        ]
        return russian[stem]
    }

    /// `1200` / `12:00` / `12.00` / `1200Z` → (hour, minute).
    static func clock(_ text: String) -> (Int, Int)? {
        let digits = text.filter { $0.isASCII && $0.isNumber }
        guard (3...4).contains(digits.count), let value = Int(digits) else { return nil }
        let (hour, minute) = (value / 100, value % 100)
        guard hour <= 24, minute < 60, !(hour == 24 && minute != 0) else { return nil }
        return (hour, minute)
    }

    // MARK: - modes and bands

    /// Mode names of the contest definitions found in free text (`CW/SSB`, `ТЛГ`, `Digi`, `Phone`).
    static func modes(in text: String) -> [String] {
        let tokens = text.uppercased().split { !($0.isLetter || $0.isNumber) }.map(String.init)
        var found = Set<String>()
        for token in tokens {
            switch token {
            case "CW", "ТЛГ", "ТЕЛЕГРАФ": found.insert("CW")
            case "SSB", "PHONE", "ТЛФ", "ТЕЛЕФОН", "LSB", "USB": found.insert("SSB")
            case "RTTY", "BAUDOT": found.insert("RTTY")
            case "FT8": found.insert("FT8")
            case "FT4": found.insert("FT4")
            case "PSK", "PSK31", "PSK63", "BPSK31", "BPSK63": found.insert("PSK")
            case "SSTV": found.insert("SSTV")
            case "FM": found.insert("FM")
            case "AM": found.insert("AM")
            case "DIGI", "DIGITAL", "DATA", "ЦИФРА": found.insert("DIGITAL")
            case "JT65": found.insert("JT65")
            case "Q65": found.insert("Q65")
            default: continue
            }
        }
        return found.sorted()
    }

    static let meterBands: [String: String] = [
        "2200": "2200m", "630": "630m", "160": "160m", "80": "80m", "60": "60m", "40": "40m", "30": "30m",
        "20": "20m", "17": "17m", "15": "15m", "12": "12m", "10": "10m", "6": "6m", "4": "4m", "2": "2m",
    ]

    /// Lower band edges in MHz (as calendars name the bands: `3.5`, `144`, `1296`).
    static let megahertzBands: [(Double, String)] = [
        (1.8, "160m"), (3.5, "80m"), (5.3, "60m"), (7, "40m"), (10.1, "30m"), (14, "20m"), (18, "17m"), (21, "15m"),
        (24.8, "12m"), (28, "10m"), (50, "6m"), (70, "4m"), (144, "2m"), (430, "70cm"), (432, "70cm"),
        (435, "70cm"), (1296, "23cm"), (1240, "23cm"), (2320, "13cm"), (2300, "13cm"), (3400, "9cm"),
        (5760, "6cm"), (10368, "3cm"), (10000, "3cm"), (24048, "1.25cm"), (24000, "1.25cm"),
    ]

    /// Band names of the contest definitions in a bands cell: `160-10 m`, `1.8, 3.5 МГц`, `144/432 MHz`, `80м`,
    /// `КВ` (HF: the six contest bands), `УКВ` (no band), `70cm`.
    static func bands(in text: String) -> [String] {
        var found = Set<String>()
        let lower = text.lowercased().replacingOccurrences(of: ",", with: " ")
        let words = lower.split { $0.isWhitespace || $0 == "/" || $0 == ";" }.map(String.init)
        if words.contains(where: { $0 == "кв" || $0 == "hf" }) {
            found.formUnion(["160m", "80m", "40m", "20m", "15m", "10m"])
        }
        for groups in HTMLText.matches("(\\d+(?:[.]\\d+)?)\\s*(cm|см)\\b", in: lower) {
            if let number = groups[1] { found.insert(number + "cm") }
        }
        let withoutCm = HTMLText.replace("\\d+(?:[.]\\d+)?\\s*(cm|см)\\b", in: lower, with: " ")
        let megahertz = withoutCm.contains("mhz") || withoutCm.contains("мгц") || withoutCm.contains("ghz")
            || withoutCm.contains("ггц")
        for groups in HTMLText.matches("(\\d+(?:[.]\\d+)?)", in: withoutCm) {
            guard let token = groups[1], let value = Double(token) else { continue }
            if !megahertz, !token.contains("."), let band = meterBands[token] {
                found.insert(band)
            } else if let band = megahertzBands.first(where: { abs($0.0 - value) < 0.0001 })?.1 {
                found.insert(band)
            } else if megahertz, let band = megahertzBands.first(where: { abs($0.0 - value * 1000) < 0.5 })?.1 {
                found.insert(band)  // GHz
            }
        }
        // A range `160-10 m` names every contest band in between.
        if !megahertz, let range = HTMLText.firstMatch("\\b(160|80|40|20|15)\\s*[-–]\\s*(80|40|20|15|10)\\s*(m|м)\\b",
                                                       in: withoutCm),
           let from = range[1].flatMap(Int.init), let to = range[2].flatMap(Int.init) {
            for meters in [160, 80, 40, 20, 15, 10] where meters <= from && meters >= to { found.insert("\(meters)m") }
        }
        return found.sorted()
    }
}
