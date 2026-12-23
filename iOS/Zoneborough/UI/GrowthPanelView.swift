#if DEBUG && ZONEBOROUGH_DEV
import Foundation
import SwiftUI
import UIKit

// MARK: Device Approval Notice

struct DeviceApprovalNoticeView: View {
  let notice: DeviceIdentity.ApprovalNotice
  @State private var copied: Bool = false

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text(notice.message)
        .font(CityTheme.caption)
        .foregroundStyle(CityTheme.warning)
        .fixedSize(horizontal: false, vertical: true)

      if let command = notice.command {
        HStack(spacing: 8) {
          Text(command)
            .font(.system(size: 12, weight: .semibold, design: .monospaced))
            .foregroundStyle(.white)
            .textSelection(.enabled)
            .lineLimit(2)
            .frame(maxWidth: .infinity, alignment: .leading)

          Button {
            UIPasteboard.general.string = command
            copied = true
          } label: {
            Image(systemName: copied ? "checkmark" : "doc.on.doc")
              .font(.system(size: 13, weight: .bold))
              .foregroundStyle(copied ? CityTheme.green : CityTheme.gold)
              .frame(width: 32, height: 32)
              .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                  .fill(CityTheme.rowFill)
              )
          }
          .buttonStyle(.plain)
          .accessibilityLabel(copied ? "Command copied" : "Copy approval command")
        }
        .padding(8)
        .background(
          RoundedRectangle(cornerRadius: 9, style: .continuous)
            .fill(CityTheme.navyDark)
        )
      }
    }
    .padding(10)
    .background(
      RoundedRectangle(cornerRadius: 12, style: .continuous)
        .fill(CityTheme.navyCard)
    )
    .overlay(
      RoundedRectangle(cornerRadius: 12, style: .continuous)
        .strokeBorder(CityTheme.warning.opacity(0.45), lineWidth: 1)
    )
    .onChange(of: notice) { _, _ in
      copied = false
    }
  }
}

// MARK: Growth Panel View

struct GrowthPanelView: View {
  @ObservedObject var growth: GrowthClient
  @ObservedObject var room: MultiplayerClient
  let city: City
  var pilot: AwayModeClient? = nil
  var onOpenAutopilot: (() -> Void)? = nil

  var body: some View {
    if !room.leader {
      Text("Only the host can approve a new district in this room.")
        .font(CityTheme.body)
        .foregroundStyle(CityTheme.pale)
        .fixedSize(horizontal: false, vertical: true)
    } else if let plan = growth.plan {
      previewContent(for: plan)
    } else {
      plannerForm
    }
  }

  // MARK: Planner Form

  private var plannerForm: some View {
    let roomState = room.state
    let gated = roomState?.gemini ?? false
    let needs = Capacity.growthNeeds(city)

    return VStack(alignment: .leading, spacing: 12) {
      if roomState == nil, let onOpenAutopilot = onOpenAutopilot {
        Button(action: onOpenAutopilot) {
          HStack(spacing: 10) {
            Image(systemName: "sparkles")
              .font(.system(size: 16, weight: .bold))
              .foregroundStyle(CityTheme.cyan)
            VStack(alignment: .leading, spacing: 2) {
              Text("AI Autopilot")
                .font(CityTheme.label)
                .foregroundStyle(.white)
              Text(pilot?.subtitle ?? "Play alongside Nova")
                .font(CityTheme.micro)
                .foregroundStyle(CityTheme.pale)
            }
            Spacer()
            if let badge = pilot?.badgeLabel, !badge.isEmpty {
              Text(badge)
                .font(CityTheme.font(12, weight: .heavy))
                .foregroundStyle(CityTheme.gold)
            }
          }
        }
        .buttonStyle(CityRowButtonStyle())
      }

      if let needs = needs {
        VStack(alignment: .leading, spacing: 8) {
          Text("Resolve growth")
            .font(CityTheme.heading)
            .foregroundStyle(.white)
          Text(needs.reason)
            .font(CityTheme.caption)
            .foregroundStyle(CityTheme.pale)
            .fixedSize(horizontal: false, vertical: true)

          if roomState == nil || gated {
            Button {
              growth.preview(city: city, fix: "gemini")
            } label: {
              HStack(spacing: 6) {
                Image(systemName: "sparkles")
                Text("Ask Gemini to resolve")
              }
            }
            .buttonStyle(CityPrimaryButtonStyle())
            .disabled(growth.pending)

            Text("Review the site and price before building.")
              .font(CityTheme.micro)
              .foregroundStyle(CityTheme.pale)
          }

          Button {
            growth.preview(city: city, fix: "local")
          } label: {
            HStack {
              Text("Preview a local fix")
              Spacer()
              Image(systemName: "chevron.right")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(CityTheme.pale)
            }
          }
          .buttonStyle(CityRowButtonStyle())
          .disabled(growth.pending)
        }
        .padding(12)
        .background(
          RoundedRectangle(cornerRadius: 14, style: .continuous)
            .fill(CityTheme.navyCard)
        )
        .overlay(
          RoundedRectangle(cornerRadius: 14, style: .continuous)
            .strokeBorder(CityTheme.gold.opacity(0.35), lineWidth: 1)
        )
      }

      Text("Nova can add a connected neighborhood without replacing existing buildings.")
        .font(CityTheme.caption)
        .foregroundStyle(CityTheme.pale)
        .fixedSize(horizontal: false, vertical: true)

      VStack(alignment: .leading, spacing: 6) {
        Text("District size")
          .font(CityTheme.label)
          .foregroundStyle(.white)
        Picker("District size", selection: $growth.blocks) {
          ForEach(GrowthClient.blockOptions, id: \.self) { count in
            Text("\(count) block\(count == 1 ? "" : "s") · \(count * 16) lots").tag(count)
          }
        }
        .pickerStyle(.menu)
        .tint(CityTheme.gold)
        .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
        .padding(.horizontal, 10)
        .background(
          RoundedRectangle(cornerRadius: 11, style: .continuous)
            .fill(CityTheme.navyCard)
        )
        .overlay(
          RoundedRectangle(cornerRadius: 11, style: .continuous)
            .strokeBorder(CityTheme.stroke, lineWidth: 1)
        )
      }

      VStack(alignment: .leading, spacing: 6) {
        Text("Priority")
          .font(CityTheme.label)
          .foregroundStyle(.white)
        Picker("Priority", selection: $growth.priority) {
          ForEach(GrowthClient.priorityOptions, id: \.id) { option in
            Text(option.label).tag(option.id)
          }
        }
        .pickerStyle(.menu)
        .tint(CityTheme.gold)
        .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
        .padding(.horizontal, 10)
        .background(
          RoundedRectangle(cornerRadius: 11, style: .continuous)
            .fill(CityTheme.navyCard)
        )
        .overlay(
          RoundedRectangle(cornerRadius: 11, style: .continuous)
            .strokeBorder(CityTheme.stroke, lineWidth: 1)
        )
      }

      if roomState != nil {
        Text(
          gated
            ? "Gemini can choose a plan. One preview uses at most one Gemini request."
            : "This room uses the local planner."
        )
        .font(CityTheme.caption)
        .foregroundStyle(CityTheme.pale)
        .fixedSize(horizontal: false, vertical: true)
      } else {
        Toggle("Use Gemini", isOn: $growth.useGemini)
          .font(CityTheme.label)
          .foregroundStyle(.white)
          .tint(CityTheme.gold)
          .padding(.horizontal, 12)
          .padding(.vertical, 8)
          .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
              .fill(CityTheme.navyCard)
          )

        if let notice = growth.approvalNotice {
          DeviceApprovalNoticeView(notice: notice)
        }
      }

      Button {
        growth.preview(city: city)
      } label: {
        HStack(spacing: 8) {
          if growth.pending {
            ProgressView()
              .tint(CityTheme.navy)
              .scaleEffect(0.85)
          } else {
            Image(systemName: "sparkles")
          }
          Text("Preview district")
        }
      }
      .buttonStyle(CityPrimaryButtonStyle())
      .disabled(growth.pending)

      if !growth.infoMessage.isEmpty {
        Text(growth.infoMessage)
          .font(CityTheme.micro)
          .foregroundStyle(CityTheme.pale)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
  }

  // MARK: Preview Content

  private func previewContent(for plan: DistrictPlan) -> some View {
    let sourceLabel = plan.source.flatMap { GrowthClient.sourceLabels[$0] } ?? ""
    let summary = GrowthClient.actionSummary(for: plan)
    let isRecovery = (plan.recovery != nil)
    let headerText =
      isRecovery
      ? "\(sourceLabel) · Growth recovery"
      : "\(sourceLabel) · \(plan.blocks) \(plan.blocks == 1 ? "block" : "blocks")"

    return VStack(alignment: .leading, spacing: 10) {
      Text(headerText)
        .font(CityTheme.font(11, weight: .heavy))
        .foregroundStyle(CityTheme.cyan)

      Text(plan.name)
        .font(CityTheme.font(18, weight: .heavy))
        .foregroundStyle(.white)
        .fixedSize(horizontal: false, vertical: true)

      if let reason = plan.reason, !reason.isEmpty {
        Text(reason)
          .font(CityTheme.caption)
          .foregroundStyle(CityTheme.pale)
          .fixedSize(horizontal: false, vertical: true)
      }

      if isRecovery {
        let addedPower = plan.addedPower ?? 0
        let addedWater = plan.addedWater ?? 0
        if addedPower != 0 || addedWater != 0 {
          Text("Added capacity · residents served")
            .font(CityTheme.micro)
            .foregroundStyle(CityTheme.pale)
          HStack(spacing: 8) {
            estimateCell("Power", "+\(fmt(addedPower))")
            estimateCell("Water", "+\(fmt(addedWater))")
          }
        }
      } else {
        Text("Estimated after construction · 2–4 game months")
          .font(CityTheme.micro)
          .foregroundStyle(CityTheme.pale)
        HStack(spacing: 8) {
          estimateCell("Residents", "+\(fmt(plan.residents ?? 0))")
          estimateCell("Jobs", "+\(fmt(plan.jobs ?? 0))")
        }
      }

      if !summary.isEmpty {
        Text(summary)
          .font(CityTheme.caption)
          .foregroundStyle(.white)
          .fixedSize(horizontal: false, vertical: true)
      }

      Button {
        growth.approve(city: city, pilot: pilot)
      } label: {
        HStack(spacing: 8) {
          if growth.pending {
            ProgressView()
              .tint(CityTheme.navy)
              .scaleEffect(0.85)
          }
          Text("\(isRecovery ? "Build fix" : "Zone district") · \(cash(plan.cost))")
        }
      }
      .buttonStyle(CityPrimaryButtonStyle())
      .disabled(growth.pending)

      Button {
        growth.reset()
      } label: {
        HStack {
          Text(isRecovery ? "Back without building" : "Change plan")
          Spacer()
          Image(systemName: "arrow.uturn.backward")
            .font(.system(size: 13, weight: .bold))
            .foregroundStyle(CityTheme.pale)
        }
      }
      .buttonStyle(CityRowButtonStyle())
      .disabled(growth.pending)

      if !growth.infoMessage.isEmpty {
        Text(growth.infoMessage)
          .font(CityTheme.micro)
          .foregroundStyle(CityTheme.warning)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
  }

  private func estimateCell(_ label: String, _ value: String) -> some View {
    VStack(alignment: .leading, spacing: 2) {
      Text(label)
        .font(CityTheme.micro)
        .foregroundStyle(CityTheme.pale)
      Text(value)
        .font(CityTheme.font(16, weight: .heavy))
        .foregroundStyle(CityTheme.green)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(.horizontal, 12)
    .padding(.vertical, 9)
    .background(
      RoundedRectangle(cornerRadius: 10, style: .continuous)
        .fill(CityTheme.navyCard)
    )
  }
}
#endif
