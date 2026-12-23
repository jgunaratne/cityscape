import SwiftUI
import UIKit

struct iPadSettingsView: View {
  @ObservedObject var settings: AppSettings
  @ObservedObject var saveStore: SaveStore
  @ObservedObject var controller: GameController
  @Environment(\.dismiss) private var dismiss

  @State private var recoveryLoadError: String?

  @State private var serverDraft = ""
  @State private var checkState: ServerCheckState = .idle

  private enum ServerCheckState: Equatable {
    case idle
    case checking
    case ok
    case failed(String)
  }

  private var recoveryBlockedReason: String? {
    if controller.isRoomActive {
      return "Leave the shared room before restoring a save."
    }
    if ZoneboroughFeatures.companion && controller.away.active {
      return "Turn off Autopilot before restoring a save."
    }
    return nil
  }

  var body: some View {
    NavigationStack {
      Form {
        Group {
          Section {
            Toggle("One-finger turn button", isOn: $settings.showOrbitButton)
            Toggle("Show cost above my finger", isOn: $settings.liftTouchPreview)
            Toggle("Vibration", isOn: $settings.hapticsEnabled)
            if HardwareKeyboard.isConnected {
              Toggle(
                "Keyboard shortcuts",
                isOn: Binding(
                  get: { controller.shortcutsEnabled },
                  set: { controller.setShortcutsEnabled($0) }
                )
              )
            }
            if UIDevice.current.userInterfaceIdiom == .pad {
              Picker("Apple Pencil double-tap", selection: $settings.pencilAction) {
                ForEach(PencilGestureAction.allCases) { action in
                  Text(action.title).tag(action)
                }
              }
            }
          } header: {
            Text("Controls")
          }

          Section {
            Toggle("Keep screen on", isOn: $settings.keepScreenAwake)
            if ZoneboroughFeatures.companion {
              Toggle("Hide status bar", isOn: $settings.hideStatusBar)
            }
            Toggle("Play sound in silent mode", isOn: $settings.ignoreSilentSwitch)
          } header: {
            Text("Screen and sound")
          }

          Section {
            Button {
              dismiss()
              Task { @MainActor in
                try? await Task.sleep(nanoseconds: 250_000_000)
                controller.requestExport()
              }
            } label: {
              Label("Export a backup", systemImage: "square.and.arrow.up")
            }
            Button {
              dismiss()
              Task { @MainActor in
                try? await Task.sleep(nanoseconds: 250_000_000)
                controller.isShowingImporter = true
              }
            } label: {
              Label("Import a backup", systemImage: "square.and.arrow.down")
            }
            NavigationLink {
              SaveRecoveryListView(
                saveStore: saveStore,
                controller: controller,
                recoveryBlockedReason: recoveryBlockedReason
              )
            } label: {
              Label("Restore an earlier save", systemImage: "clock.arrow.circlepath")
            }
            if ZoneboroughFeatures.companion {
              Button {
                createManualCheckpoint()
              } label: {
                Label("Save a checkpoint now", systemImage: "clock.badge.checkmark")
              }
            }
          } header: {
            Text("Backups")
          } footer: {
            Text("Your city is saved on this device. Export a backup to keep a copy somewhere else.")
          }

        #if DEBUG && ZONEBOROUGH_DEV
          if ZoneboroughFeatures.companion {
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
                "Solo play, all four regional cities, music, and textures work offline. Add a Cityscape Node server URL to enable Multiplayer rooms, Grow city, Resolve growth, and AI Autopilot. Use HTTPS for remote servers."
              )
            }
          }
        #endif

          Section {
            if !ZoneboroughFeatures.companion {
              NavigationLink("Privacy policy") {
                PrivacyPolicyView()
              }
            }
            LabeledContent("Version", value: Self.appVersion)
          } header: {
            Text("About")
          }
        }
        .listRowBackground(CityTheme.surfaceTop)
      }
      .scrollContentBackground(.hidden)
      .background(CityTheme.navyDeep.ignoresSafeArea())
      .tint(CityTheme.gold)
      .navigationTitle("Controls and backups")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .confirmationAction) {
          Button("Done") { dismiss() }
        }
      }
      .onAppear {
        if ZoneboroughFeatures.companion {
          serverDraft = settings.serverURL
        }
      }
      .alert(
        "Zoneborough",
        isPresented: Binding(
          get: { recoveryLoadError != nil },
          set: { if !$0 { recoveryLoadError = nil } }
        )
      ) {
        Button("OK", role: .cancel) { recoveryLoadError = nil }
      } message: {
        Text(recoveryLoadError ?? "")
      }
    }
    .preferredColorScheme(.dark)
  }

  private func createManualCheckpoint() {
    controller.save(silent: true)
    do {
      try saveStore.checkpointNow(reason: .beforeReplacement)
    } catch {
      recoveryLoadError = error.localizedDescription
    }
  }

  #if DEBUG && ZONEBOROUGH_DEV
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
  #endif

  // MARK: Formatting Helpers

  static var appVersion: String {
    let info = Bundle.main.infoDictionary
    let version = info?["CFBundleShortVersionString"] as? String ?? "1.0"
    let build = info?["CFBundleVersion"] as? String ?? "1"
    return "\(version) (\(build))"
  }

  static func formattedTimestamp(_ date: Date) -> String {
    date.formatted(date: .abbreviated, time: .shortened)
  }

  static func restoreConfirmationMessage(for point: SaveStore.RecoveryPoint) -> String {
    "This save from \(formattedTimestamp(point.createdAt)) will replace your current city. We’ll keep a copy of your current city too."
  }
}

// MARK: Recovery Subviews

private struct RecoveryPointButton: View {
  let point: SaveStore.RecoveryPoint
  let blockedReason: String?
  let action: () -> Void

  private var badgeText: String {
    point.isPreRestoreFallback ? "Previous city" : point.reason.displayLabel
  }

  private var badgeColor: Color {
    point.isPreRestoreFallback ? CityTheme.gold : .secondary
  }

  private var detailsLine: String {
    "\(iPadSettingsView.formattedTimestamp(point.createdAt)), \(fmt(point.population)) residents"
  }

  var body: some View {
    Button(action: action) {
      VStack(alignment: .leading, spacing: 5) {
        ViewThatFits(in: .horizontal) {
          HStack(alignment: .firstTextBaseline, spacing: 8) {
            cityTitle
            Spacer(minLength: 4)
            badgeView
          }

          VStack(alignment: .leading, spacing: 4) {
            cityTitle
            badgeView
          }
        }

        if point.isPreRestoreFallback {
          Text("Your city before the last import or restore")
            .font(.footnote)
            .foregroundStyle(CityTheme.gold.opacity(0.9))
            .fixedSize(horizontal: false, vertical: true)
        }

        Text(detailsLine)
          .font(.footnote)
          .foregroundStyle(.secondary)
          .fixedSize(horizontal: false, vertical: true)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .contentShape(Rectangle())
    }
    .disabled(blockedReason != nil)
    .accessibilityElement(children: .combine)
    .accessibilityLabel("\(point.cityName), \(badgeText), \(detailsLine)")
    .accessibilityHint(Text(blockedReason ?? (point.isPreRestoreFallback
      ? "Your city before the last import or restore. Asks before restoring."
      : "Asks before restoring.")))
  }

  private var cityTitle: some View {
    Text(point.cityName)
      .font(.body.weight(.medium))
      .foregroundStyle(blockedReason != nil ? .secondary : .primary)
      .fixedSize(horizontal: false, vertical: true)
  }

  private var badgeView: some View {
    Text(badgeText)
      .font(.caption2.weight(.semibold))
      .foregroundStyle(point.isPreRestoreFallback ? CityTheme.navy : Color.primary)
      .padding(.horizontal, 7)
      .padding(.vertical, 3)
      .background(
        Capsule(style: .continuous)
          .fill(point.isPreRestoreFallback ? badgeColor : Color.secondary.opacity(0.14))
      )
      .fixedSize(horizontal: false, vertical: true)
  }
}

private struct SaveRecoveryListView: View {
  @ObservedObject var saveStore: SaveStore
  @ObservedObject var controller: GameController
  let recoveryBlockedReason: String?

  @State private var pendingRecoveryRestore: SaveStore.RecoveryPoint?
  @State private var recoveryLoadError: String?

  var body: some View {
    Form {
      if let fallback = saveStore.preRestoreFallback {
        Section {
          RecoveryPointButton(
            point: fallback,
            blockedReason: recoveryBlockedReason
          ) {
            pendingRecoveryRestore = fallback
          }
        } header: {
          Text("Previous city")
        }
      }

      Section {
        if saveStore.recoveryPoints.isEmpty {
          Text("No earlier saves yet. They appear as you play.")
            .foregroundStyle(.secondary)
        } else {
          ForEach(saveStore.recoveryPoints) { point in
            RecoveryPointButton(
              point: point,
              blockedReason: recoveryBlockedReason
            ) {
              pendingRecoveryRestore = point
            }
          }
        }
      } header: {
        Text("Recent saves")
      } footer: {
        if let blocked = recoveryBlockedReason {
          Text(blocked)
        } else {
          Text(
            "The last six saves are kept here."
          )
        }
      }
    }
    .navigationTitle("Earlier saves")
    .scrollContentBackground(.hidden)
    .background(CityTheme.navyDeep.ignoresSafeArea())
    .navigationBarTitleDisplayMode(.inline)
    .preferredColorScheme(.dark)
    .alert(item: $pendingRecoveryRestore) { point in
      Alert(
        title: Text("Restore \(point.cityName)?"),
        message: Text(iPadSettingsView.restoreConfirmationMessage(for: point)),
        primaryButton: .destructive(Text("Restore")) {
          do {
            let data = try saveStore.recoveryData(for: point)
            controller.restoreRecovery(data)
            if let message = controller.alertMessage {
              controller.alertMessage = nil
              recoveryLoadError = message
            }
          } catch {
            recoveryLoadError = error.localizedDescription
          }
        },
        secondaryButton: .cancel()
      )
    }
    .alert(
      "Zoneborough",
      isPresented: Binding(
        get: { recoveryLoadError != nil },
        set: { if !$0 { recoveryLoadError = nil } }
      )
    ) {
      Button("OK", role: .cancel) { recoveryLoadError = nil }
    } message: {
      Text(recoveryLoadError ?? "")
    }
  }
}

private struct PrivacyPolicyView: View {
  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 14) {
        Text(
          "Zoneborough doesn’t collect any data. There are no accounts, ads or tracking, and the game works offline."
        )
        .fixedSize(horizontal: false, vertical: true)

        Text(
          "Your cities and settings stay on your device, and may be included in your device backups. Photos and backup files only leave the game when you share or export them."
        )
        .fixedSize(horizontal: false, vertical: true)

        Text(
          "Deleting the game deletes its data. Files you exported stay where you saved them."
        )
        .fixedSize(horizontal: false, vertical: true)
      }
      .font(.body)
      .foregroundStyle(.primary)
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding()
    }
    .background(CityTheme.navyDeep.ignoresSafeArea())
    .navigationTitle("Privacy policy")
    .navigationBarTitleDisplayMode(.inline)
    .preferredColorScheme(.dark)
  }
}
