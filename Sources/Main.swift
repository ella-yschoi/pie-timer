import SwiftUI

@main
struct PieTimerApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        Settings { EmptyView() }  // no windows of its own; everything lives in the status item
    }
}
