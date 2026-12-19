import SwiftUI

struct SetupGuideView: View {
    @Environment(\.dismiss) private var dismiss

    private let accent = Color(red: 1.0, green: 0.45, blue: 0.12)

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text("Setup Soundbrenner Pulse in 30 Seconds")
                        .font(.title3.bold())
                        .foregroundStyle(.white)

                    stepCard(
                        number: "1",
                        title: "Configure Soundbrenner App",
                        details: """
                        In "The Metronome by Soundbrenner":
                        • Connect your Soundbrenner Pulse wearable.
                        • Go to Settings → Sounds → turn OFF (prevents click audio from looping back into auto-pause).
                        • Go to Settings → Ableton Link → turn Ableton Link ON and Sync Start/Stop ON.
                        """
                    )

                    stepCard(
                        number: "2",
                        title: "Enable Link in PulseSync",
                        details: """
                        In PulseSync:
                        • Tap the "Link" pill at the top-right.
                        • Turn Ableton Link ON and Sync Start/Stop ON.
                        • Once connected, the pill turns green ("Link · 1").
                        """
                    )

                    stepCard(
                        number: "3",
                        title: "Start System Audio Sync",
                        details: """
                        • Tap the circular Broadcast icon on the main screen → PulseSync → Start Broadcast.
                        • Switch to Spotify, YouTube, or any music app and hit Play or Pause!
                        """
                    )

                    VStack(alignment: .leading, spacing: 8) {
                        Label("Quick Tips", systemImage: "sparkles")
                            .font(.subheadline.bold())
                            .foregroundStyle(accent)
                        Text("• Use ÷2 or ×2 if a song locks onto half-time or double-time.")
                        Text("• Tap Lock to freeze a tempo once it's dialed in.")
                        Text("• Use Test to verify your Soundbrenner Pulse vibrates before starting a song.")
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 16))
                    .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.white.opacity(0.08), lineWidth: 1))
                }
                .padding(20)
            }
            .background(Color(red: 0.05, green: 0.05, blue: 0.07).ignoresSafeArea())
            .navigationTitle("Setup Guide")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .foregroundStyle(accent)
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func stepCard(number: String, title: String, details: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Text(number)
                .font(.subheadline.bold())
                .frame(width: 28, height: 28)
                .background(accent, in: Circle())
                .foregroundStyle(.black)

            VStack(alignment: .leading, spacing: 5) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                Text(details)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.white.opacity(0.08), lineWidth: 1))
    }
}
