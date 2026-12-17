import AppKit
import WalkieKit

@main
enum WalkieTalkieMain {
    @MainActor
    static func main() {
        let app = NSApplication.shared
        let coordinator = AppCoordinator()
        app.delegate = coordinator
        // Menu-bar utility: no Dock icon, never steals the menu bar.
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(coordinator) {
            app.run()
        }
    }
}
