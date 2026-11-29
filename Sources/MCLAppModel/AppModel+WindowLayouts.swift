import Foundation
import MCLCore

/// The saved window layouts as the menu and the „Rozložení oken" gallery use them: a save records the time and the
/// open contest, applying one moves the windows and opens the layout's windows.
extension AppModel {

    /// The gallery window's id (`WindowsModel.notPersisted`: it is not reopened after a restart).
    public static let layoutsWindowId = "layouts"

    /// Saves the current layout under `name` with the contest open now; the pending window moves are written first.
    public func saveWindowLayout(name: String) async {
        geometry.flush()
        let contestId: String? = contest.isActive ? contest.activeId : nil
        let contestName: String? = contest.isActive
            ? KotlinStrings.nilIfBlank(contest.activeName ?? contest.activeId) : nil
        await profiles.saveLayout(name: name, contestId: contestId, contestName: contestName)
    }

    /// Applies a saved layout to the current contest: the windows move to its places and its windows open.
    public func applyWindowLayout(name: String) async {
        guard let ids = await profiles.restoreLayout(name: name) else { return }
        for id in ids where WindowsModel.implemented.contains(id) {
            windows.setOpen(id, true)
        }
    }

    /// Tools › Restore window layout: the gallery of the saved layouts.
    public func openLayoutGallery() {
        windows.setOpen(Self.layoutsWindowId, true)
        Task { await profiles.refreshLayouts() }
    }
}
