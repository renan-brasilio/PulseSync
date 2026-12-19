import SwiftUI

struct ContentView: View {
    @StateObject private var viewModel = PulseSyncViewModel()
    @State private var showSetupGuide = false
    @State private var showLinkSettings = false

    var body: some View {
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()

                VStack(spacing: 22) {
                    statusBar

                    Spacer(minLength: 4)

                    bpmDial

                    audioMeter

                    broadcastCard

                    tempoControls

                    Spacer(minLength: 4)
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
            }
            .navigationTitle("PulseSync")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showSetupGuide = true
                    } label: {
                        Image(systemName: "questionmark.circle")
                            .foregroundStyle(.orange)
                    }
                }
            }
            .sheet(isPresented: $showSetupGuide) {
                SetupGuideView()
            }
            .sheet(isPresented: $showLinkSettings, onDismiss: {
                viewModel.linkEngine.refreshStatus()
            }) {
                LinkSettingsSheet(linkRef: viewModel.linkEngine.linkRef)
            }
        }
        .preferredColorScheme(.dark)
    }

    // MARK: - Subviews

    private var statusBar: some View {
        HStack(spacing: 10) {
            Button {
                showLinkSettings = true
            } label: {
                let linkLabel: String = {
                    if !viewModel.isLinkEnabled { return "Link Off" }
                    if !viewModel.isLinkStartStopEnabled { return "Link · Start/Stop Off" }
                    if viewModel.linkPeerCount > 0 {
                        return "Link · \(viewModel.linkPeerCount)"
                    }
                    return "Link On"
                }()
                let linkColor: Color = {
                    if !viewModel.isLinkEnabled { return .red }
                    if !viewModel.isLinkStartStopEnabled { return .yellow }
                    return viewModel.linkPeerCount > 0 ? .green : .yellow
                }()
                statusPill(label: linkLabel, color: linkColor)
            }
            .buttonStyle(.plain)

            statusPill(
                label: viewModel.isBroadcastActive ? "Audio Sync On" : "Audio Sync Off",
                color: viewModel.isBroadcastActive ? .orange : .gray
            )

            Spacer()

            statusPill(
                label: viewModel.isMIDIRunning ? "PLAYING" : "PAUSED",
                color: viewModel.isMIDIRunning ? .green : .secondary
            )
        }
    }

    private func statusPill(label: String, color: Color) -> some View {
        HStack(spacing: 6) {
            Circle()
                .fill(color)
                .frame(width: 8, height: 8)
            Text(label)
                .font(.caption.weight(.semibold))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Color.white.opacity(0.08), in: Capsule())
    }

    private var bpmDial: some View {
        ZStack {
            Circle()
                .stroke(
                    viewModel.isMIDIRunning ? Color.orange.opacity(0.35) : Color.white.opacity(0.12),
                    lineWidth: 10
                )
                .frame(width: 220, height: 220)

            Circle()
                .stroke(Color.orange, lineWidth: viewModel.beatFlash ? 14 : 4)
                .scaleEffect(viewModel.beatFlash ? 1.04 : 1.0)
                .opacity(viewModel.isMIDIRunning ? (viewModel.beatFlash ? 1.0 : 0.45) : 0.1)
                .frame(width: 220, height: 220)
                .animation(.easeOut(duration: 0.12), value: viewModel.beatFlash)

            VStack(spacing: 6) {
                Text(String(format: "%.1f", viewModel.activeBPM))
                    .font(.system(size: 56, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white)

                Text("BPM")
                    .font(.caption.weight(.bold))
                    .tracking(2)
                    .foregroundStyle(.orange)

                if viewModel.isBPMLocked {
                    Label("LOCKED", systemImage: "lock.fill")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.yellow)
                        .padding(.top, 2)
                } else if viewModel.detectedBPM > 0 {
                    Text("Confidence \(Int((viewModel.confidence * 100).rounded()))%")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .padding(.top, 2)
                } else {
                    Text(viewModel.isBroadcastActive ? "Listening for beat..." : "Waiting for audio")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .padding(.top, 2)
                }
            }
        }
    }

    private var audioMeter: some View {
        let normalized = max(0.0, min(1.0, Double((viewModel.levelDb + 60.0) / 54.0)))
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("System Audio Level")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Text(viewModel.isBroadcastActive ? String(format: "%.0f dB", viewModel.levelDb) : "-- dB")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.white.opacity(0.1))
                    Capsule()
                        .fill(viewModel.isAudioPlaying ? Color.orange : Color.gray)
                        .frame(width: geo.size.width * normalized)
                        .animation(.linear(duration: 0.1), value: normalized)
                }
            }
            .frame(height: 8)
        }
    }

    private var broadcastCard: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 12)
                    .fill(viewModel.isBroadcastActive ? Color.orange : Color.white.opacity(0.14))
                    .frame(width: 52, height: 52)
                BroadcastPickerView()
                    .frame(width: 52, height: 52)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(viewModel.isBroadcastActive ? "System Audio Sync Active" : "Start System Audio Sync")
                    .font(.subheadline.weight(.semibold))
                Text("Tap icon → Select PulseSync → Start Broadcast. Then play Spotify or YouTube.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 0)
        }
        .padding(14)
        .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 16))
    }

    private var tempoControls: some View {
        VStack(spacing: 12) {
            HStack(spacing: 10) {
                controlButton("÷2") { viewModel.applyHalfTime() }
                controlButton("-1") { viewModel.nudgeBPM(by: -1) }
                controlButton("+1") { viewModel.nudgeBPM(by: 1) }
                controlButton("×2") { viewModel.applyDoubleTime() }
            }

            HStack(spacing: 10) {
                Button {
                    viewModel.toggleBPMLock()
                } label: {
                    Label(viewModel.isBPMLocked ? "Unlock BPM" : "Lock BPM",
                          systemImage: viewModel.isBPMLocked ? "lock.fill" : "lock.open")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(
                            viewModel.isBPMLocked ? Color.yellow.opacity(0.25) : Color.white.opacity(0.09),
                            in: RoundedRectangle(cornerRadius: 12)
                        )
                        .foregroundStyle(viewModel.isBPMLocked ? .yellow : .white)
                }

                Button {
                    viewModel.registerTap()
                } label: {
                    Label("Tap", systemImage: "hand.tap.fill")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(Color.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 12))
                        .foregroundStyle(.white)
                }

                Button {
                    viewModel.toggleManualTest()
                } label: {
                    Label(viewModel.isManualTestMode ? "Stop Test" : "Test Pulse",
                          systemImage: viewModel.isManualTestMode ? "stop.fill" : "waveform.path")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(
                            viewModel.isManualTestMode ? Color.orange : Color.orange.opacity(0.22),
                            in: RoundedRectangle(cornerRadius: 12)
                        )
                        .foregroundStyle(viewModel.isManualTestMode ? .black : .orange)
                }
            }
        }
    }

    private func controlButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.headline.monospacedDigit())
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(Color.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 12))
                .foregroundStyle(.white)
        }
    }
}

#Preview {
    ContentView()
}
