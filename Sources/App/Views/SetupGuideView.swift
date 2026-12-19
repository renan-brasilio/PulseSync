import SwiftUI

struct SetupGuideView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text("Connect Soundbrenner Pulse in 2 Steps")
                        .font(.title2.bold())

                    stepCard(
                        number: "1",
                        title: "Enable Ableton Link in Both Apps",
                        details: """
                        In "The Metronome by Soundbrenner":
                        • Pair your Soundbrenner Pulse wearable.
                        • Go to Settings → Ableton Link → turn Ableton Link ON (and Start/Stop Sync ON).

                        In PulseSync:
                        • Tap the "Link" pill at the top-left of the screen.
                        • Turn Ableton Link ON and Sync Start/Stop ON.
                        • The pill will turn green ("Link · 1") once connected!
                        """
                    )

                    stepCard(
                        number: "2",
                        title: "Start System Audio Sync",
                        details: """
                        Back in PulseSync:
                        • Tap the Broadcast button on the main screen.
                        • Select "PulseSync" and tap "Start Broadcast".
                        • Switch to Spotify, YouTube, or any music app and hit Play!
                        
                        PulseSync captures internal iOS audio (no microphone needed), detects the tempo in real time, and automatically starts & pauses your Soundbrenner Pulse.
                        """
                    )

                    VStack(alignment: .leading, spacing: 8) {
                        Label("Tips", systemImage: "lightbulb.fill")
                            .font(.headline)
                            .foregroundStyle(.yellow)
                        Text("• Use \"Test Pulse\" on the main screen first to confirm your Soundbrenner Pulse vibrates when MIDI Start is sent.")
                        Text("• If a song locks onto half-time or double-time, tap ÷2 or ×2.")
                        Text("• DRM-protected video streams on iOS may mute ReplayKit audio; standard Spotify and YouTube tracks work directly.")
                    }
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .padding()
                    .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 14))
                }
                .padding()
            }
            .background(Color.black.ignoresSafeArea())
            .navigationTitle("Setup Guide")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func stepCard(number: String, title: String, details: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Text(number)
                .font(.headline.bold())
                .frame(width: 30, height: 30)
                .background(Color.orange, in: Circle())
                .foregroundStyle(.black)

            VStack(alignment: .leading, spacing: 6) {
                Text(title)
                    .font(.headline)
                Text(details)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 14))
    }
}
