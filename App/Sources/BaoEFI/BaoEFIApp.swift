import AppKit
import BaoEFIPresentation
import BaoEFIViews
import SwiftUI

@main
struct BaoEFIApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        Window("BaoEFI", id: "main") {
            MainView(model: delegate.model)
        }
        .defaultSize(width: 1160, height: 760)
        .windowResizability(.contentMinSize)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = AppModel(useCases: .live)

    /// The write would go on, but then nobody would see how it ends.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        model.askToClose() ? .terminateNow : .terminateCancel
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}
