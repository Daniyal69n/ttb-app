import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private let deviceIdentity = SecureDeviceIdentity()

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let channel = FlutterMethodChannel(
      name: "com.ttb.opsdesk/device_identity",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self else {
        result(FlutterError(
          code: "device_identity_failed",
          message: "Secure device identity is unavailable.",
          details: nil
        ))
        return
      }

      do {
        switch call.method {
        case "publicKey":
          result(try self.deviceIdentity.publicKey())
        case "signChallenge":
          guard
            let arguments = call.arguments as? [String: Any],
            let challenge = arguments["challenge"] as? String
          else {
            throw DeviceIdentityError.invalidChallenge
          }
          result(try self.deviceIdentity.signChallenge(challenge))
        default:
          result(FlutterMethodNotImplemented)
        }
      } catch {
        result(FlutterError(
          code: "device_identity_failed",
          message: error.localizedDescription,
          details: nil
        ))
      }
    }
  }
}
