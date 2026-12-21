import Flutter
import Foundation
import UIKit
#if canImport(AppIntents)
import AppIntents
#endif

/// Bridges Apple Siri (App Intents / App Shortcuts) into the Flutter
/// `VoiceAssistantRouter` via MethodChannel (`com.ngabar.app/voice_assistant`).
final class MiQroVoiceBridge {
  static let shared = MiQroVoiceBridge()

  private let lock = NSLock()
  private var channel: FlutterMethodChannel?
  private var pendingCommandUri: String?

  private init() {}

  func attach(channel: FlutterMethodChannel) {
    lock.lock()
    self.channel = channel
    lock.unlock()
  }

  func consumeInitialCommand() -> String? {
    lock.lock()
    defer { lock.unlock() }
    let uri = pendingCommandUri
    pendingCommandUri = nil
    return uri
  }

  func dispatch(uriString: String) {
    lock.lock()
    let activeChannel = channel
    if activeChannel == nil {
      pendingCommandUri = uriString
    }
    lock.unlock()

    guard let activeChannel = activeChannel else { return }
    DispatchQueue.main.async {
      activeChannel.invokeMethod("onVoiceCommand", arguments: uriString)
    }
  }

  func saveLastRead(surah: Int, ayah: Int, page: Int, surahName: String, isIndonesian: Bool) {
    let defaults = UserDefaults.standard
    defaults.set(surah, forKey: "miqro_last_surah")
    defaults.set(ayah, forKey: "miqro_last_ayah")
    defaults.set(page, forKey: "miqro_last_page")
    defaults.set(surahName, forKey: "miqro_last_surah_name")
    defaults.set(isIndonesian, forKey: "miqro_lang_is_id")
  }

  func loadLastRead() -> (surah: Int, ayah: Int, surahName: String, isIndonesian: Bool) {
    let defaults = UserDefaults.standard
    let surah = defaults.integer(forKey: "miqro_last_surah")
    let ayah = defaults.integer(forKey: "miqro_last_ayah")
    let name = defaults.string(forKey: "miqro_last_surah_name") ?? "Al-Fatihah"
    let isId = defaults.object(forKey: "miqro_lang_is_id") as? Bool ?? true
    return (surah > 0 ? surah : 1, ayah > 0 ? ayah : 1, name, isId)
  }

  static func encodeQuery(_ value: String) -> String {
    var allowed = CharacterSet.urlQueryAllowed
    allowed.remove(charactersIn: "&=?+#")
    return value.trimmingCharacters(in: .whitespacesAndNewlines)
      .addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
  }
}

#if canImport(AppIntents)

@available(iOS 16.0, *)
struct ContinueReadingIntent: AppIntent {
  static var title: LocalizedStringResource = "Lanjutkan Bacaan Al-Qur'an"
  static var description = IntentDescription(
    "Membuka posisi bacaan Mushaf terakhir Anda di Mi-Qro."
  )
  static var openAppWhenRun: Bool = true

  @MainActor
  func perform() async throws -> some IntentResult & ProvidesDialog {
    let last = MiQroVoiceBridge.shared.loadLastRead()
    MiQroVoiceBridge.shared.dispatch(uriString: "natlu://assistant/continue?src=siri")
    if last.isIndonesian {
      return .result(
        dialog: "Melanjutkan bacaan Surah \(last.surahName) ayat \(last.ayah) di Mi-Qro."
      )
    } else {
      return .result(
        dialog: "Continuing Surah \(last.surahName) ayah \(last.ayah) in Mi-Qro."
      )
    }
  }
}

@available(iOS 16.0, *)
struct OpenSurahIntent: AppIntent {
  static var title: LocalizedStringResource = "Buka Surah atau Ayat"
  static var description = IntentDescription(
    "Membuka surah, ayat, halaman, atau juz tertentu di Mushaf Mi-Qro."
  )
  static var openAppWhenRun: Bool = true

  @Parameter(
    title: "Surah atau Ayat",
    requestValueDialog: IntentDialog("Surah atau ayat apa yang ingin dibuka di Mi-Qro?")
  )
  var surahQuery: String

  static var parameterSummary: some ParameterSummary {
    Summary("Buka \(\.$surahQuery) di Mi-Qro")
  }

  @MainActor
  func perform() async throws -> some IntentResult & ProvidesDialog {
    let encoded = MiQroVoiceBridge.encodeQuery(surahQuery)
    MiQroVoiceBridge.shared.dispatch(
      uriString: "natlu://assistant/open?src=siri&q=\(encoded)"
    )
    return .result(dialog: "Membuka \(surahQuery) di Mi-Qro.")
  }
}

@available(iOS 16.0, *)
struct PlayMurottalIntent: AppIntent {
  static var title: LocalizedStringResource = "Putar Murottal Al-Qur'an"
  static var description = IntentDescription(
    "Memutar audio murottal Al-Qur'an di Mi-Qro."
  )
  static var openAppWhenRun: Bool = true

  @Parameter(
    title: "Surah (Opsional)",
    description: "Nama surah atau ayat yang ingin diputar. Kosongkan untuk melanjutkan bacaan terakhir."
  )
  var surahQuery: String?

  static var parameterSummary: some ParameterSummary {
    Summary("Putar murottal \(\.$surahQuery) di Mi-Qro")
  }

  @MainActor
  func perform() async throws -> some IntentResult & ProvidesDialog {
    let trimmed = surahQuery?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    if trimmed.isEmpty {
      MiQroVoiceBridge.shared.dispatch(uriString: "natlu://assistant/play?src=siri")
      return .result(dialog: "Memutar murottal Al-Qur'an di Mi-Qro.")
    } else {
      let encoded = MiQroVoiceBridge.encodeQuery(trimmed)
      MiQroVoiceBridge.shared.dispatch(
        uriString: "natlu://assistant/play?src=siri&q=\(encoded)"
      )
      return .result(dialog: "Memutar murottal \(trimmed) di Mi-Qro.")
    }
  }
}

@available(iOS 16.0, *)
struct StartRecitationIntent: AppIntent {
  static var title: LocalizedStringResource = "Mulai Ngaji AI"
  static var description = IntentDescription(
    "Membuka Mushaf Mi-Qro dan langsung mengaktifkan pelacak bacaan Al-Qur'an AI."
  )
  static var openAppWhenRun: Bool = true

  @MainActor
  func perform() async throws -> some IntentResult & ProvidesDialog {
    MiQroVoiceBridge.shared.dispatch(uriString: "natlu://assistant/recite?src=siri")
    return .result(dialog: "Siap mendengarkan bacaan Al-Qur'an Anda di Mi-Qro.")
  }
}

@available(iOS 16.0, *)
struct AskTafsirIntent: AppIntent {
  static var title: LocalizedStringResource = "Tanya Tafsir & Hadits AI"
  static var description = IntentDescription(
    "Bertanya tafsir Al-Qur'an, tajwid, atau hadits shahih terkait di Mi-Qro."
  )
  static var openAppWhenRun: Bool = true

  @Parameter(
    title: "Pertanyaan",
    requestValueDialog: IntentDialog("Apa yang ingin Anda tanyakan tentang Al-Qur'an atau tafsir?")
  )
  var question: String

  static var parameterSummary: some ParameterSummary {
    Summary("Tanya tafsir \(\.$question) di Mi-Qro")
  }

  @MainActor
  func perform() async throws -> some IntentResult & ProvidesDialog {
    let encoded = MiQroVoiceBridge.encodeQuery(question)
    MiQroVoiceBridge.shared.dispatch(
      uriString: "natlu://assistant/tafsir?src=siri&q=\(encoded)"
    )
    return .result(dialog: "Mencari tafsir tentang \(question) di Mi-Qro.")
  }
}

/// Automatically surfaces Mi-Qro commands in Apple Siri, Shortcuts app, and Spotlight
/// immediately upon app installation (iOS 16+).
@available(iOS 16.0, *)
struct MiQroAppShortcutsProvider: AppShortcutsProvider {
  static var shortcutTileColor: ShortcutTileColor = .teal

  static var appShortcuts: [AppShortcut] {
    AppShortcut(
      intent: ContinueReadingIntent(),
      phrases: [
        "Lanjutkan bacaan di \(.applicationName)",
        "Lanjutkan mengaji di \(.applicationName)",
        "Continue reading in \(.applicationName)",
        "Resume Quran in \(.applicationName)"
      ],
      shortTitle: "Lanjut Baca",
      systemImageName: "book.fill"
    )

    AppShortcut(
      intent: StartRecitationIntent(),
      phrases: [
        "Mulai ngaji di \(.applicationName)",
        "Mulai tilawah di \(.applicationName)",
        "Start reciting in \(.applicationName)",
        "Recite Quran in \(.applicationName)"
      ],
      shortTitle: "Mulai Ngaji",
      systemImageName: "mic.fill"
    )

    AppShortcut(
      intent: PlayMurottalIntent(),
      phrases: [
        "Putar murottal di \(.applicationName)",
        "Dengarkan Quran di \(.applicationName)",
        "Play murottal in \(.applicationName)",
        "Play Quran in \(.applicationName)"
      ],
      shortTitle: "Putar Murottal",
      systemImageName: "play.circle.fill"
    )

    AppShortcut(
      intent: OpenSurahIntent(),
      phrases: [
        "Buka surah di \(.applicationName)",
        "Buka ayat di \(.applicationName)",
        "Open surah in \(.applicationName)",
        "Open verse in \(.applicationName)"
      ],
      shortTitle: "Buka Surah",
      systemImageName: "text.book.closed.fill"
    )

    AppShortcut(
      intent: AskTafsirIntent(),
      phrases: [
        "Tanya tafsir di \(.applicationName)",
        "Tanya Quran di \(.applicationName)",
        "Ask tafsir in \(.applicationName)",
        "Ask Quran in \(.applicationName)"
      ],
      shortTitle: "Tanya Tafsir",
      systemImageName: "sparkles"
    )
  }
}

#endif
