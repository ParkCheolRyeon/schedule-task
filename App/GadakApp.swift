import GadakUI
import SwiftUI

@main
struct GadakApp: App {
    @NSApplicationDelegateAdaptor(GadakAppDelegate.self) private var delegate

    var body: some Scene { GadakScenes(launch: delegate.launch) }
}
