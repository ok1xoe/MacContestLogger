import AppKit
import MCLAppModel
import MCLCore
import SwiftUI

/// „Test spojení" (MCL-147): the button and the steps of the last test, each with ✓ / ✗ / ⚠ / –, what was found and,
/// for a failed or warned step, what to check. Used by the CAT window and the first-run guide.
struct CatConnectionTestView: View {
    let app: AppModel

    var body: some View {
        let language: LanguageModel = app.language
        let rig: MCLAppModel.RigModel = app.rig
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Button {
                    rig.runConnectionTest()
                } label: {
                    Text(verbatim: language.tr("Test spojení"))
                        .windowFont(13)
                }
                .disabled(rig.connectionTestRunning)
                .help(language.tr("Ověří po krocích port, rigctld, rádio, kmitočet a model (jen čtení, nic nevysílá)"))
                // MCL-150: the troubleshooting page of the guide, in the UI language (Czech page for Czech).
                Button {
                    app.callbook.openDocs(.page(CatTestTexts.troubleshootingPage(language: app.language.code)))
                } label: {
                    Text(verbatim: language.tr("Řešení potíží…"))
                        .windowFont(13)
                }
                .help(language.tr("Nejčastější příčiny, proč se rádio nepřipojí, a co s nimi"))
                if rig.connectionTestRunning {
                    ProgressView()
                        .controlSize(.small)
                    Text(verbatim: language.tr("Testuji spojení…"))
                        .windowFont(12)
                        .foregroundStyle(.secondary)
                }
            }
            if let steps = rig.connectionTestSteps {
                ForEach(Array(steps.enumerated()), id: \.offset) { _, step in
                    CatTestStepRow(step: step, language: language)
                }
            }
        }
    }
}

private struct CatTestStepRow: View {
    let step: CatConnectionTest.Step
    let language: LanguageModel

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(verbatim: Self.mark(step.outcome))
                .windowFont(13, weight: .bold)
                .foregroundStyle(Self.color(step.outcome))
                .frame(width: 16)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(verbatim: language.tr(CatTestTexts.title(step.kind)))
                        .windowFont(13, weight: .medium)
                    if let detail = step.detail {
                        Text(verbatim: detail)
                            .windowFont(12, design: .monospaced)
                            .foregroundStyle(.secondary)
                    } else if step.outcome == .skipped {
                        Text(verbatim: language.tr("přeskočeno"))
                            .windowFont(12)
                            .foregroundStyle(.secondary)
                    }
                }
                if let reason = step.reason {
                    Text(verbatim: CatTestTexts.advice(reason, language: language))
                        .windowFont(12)
                        .foregroundStyle(Self.color(step.outcome))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    static func mark(_ outcome: CatConnectionTest.Outcome) -> String {
        switch outcome {
        case .passed: return "✓"
        case .failed: return "✗"
        case .warning: return "⚠"
        case .skipped: return "–"
        }
    }

    static func color(_ outcome: CatConnectionTest.Outcome) -> Color {
        switch outcome {
        case .passed: return .green
        case .failed: return Color(domain: DomainColors.dupe)
        case .warning: return .orange
        case .skipped: return .secondary
        }
    }
}

/// The step titles and the advice of the connection test (Czech keys, translated with `tr`).
@MainActor
enum CatTestTexts {
    /// The guide's „Radio does not connect" page: the Czech one for the Czech UI, the English one otherwise.
    static func troubleshootingPage(language: String) -> String {
        language == LanguageCatalog.sourceCode ? "cs/radio-troubleshooting.md" : "radio-troubleshooting.md"
    }

    static func title(_ kind: CatConnectionTest.StepKind) -> String {
        switch kind {
        case .port: return "Sériový port"
        case .daemon: return "rigctld odpovídá"
        case .rig: return "Rádio odpovídá"
        case .frequency: return "Kmitočet načten"
        case .model: return "Model rádia"
        }
    }

    static func advice(_ reason: CatConnectionTest.Reason, language: LanguageModel) -> String {
        switch reason {
        case .noPortChosen:
            return language.tr("Není vybraný sériový port — vyber ho v Nastavení → Hardware → Set.")
        case .portMissing(let port):
            return language.tr("Port %s nebyl nalezen — zkontroluj kabel a USB převodník (případně jeho ovladač) a vyber port znovu.",
                               .string(port))
        case .daemonNotStarted:
            return language.tr("rigctld spouští aplikace až při připojení CATu — stiskni TRX a test zopakuj.")
        case .daemonUnreachable(let host, let port):
            return language.tr("Na %s:%s neodpovídá rigctld — spusť ho, nebo v Nastavení zvol, že ho spouští aplikace.",
                               .string(host), .int(port))
        case .rigSilent(let message):
            return language.tr("rigctld běží, ale rádio neodpovídá (%s) — zkontroluj napájení rádia, kabel, port a rychlost (musí odpovídat menu rádia).",
                               .message(message))
        case .implausibleFrequency(let hz):
            return language.tr("Rádio vrátilo nesmyslný kmitočet (%s Hz) — zkontroluj model rádia v nastavení.",
                               .string(String(hz)))
        case .modelMismatch(let reported, let configured):
            return language.tr("rigctld je nastavený na %s, v MCL je %s — sjednoť model, jinak příkazy nemusí fungovat.",
                               .string(reported), .string(configured))
        }
    }
}
