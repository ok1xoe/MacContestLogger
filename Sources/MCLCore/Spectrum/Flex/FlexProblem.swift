import Foundation

/// What went wrong with a Flex radio source. The description is the Czech translation key with its details filled
/// in (core errors describe themselves in Czech); `status` is the same text for the window's info line, translated
/// where it is shown.
public enum FlexProblem: Error, Equatable, Sendable, CustomStringConvertible {
    /// No radio address is set.
    case noHost
    /// The network is switched off (`MCL_INERT_NETWORK`).
    case networkDisabled
    /// The UDP socket for the radio's data could not be opened.
    case dataPort(String)
    /// The command channel could not be opened.
    case connect(String)
    /// The command channel ended.
    case lost(String?)
    /// The radio refused a command: the command, the code (hex) and the radio's text.
    case command(String, String, String)
    /// The radio removed the panadapter (another client or the radio itself).
    case panadapterRemoved
    /// An error message of the radio.
    case radio(String)

    public var status: EntryStatus {
        switch self {
        case .noHost:
            return .tr("Zadej adresu rádia Flex (Volby spektra → Zdroj a síť)")
        case .networkDisabled:
            return .tr("Síť je vypnutá (MCL_INERT_NETWORK)")
        case .dataPort(let detail):
            return .tr("Nelze otevřít UDP port pro data rádia Flex: %s", .string(detail))
        case .connect(let detail):
            return .tr("Nelze se spojit s rádiem Flex: %s", .string(detail))
        case .lost(let detail):
            if let detail, !detail.isEmpty {
                return .tr("Spojení s rádiem Flex bylo ztraceno: %s", .string(detail))
            }
            return .tr("Spojení s rádiem Flex bylo ztraceno")
        case .command(let command, let code, let text):
            return .tr("Rádio Flex odmítlo příkaz „%s“ (kód %s): %s", .string(command), .string(code), .string(text))
        case .panadapterRemoved:
            return .tr("Rádio Flex zrušilo panadapter")
        case .radio(let text):
            return .tr("Zpráva rádia Flex: %s", .string(text))
        }
    }

    public var description: String {
        status.czech
    }
}
