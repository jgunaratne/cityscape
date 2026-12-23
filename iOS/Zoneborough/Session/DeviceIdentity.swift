import Foundation
import Security

// Independent per-device credential. Do not include it in exported cities,
// room invites, URLs, the on-screen approval code, or model prompts.
enum DeviceIdentity {
  static let storageKey: String = "cityscape.browser.v1"

  static let missingStorageMessage: String =
    "Allow device storage and check the game server’s Gemini settings."

  static let approvalInstructions: String =
    "One-time setup: on the server, run this in the Cityscape folder. Then try again. Only approve your own device."

  struct ApprovalNotice: Equatable, Hashable {
    let message: String
    let command: String?
  }

  static func isValidProof(_ value: String) -> Bool {
    isLowercaseHex(value, length: 64)
  }

  static func isValidDeviceId(_ value: String) -> Bool {
    isLowercaseHex(value, length: 24)
  }

  static func randomHex(byteCount: Int = 32) -> String? {
    guard byteCount > 0 else { return nil }
    var bytes = [UInt8](repeating: 0, count: byteCount)
    let status = SecRandomCopyBytes(kSecRandomDefault, byteCount, &bytes)
    guard status == errSecSuccess else { return nil }
    var hex = String()
    hex.reserveCapacity(byteCount * 2)
    for byte in bytes {
      hex.append(String(format: "%02x", byte))
    }
    return hex
  }

  static func browserProof(in storage: KeyValueStorage) -> String {
    if let existing = storage.getItem(storageKey), isValidProof(existing) {
      return existing
    }
    guard let generated = randomHex(byteCount: 32) else {
      return ""
    }
    storage.setItem(storageKey, generated)
    return generated
  }

  static func approvalCommand(for deviceId: String?) -> String? {
    guard let id = deviceId, isValidDeviceId(id) else { return nil }
    return "npm run approve-device -- \(id)"
  }

  static func notice(for deviceId: String?) -> ApprovalNotice {
    guard let command = approvalCommand(for: deviceId) else {
      return ApprovalNotice(message: missingStorageMessage, command: nil)
    }
    return ApprovalNotice(message: approvalInstructions, command: command)
  }

  private static func isLowercaseHex(_ value: String, length: Int) -> Bool {
    guard value.utf8.count == length else { return false }
    for byte in value.utf8 {
      let isDigit = byte >= 0x30 && byte <= 0x39
      let isLowerHex = byte >= 0x61 && byte <= 0x66
      if !isDigit && !isLowerHex { return false }
    }
    return true
  }
}
