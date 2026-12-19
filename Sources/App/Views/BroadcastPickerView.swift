import ReplayKit
import SwiftUI

/// Wraps iOS's `RPSystemBroadcastPickerView` with proper Auto Layout / bounds centering
/// so the system broadcast glyph sits pixel-perfectly inside our circular button.
struct BroadcastPickerView: UIViewRepresentable {
    var preferredExtension: String = PulseSyncConstants.broadcastExtensionBundleID

    func makeUIView(context: Context) -> CenteredBroadcastContainerView {
        let container = CenteredBroadcastContainerView()
        container.picker.preferredExtension = preferredExtension
        container.picker.showsMicrophoneButton = false
        return container
    }

    func updateUIView(_ uiView: CenteredBroadcastContainerView, context: Context) {
        uiView.picker.preferredExtension = preferredExtension
        uiView.picker.showsMicrophoneButton = false
        uiView.setNeedsLayout()
    }
}

final class CenteredBroadcastContainerView: UIView {
    let picker = RPSystemBroadcastPickerView(frame: .zero)

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        picker.backgroundColor = .clear
        addSubview(picker)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        picker.frame = bounds
        for subview in picker.subviews {
            if let button = subview as? UIButton {
                button.frame = picker.bounds
                button.contentHorizontalAlignment = .center
                button.contentVerticalAlignment = .center
                button.imageView?.tintColor = .white
                button.imageView?.contentMode = .scaleAspectFit
            }
        }
    }
}
