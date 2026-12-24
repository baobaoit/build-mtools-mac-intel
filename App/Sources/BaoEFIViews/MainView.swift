import BaoEFIDomain
import BaoEFIPresentation
import SwiftUI

/// The whole window.
public struct MainView: View {
    @Bindable private var model: AppModel

    public init(model: AppModel) {
        _model = Bindable(model)
    }

    public var body: some View {
        NavigationSplitView {
            Sidebar(model: model)
                .navigationSplitViewColumnWidth(min: 210, ideal: 230, max: 320)
        } detail: {
            VStack(spacing: 0) {
                if let step = model.step, model.selection != nil { StepIndicator(current: step) }
                screen
            }
            .frame(minWidth: 780, maxWidth: .infinity, minHeight: 480, maxHeight: .infinity)
        }
        .navigationTitle("BaoEFI")
        .windowDismissBehavior(model.canClose ? .automatic : .disabled)
        .alert(model.message ?? "", isPresented: $model.hasMessage) {
            Button("OK") {}
        }
        .task { await model.launch() }
        .task { await model.followPartitions() }
    }

    @ViewBuilder private var screen: some View {
        switch model.screen {
        case .starting: ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        case .unsettled: UnsettledView(model: model)
        case .start: start
        case .copying(let stage): CopyingView(model: model, stage: stage)
        case .identifying: IdentifyingView(model: model)
        case .identified(let identified): IdentifiedView(model: model, identified: identified)
        case .editing(let editing): EditView(model: model, editing: editing)
        case .reviewing(let review): ReviewView(model: model, review: review)
        case .writing(let writing): WritingView(model: model, writing: writing)
        case .finished(let finished): FinishedView(model: model, finished: finished)
        case .askingToRestore(let question): RestoreView(model: model, question: question)
        }
    }

    @ViewBuilder private var start: some View {
        if let partition = model.selectedPartition {
            StartView(model: model, partition: partition)
        } else if model.cannotListDrives {
            ContentUnavailableView {
                Label("The drives could not be listed", systemImage: "exclamationmark.triangle")
            } actions: {
                Button("Try Again") { Task { await model.refresh() } }.disabled(!model.canRefresh)
            }
        } else if model.partitions?.entries.isEmpty == false {
            ContentUnavailableView(
                "No EFI partition can be used", systemImage: "lock",
                description: Text("Look at the list on the left to see why.")
            )
        } else if model.partitions != nil {
            ContentUnavailableView(
                "No EFI partition", systemImage: "externaldrive.badge.questionmark",
                description: Text("Connect a drive that has an EFI partition. It appears here by itself.")
            )
        } else {
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}
