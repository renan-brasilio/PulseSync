import SwiftUI

/// Presents Ableton's official `ABLLinkSettingsViewController` so the user can toggle
/// Ableton Link and Start/Stop Sync ON inside PulseSync.
struct LinkSettingsSheet: UIViewControllerRepresentable {
    let linkRef: ABLLinkRef

    func makeUIViewController(context: Context) -> UINavigationController {
        let vc = ABLLinkSettingsViewController.instance(linkRef)!
        let nav = UINavigationController(rootViewController: vc)
        return nav
    }

    func updateUIViewController(_ uiViewController: UINavigationController, context: Context) {}
}
