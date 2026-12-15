import AppKit
import MCLAppModel
import MCLCore
import SwiftUI

/// „Vybrat adresář…" beside a folder path field, shown in the App Store build only: the sandbox opens a folder to
/// the app only when the user picks it in a panel, a typed path alone gives no access.
struct SandboxFolderButton: View {
    let language: LanguageModel
    let chosen: (String) -> Void

    var body: some View {
        Button {
            guard let url = DirectoryPanel.choose(title: language.tr("Vybrat adresář…")) else { return }
            chosen(url.path)
        } label: {
            Text(verbatim: language.tr("Vybrat adresář…"))
        }
        .buttonStyle(.borderedProminent)
    }
}
