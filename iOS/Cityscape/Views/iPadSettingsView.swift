import SwiftUI

struct iPadSettingsView: View {
  @ObservedObject var settings: AppSettings
  @ObservedObject var saveStore: SaveStore
  @ObservedObject var controller: GameController
  @Environment(\.dismiss) private var dismiss

  @State private var serverDraft = ""
  @State private var checkState: ServerCheckState = .idle

  private enum ServerCheckState: Equatable {
    case idle
    case checking
    case ok
    case failed(String)
  }

  var body: some View {
    NavigationStack {
      Form {
        Section {
          LabeledContent("Active City", value: saveStore.activeCityName)
          LabeledContent("Local Save Size", value: formattedBytes(saveStore.totalBytes))
          if let savedAt = saveStore.lastSavedAt {
            LabeledContent("Last Saved") {
              Text(savedAt, style: .relative)
                .foregroundStyle(.secondary)
            }
          }

          Button {
            controller.save(silent: false)
          } label: {
            Label("Save Now", systemImage: "square.and.arrow.down")
          }

          Button {
            dismiss()
            Task { @MainActor in
              try? await Task.sleep(nanoseconds: 250_000_000)
              controller.requestExport()
            }
          } label: {
            Label("Export Backup to Files…", systemImage: "square.and.arrow.up")
          }

          Button {
            dismiss()
            Task { @MainActor in
              try? await Task.sleep(nanoseconds: 250_000_000)
              controller.isShowingImporter = true
            }
          } label: {
            Label("Import Backup from Files…", systemImage: "folder")
          }

          Button {
            controller.capturePostcard()
          } label: {
            Label("Share HUD-Free Postcard…", systemImage: "camera.viewfinder")
          }
        } header: {
          Text("Saves & Sharing")
        } footer: {
          Text(
            "Cities and regions are stored locally in this iPad's app storage. Exported backups exclude private device approval and Autopilot tokens."
          )
        }

        Section {
          TextField("https://your-server:4186 (optional)", text: $serverDraft)
            .keyboardType(.URL)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .onChange(of: serverDraft) { _, newValue in
              settings.serverURL = newValue
              checkState = .idle
            }

          HStack {
            Button("Test Connection") {
              Task { await testServer() }
            }
            .disabled(
              AppSettings.normalizeServerURL(serverDraft) == nil || checkState == .checking
            )

            Spacer()

            switch checkState {
            case .idle:
              if serverDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text("Offline solo mode")
                  .font(.footnote)
                  .foregroundStyle(.secondary)
              }
            case .checking:
              ProgressView()
            case .ok:
              Label("Reachable", systemImage: "checkmark.circle.fill")
                .font(.footnote)
                .foregroundStyle(.green)
            case .failed(let reason):
              Text(reason)
                .font(.footnote)
                .foregroundStyle(.red)
                .lineLimit(2)
            }
          }

          if !serverDraft.isEmpty {
            Button("Clear Server (Play Offline)", role: .destructive) {
              serverDraft = ""
              settings.serverURL = ""
              controller.disconnectAllSockets()
              checkState = .idle
            }
          }
        } header: {
          Text("Companion Server (Optional)")
        } footer: {
          Text(
            "Solo play, all four regional cities, music, and textures run completely offline on your iPad. Add a Cityscape Node server URL to enable Multiplayer rooms, Grow city, Resolve growth, and AI Autopilot. Use HTTPS for remote servers."
          )
        }

        Section {
          Toggle("Show 1-Finger 3D Orbit Button", isOn: $settings.showOrbitButton)
          Toggle("Lift Build Preview Above Finger", isOn: $settings.liftTouchPreview)
          Picker("Apple Pencil Double-Tap", selection: $settings.pencilAction) {
            ForEach(PencilGestureAction.allCases) { action in
              Text(action.title).tag(action)
            }
          }
          Toggle("Haptic Feedback", isOn: $settings.hapticsEnabled)
        } header: {
          Text("Touch & Apple Pencil")
        } footer: {
          Text(
            "In 3D mode, you can also drag with three fingers to orbit and tilt at any time. Two fingers pan and pinch-zoom."
          )
        }

        Section("Display & Audio") {
          Toggle("Keep Screen Awake", isOn: $settings.keepScreenAwake)
          Toggle("Hide Status Bar", isOn: $settings.hideStatusBar)
          Toggle("Play Audio When Muted", isOn: $settings.ignoreSilentSwitch)
        }
      }
      .navigationTitle("iPad Settings")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .confirmationAction) {
          Button("Done") { dismiss() }
        }
      }
      .onAppear {
        serverDraft = settings.serverURL
      }
    }
    .preferredColorScheme(.dark)
  }

  private func formattedBytes(_ count: Int) -> String {
    ByteCountFormatter.string(fromByteCount: Int64(count), countStyle: .file)
  }

  private func testServer() async {
    guard let base = AppSettings.normalizeServerURL(serverDraft) else {
      checkState = .failed("Invalid URL")
      return
    }
    checkState = .checking
    let healthURL = base.appendingPathComponent("healthz")
    var request = URLRequest(url: healthURL)
    request.timeoutInterval = 8
    do {
      let (_, response) = try await URLSession.shared.data(for: request)
      if let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) {
        checkState = .ok
      } else if let http = response as? HTTPURLResponse {
        checkState = .failed("HTTP \(http.statusCode)")
      } else {
        checkState = .failed("No HTTP response")
      }
    } catch {
      checkState = .failed("Unreachable")
    }
  }
}
