import Flutter
import Security
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private let queue = DispatchQueue(label: "thingviewer.credentials")

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "ChannelCredentials")!
    let channel = FlutterMethodChannel(name: "thingviewer/credentials", binaryMessenger: registrar.messenger())
    let store = CredentialStore(bundle: Bundle.main.bundleIdentifier!)
    channel.setMethodCallHandler { [queue] call, result in
      guard let args = call.arguments as? [String: String], let reference = args["reference"],
            reference.range(of: "^[0-9a-f]{32}$", options: .regularExpression) != nil else {
        result(FlutterError(code: "invalid", message: nil, details: nil))
        return
      }
      queue.async {
        let response: Any?
        do {
          response = try store.perform(call.method, reference: reference, value: args["value"])
        } catch {
          response = FlutterError(code: (error as? CredentialStore.Failure)?.rawValue ?? "failed", message: nil, details: nil)
        }
        DispatchQueue.main.async { result(response) }
      }
    }
  }
}

/// Moves the app bar below the iPadOS window controls, which float over the top left corner of a resized window and would cover the back button. Flutter only sees the plain safe area.
class WindowedViewController: FlutterViewController {
  override func viewDidLayoutSubviews() {
    clearWindowControls()
    super.viewDidLayoutSubviews()
  }

  private func clearWindowControls() {
    guard #available(iOS 26.0, *), traitCollection.userInterfaceIdiom == .pad, let window = view.window else { return }
    // Measured on the window, because the view's own insets already include the extra one.
    let adapted = window.edgeInsets(for: .safeArea(cornerAdaptation: .vertical)).top
    let extra = max(0, adapted - window.safeAreaInsets.top)
    if additionalSafeAreaInsets.top != extra { additionalSafeAreaInsets.top = extra }
  }
}

struct CredentialStore {
  enum Failure: String, Error {
    case locked, unavailable, failed

    static func check(_ status: OSStatus) throws {
      switch status {
      case errSecSuccess: return
      case errSecInteractionNotAllowed: throw Failure.locked
      case errSecNotAvailable: throw Failure.unavailable
      default: throw Failure.failed
      }
    }
  }

  let bundle: String

  func query(_ reference: String) -> [String: Any] {
    [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: bundle + ".channels.v1",
      kSecAttrAccount as String: reference,
      kSecAttrSynchronizable as String: false,
    ]
  }

  func perform(_ method: String, reference: String, value: String? = nil) throws -> String? {
    var request = query(reference)
    switch method {
    case "add":
      guard let value else { throw Failure.failed }
      request[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
      request[kSecValueData as String] = Data(value.utf8)
      try Failure.check(SecItemAdd(request as CFDictionary, nil))
    case "read":
      request[kSecReturnData as String] = true
      request[kSecMatchLimit as String] = kSecMatchLimitOne
      var item: CFTypeRef?
      let status = SecItemCopyMatching(request as CFDictionary, &item)
      if status == errSecItemNotFound { return nil }
      try Failure.check(status)
      guard let data = item as? Data, let value = String(data: data, encoding: .utf8) else { throw Failure.failed }
      return value
    case "delete":
      let status = SecItemDelete(request as CFDictionary)
      if status != errSecItemNotFound { try Failure.check(status) }
    default: throw Failure.failed
    }
    return nil
  }
}
