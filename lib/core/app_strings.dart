import 'app_state.dart';

/// Centralized internationalization dictionary providing clean UI strings
/// across all supported international languages.
class AppStrings {
  AppStrings._();

  static String tr(
    String key, {
    AppLanguage? language,
  }) {
    final lang = language ?? AppState.instance.lang;
    final map = _localizedValues[lang] ?? _localizedValues[AppLanguage.en]!;
    return map[key] ?? _localizedValues[AppLanguage.en]?[key] ?? key;
  }

  // Common UI keys
  static String get appName => tr('app_name');
  static String get language => tr('language');
  static String get theme => tr('theme');
  static String get lightTheme => tr('theme_light');
  static String get darkTheme => tr('theme_dark');
  static String get translationAndTafsir => tr('translation_and_tafsir');
  static String get recitePlayer => tr('recite_player');
  static String get play => tr('play');
  static String get pause => tr('pause');
  static String get stop => tr('stop');
  static String get close => tr('close');
  static String get cancel => tr('cancel');
  static String get search => tr('search');
  static String get searchLanguage => tr('search_language');
  static String get copy => tr('copy');
  static String get share => tr('share');
  static String get surah => tr('surah');
  static String get ayah => tr('ayah');
  static String get page => tr('page');
  static String get juz => tr('juz');
  static String get previous => tr('previous');
  static String get next => tr('next');
  static String get copiedToClipboard => tr('copied_to_clipboard');
  static String get changeLanguage => tr('change_language');
  static String get iqroTitle => tr('iqro_title');
  static String get openIqro => tr('open_iqro');
  static String get fontSize => tr('font_size');
  static String get autoScroll => tr('auto_scroll');
  static String get modeWordChecker => tr('mode_word_checker');
  static String get modeTajweed => tr('mode_tajweed');

  static const Map<AppLanguage, Map<String, String>> _localizedValues = {
    // 1. Bahasa Indonesia
    AppLanguage.id: {
      'app_name': 'ngabar',
      'language': 'Bahasa Aplikasi',
      'theme': 'Tema',
      'theme_light': 'Terang',
      'theme_dark': 'Gelap',
      'translation_and_tafsir': 'Terjemahan & Tafsir',
      'recitePlayer': 'Recite Player (Murottal)',
      'play': 'Putar',
      'pause': 'Jeda',
      'stop': 'Berhenti',
      'close': 'Tutup',
      'cancel': 'Batal',
      'search': 'Cari...',
      'search_language': 'Cari bahasa (Indonesia, English, dll)...',
      'copy': 'Salin',
      'share': 'Bagikan',
      'surah': 'Surah',
      'ayah': 'Ayat',
      'page': 'Halaman',
      'juz': 'Juz',
      'previous': 'Sebelumnya',
      'next': 'Berikutnya',
      'copied_to_clipboard': 'Berhasil disalin ke clipboard',
      'change_language': 'Ganti Bahasa',
      'iqro_title': "Iqro'",
      'open_iqro': 'Buka Iqro',
      'font_size': 'Ukuran Huruf',
      'auto_scroll': 'Gulir Otomatis',
      'mode_word_checker': 'Cek Kata',
      'mode_tajweed': 'Tajwid',
    },

    // 2. English
    AppLanguage.en: {
      'app_name': 'ngabar',
      'language': 'App Language',
      'theme': 'Theme',
      'theme_light': 'Light',
      'theme_dark': 'Dark',
      'translation_and_tafsir': 'Translation & Tafsir',
      'recitePlayer': 'Recite Player (Murottal)',
      'play': 'Play',
      'pause': 'Pause',
      'stop': 'Stop',
      'close': 'Close',
      'cancel': 'Cancel',
      'search': 'Search...',
      'search_language': 'Search language...',
      'copy': 'Copy',
      'share': 'Share',
      'surah': 'Surah',
      'ayah': 'Ayah',
      'page': 'Page',
      'juz': 'Juz',
      'previous': 'Previous',
      'next': 'Next',
      'copied_to_clipboard': 'Copied to clipboard',
      'change_language': 'Change Language',
      'iqro_title': "Iqro'",
      'open_iqro': 'Open Iqro',
      'font_size': 'Font Size',
      'auto_scroll': 'Auto Scroll',
      'mode_word_checker': 'Word Checker',
      'mode_tajweed': 'Tajweed',
    },

    // 3. Arabic (العربية)
    AppLanguage.ar: {
      'app_name': 'نكبر',
      'language': 'لغة التطبيق',
      'theme': 'المظهر',
      'theme_light': 'فاتح',
      'theme_dark': 'داكن',
      'translation_and_tafsir': 'الترجمة والتفسير',
      'recitePlayer': 'المشغل الصوتي (المرتل)',
      'play': 'تشغيل',
      'pause': 'إيقاف مؤقت',
      'stop': 'إيقاف',
      'close': 'إغلاق',
      'cancel': 'إلغاء',
      'search': 'بحث...',
      'search_language': 'البحث عن لغة...',
      'copy': 'نسخ',
      'share': 'مشاركة',
      'surah': 'سورة',
      'ayah': 'آية',
      'page': 'صفحة',
      'juz': 'جزء',
      'previous': 'السابق',
      'next': 'التالي',
      'copied_to_clipboard': 'تم النسخ إلى الحافظة',
      'change_language': 'تغيير اللغة',
      'iqro_title': 'اقرأ',
      'open_iqro': 'فتح اقرأ',
      'font_size': 'حجم الخط',
      'auto_scroll': 'التمرير التلقائي',
      'mode_word_checker': 'فحص الكلمات',
      'mode_tajweed': 'التجويد',
    },

    // 4. Bahasa Melayu
    AppLanguage.ms: {
      'app_name': 'ngabar',
      'language': 'Bahasa Aplikasi',
      'theme': 'Tema',
      'theme_light': 'Cerah',
      'theme_dark': 'Gelap',
      'translation_and_tafsir': 'Terjemahan & Tafsir',
      'recitePlayer': 'Pemain Bacaan (Murottal)',
      'play': 'Mainkan',
      'pause': 'Jeda',
      'stop': 'Berhenti',
      'close': 'Tutup',
      'cancel': 'Batal',
      'search': 'Cari...',
      'search_language': 'Cari bahasa...',
      'copy': 'Salin',
      'share': 'Kongsi',
      'surah': 'Surah',
      'ayah': 'Ayat',
      'page': 'Halaman',
      'juz': 'Juzuk',
      'previous': 'Sebelumnya',
      'next': 'Seterusnya',
      'copied_to_clipboard': 'Berjaya disalin ke papan keratan',
      'change_language': 'Tukar Bahasa',
      'iqro_title': "Iqro'",
      'open_iqro': 'Buka Iqro',
      'font_size': 'Saiz Fon',
      'auto_scroll': 'Tatal Automatik',
      'mode_word_checker': 'Semak Perkataan',
      'mode_tajweed': 'Tajwid',
    },

    // 5. Türkçe (Turkish)
    AppLanguage.tr: {
      'app_name': 'ngabar',
      'language': 'Uygulama Dili',
      'theme': 'Tema',
      'theme_light': 'Açık',
      'theme_dark': 'Koyu',
      'translation_and_tafsir': 'Meal ve Tefsir',
      'recitePlayer': 'Kuran Oynatıcı (Tilavet)',
      'play': 'Oynat',
      'pause': 'Duraklat',
      'stop': 'Durdur',
      'close': 'Kapat',
      'cancel': 'İptal',
      'search': 'Ara...',
      'search_language': 'Dil ara...',
      'copy': 'Kopyala',
      'share': 'Paylaş',
      'surah': 'Sure',
      'ayah': 'Ayet',
      'page': 'Sayfa',
      'juz': 'Cüz',
      'previous': 'Önceki',
      'next': 'Sonraki',
      'copied_to_clipboard': 'Panoya kopyalandı',
      'change_language': 'Dili Değiştir',
      'iqro_title': 'İkra',
      'open_iqro': 'İkra Aç',
      'font_size': 'Yazı Boyutu',
      'auto_scroll': 'Otomatik Kaydırma',
      'mode_word_checker': 'Kelime Kontrolü',
      'mode_tajweed': 'Tecvid',
    },

    // 6. Urdu (اردو)
    AppLanguage.ur: {
      'app_name': 'نکبار',
      'language': 'ایپ کی زبان',
      'theme': 'تھیم',
      'theme_light': 'روشن',
      'theme_dark': 'تاریک',
      'translation_and_tafsir': 'ترجمہ اور تفسیر',
      'recitePlayer': 'تلاوت پلیئر',
      'play': 'چلائیں',
      'pause': 'وقفہ',
      'stop': 'روکیں',
      'close': 'بند کریں',
      'cancel': 'منسوخ',
      'search': 'تلاش کریں...',
      'search_language': 'زبان تلاش کریں...',
      'copy': 'کاپی کریں',
      'share': 'شیئر کریں',
      'surah': 'سورۃ',
      'ayah': 'آیت',
      'page': 'صفحہ',
      'juz': 'پارہ',
      'previous': 'پچھلا',
      'next': 'اگلا',
      'copied_to_clipboard': 'کلپ بورڈ پر کاپی ہو گیا',
      'change_language': 'زبان تبدیل کریں',
      'iqro_title': 'اقراء',
      'open_iqro': 'اقراء کھولیں',
      'font_size': 'فونٹ کا سائز',
      'auto_scroll': 'خودکار سکرول',
      'mode_word_checker': 'الفاظ چیکر',
      'mode_tajweed': 'تجوید',
    },

    // 7. Français (French)
    AppLanguage.fr: {
      'app_name': 'ngabar',
      'language': 'Langue de l\'application',
      'theme': 'Thème',
      'theme_light': 'Clair',
      'theme_dark': 'Sombre',
      'translation_and_tafsir': 'Traduction & Tafsir',
      'recitePlayer': 'Lecteur de récitation',
      'play': 'Lire',
      'pause': 'Pause',
      'stop': 'Arrêter',
      'close': 'Fermer',
      'cancel': 'Annuler',
      'search': 'Rechercher...',
      'search_language': 'Rechercher une langue...',
      'copy': 'Copier',
      'share': 'Partager',
      'surah': 'Sourate',
      'ayah': 'Verset',
      'page': 'Page',
      'juz': 'Juz',
      'previous': 'Précédent',
      'next': 'Suivant',
      'copied_to_clipboard': 'Copié dans le presse-papiers',
      'change_language': 'Changer de langue',
      'iqro_title': "Iqro'",
      'open_iqro': 'Ouvrir Iqro',
      'font_size': 'Taille de police',
      'auto_scroll': 'Défilement automatique',
      'mode_word_checker': 'Vérificateur de mots',
      'mode_tajweed': 'Tadjwid',
    },

    // 8. Русский (Russian)
    AppLanguage.ru: {
      'app_name': 'ngabar',
      'language': 'Язык приложения',
      'theme': 'Тема',
      'theme_light': 'Светлая',
      'theme_dark': 'Темная',
      'translation_and_tafsir': 'Перевод и Тафсир',
      'recitePlayer': 'Аудио плеер Корана',
      'play': 'Воспроизвести',
      'pause': 'Пауза',
      'stop': 'Стоп',
      'close': 'Закрыть',
      'cancel': 'Отмена',
      'search': 'Поиск...',
      'search_language': 'Поиск языка...',
      'copy': 'Копировать',
      'share': 'Поделиться',
      'surah': 'Сура',
      'ayah': 'Аят',
      'page': 'Страница',
      'juz': 'Джуз',
      'previous': 'Предыдущий',
      'next': 'Следующий',
      'copied_to_clipboard': 'Скопировано в буфер',
      'change_language': 'Изменить язык',
      'iqro_title': 'Икро',
      'open_iqro': 'Открыть Икро',
      'font_size': 'Размер шрифта',
      'auto_scroll': 'Автопрокрутка',
      'mode_word_checker': 'Проверка слов',
      'mode_tajweed': 'Таджвид',
    },
  };
}
