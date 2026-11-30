import AppKit
import MCLAppModel
import MCLCore
import SwiftUI

/// The header of an entry window with two entry windows (SO2V/SO2R, `EP:1045-1051`): N1MM's focus LEDs — green =
/// the entry (RX, keyboard) focus, red = the transmit focus, orange while it transmits — then `tr("Rig %s")` in SO2R,
/// otherwise „VFO A"/„VFO B", „ — " and the state in the primary colour or muted.
struct EntryWindowHeader: View {
    let app: AppModel
    let vfo: Int

    var body: some View {
        let rig: MCLAppModel.RigModel = app.rig
        if rig.vfo.twoEntryWindows {
            let active: Bool = rig.vfo.activeVfo == vfo
            let transmitFocus: Bool = rig.vfo.txVfo == vfo
            let keying: Bool = transmitFocus && (app.keyer.isSending || app.keyer.isTuning)
            HStack(spacing: 4) {
                Circle()
                    .fill(active ? Color.green : Color.secondary.opacity(0.25))
                    .frame(width: 9, height: 9)
                Circle()
                    .fill(keying ? Color.orange : transmitFocus ? Color.red : Color.secondary.opacity(0.25))
                    .frame(width: 9, height: 9)
                Text(verbatim: Self.text(so2r: rig.vfo.so2r, vfo: vfo, active: active, transmitFocus: transmitFocus,
                                         language: app.language))
                    .windowFont(12, weight: .medium)
                    .foregroundStyle(active ? AnyShapeStyle(.mclPrimary) : AnyShapeStyle(Color.secondary))
                // N1MM: each window has its own Run/S&P.
                let run: Bool = app.operating.isRun(window: vfo)
                Text(verbatim: run ? "Run" : "S&P")
                    .windowFont(11, weight: .semibold)
                    .padding(.horizontal, 5)
                    .background(Capsule().fill(run ? Color.accentColor.opacity(0.25) : Color.secondary.opacity(0.15)))
            }
            .accessibilityElement(children: .combine)
        }
    }

    static func text(so2r: Bool, vfo: Int, active: Bool, transmitFocus: Bool = true,
                     language: LanguageModel) -> String {
        let name: String
        if so2r {
            name = language.tr("Rig %s", .int(vfo + 1))
        } else {
            name = vfo == 0 ? "VFO A" : "VFO B"
        }
        let state: String
        if active && transmitFocus {
            state = language.tr("aktivní (vysílá)")
        } else if active {
            state = language.tr("příjem (fokus RX)")
        } else if transmitFocus {
            state = language.tr("vysílá (fokus TX)")
        } else {
            state = language.tr("klikni do okna pro přepnutí")
        }
        return name + " — " + state
    }
}

/// The frequency strip (Kotlin `InfoBar`, `EP:1052-1062, 1544-1690`): the editable frequency (sets the band without
/// CAT), `kHz`, SPLIT with the transmit frequency of the active rig (`state.cat.state`, in both windows as Kotlin),
/// the mode (a picker in a digital contest), „VFO A" (Kotlin writes it in the VFO B window too) and the TRX icon of
/// the window's rig.
struct FrequencyStripView: View {
    let app: AppModel
    let panel: EntryPanel
    let focus: EntryFocusController

    var body: some View {
        let entry: EntryModel = panel.entry
        let onStrip = AccentToken(kind: .onStrip)
        HStack(alignment: .center, spacing: 0) {
            WindowFontReader { size in
                EntryTextField(key: nil, text: entry.form.freqKHz, transform: .frequency,
                               fontSize: WindowFont.size(22, windowSize: size), bold: true, placeholder: "----.--",
                               accessibilityLabel: "kHz", onChange: { entry.setFrequency($0) })
                    .frame(width: 150 * Double(size) / Double(WindowFont.defaultSize),
                           height: WindowFont.size(34, windowSize: size))
            }
            Text(verbatim: "kHz")
                .windowFont(16, weight: .bold, design: .monospaced)
                .fixedSize()
                .padding(.leading, 4)
            SplitLabel(state: app.rig.activeState)
                .fixedSize()
            Spacer().frame(width: 12)
            ModeLabel(app: app, entry: entry)
                .fixedSize()
            if entry.isShown(.hints) {
                StripHintsView(app: app, panel: panel, focus: focus)
            }
            Spacer(minLength: 0)
            if entry.showsUtcClock {
                UtcClockView()
                    .padding(.trailing, 10)
            }
            Text(verbatim: "VFO A")
                .windowFont(13, design: .monospaced)
                .fixedSize()
            TrxButton(app: app, vfo: panel.vfo)
                .fixedSize()
                .padding(.leading, 6)
        }
        .foregroundStyle(onStrip)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 6).fill(.mclStrip))
    }
}

/// „SPLIT" and, with a known transmit frequency, `" TX %.1f"` kHz (Kotlin `Locale.US`), in the error colour.
private struct SplitLabel: View {
    let state: RigState?

    var body: some View {
        if let state, state.split {
            Text(verbatim: Self.text(txFreqHz: state.txFreqHz))
                .windowFont(14, weight: .bold, design: .monospaced)
                .foregroundStyle(Color(domain: DomainColors.dupe))
                .padding(.leading, 10)
        }
    }

    static func text(txFreqHz: Int64) -> String {
        txFreqHz > 0 ? "SPLIT TX " + EntryFormat.oneDecimal(Double(txFreqHz) / 1000.0) : "SPLIT"
    }
}

/// The mode: a menu of the digital modes in a digital contest, otherwise its name.
private struct ModeLabel: View {
    let app: AppModel
    let entry: EntryModel

    var body: some View {
        if EntryGrid.digiPickable(app.contest, mode: entry.form.mode) {
            Menu {
                ForEach(EntryGrid.digiModes, id: \.self) { mode in
                    Button(mode.rawValue) { entry.setMode(mode) }
                }
            } label: {
                Text(verbatim: entry.form.mode.rawValue)
                    .windowFont(16, weight: .bold, design: .monospaced)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
        } else {
            Text(verbatim: entry.form.mode.rawValue)
                .windowFont(16, weight: .bold, design: .monospaced)
        }
    }
}

/// The hints of the entry window, in the strip between the mode and „VFO A": the DUPE and multiplier chips of the
/// contest preview first (Kotlin shows them in a row under the fields), then the worked-before strip, the callbook
/// line and the reverse call history lookup (Kotlin shows them in rows under the fields too; Check partial and N+1
/// stay under the call field on their own `SCP:` and `N+1:` rows),
/// a deliberate UI divergence from Java v1.1.1. At most two rows; the strip always reserves the height of two rows and
/// takes only the width the window has left, so the window does not change size while the hints come and go.
private struct StripHintsView: View {
    let app: AppModel
    let panel: EntryPanel
    let focus: EntryFocusController

    var body: some View {
        let language: LanguageModel = app.language
        WindowFontReader { size in
            ChipRowsLayout(rows: 2, rowHeight: WindowFont.size(20, windowSize: size)) {
                if let quick = panel.entry.quickEdit {
                    ChipView(text: language.tr("QuickEdit %s/%s", .int(quick.position), .int(quick.count)),
                             background: DomainColors.quickEdit, foreground: .labelColor)
                }
                if app.contest.isActive, panel.entry.quickEdit == nil,
                   case .contest(let dupe, let chips) = EntryFeedback.of(entry: panel.entry, contest: app.contest) {
                    if dupe {
                        ChipView(text: "DUPE", background: DomainColors.dupe, foreground: .white)
                    }
                    ForEach(Array(chips.enumerated()), id: \.offset) { _, chip in
                        let colors = DomainColors.chip(chip.state)
                        ChipView(text: chip.bindingId + ": " + language.tr(chip.stateKey),
                                 background: colors.background, foreground: colors.text)
                    }
                }
                if let warning = app.gridWarning(panel.entry) {
                    ChipView(text: warning, background: DomainColors.dupe, foreground: .white)
                        .help(language.tr("Lokátor neodpovídá zemi volačky — zkontroluj ho"))
                }
                WorkedBeforeStripView(app: app, panel: panel)
                if panel.entry.isShown(.bearing), let bearing = panel.entry.bearingLine {
                    Text(verbatim: bearing)
                        .windowFont(11, weight: .medium, design: .monospaced)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .accessibilityIdentifier("entry.bearing")
                }
                CallbookLineView(app: app, panel: panel)
                CallHistoryLineView(panel: panel)
                CallHistoryMismatchView(app: app, panel: panel)
                UserTextLineView(app: app, panel: panel)
                ReverseLookupView(app: app, panel: panel, focus: focus)
            }
        }
        .padding(.leading, 12)
        .layoutPriority(1)
    }
}

/// Items left to right, wrapping into at most `rows` rows, always as tall as `rows` rows of `rowHeight`; the rows are
/// centred vertically in the strip. The layout never widens its window: it has no ideal width of its own (a
/// `fixedSize` window sizes itself from the other rows) and fills only the width it is given. An item that does not
/// fit the rest of its row goes to the next one; one that fits no row whole is cut to the room left in the last row
/// (its text truncates), and the items after it are not shown.
struct ChipRowsLayout: Layout {
    let rows: Int
    let rowHeight: CGFloat
    var spacing: CGFloat = 6
    var rowSpacing: CGFloat = 2
    /// Less room than this is not worth a cut item: it is left out.
    var minCutWidth: CGFloat = 24

    struct Slot: Equatable {
        let x: CGFloat
        let row: Int
        /// The width offered to the item: its own, or less when it is cut.
        let width: CGFloat
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        // An unspecified or unbounded width (the ideal size of a `fixedSize` window) gets none: the content must not
        // decide the window's width.
        let width: CGFloat = proposal.width.flatMap { $0.isFinite ? $0 : nil } ?? 0
        let widths: [CGFloat] = subviews.map { $0.sizeThatFits(.unspecified).width }
        let slots: [Slot?] = Self.arrange(widths: widths, width: width, rows: rows, spacing: spacing,
                                          minCutWidth: minCutWidth)
        let used: CGFloat = slots.compactMap { $0.map { $0.x + $0.width } }.max() ?? 0
        return CGSize(width: Swift.min(used, width), height: CGFloat(rows) * rowHeight + CGFloat(rows - 1) * rowSpacing)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let widths: [CGFloat] = subviews.map { $0.sizeThatFits(.unspecified).width }
        let slots: [Slot?] = Self.arrange(widths: widths, width: bounds.width, rows: rows, spacing: spacing,
                                          minCutWidth: minCutWidth)
        let used: Int = (slots.compactMap { $0?.row }.max() ?? -1) + 1
        let usedHeight: CGFloat = CGFloat(used) * rowHeight + CGFloat(Swift.max(used - 1, 0)) * rowSpacing
        let top: CGFloat = bounds.minY + (bounds.height - usedHeight) / 2
        for (index, slot) in slots.enumerated() {
            guard let slot else {
                // No room: placed out of sight with no size (and out of the way of clicks).
                subviews[index].place(at: CGPoint(x: bounds.minX - 10_000, y: bounds.minY), anchor: .topLeading,
                                      proposal: ProposedViewSize(width: 0, height: 0))
                continue
            }
            let y: CGFloat = top + CGFloat(slot.row) * (rowHeight + rowSpacing)
            subviews[index].place(at: CGPoint(x: bounds.minX + slot.x, y: y), anchor: .topLeading,
                                  proposal: ProposedViewSize(width: slot.width, height: rowHeight))
        }
    }

    /// Where each item goes in `width`; nil = not shown. An item of zero width (an empty view) takes no room.
    static func arrange(widths: [CGFloat], width: CGFloat, rows: Int, spacing: CGFloat,
                        minCutWidth: CGFloat) -> [Slot?] {
        var slots: [Slot?] = []
        var x: CGFloat = 0
        var row = 0
        var full = false
        for itemWidth in widths {
            if itemWidth <= 0 {
                slots.append(Slot(x: 0, row: Swift.min(row, rows - 1), width: 0))
                continue
            }
            if full || rows <= 0 {
                slots.append(nil)
                continue
            }
            if x > 0 && x + itemWidth > width && row + 1 < rows {
                row += 1
                x = 0
            }
            let room: CGFloat = width - x
            if itemWidth <= room {
                slots.append(Slot(x: x, row: row, width: itemWidth))
                x += itemWidth + spacing
            } else {
                // Fits no row whole: cut to the room left (or left out), and nothing more is shown after it.
                slots.append(room >= minCutWidth ? Slot(x: x, row: row, width: room) : nil)
                full = true
            }
        }
        return slots
    }
}

/// N1MM „Show GMT Time": the UTC clock of the Entry window.
struct UtcClockView: View {
    private static let format: Date.FormatStyle = {
        var style = Date.FormatStyle(date: .omitted, time: .standard, locale: Locale(identifier: "en_GB"))
        style.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        return style
    }()

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            Text(verbatim: context.date.formatted(Self.format) + " UTC")
                .windowFont(13, weight: .medium, design: .monospaced)
                .fixedSize()
        }
    }
}
