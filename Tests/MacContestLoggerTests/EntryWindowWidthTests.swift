import AppKit
import Foundation
@testable import MacContestLogger
@testable import MCLAppModel
import MCLCore
import SwiftUI
import Testing

/// The main (entry) window sizes itself from its content (`.windowResizability(.contentSize)` + `fixedSize`), so no
/// informational text may take part in its width: the hints of the frequency strip, the SCP / N+1 rows and the status
/// line fill the width the window has and wrap or truncate, but never widen (or later shrink) the window. Each row's
/// ideal width (what a `fixedSize` window asks of it) must not depend on what it shows.
@MainActor @Suite(.serialized) struct EntryWindowWidthTests {

    /// The ideal width of `view` at the stepper's `fontSize` (the width it asks of a `fixedSize` window).
    static func idealWidth<V: View>(_ view: V, fontSize: Int) -> CGFloat {
        let controller = NSHostingController(rootView: view.environment(\.windowFontSize, fontSize).fixedSize())
        return controller.sizeThatFits(in: CGSize(width: CGFloat.infinity, height: CGFloat.infinity)).width
    }

    /// The informational rows of the entry window, in their ideal widths.
    static func rowWidths(_ app: AppModel, fontSize: Int) -> [String: CGFloat] {
        let panel: EntryPanel = app.panel(vfo: 0)
        return [
            "frequency strip": idealWidth(FrequencyStripView(app: app, panel: panel, focus: EntryFocusController()),
                                          fontSize: fontSize),
            "SCP": idealWidth(ScpSuggestionsView(app: app, panel: panel), fontSize: fontSize),
            "N+1": idealWidth(NPlusOneView(app: app, panel: panel), fontSize: fontSize),
            "status line": idealWidth(StatusBarView(app: app), fontSize: fontSize),
        ]
    }

    @Test func typedCallsAndLongTextsDoNotChangeTheRowWidths() async throws {
        let demo: ShotDemo = try await ShotDemo.make(language: "cs", withCty: true)
        defer { demo.remove() }
        let app: AppModel = demo.model
        // A station position: the strip shows the bearing and the distance too (the longest hint).
        app.config.config.station.latitude = "50.1"
        app.config.config.station.longitude = "14.4"
        for fontSize in [12, 16] {
            app.entry.callChanged("")
            app.status.showVerbatim("")
            let empty: [String: CGFloat] = Self.rowWidths(app, fontSize: fontSize)

            // A call with a country, bearing and multiplier chips in the strip; a long status message.
            app.entry.callChanged("DL1AB")
            app.status.showVerbatim(String(repeating: "Rozložení oken „OK1K CQ WW SSB“ uloženo ", count: 6))
            let typed: [String: CGFloat] = Self.rowWidths(app, fontSize: fontSize)

            #expect(app.entry.bearingLine?.contains(" km") == true)
            for (row, width) in empty {
                #expect(typed[row] == width, "font \(fontSize), \(row): \(width) pt empty, \(typed[row] ?? 0) pt typed")
            }
        }
    }

    @Test func hintsWrapIntoTheNextRowAndAreCutOnlyInTheLastOne() {
        let slots = ChipRowsLayout.arrange(widths: [60, 60, 60], width: 130, rows: 2, spacing: 6, minCutWidth: 24)
        #expect(slots == [.init(x: 0, row: 0, width: 60), .init(x: 66, row: 0, width: 60),
                          .init(x: 0, row: 1, width: 60)])

        // Too long for any row: cut to the room left in the last row; the items after it are not shown.
        let cut = ChipRowsLayout.arrange(widths: [60, 300, 20], width: 130, rows: 2, spacing: 6, minCutWidth: 24)
        #expect(cut == [.init(x: 0, row: 0, width: 60), .init(x: 0, row: 1, width: 130), nil])

        // Calls are never cut: one that does not fit is left out.
        let calls = ChipRowsLayout.arrange(widths: [60, 60, 60], width: 150, rows: 1, spacing: 2,
                                           minCutWidth: .infinity)
        #expect(calls == [.init(x: 0, row: 0, width: 60), .init(x: 62, row: 0, width: 60), nil])
    }
}
