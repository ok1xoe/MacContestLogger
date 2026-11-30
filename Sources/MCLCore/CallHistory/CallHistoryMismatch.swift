import Foundation

/// Swift-only (MCL-207): the received exchange checked against the call history — a member number that does not
/// belong to the typed call. Only a warning in the entry window; the QSO is logged as typed.
public struct CallHistoryMismatch: Equatable, Sendable {
    /// The field id.
    public let field: String
    /// What was typed (trimmed, upper case).
    public let typed: String
    /// What the call history gives the typed call for the field (`nil` = nothing).
    public let listed: String?
    /// Other calls the typed value belongs to (only a value with a digit, e.g. a member number), at most 3.
    public let owners: [String]

    public init(field: String, typed: String, listed: String?, owners: [String]) {
        self.field = field
        self.typed = typed
        self.listed = listed
        self.owners = owners
    }

    /// The most calls listed as owners of a typed value.
    public static let ownerLimit = 3

    /// The fields of `exchange` that disagree with the call history:
    /// - the call's record gives the field another value (prefill's rules: the field's column, its type's columns,
    ///   Exch1), or
    /// - the typed value has a digit and belongs to other calls (the reverse lookup) — a number given to the wrong call.
    /// A blank value, RST, RS and the serial number are not checked; a blank call → none.
    public static func of(_ call: String?, _ exchange: JavaLinkedMap<String>,
                          _ received: [ContestDefinition.ExchangeField]?, in history: CallHistory) -> [CallHistoryMismatch] {
        guard let call, !JavaText.isBlank(call), let received else { return [] }
        let key: String = JavaText.toUpperCase(JavaText.trim(call))
        let expected: JavaLinkedMap<String> = history.prefill(key, received)
        var out: [CallHistoryMismatch] = []
        for field in received {
            guard let id = field.id, !CallHistory.isSkipped(field.type),
                  let raw = exchange[id], !JavaText.isBlank(raw) else { continue }
            let typed: String = JavaText.toUpperCase(JavaText.trim(raw))
            let listed: String? = expected[id]
            if let listed, JavaChar.equalsIgnoreCase(listed, typed) {
                continue
            }
            var owners: [String] = []
            if typed.contains(where: \.isNumber) {
                owners = history.reverse(JavaLinkedMap([(id, typed)]), received, limit: ownerLimit + 1)
                    .filter { $0 != key }
                owners = Array(owners.prefix(ownerLimit))
            }
            if listed != nil || !owners.isEmpty {
                out.append(CallHistoryMismatch(field: id, typed: typed, listed: listed, owners: owners))
            }
        }
        return out
    }
}
