import SwiftUI
import UIKit

struct ContentView: View {
    @StateObject private var viewModel = PulseSyncViewModel()
    @State private var showSetupGuide = false
    @State private var showLinkSettings = false

    private let accent = Color(red: 1.0, green: 0.45, blue: 0.12)
    private let accentBright = Color(red: 1.0, green: 0.65, blue: 0.18)
    private let surface = Color.white.opacity(0.06)
    private let surfaceBorder = Color.white.opacity(0.10)

    var body: some View {
        ZStack {
            backgroundLayer

            VStack(spacing: 0) {
                headerBar
                    .padding(.top, 8)

                Spacer(minLength: 16)

                heroDial

                Spacer(minLength: 18)

                studioLevelMeter
                    .padding(.bottom, 16)

                audioSyncCard
                    .padding(.bottom, 14)

                controlDeck
                    .padding(.bottom, 8)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 8)
        }
        .sheet(isPresented: $showSetupGuide) {
            SetupGuideView()
        }
        .sheet(isPresented: $showLinkSettings, onDismiss: {
            viewModel.linkEngine.refreshStatus()
        }) {
            LinkSettingsSheet(linkRef: viewModel.linkEngine.linkRef)
        }
        .preferredColorScheme(.dark)
    }

    // MARK: - Background

    private var backgroundLayer: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color(red: 0.04, green: 0.04, blue: 0.06),
                    Color(red: 0.07, green: 0.07, blue: 0.09)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            // Reactive ambient glow behind the BPM dial
            RadialGradient(
                colors: [
                    (viewModel.isMIDIRunning ? accent : Color.white)
                        .opacity(viewModel.isMIDIRunning ? (viewModel.beatFlash ? 0.24 : 0.14) : 0.04),
                    Color.clear
                ],
                center: UnitPoint(x: 0.5, y: 0.36),
                startRadius: 20,
                endRadius: 260
            )
            .ignoresSafeArea()
            .animation(.easeOut(duration: 0.18), value: viewModel.beatFlash)
            .animation(.easeInOut(duration: 0.35), value: viewModel.isMIDIRunning)
        }
    }

    // MARK: - Header

    private var headerBar: some View {
        HStack(spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "waveform.path.ecg")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(
                        LinearGradient(colors: [accent, accentBright], startPoint: .topLeading, endPoint: .bottomTrailing)
                    )
                Text("PulseSync")
                    .font(.system(size: 19, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
            }

            Spacer()

            Button {
                haptic(.light)
                showLinkSettings = true
            } label: {
                HStack(spacing: 6) {
                    Circle()
                        .fill(linkStatusColor)
                        .frame(width: 7, height: 7)
                        .shadow(color: linkStatusColor.opacity(0.8), radius: 4)
                    Text(linkStatusLabel)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(surface, in: Capsule())
                .overlay(Capsule().stroke(surfaceBorder, lineWidth: 1))
            }
            .buttonStyle(.plain)

            Button {
                haptic(.light)
                showSetupGuide = true
            } label: {
                Image(systemName: "questionmark")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 32, height: 32)
                    .background(surface, in: Circle())
                    .overlay(Circle().stroke(surfaceBorder, lineWidth: 1))
            }
            .buttonStyle(.plain)
        }
    }

    private var linkStatusLabel: String {
        if !viewModel.isLinkEnabled { return "Link Off" }
        if !viewModel.isLinkStartStopEnabled { return "Start/Stop Off" }
        if viewModel.linkPeerCount > 0 { return "Link · \(viewModel.linkPeerCount)" }
        return "Link Ready"
    }

    private var linkStatusColor: Color {
        if !viewModel.isLinkEnabled { return .red }
        if !viewModel.isLinkStartStopEnabled { return .yellow }
        return viewModel.linkPeerCount > 0 ? .green : .yellow
    }

    // MARK: - Hero BPM Dial

    private var heroDial: some View {
        let confidenceProgress = viewModel.isBPMLocked ? 1.0 : max(0.05, min(1.0, viewModel.confidence))

        return ZStack {
            // Subtle outer beat ripple
            Circle()
                .stroke(accent.opacity(viewModel.beatFlash && viewModel.isMIDIRunning ? 0.45 : 0.0), lineWidth: 2)
                .frame(width: 264, height: 264)
                .scaleEffect(viewModel.beatFlash ? 1.08 : 0.98)
                .animation(.easeOut(duration: 0.22), value: viewModel.beatFlash)

            // Studio precision tick bezel
            ForEach(0..<48, id: \.self) { tick in
                let isMajor = tick % 4 == 0
                Rectangle()
                    .fill(Color.white.opacity(isMajor ? 0.22 : 0.08))
                    .frame(width: isMajor ? 2 : 1, height: isMajor ? 8 : 5)
                    .offset(y: -124)
                    .rotationEffect(.degrees(Double(tick) * 7.5))
            }

            // Inner dark glass disc
            Circle()
                .fill(Color.white.opacity(0.035))
                .frame(width: 222, height: 222)
                .overlay(Circle().stroke(Color.white.opacity(0.08), lineWidth: 1))

            // Track ring
            Circle()
                .stroke(Color.white.opacity(0.08), lineWidth: 7)
                .frame(width: 222, height: 222)

            // Confidence / active tempo arc
            Circle()
                .trim(from: 0, to: viewModel.isMIDIRunning ? confidenceProgress : 0.0)
                .stroke(
                    AngularGradient(
                        colors: [accent, accentBright, accent],
                        center: .center
                    ),
                    style: StrokeStyle(lineWidth: viewModel.beatFlash ? 9 : 7, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
                .frame(width: 222, height: 222)
                .shadow(color: accent.opacity(viewModel.beatFlash ? 0.65 : 0.25), radius: viewModel.beatFlash ? 14 : 6)
                .animation(.easeOut(duration: 0.14), value: viewModel.beatFlash)
                .animation(.easeInOut(duration: 0.25), value: confidenceProgress)

            // Center readout
            VStack(spacing: 6) {
                HStack(spacing: 5) {
                    Circle()
                        .fill(viewModel.isMIDIRunning ? Color.green : Color.secondary.opacity(0.6))
                        .frame(width: 6, height: 6)
                    Text(viewModel.isMIDIRunning ? "SYNCING" : "PAUSED")
                        .font(.system(size: 10, weight: .bold, design: .rounded))
                        .tracking(1.6)
                        .foregroundStyle(viewModel.isMIDIRunning ? .green : .secondary)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(Color.white.opacity(0.06), in: Capsule())

                Text(String(format: "%.1f", viewModel.activeBPM))
                    .font(.system(size: 56, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                    .contentTransition(.numericText())
                    .animation(.snappy(duration: 0.2), value: viewModel.activeBPM)

                Text("BPM")
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .tracking(2.5)
                    .foregroundStyle(accentBright)

                Group {
                    if viewModel.isBPMLocked {
                        Label("Tempo Locked", systemImage: "lock.fill")
                            .foregroundStyle(.yellow)
                    } else if viewModel.detectedBPM > 0 && viewModel.isAudioPlaying {
                        Text("Lock \(Int((viewModel.confidence * 100).rounded()))%")
                            .foregroundStyle(.secondary)
                    } else {
                        Text(viewModel.isBroadcastActive ? "Waiting for audio..." : "Broadcast off")
                            .foregroundStyle(.secondary)
                    }
                }
                .font(.caption2.weight(.medium))
                .padding(.top, 2)
            }
        }
        .frame(height: 270)
    }

    // MARK: - Studio LED Level Meter

    private var studioLevelMeter: some View {
        let normalized = max(0.0, min(1.0, Double((viewModel.levelDb + 60.0) / 54.0)))
        let segments = 24
        let activeCount = viewModel.isBroadcastActive ? Int((normalized * Double(segments)).rounded()) : 0

        return VStack(spacing: 8) {
            HStack {
                Text("SYSTEM AUDIO")
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .tracking(1.4)
                    .foregroundStyle(.secondary)
                Spacer()
                Text(viewModel.isBroadcastActive ? String(format: "%.0f dB", viewModel.levelDb) : "OFFLINE")
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(viewModel.isAudioPlaying ? accentBright : .secondary)
            }

            HStack(spacing: 3) {
                ForEach(0..<segments, id: \.self) { index in
                    let isLit = index < activeCount
                    let segColor: Color = {
                        if index >= 20 { return Color(red: 1.0, green: 0.28, blue: 0.24) }
                        if index >= 14 { return accentBright }
                        return accent
                    }()
                    RoundedRectangle(cornerRadius: 2)
                        .fill(isLit ? segColor : Color.white.opacity(0.08))
                        .frame(height: 7)
                        .animation(.linear(duration: 0.08), value: activeCount)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(surface, in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(surfaceBorder, lineWidth: 1))
    }

    // MARK: - Broadcast Audio Sync Card

    private var audioSyncCard: some View {
        HStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(
                        viewModel.isBroadcastActive
                            ? LinearGradient(colors: [accent, accentBright], startPoint: .topLeading, endPoint: .bottomTrailing)
                            : LinearGradient(colors: [Color.white.opacity(0.14), Color.white.opacity(0.08)], startPoint: .topLeading, endPoint: .bottomTrailing)
                    )
                    .frame(width: 48, height: 48)
                    .shadow(color: viewModel.isBroadcastActive ? accent.opacity(0.4) : .clear, radius: 10)

                BroadcastPickerView()
                    .frame(width: 48, height: 48)
            }

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(viewModel.isBroadcastActive ? "System Audio Active" : "Start System Audio")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                    if viewModel.isBroadcastActive {
                        Text("LIVE")
                            .font(.system(size: 9, weight: .heavy, design: .rounded))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(accent.opacity(0.22), in: Capsule())
                            .foregroundStyle(accentBright)
                    }
                }

                Text(
                    viewModel.isBroadcastActive
                        ? "Auto-following Spotify, YouTube & any iOS audio."
                        : "Tap icon → Select PulseSync → Start Broadcast."
                )
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)
            }

            Spacer(minLength: 0)
        }
        .padding(14)
        .background(surface, in: RoundedRectangle(cornerRadius: 18))
        .overlay(
            RoundedRectangle(cornerRadius: 18)
                .stroke(viewModel.isBroadcastActive ? accent.opacity(0.35) : surfaceBorder, lineWidth: 1)
        )
    }

    // MARK: - Tactile Control Deck

    private var controlDeck: some View {
        VStack(spacing: 10) {
            // Unified segmented tempo adjustment bar
            HStack(spacing: 1) {
                stepperSegment("÷2") {
                    haptic(.medium)
                    viewModel.applyHalfTime()
                }
                dividerLine
                stepperSegment("−1") {
                    haptic(.light)
                    viewModel.nudgeBPM(by: -1)
                }
                dividerLine
                stepperSegment("+1") {
                    haptic(.light)
                    viewModel.nudgeBPM(by: 1)
                }
                dividerLine
                stepperSegment("×2") {
                    haptic(.medium)
                    viewModel.applyDoubleTime()
                }
            }
            .background(surface, in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(surfaceBorder, lineWidth: 1))

            HStack(spacing: 10) {
                actionButton(
                    title: viewModel.isBPMLocked ? "Locked" : "Lock",
                    icon: viewModel.isBPMLocked ? "lock.fill" : "lock.open",
                    isHighlighted: viewModel.isBPMLocked,
                    highlightColor: .yellow
                ) {
                    haptic(.medium)
                    viewModel.toggleBPMLock()
                }

                actionButton(
                    title: "Tap",
                    icon: "hand.tap.fill",
                    isHighlighted: false,
                    highlightColor: accent
                ) {
                    haptic(.rigid)
                    viewModel.registerTap()
                }

                actionButton(
                    title: viewModel.isManualTestMode ? "Stop" : "Test",
                    icon: viewModel.isManualTestMode ? "stop.fill" : "waveform",
                    isHighlighted: viewModel.isManualTestMode,
                    highlightColor: accent
                ) {
                    haptic(.medium)
                    viewModel.toggleManualTest()
                }
            }
        }
    }

    private var dividerLine: some View {
        Rectangle()
            .fill(Color.white.opacity(0.08))
            .frame(width: 1, height: 22)
    }

    private func stepperSegment(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 16, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .frame(maxWidth: .infinity)
                .padding(.vertical, 13)
                .foregroundStyle(.white)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func actionButton(
        title: String,
        icon: String,
        isHighlighted: Bool,
        highlightColor: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .semibold))
                Text(title)
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 13)
            .background(
                isHighlighted ? highlightColor.opacity(0.22) : surface,
                in: RoundedRectangle(cornerRadius: 14)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14)
                    .stroke(isHighlighted ? highlightColor.opacity(0.6) : surfaceBorder, lineWidth: 1)
            )
            .foregroundStyle(isHighlighted ? highlightColor : .white)
        }
        .buttonStyle(.plain)
    }

    private func haptic(_ style: UIImpactFeedbackGenerator.FeedbackStyle) {
        UIImpactFeedbackGenerator(style: style).impactOccurred()
    }
}

#Preview {
    ContentView()
}
