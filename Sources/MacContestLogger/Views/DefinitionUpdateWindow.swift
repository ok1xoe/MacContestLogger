import MCLAppModel
import MCLCore
import SwiftUI

/// „Aktualizovat definice z internetu" (Tools menu and the contest calendar): a window with the live log of what
/// the update is doing, a progress bar, the closing counts and a Zrušit button while it runs (closing the window cancels too) and Zavřít.
struct DefinitionUpdateWindowView: View {
    let host: AppHost

    var body: some View {
        DialogWindowView(host: host, dialog: .definitionUpdate, padding: 12, title: { app in
            app.language.tr("Aktualizace definic závodů")
        }) { app in
            DefinitionUpdateContent(app: app)
        }
    }
}

/// Opens (or brings to the front) the update window whenever an update starts, from the window it was started in.
/// The calendar's „Aktualizovat definice z internetu" buttons start the update there, so the window must not depend
/// on another window's presenter to appear: `openWindow` of a window that is already open only raises it.
struct DefinitionUpdateWindowOpener: ViewModifier {
    let dataTools: DataToolsModel

    @Environment(\.openWindow) private var openWindow

    func body(content: Content) -> some View {
        content.onChange(of: dataTools.definitionUpdate.map(ObjectIdentifier.init)) { _, started in
            if started != nil {
                openWindow(id: DialogsModel.Window.definitionUpdate.rawValue)
            }
        }
    }
}

private struct DefinitionUpdateContent: View {
    let app: AppModel

    var body: some View {
        if let session = app.dataTools.definitionUpdate {
            DefinitionUpdateForm(app: app, session: session)
        } else {
            Spacer()
        }
    }
}

private struct DefinitionUpdateForm: View {
    let app: AppModel
    let session: DefinitionUpdateSession

    private var language: LanguageModel { app.language }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(verbatim: headline).windowFont(14, weight: .semibold)
            if session.isRunning {
                if let fraction = session.fraction {
                    ProgressView(value: fraction)
                } else {
                    ProgressView().progressViewStyle(.linear)
                }
            }
            log
            if case .cancelled = session.phase {
                Text(verbatim: language.tr("Aktualizace byla zrušena, nic se neuložilo."))
                    .windowFont(12, weight: .medium)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("definitionUpdate.summary")
            }
            if let report = session.report {
                Text(verbatim: report.summary(language.translator))
                    .windowFont(12, weight: .medium)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("definitionUpdate.summary")
            }
            DialogButtonRow {
                if session.isRunning {
                    Button(language.tr("Zrušit")) {
                        session.requestCancel()
                    }
                    .disabled(session.isCancelling)
                    .accessibilityIdentifier("definitionUpdate.cancel")
                }
                // Closing the window while it runs cancels the update.
                Button(language.tr("Zavřít")) {
                    app.dialogs.setOpen(.definitionUpdate, false)
                }
                .keyboardShortcut(.defaultAction)
                .accessibilityIdentifier("definitionUpdate.close")
            }
        }
    }

    private var headline: String {
        switch session.phase {
        case .running: return session.isCancelling ? language.tr("Rušení aktualizace…")
                                                   : language.tr("Aktualizace definic probíhá…")
        case .finished: return session.hasProblems ? language.tr("Aktualizace skončila s chybami")
                                                   : language.tr("Aktualizace dokončena")
        case .failed: return language.tr("Aktualizace definic selhala")
        case .cancelled: return language.tr("Aktualizace definic zrušena")
        }
    }

    private var log: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(session.lines) { line in
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Image(systemName: symbol(line.kind))
                                .foregroundStyle(color(line.kind))
                                .frame(width: 16)
                                .accessibilityHidden(true)
                            Text(verbatim: text(line))
                                .windowFont(12, design: .monospaced)
                                .foregroundStyle(line.kind == .step || line.kind == .unchanged ? .secondary : .primary)
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .id(line.id)
                    }
                }
                .padding(6)
            }
            .background(RoundedRectangle(cornerRadius: 6).fill(Color.secondary.opacity(0.08)))
            .frame(maxHeight: .infinity)
            .onChange(of: session.lines.count) {
                if let last = session.lines.last {
                    proxy.scrollTo(last.id, anchor: .bottom)
                }
            }
            .accessibilityIdentifier("definitionUpdate.log")
        }
    }

    private func text(_ line: DefinitionUpdateSession.Line) -> String {
        let head: String = language.text(line.message)
        guard let detail = line.detail else { return head }
        return head + " — " + language.tr(detail)
    }

    private func symbol(_ kind: DefinitionUpdateSession.Kind) -> String {
        switch kind {
        case .step: return "arrow.right.circle"
        case .new: return "plus.circle.fill"
        case .updated: return "arrow.triangle.2.circlepath.circle.fill"
        case .unchanged: return "checkmark.circle"
        case .kept: return "pencil.circle.fill"
        case .failed: return "exclamationmark.triangle.fill"
        case .removed: return "minus.circle.fill"
        }
    }

    private func color(_ kind: DefinitionUpdateSession.Kind) -> Color {
        switch kind {
        case .step, .unchanged: return .secondary
        case .new: return .green
        case .updated: return .blue
        case .kept: return .orange
        case .failed: return .red
        case .removed: return .purple
        }
    }
}
