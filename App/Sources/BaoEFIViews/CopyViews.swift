import BaoEFIApplication
import BaoEFIDomain
import BaoEFIPresentation
import SwiftUI

struct StartView: View {
    let model: AppModel
    let partition: EFIPartition

    var body: some View {
        ScreenLayout {
            VStack(spacing: 16) {
                Hero(symbol: partition.symbol, title: partition.driveName, text: "Copy the EFI partition to this Mac before editing.")
                FactBox(facts: [
                    Fact(name: "Partition", value: "\(partition.device), EFI, \(partition.size.asFileSize)"),
                    Fact(name: "Mounted", value: partition.isMounted ? "Yes" : "No"),
                    Fact(name: "Free space on this Mac", value: model.freeSpace?.asFileSize ?? "Unknown"),
                    Fact(name: "Last backup", value: model.backups.first?.createdAt.text ?? "None"),
                ])
                Callout(symbol: "checkmark.shield", color: .green, text: Texts.beforeCopy(isMounted: partition.isMounted))
            }
            .frame(maxWidth: 440)
        } buttons: {
            Spacer()
            Button("Copy to This Mac") { Task { await model.copy() } }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
        }
    }
}

struct CopyingView: View {
    let model: AppModel
    let stage: Stage

    var body: some View {
        ScreenLayout {
            GettingReady(steps: ProgressStep.copying(stage))
        } buttons: {
            Spacer()
            Button("Continue") {}.buttonStyle(.borderedProminent).disabled(true)
        }
    }
}

struct IdentifyingView: View {
    let model: AppModel

    var body: some View {
        ScreenLayout {
            GettingReady(steps: ProgressStep.identifying)
        } buttons: {
            Button("Cancel") { model.discard() }.keyboardShortcut(.cancelAction)
            Spacer()
            Button("Continue") {}.buttonStyle(.borderedProminent).disabled(true)
        }
    }
}

private struct GettingReady: View {
    let steps: [ProgressStep]

    var body: some View {
        VStack(spacing: 16) {
            Hero(symbol: "doc.viewfinder", title: "Getting ready", text: "The OpenCore version is identified from OpenCore.efi in the copy.")
            StepBox(steps: steps)
        }
        .frame(maxWidth: 440)
    }
}

struct IdentifiedView: View {
    let model: AppModel
    let identified: AppModel.Identified

    var body: some View {
        ScreenLayout {
            VStack(spacing: 16) {
                hero
                StepBox(steps: ProgressStep.identified(identified.readiness))
                explanation
                if !identified.copied.warnings.isEmpty {
                    Text("Problems that are already on this EFI").font(.headline).frame(maxWidth: .infinity, alignment: .leading)
                    ProblemBox(problems: identified.copied.warnings)
                }
            }
            .frame(maxWidth: 480)
        } buttons: {
            Button("Discard Copy") { model.discard() }.keyboardShortcut(.cancelAction)
            Spacer()
            if identified.canContinue {
                Button("Continue") { Task { await model.continueToEdit() } }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
            } else {
                Button(identified.readiness == .notRecognized ? "Check for New Releases" : "Try Again", systemImage: "arrow.clockwise") {
                    Task { await model.tryAgain() }
                }
            }
        }
    }

    private var hero: Hero {
        switch identified.readiness {
        case .ready(let build): Hero(symbol: "checkmark.circle", color: .green, title: "Ready to edit", text: "This EFI uses OpenCore \(Texts.name(of: build)).")
        case .validatorUnavailable:
            Hero(symbol: "wifi.exclamationmark", color: .orange, title: "ocvalidate is missing", text: "Your files cannot be checked without it, so you cannot continue yet.")
        case .notRecognized:
            Hero(
                symbol: "questionmark.circle", color: .orange, title: "OpenCore version not recognized",
                text: "OpenCore.efi on this EFI does not match any official release, so the right ocvalidate cannot be chosen."
            )
        case .notInstalled: Hero(symbol: "questionmark.circle", color: .orange, title: "OpenCore not found", text: "There is no OpenCore on this EFI partition.")
        }
    }

    @ViewBuilder private var explanation: some View {
        switch identified.readiness {
        case .ready: EmptyView()
        case .validatorUnavailable: Callout(symbol: "info.circle", text: "The backup is kept. Nothing was changed on the drive.")
        case .notRecognized:
            Callout(symbol: "info.circle", text: """
                This happens with a custom build, a file signed for Secure Boot or Vault, a damaged file, or a release newer than this app knows. \
                Editing is blocked. The backup is kept. Nothing was changed on the drive.
                """)
        case .notInstalled: Callout(symbol: "info.circle", text: "Choose the drive that starts your Mac. The backup is kept. Nothing was changed on the drive.")
        }
    }
}
