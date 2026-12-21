import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    application.isIdleTimerDisabled = true
    let result = super.application(application, didFinishLaunchingWithOptions: launchOptions)

    if let controller = window?.rootViewController as? FlutterViewController {
      let storageChannel = FlutterMethodChannel(
        name: "com.ngabar.app/storage",
        binaryMessenger: controller.binaryMessenger
      )
      storageChannel.setMethodCallHandler { (call: FlutterMethodCall, result: @escaping FlutterResult) in
        if call.method == "excludeFromBackup",
           let args = call.arguments as? [String: Any],
           let path = args["path"] as? String {
          var url = URL(fileURLWithPath: path)
          var resourceValues = URLResourceValues()
          resourceValues.isExcludedFromBackup = true
          do {
            try url.setResourceValues(resourceValues)
            result(true)
          } catch {
            result(false)
          }
        } else {
          result(FlutterMethodNotImplemented)
        }
      }

      let lifecycleChannel = FlutterMethodChannel(
        name: "com.ngabar.app/audio_lifecycle",
        binaryMessenger: controller.binaryMessenger
      )
      lifecycleChannel.setMethodCallHandler { (call: FlutterMethodCall, result: @escaping FlutterResult) in
        if call.method == "isScreenOffOrLocked" {
          result(!UIApplication.shared.isProtectedDataAvailable)
        } else {
          result(FlutterMethodNotImplemented)
        }
      }

      // Apple Siri (App Intents / App Shortcuts) <-> Flutter VoiceAssistantRouter bridge
      let voiceAssistantChannel = FlutterMethodChannel(
        name: "com.ngabar.app/voice_assistant",
        binaryMessenger: controller.binaryMessenger
      )
      MiQroVoiceBridge.shared.attach(channel: voiceAssistantChannel)
      voiceAssistantChannel.setMethodCallHandler { (call: FlutterMethodCall, result: @escaping FlutterResult) in
        switch call.method {
        case "getInitialCommand":
          result(MiQroVoiceBridge.shared.consumeInitialCommand())
        case "updateLastRead":
          if let args = call.arguments as? [String: Any] {
            let surah = args["surah"] as? Int ?? 1
            let ayah = args["ayah"] as? Int ?? 1
            let page = args["page"] as? Int ?? 1
            let surahName = args["surahName"] as? String ?? "Al-Fatihah"
            let isIndonesian = args["isIndonesian"] as? Bool ?? true
            MiQroVoiceBridge.shared.saveLastRead(
              surah: surah,
              ayah: ayah,
              page: page,
              surahName: surahName,
              isIndonesian: isIndonesian
            )
          }
          result(true)
        case "reportShortcutUsed":
          result(true)
        default:
          result(FlutterMethodNotImplemented)
        }
      }
    }

    #if canImport(AppIntents)
    if #available(iOS 16.0, *) {
      MiQroAppShortcutsProvider.updateAppShortcutParameters()
    }
    #endif

    return result
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
  }
}
