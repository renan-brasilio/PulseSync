import ReplayKit
import SwiftUI

/// Wraps iOS's `RPSystemBroadcastPickerView` so the user can start/stop system audio capture
/// directly from PulseSync with a single tap (with microphone disabled by default).
struct BroadcastPickerView: UIViewRepresentable {
    var preferredExtension: String = PulseSyncConstants.broadcastExtensionBundleID

    func makeUIView(context: Context) -> RPSystemBroadcastPickerView {
        let picker = RPSystemBroadcastPickerView(frame: CGRect(x: 0, y: 0, width: 64, height: 64))
        picker.preferredExtension = preferredExtension
        picker.showsMicrophoneButton = false
        for subview in picker.subviews {
            if let button = subview as? UIButton {
                button.imageView?.tintColor = .white
            }
        }
        return picker
    }

    func updateUIView(_ uiView: RPSystemBroadcastPickerView, context: Context) {
        uiView.preferredExtension = preferredExtension
        uiView.showsMicrophoneButton = false
    }
}
