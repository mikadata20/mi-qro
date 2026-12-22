import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../core/app_state.dart';
import 'dialog_base.dart';

// ══════════════════════════════════════════════════════════════════════════════
// 1. APP GUIDE & HOW-TO SHEET (PANDUAN LENGKAP + TIPS ANTI-STUCK AI)
// ══════════════════════════════════════════════════════════════════════════════

class _GuideFeatureItem {
  final String id;
  final IconData icon;
  final Color color;
  final String titleId;
  final String titleEn;
  final String titleAr;
  final String summaryId;
  final String summaryEn;
  final String summaryAr;
  final List<String> stepsId;
  final List<String> stepsEn;
  final String keywords;
  final String? badge;

  const _GuideFeatureItem({
    required this.id,
    required this.icon,
    required this.color,
    required this.titleId,
    required this.titleEn,
    required this.titleAr,
    required this.summaryId,
    required this.summaryEn,
    required this.summaryAr,
    required this.stepsId,
    required this.stepsEn,
    required this.keywords,
    this.badge,
  });
}

class _GuideFeatureCategory {
  final String titleId;
  final String titleEn;
  final String titleAr;
  final IconData icon;
  final Color accent;
  final List<_GuideFeatureItem> items;

  const _GuideFeatureCategory({
    required this.titleId,
    required this.titleEn,
    required this.titleAr,
    required this.icon,
    required this.accent,
    required this.items,
  });
}

/// Comprehensive interactive Help & Guide sheet covering ALL features of Mi-Qro:
/// - Tab 0: All 17+ features grouped by category with instant search & expandable how-to steps
/// - Tab 1: Practical reading tips so the AI tracker stays smooth (Anti-Stuck AI)
/// - Tab 2: Step-by-step actions when a recitation mistake (Red/Yellow) is detected
/// - Tab 3: Apple Siri, Google Assistant ("Hey Google") & TV Cast setup guide
class AppGuideDialog extends StatefulWidget {
  final int initialTab;

  const AppGuideDialog({
    super.key,
    this.initialTab = 0,
  });

  /// Displays the Complete Guide bottom sheet.
  static Future<void> show(
    BuildContext context, {
    int initialTab = 0,
  }) async {
    await showAdaptiveModalSheet<void>(
      context: context,
      barrierColor: DialogTokens.barrierColor,
      builder: (_) => AppGuideDialog(initialTab: initialTab),
    );
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('has_seen_app_guide_v1', true);
    await prefs.setBool('has_seen_v1_2_maglis_whats_new', true);
  }

  @override
  State<AppGuideDialog> createState() => _AppGuideDialogState();
}

class _AppGuideDialogState extends State<AppGuideDialog> {
  late int _selectedTab;
  final TextEditingController _searchCtrl = TextEditingController();
  String _searchQuery = '';
  final Set<String> _expandedIds = <String>{'ai_tracking'};

  static const List<_GuideFeatureCategory> _categories = [
    _GuideFeatureCategory(
      titleId: 'Membaca & Pelacakan AI',
      titleEn: 'Reading & AI Tracking',
      titleAr: 'القراءة والتتبع بالذكاء الاصطناعي',
      icon: Icons.menu_book_rounded,
      accent: Color(0xFF10B981),
      items: [
        _GuideFeatureItem(
          id: 'ai_tracking',
          icon: Icons.mic_rounded,
          color: Color(0xFF10B981),
          titleId: 'Mushaf Digital & Pelacakan Tilawah AI',
          titleEn: 'Digital Mushaf & AI Recitation Tracking',
          titleAr: 'المصحف الرقمي وتتبع التلاوة بالذكاء الاصطناعي',
          summaryId:
              'Lacak bacaan Al-Qur’an secara real-time per kata dengan Mushaf Madinah (1 atau 2 halaman).',
          summaryEn:
              'Track your Quran recitation word-by-word in real time with Madinah Mushaf (1 or 2 pages).',
          summaryAr:
              'تتبع تلاوتك للقرآن الكريم كلمة بكلمة لحظياً مع مصحف المدينة.',
          stepsId: [
            'Buka Al-Qur’an dari Beranda, lalu tekan tombol Mikrofon hijau di tengah dock bawah.',
            'Baca ayat dengan suara jelas (jarak 15–30 cm). Kata berubah Hijau (benar), Kuning (catatan tajwid), atau Merah (salah/terlewat).',
            'Ketuk ayat mana saja untuk memindahkan posisi bacaan, atau gunakan tombol 1/2 Halaman di toolbar atas.',
          ],
          stepsEn: [
            'Open Al-Quran from Home and tap the green center Microphone button.',
            'Recite clearly (15–30 cm away). Words highlight Green (correct), Yellow (Tajweed note), or Red (mistake/skipped).',
            'Tap any verse to reposition tracking, or toggle 1-Page / 2-Page layout in the top bar.',
          ],
          keywords: 'mushaf ai mic rekam baca tilawah lacak hijau kuning merah',
        ),
        _GuideFeatureItem(
          id: 'ai_tafsir_chat',
          icon: Icons.auto_awesome_rounded,
          color: Color(0xFF059669),
          badge: 'PRO',
          titleId: 'AI Pendamping Islami (Tafsir, Doa, Fiqih & Zakat)',
          titleEn: 'Islamic AI Companion (Tafsir, Duas, Fiqh & Zakat)',
          titleAr: 'المساعد الإسلامي الذكي (تفسير، أدعية، فقه وزكاة)',
          summaryId:
              'Asisten Islami anti-halusinasi dengan Multi-Turn Memory, 5 Mode Spesialis, Mood + Doa Hisnul Muslim, Kalkulator Zakat/Fidyah, Kultum 5 Menit, Voice-to-Chat & Audio 1-Tap.',
          summaryEn:
              'Zero-hallucination Islamic AI with Multi-Turn Memory, 5 Specialist Modes, Mood + Hisnul Muslim Duas, Offline Zakat/Fidyah Calculator, 5-Min Talk Builder, Voice-to-Chat & 1-Tap Audio.',
          summaryAr:
              'مساعد إسلامي ذكي موثق مع ذاكرة محادثة متعددة الأدوار، أدعية حصن المسلم، حاسبة الزكاة، وتفسير موثق.',
          stepsId: [
            'Ketuk ikon bintang hijau AI di samping kiri tombol Mikrofon (atau dari detail ayat).',
            'Pilih Mood Hati (Gelisah, Susah Tidur, Rezeki, Ujian, dll) atau 5 Mode Spesialis: Tafsir, Doa & Hati, Asbab & Kisah, Fiqih 4 Mazhab, atau Kultum 5m.',
            'Gunakan ikon Kalkulator untuk menghitung Zakat Maal/Penghasilan/Fitrah/Fidyah offline, atau tekan tombol Mikrofon untuk bertanya dengan suara.',
            'Ketuk Putar Audio, Buka Mushaf, Hafalkan (Hafiz Studio), Latih Irama, Pasang Sholat, Simpan/Bagikan, atau TV Cast langsung dari kartu jawaban.',
          ],
          stepsEn: [
            'Tap the green AI sparkles icon to the left of the Mic button (or from Ayah detail).',
            'Pick a Mood chip (Anxious, Sleepless, Sustenance, Exams, etc.) or 5 Specialist Modes: Tafsir, Dua & Mood, Context & Stories, 4-Madhhab Fiqh, or 5-Min Talk.',
            'Use the Calculator icon for offline Zakat/Fidyah, or tap the Mic button for Voice-to-Chat dictation.',
            'Tap Play Audio, Open Mushaf, Memorize (Hafiz Studio), Maqam Practice, Prayer R1, Save/Share, or TV Cast right from any card.',
          ],
          keywords:
              'tafsir ai chat chatbot hadits bukhari muslim ibnu katsir kemenag tadabbur doa hisnul muslim mood zakat fidyah fiqih mazhab kultum asbabun nuzul',
        ),
        _GuideFeatureItem(
          id: 'murottal_audio',
          icon: Icons.headphones_rounded,
          color: Color(0xFF2563EB),
          titleId: 'Audio Murottal, Terjemahan & Unduh Offline',
          titleEn: 'Murottal Audio, Translation & Offline Download',
          titleAr: 'التلاوة الصوتية والترجمة والتحميل بدون إنترنت',
          summaryId:
              'Dengarkan murottal per ayat atau per kata (Qari Al-Husary, Alafasy, Al-Minshawi, dll) dengan opsi suara terjemahan.',
          summaryEn:
              'Listen verse-by-verse or word-by-word (Al-Husary, Alafasy, Al-Minshawi, etc.) with optional spoken translation.',
          summaryAr:
              'استمع للتلاوة آية بآية أو كلمة بكلمة مع إمكانية التحميل للعمل بدون إنترنت.',
          stepsId: [
            'Ketuk tombol Play di dock bawah atau ketuk nomor ayat untuk memutar murottal berkesinambungan.',
            'Ketuk satu kata di Mushaf untuk mendengarkan pelafalan khusus kata tersebut.',
            'Buka kontrol Murottal untuk mengganti Qari, kecepatan (0.75x–1.5x), mode Arab / Arti ID / Arab+Arti, atau loop rentang ayat.',
            'Gunakan menu "Unduh Audio Murottal" di Fitur Lainnya untuk menyimpan audio offline.',
          ],
          stepsEn: [
            'Tap Play on the bottom dock or tap any verse number for continuous recitation audio.',
            'Tap any individual word in the Mushaf to hear its exact pronunciation.',
            'Open Murottal Controls to switch Qari, adjust speed, loop verse ranges, or enable bilingual translation audio.',
            'Use "Download Murottal Audio" in More Features to cache verses offline.',
          ],
          keywords: 'audio murottal qari husary alafasy putar offline download terjemahan loop',
        ),
        _GuideFeatureItem(
          id: 'voice_search',
          icon: Icons.graphic_eq_rounded,
          color: Color(0xFF0EA5E9),
          titleId: 'Pencarian Ayat Suara & Perintah Suara Surah',
          titleEn: 'Voice Verse Search & Spoken Surah Jump',
          titleAr: 'البحث الصوتي عن الآية والانتقال بالصوت',
          summaryId:
              'Cari ayat dengan melafalkan potongannya, atau sebut nama surah/juz/halaman langsung di pemilih surah.',
          summaryEn:
              'Find any verse by reciting a snippet, or speak a Surah/Juz/Page name directly in the Surah picker.',
          summaryAr:
              'ابحث عن أي آية بتلاوة جزء منها أو نطق اسم السورة والصفحة.',
          stepsId: [
            'Ketuk ikon Cari Suara di dock bawah atau Beranda, lalu bacakan potongan ayat Arab yang diingat.',
            'AI akan menampilkan kandidat ayat terdekat; ketuk hasilnya untuk langsung membuka Mushaf.',
            'Saat membuka Daftar Surah, tekan ikon mikrofon kecil lalu ucapkan misalnya "Al-Kahfi ayat 10", "Ayat Kursi", atau "Halaman 562".',
          ],
          stepsEn: [
            'Tap Voice Search from the bottom dock or Home and recite any Arabic snippet you remember.',
            'Tap the matching verse candidate to jump right into the Mushaf.',
            'Inside the Surah Picker, tap the mic icon and say e.g. "Al-Kahf verse 10", "Ayat Kursi", or "Page 562".',
          ],
          keywords: 'cari suara voice search temukan ayat surah picker lompat halaman juz',
        ),
      ],
    ),
    _GuideFeatureCategory(
      titleId: 'Hafalan, Tajwid & Belajar',
      titleEn: 'Memorization, Tajweed & Learning',
      titleAr: 'الحفظ والتجويد والتعلم',
      icon: Icons.school_rounded,
      accent: Color(0xFF8B5CF6),
      items: [
        _GuideFeatureItem(
          id: 'hafiz_studio',
          icon: Icons.star_rounded,
          color: Color(0xFFEAB308),
          titleId: 'Hafiz Studio Pro (FSRS, Mutasyabihat, MHQ & Turki)',
          titleEn: 'Hafiz Studio Pro (FSRS, Mutasyabihat, MHQ & Turkish)',
          titleAr: 'استوديو الحافظ الاحترافي (متشابهات، مسابقة، FSRS)',
          summaryId:
              'Lengkap dengan FSRS + Heatmap Titik Rawan, Radar & Kuis Mutasyabihat, Fotografi Mushaf 15 Baris, Yadain Makna→Ayat, Chaining 3×3, Auto-Talqin 2 Kata, Metode Turki/Fami bi Syauqin, Simulasi MHQ, dan Muroja’ah Sholat.',
          summaryEn:
              'Complete Hifz suite: FSRS + Error Heatmap, Mutasyabihat Radar & Quiz, 15-Line Mushaf Photography, Yadain Meaning Recall, Madinah 3×3 Chaining, 2-Word Auto-Talqin, Turkish/Fami bi Syauqin tracks, MHQ Exam, and Prayer Muroja’ah.',
          summaryAr:
              'منظومة حفظ شاملة مع المتشابهات والتصوير البصري والتلقين الذكي والمراجعة في الصلاة.',
          stepsId: [
            'Di Mushaf, aktifkan Mode Blur AI untuk Setor Tasmi’ live dilengkapi Auto-Talqin "Bisik 2 Kata" otomatis jika diam sejenak.',
            'Di Tab Program, pilih jalur standar, Metode Turki (Utsmani), atau Muroja’ah Fami bi Syauqin 7 Hari.',
            'Di Tab SRS, pantau skor FSRS & pasang jadwal muroja’ah jatuh tempo langsung ke Rakaat 1 & 2 Sholat.',
            'Di Tab Latihan, akses 7 metode: Tikrar & Chaining Madinah 3×3 + Tangga Hadr, Isi Kata, Sambung Ayat, Radar Mutasyabihat, Fotografi Mushaf 15 Baris, Yadain (Makna→Ayat), dan Klinik Heatmap Titik Rawan.',
            'Di Tab Ujian, pilih Sambung Ayat Acak atau Simulasi Tasmi’ Sekali Duduk dengan potongan skor juri MHQ (100 poin).',
          ],
          stepsEn: [
            'In Mushaf Blur Mode, recite live with AI accuracy tracking and 2-Word Auto-Talqin whispers when paused.',
            'In Program tab, choose standard tracks, Turkish Utsmani method, or 7-day Fami bi Syauqin cycle.',
            'In SRS tab, monitor FSRS stability/retrievability and assign due units straight into Prayer Rakaat 1 & 2.',
            'In Practice tab, train with 7 drills: Madinah 3×3 Chaining + Hadr Speed Ladder, Cloze, Verse Link, Mutasyabihat Radar, 15-Line Mushaf Photography, Yadain Meaning Recall, and Weak-Spot Clinic.',
            'In Exam tab, run Random Continuation or Single-Sitting MHQ Judge Simulation.',
          ],
          keywords:
              'hafalan hifz hafiz studio tasmi murojaah khatam juz amma pengingat mutasyabihat fsrs heatmap turki fami bi syauqin yadain fotografi mushaf mhq talqin chaining hadr',
        ),
        _GuideFeatureItem(
          id: 'tajweed_academy',
          icon: Icons.auto_stories_rounded,
          color: Color(0xFF0284C7),
          titleId: 'Tajweed Academy, Makhraj Atlas & Arena Mad',
          titleEn: 'Tajweed Academy, Makhraj Atlas & Madd Arena',
          titleAr: 'أكاديمية التجويد وأطلس المخارج وحلبة المدود',
          summaryId:
              'Pelajari hukum tajwid, peta makhraj 28 huruf Hijaiyah, flashcard drill, ujian bab & latihan panjang mad harakat.',
          summaryEn:
              'Master Tajweed rules, 28-letter Makhraj articulation atlas, flashcard drills, chapter exams & live Madd duration arena.',
          summaryAr:
              'تعلّم أحكام التجويد ومخارج الحروف مع بطاقات تدريبية واختبارات وقياس زمن المد.',
          stepsId: [
            'Buka menu "Tajwid & Tafsir" di Beranda atau tab Belajar untuk memilih Tajweed Academy.',
            'Jelajahi Makhraj Atlas untuk melihat titik keluar huruf dan audio contohnya.',
            'Gunakan Arena Mad Harakat untuk melatih kestabilan panjang bacaan 2, 4, hingga 6 harakat secara visual.',
          ],
          stepsEn: [
            'Open "Tajweed & Tafsir" on Home or the Learn tab to launch Tajweed Academy.',
            'Explore the Makhraj Atlas to view articulation points with audio examples.',
            'Practice in Madd Harakat Arena to visualize and calibrate 2, 4, and 6-beat elongations.',
          ],
          keywords: 'tajwid tajweed academy makhraj atlas mad harakat arena flashcard ujian',
        ),
        _GuideFeatureItem(
          id: 'iqro_interactive',
          icon: Icons.menu_book_rounded,
          color: Color(0xFF22C55E),
          titleId: "Buku Iqro' Interaktif AI (Jilid 1–6)",
          titleEn: "Interactive AI Iqro' Book (Vol. 1–6)",
          titleAr: 'كتاب اقرأ التفاعلي (الأجزاء ١-٦)',
          summaryId:
              'Belajar membaca huruf Hijaiyah dari nol (Jilid 1–6) dengan koreksi suara AI real-time & audio offline per kotak.',
          summaryEn:
              'Learn Hijaiyah reading from scratch (Volumes 1–6) with live AI voice checking & offline tap-to-hear audio.',
          summaryAr:
              'تعلّم قراءة الحروف الهجائية من البداية مع التصحيح الصوتي الفوري.',
          stepsId: [
            'Ketuk kartu "Iqro" di Beranda (atau tombol IQRO di dock bawah).',
            'Pilih Jilid 1–6 dan halaman latihan.',
            'Ketuk kotak huruf untuk mendengar bunyi aslinya, atau tekan Mic agar AI menilai bacaan Anda (hijau = benar, merah = ulangi).',
          ],
          stepsEn: [
            'Tap the "Iqro" card on Home (or the IQRO button on the dock).',
            'Select Volume 1–6 and your lesson page.',
            'Tap any syllable box to hear offline pronunciation, or tap Mic for real-time AI feedback.',
          ],
          keywords: 'iqro hijaiyah pemula jilid belajar huruf anak',
        ),
        _GuideFeatureItem(
          id: 'pitchlab_maqam',
          icon: Icons.graphic_eq_rounded,
          color: Color(0xFFEC4899),
          titleId: 'Practice Studio (PitchLab Pro), 8 Maqam & SVRC',
          titleEn: 'Practice Studio (PitchLab Pro), 8 Maqamat & SVRC',
          titleAr: 'استوديو المقامات وضبط النغمات',
          summaryId:
              'Latihan irama tilawah 8 Maqam (Bayati, Hijaz, Rast, Nahawand, dll) dengan grafik pitch DAW, tuner ¼ nada & Loop A–B.',
          summaryEn:
              'Train 8 Quranic Maqamat melodies with live DAW pitch curve, quarter-tone tuner, A–B loops & Talqin reference clips.',
          summaryAr:
              'تدرب على المقامات الثمانية مع مقياس النغمة المباشر وتكرار المقاطع.',
          stepsId: [
            'Buka "Practice Studio" dari baris Fitur Lainnya di Beranda atau tab Belajar.',
            'Pilih Maqam (Bayati, Shoba, Hijaz, Nahawand, Rast, Sikah, Jiharkah, Ajam) dan dengarkan contoh Qari.',
            'Aktifkan mikrofon untuk melatih bidikan nada (±cents), atur metronome/loop A–B, atau rekam panduan suara Ustadz (Talqin).',
          ],
          stepsEn: [
            'Open "Practice Studio" from More Features on Home or the Learn tab.',
            'Choose any of the 8 Maqamat and play Qari reference clips with A–B looping.',
            'Turn on the mic to track pitch accuracy (±cents) or record a teacher reference (Talqin).',
          ],
          keywords: 'practice studio pitchlab maqam nada tuner bayati hijaz rast nahawand irama lagu svrc',
        ),
        _GuideFeatureItem(
          id: 'kitabah_canvas',
          icon: Icons.draw_rounded,
          color: Color(0xFF6366F1),
          titleId: 'Kitabah Canvas (Latihan Menulis Ayat / Khat)',
          titleEn: 'Kitabah Canvas (Arabic Writing Practice)',
          titleAr: 'لوحة الكتابة والتدريب على الخط',
          summaryId:
              'Latihan menulis huruf & ayat Al-Qur’an langsung di layar dengan panduan garis tipis untuk memperkuat hafalan.',
          summaryEn:
              'Practice handwriting Arabic verses directly on screen over tracing guides to reinforce memorization.',
          summaryAr:
              'تدرب على كتابة الآيات القرآنية مباشرة على الشاشة لتثبيت الحفظ.',
          stepsId: [
            'Buka Kitabah dari toolbar Mushaf (ikon pena/Kitab) atau menu Belajar.',
            'Ikuti garis panduan huruf Arab menggunakan jari atau stylus, lalu bersihkan/ulangi kapan saja.',
          ],
          stepsEn: [
            'Open Kitabah from the Mushaf toolbar or the Learn tab.',
            'Trace the faint Arabic verse guides with finger or stylus, and undo/clear anytime.',
          ],
          keywords: 'kitabah tulis menulis kaligrafi khat kanvas stylus pena',
        ),
      ],
    ),
    _GuideFeatureCategory(
      titleId: 'Sholat & Ibadah Harian',
      titleEn: 'Prayer & Daily Worship',
      titleAr: 'الصلاة والعبادة اليومية',
      icon: Icons.mosque_rounded,
      accent: Color(0xFF16A34A),
      items: [
        _GuideFeatureItem(
          id: 'prayer_imam_mode',
          icon: Icons.mosque_rounded,
          color: Color(0xFF16A34A),
          titleId: 'Sholat Mode & Imam Mode (Alur Rakaat)',
          titleEn: 'Prayer Mode & Imam Rakaat Flow',
          titleAr: 'وضع الصلاة ووضع الإمام',
          summaryId:
              'Susun bacaan rakaat 1–4 (Al-Fatihah + surah pilihan) dengan tampilan teks besar, nyaman di mata & auto-follow AI.',
          summaryEn:
              'Configure Rakaat 1–4 recitations (Al-Fatihah + chosen Surahs) with large glare-free display & AI auto-follow.',
          summaryAr:
              'جهّز سور الركعات مع عرض مريح للعين وتتبع تلقائي أثناء الصلاة.',
          stepsId: [
            'Ketuk tombol "Sholat Mode" di pojok kanan atas Beranda atau ikon "Imam" pada grid Al-Qur’an.',
            'Pilih sholat / jumlah rakaat dan surat bacaan untuk tiap rakaat.',
            'Layar otomatis terjaga tetap menyala dan dapat meredup lembut saat ruku’/sujud (Mode Khusyuk).',
          ],
          stepsEn: [
            'Tap "Sholat Mode" at the top-right of Home or the "Imam" tile in the Al-Quran grid.',
            'Select prayer/rakaat count and assign Surahs for each rakaat.',
            'The screen stays awake with comfortable contrast and optional Khusyuk dimming.',
          ],
          keywords: 'sholat salat imam rakaat tarawih qiyamul lail mode khusyuk',
        ),
        _GuideFeatureItem(
          id: 'sajadah_smart_tutor',
          icon: Icons.explore_rounded,
          color: Color(0xFF0EA5E9),
          titleId: 'Sajadah Smart (Kiblat + AI) & Panduan Sholat 5 Waktu',
          titleEn: 'Smart Sajadah (Qibla + AI) & 5-Prayer Tutor',
          titleAr: 'السجادة الذكية والقبلة وتعليم الصلاة',
          summaryId:
              'Kompas arah Kiblat presisi + asisten sholat berbasis sensor serta panduan gerakan & bacaan otonom dari Niat hingga Salam.',
          summaryEn:
              'Precision Qibla compass + sensor-assisted prayer view, plus autonomous step-by-step tutor from Niyyah to Salam.',
          summaryAr:
              'بوصلة قبلة دقيقة مع مرشد تفاعلي لحركات وأذكار الصلوات الخمس.',
          stepsId: [
            'Buka kartu "Sajadah Smart" di Beranda untuk cek arah Kiblat (kalibrasi dengan menggerakkan HP membentuk angka 8).',
            'Buka kartu "Panduan Sholat" untuk belajar gerakan & lafal sholat Subuh, Dzuhur, Ashar, Maghrib, dan Isya lengkap dengan audio panduan.',
          ],
          stepsEn: [
            'Open "Sajadah Smart" on Home to align with Qibla (calibrate with a figure-8 motion if needed).',
            'Open "Prayer Guide" for an animated audio-guided walkthrough of all 5 daily prayers.',
          ],
          keywords: 'sajadah smart kiblat qibla kompas panduan sholat tutor gerakan niat salam',
        ),
        _GuideFeatureItem(
          id: 'voice_ayat_guide',
          icon: Icons.headset_mic_rounded,
          color: Color(0xFF14B8A6),
          titleId: 'Voice Ayat Guide (Panduan Suara Hands-Free)',
          titleEn: 'Voice Ayat Guide (Hands-Free)',
          titleAr: 'مرشد الآيات الصوتي',
          summaryId:
              'Latihan & muraja’ah ayat berbasis panduan suara tanpa harus terus menatap layar HP.',
          summaryEn:
              'Hands-free voice-guided verse recitation & memorization companion.',
          summaryAr:
              'مراجعة وتدريب صوتي على الآيات دون الحاجة للنظر المستمر للشاشة.',
          stepsId: [
            'Ketuk ikon "Voice Guide" pada grid Al-Qur’an di Beranda.',
            'Pilih surah/ayat target lalu ikuti panduan audio dan evaluasi suara otomatis.',
          ],
          stepsEn: [
            'Tap "Voice Guide" inside the Al-Quran grid on Home.',
            'Pick your target Surah/Ayah and follow the interactive audio prompts.',
          ],
          keywords: 'voice guide panduan suara hands free headset',
        ),
      ],
    ),
    _GuideFeatureCategory(
      titleId: 'Kebersamaan, TV & Konten Kreatif',
      titleEn: 'Community, TV & Creative Studio',
      titleAr: 'المجالس والتلفاز وصناعة المحتوى',
      icon: Icons.tv_rounded,
      accent: Color(0xFF2563EB),
      items: [
        _GuideFeatureItem(
          id: 'majlis_quran',
          icon: Icons.groups_rounded,
          color: Color(0xFF2563EB),
          titleId: 'Majelis Quran (Ngaji Bareng Link & Browser)',
          titleEn: 'Quran Majlis (Live Group Link & Web)',
          titleAr: 'مجلس القرآن (التلاوة الجماعية)',
          summaryId:
              'Halaqah tilawah bareng ustadz/teman dengan suara live & mushaf tersinkron. Teman bisa gabung langsung dari browser tanpa install!',
          summaryEn:
              'Live recitation circle with open audio & synced Mushaf. Friends can join right from Chrome/Safari without installing the app.',
          summaryAr:
              'حلقة تلاوة جماعية بصوت مباشر ومزامنة فورية للمصحف عبر التطبيق أو المتصفح.',
          stepsId: [
            'Ketuk ikon grup Majlis di samping kanan tombol Mic (atau "Ngaji Bersama" di Beranda).',
            'Pilih "Buka Majlis" untuk membuat kode 5 digit & link undangan (https://mi-qro.vercel.app/?m=kode), atau "Gabung" untuk masuk ruang teman.',
            'Semua peserta bisa saling menyimak, bergantian membaca (klaim giliran), dan chatting di ruang Majlis.',
          ],
          stepsEn: [
            'Tap the Majlis group icon to the right of the Mic button (or "Live Majlis" on Home).',
            'Choose "Create Majlis" to share a 5-digit code/link, or "Join" to enter a circle.',
            'Participants hear each other live, take turns reciting, and follow the same synced Mushaf page.',
          ],
          keywords: 'majlis majelis ngaji bareng halaqah grup link zoom browser bersama',
        ),
        _GuideFeatureItem(
          id: 'tv_cast',
          icon: Icons.cast_rounded,
          color: Color(0xFF0D9488),
          badge: '0ms SYNC',
          titleId: 'TV Cast & Layar Masjid (Audio TV + Halaman Penuh)',
          titleEn: 'TV Cast & Mosque Display (TV Audio + Full Page)',
          titleAr: 'البث للتلفاز وشاشة المسجد',
          summaryId:
              'Tampilkan Mushaf 1 Ayat, Halaman Penuh, Mode Sholat, atau AI Tafsir ke Smart TV/Proyektor dengan suara murottal langsung di speaker TV!',
          summaryEn:
              'Mirror single verse, full Mushaf page, Prayer Mode, or AI Tafsir to any Smart TV/Projector with native TV speaker audio.',
          summaryAr:
              'اعرض المصحف أو صفحة كاملة أو التفسير على التلفاز مع صوت التلاوة المباشر.',
          stepsId: [
            'Buka browser di Smart TV / Laptop dan kunjungi mi-qro.vercel.app/cast hingga muncul kode QR.',
            'Di HP, ketuk ikon Cast di pojok kanan atas Beranda lalu Scan QR (atau masukkan kode layar).',
            'Pilih mode tampilan: Mushaf 1 Ayat, Halaman Penuh, Mode Sholat, atau Arena Mad. Saat bertanya di Chat AI Tafsir, jawabannya otomatis tampil besar di TV.',
            'Aktifkan "Suara Murottal di Speaker TV" dan tekan OK sekali di remote TV untuk membuka kunci suara 0ms sinkronisasi kata.',
          ],
          stepsEn: [
            'Open mi-qro.vercel.app/cast in your Smart TV / Laptop browser to show the pairing QR.',
            'On your phone, tap the Cast icon at top-right of Home and scan the QR code.',
            'Switch between Single Ayah, Full Mushaf Page, Prayer Mode, or Madd Arena; AI Tafsir replies mirror automatically.',
            'Keep "TV Murottal Audio" enabled and press OK once on the TV remote for 0ms local word-sync audio.',
          ],
          keywords: 'tv cast proyektor masjid smart tv layar besar speaker suara backlight halaman penuh',
        ),
        _GuideFeatureItem(
          id: 'video_studio_live',
          icon: Icons.movie_creation_rounded,
          color: Color(0xFFE11D48),
          titleId: 'Murottal Video Studio 9:16, Rekam Layar & Live RTMP',
          titleEn: '9:16 Murottal Video Studio, Screen Record & RTMP Live',
          titleAr: 'استوديو فيديو التلاوة وتسجيل الشاشة والبث المباشر',
          summaryId:
              'Buat video konten tilawah vertikal estetik (AI Backdrop) atau rekam layar & siaran langsung ke YouTube, TikTok & Facebook.',
          summaryEn:
              'Create aesthetic 9:16 Quran videos with AI backdrops, record your screen, or stream Live via RTMP.',
          summaryAr:
              'صمّم فيديوهات تلاوة عمودية أو سجّل الشاشة وابدأ البث المباشر.',
          stepsId: [
            'Ketuk "Video 9:16" di grid Al-Qur’an untuk membuat video ayat + terjemahan + latar estetik AI Backdrop dan ekspor MP4.',
            'Ketuk "Rekam / Live" di Fitur Lainnya untuk merekam layar sesi ngaji AI atau siaran langsung RTMP dengan encoder ringan aman AI.',
          ],
          stepsEn: [
            'Tap "Video 9:16" in the Al-Quran grid to render vertical verse videos with AI backdrops.',
            'Tap "Record / Live" in More Features to record your AI recitation or broadcast via RTMP.',
          ],
          keywords: 'video studio 9:16 tiktok youtube facebook rekam layar live rtmp backdrop share',
        ),
      ],
    ),
    _GuideFeatureCategory(
      titleId: 'Asisten Suara & Widget Pintar',
      titleEn: 'Voice Assistants & Smart Widgets',
      titleAr: 'المساعد الصوتي والودجت الذكي',
      icon: Icons.settings_voice_rounded,
      accent: Color(0xFFF59E0B),
      items: [
        _GuideFeatureItem(
          id: 'siri_google_voice',
          icon: Icons.record_voice_over_rounded,
          color: Color(0xFFF59E0B),
          badge: 'BARU',
          titleId: 'Integrasi Apple Siri & Google Assistant ("Hey Google")',
          titleEn: 'Apple Siri & Google Assistant Voice Control',
          titleAr: 'التكامل مع سيري ومساعد جوجل الصوتي',
          summaryId:
              'Buka surah, putar murottal, mulai ngaji, atau tanya tafsir cukup lewat perintah suara tanpa menyentuh HP.',
          summaryEn:
              'Open Surahs, play Murottal, start reciting, or ask Tafsir hands-free using Siri or Hey Google.',
          summaryAr:
              'افتح السور وشغّل التلاوة وابدأ القراءة بالأوامر الصوتية عبر سيري ومساعد جوجل.',
          stepsId: [
            'Android: Ucapkan "Hey Google, buka Al-Kahfi di Mi-Qro", "Hey Google, putar Al-Mulk di Mi-Qro", atau "Hey Google, cari tafsir sabar di Mi-Qro".',
            'iOS (iOS 16+): Ucapkan "Hey Siri, lanjutkan bacaan di Mi-Qro", "Mulai ngaji di Mi-Qro", "Putar murottal di Mi-Qro", atau "Tanya tafsir di Mi-Qro".',
            'Lihat daftar frasa lengkap dan shortcut layar utama di tab "Suara & TV".',
          ],
          stepsEn: [
            'Android: Say "Hey Google, open Al-Kahf in Mi-Qro", "Play Al-Mulk in Mi-Qro", or "Search sabr tafsir in Mi-Qro".',
            'iOS 16+: Say "Hey Siri, continue reading in Mi-Qro", "Start reciting in Mi-Qro", "Play murottal in Mi-Qro", or "Ask tafsir in Mi-Qro".',
            'See full sample phrases & shortcuts inside the "Voice & TV" tab.',
          ],
          keywords: 'siri google assistant voice hey google hey siri perintah suara shortcut pintasan',
        ),
        _GuideFeatureItem(
          id: 'smartwatch_wearable_remote',
          icon: Icons.watch_rounded,
          color: Color(0xFF0EA5E9),
          badge: 'BARU',
          titleId: 'Remote Smartwatch & Bluetooth (Aolon GT6 Pro, Apple Watch, TWS)',
          titleEn: 'Smartwatch & Bluetooth Remote (Aolon GT6 Pro, Apple Watch, TWS)',
          titleAr: 'التحكم عبر الساعة الذكية والبلوتوث',
          summaryId:
              'Kontrol Next/Previous Surat, Halaman Mushaf, atau Ayat serta Play/Pause langsung dari jam tangan pintar — sinkron serentak ke Player Murottal, Mushaf & TV Screen Cast!',
          summaryEn:
              'Control Next/Previous Surah, Mushaf Page, or Ayah plus Play/Pause from your smartwatch — synced live to Murottal Player, Mushaf & TV Screen Cast.',
          summaryAr:
              'تحكّم بالتنقل بين السور والصفحات والتشغيل من ساعتك الذكية مع مزامنة المصحف والتلفاز.',
          stepsId: [
            'Hubungkan smartwatch (mis. Aolon GT6 Pro, Huawei, Amazfit, Apple Watch) ke HP melalui Bluetooth.',
            'Buka Pengaturan → "Remote Smartwatch & Bluetooth" (atau lewat Beranda → Lihat Semua → Remote Smartwatch) lalu pilih mode tombol Next/Prev: Pindah Surat (1–114), Pindah Halaman Mushaf, atau Pindah Ayat.',
            'Aktifkan "Mode Siaga Remote Mushaf & TV" agar jam tetap bisa membalik surat/halaman Mushaf & layar TV Cast meskipun audio murottal tidak sedang diputar.',
            'Buka menu Kontrol Musik di jam tangan Anda lalu tekan Next / Previous / Play-Pause.',
          ],
          stepsEn: [
            'Pair your smartwatch (e.g. Aolon GT6 Pro, Huawei, Amazfit, Apple Watch) with your phone over Bluetooth.',
            'Open Settings → "Smartwatch & Bluetooth Remote" and choose Next/Prev behavior: Switch Surah (1–114), Turn Mushaf Page, or Switch Ayah.',
            'Enable "Standby Mushaf & TV Remote Mode" to flip Mushaf pages and TV Cast from your watch even without playing audio.',
            'Open Music Control on your watch and tap Next / Previous / Play-Pause.',
          ],
          keywords: 'smartwatch jam tangan wearable aolon gt6 pro bluetooth avrcp apple watch tws next previous surat mushaf tv cast remote',
        ),
        _GuideFeatureItem(
          id: 'home_widgets',
          icon: Icons.widgets_rounded,
          color: Color(0xFF64748B),
          titleId: 'Widget Layar Utama & Lock Screen (Standby)',
          titleEn: 'Home Screen & Lock Screen Standby Widgets',
          titleAr: 'أدوات الشاشة الرئيسية وشاشة القفل',
          summaryId:
              'Pasang 4 widget sholat & ayat harian (Kurva Matahari Sholat, Jadwal 5 Waktu, Ayat Harian, & Bar Standby) langsung di layar HP.',
          summaryEn:
              'Pin 4 widgets (Prayer Sun Arc, 5-Prayer Schedule, Daily Ayah & Standby Bar) right onto your Home/Lock screen.',
          summaryAr:
              'أضف ٤ ودجت لمواقيت الصلاة وآية اليوم مباشرة على شاشة هاتفك.',
          stepsId: [
            'Buka Pengaturan (Setting) → pilih "Widget Layar Utama & Standby" (atau tekan lama layar utama HP → Widget → Mi-Qro).',
            'Pilih gaya widget yang diinginkan; jadwal sholat & ayat harian otomatis diperbarui.',
          ],
          stepsEn: [
            'Open Settings → "Home & Standby Widgets" (or long-press your home screen → Widgets → Mi-Qro).',
            'Pin your preferred widget style; prayer countdowns and daily verses refresh automatically.',
          ],
          keywords: 'widget layar utama lock screen standby jadwal sholat kurva ayat harian',
        ),
      ],
    ),
  ];

  @override
  void initState() {
    super.initState();
    _selectedTab = widget.initialTab.clamp(0, 3);
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AppBottomSheet(
      maxHeightFactor: 0.90,
      headerBuilder: (context, c, isAr, isDark) {
        final isId = AppState.instance.isIndonesian;
        final title = isId
            ? 'Pusat Bantuan & Panduan'
            : (isAr ? 'مركز المساعدة والدليل الشامل' : 'Help & Complete Guide');
        final subtitle = isId
            ? 'Panduan lengkap seluruh fitur Mi-Qro, Siri/Google Voice, TV Cast & tips AI'
            : (isAr
                ? 'دليل شامل لجميع ميزات التطبيق ونصائح الذكاء الاصطناعي'
                : 'Complete guide to all Mi-Qro features, Siri/Google Voice, TV Cast & AI tips');

        return AppModalHeader(
          title: title,
          subtitle: subtitle,
          leading: Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: const Color(0xFF10B981)
                  .withValues(alpha: isDark ? 0.18 : 0.11),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: const Color(0xFF10B981)
                    .withValues(alpha: isDark ? 0.38 : 0.24),
              ),
            ),
            alignment: Alignment.center,
            child: const Icon(
              Icons.help_outline_rounded,
              color: Color(0xFF10B981),
              size: 21,
            ),
          ),
        );
      },
      builder: (context, c, isAr, isDark) {
        final isId = AppState.instance.isIndonesian;

        final tabLabels = isId
            ? const ['Semua Fitur', 'Anti-Stuck', 'Saat Salah', 'Suara & TV']
            : (isAr
                ? const ['كل الميزات', 'منع التوقف', 'عند الخطأ', 'الصوت والتلفاز']
                : const ['All Features', 'Anti-Stuck', 'Mistakes', 'Voice & TV']);

        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: AppSegmentedPillSelector(
                labels: tabLabels,
                selected: _selectedTab,
                c: c,
                height: 38,
                onSelected: (idx) => setState(() => _selectedTab = idx),
              ),
            ),
            if (_selectedTab == 0)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: TextField(
                  controller: _searchCtrl,
                  onChanged: (v) => setState(() => _searchQuery = v.trim()),
                  style: TextStyle(color: c.text, fontSize: 13),
                  decoration: InputDecoration(
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    prefixIcon: Icon(
                      Icons.search_rounded,
                      size: 18,
                      color: c.textSecondary,
                    ),
                    suffixIcon: _searchQuery.isNotEmpty
                        ? IconButton(
                            icon: Icon(
                              Icons.close_rounded,
                              size: 16,
                              color: c.textSecondary,
                            ),
                            onPressed: () {
                              _searchCtrl.clear();
                              setState(() => _searchQuery = '');
                            },
                          )
                        : null,
                    hintText: isId
                        ? 'Cari panduan fitur (mis. TV Cast, Siri, Tafsir, Tajwid, Maqam...)'
                        : (isAr
                            ? 'ابحث عن ميزة (تفسير، تجويد، سيري، تلفاز...)'
                            : 'Search features (e.g. TV Cast, Siri, Tafsir, Tajweed...)'),
                    hintStyle: TextStyle(
                      color: c.textSecondary.withValues(alpha: 0.7),
                      fontSize: 12.2,
                    ),
                    filled: true,
                    fillColor: c.surfaceHigh.withValues(alpha: isDark ? 0.45 : 0.72),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(
                        color: c.border.withValues(alpha: isDark ? 0.25 : 0.35),
                      ),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(
                        color: c.border.withValues(alpha: isDark ? 0.22 : 0.32),
                      ),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: const BorderSide(
                        color: Color(0xFF10B981),
                        width: 1.3,
                      ),
                    ),
                  ),
                ),
              ),
            Flexible(
              child: SingleChildScrollView(
                physics: const BouncingScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 2, 16, 16),
                child: switch (_selectedTab) {
                  0 => _buildAllFeaturesTab(c, isId, isAr, isDark),
                  1 => _buildAntiStuckTab(c, isId, isAr, isDark),
                  2 => _buildMistakesTab(c, isId, isAr, isDark),
                  _ => _buildVoiceAndTvTab(c, isId, isAr, isDark),
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () => Navigator.of(context).pop(),
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF10B981),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius:
                          BorderRadius.circular(DialogTokens.buttonRadius),
                    ),
                  ),
                  child: Text(
                    isId ? 'Mengerti' : (isAr ? 'حسناً، فهمت' : 'Got it'),
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildSectionCard({
    required ThemeColors c,
    required bool isDark,
    required List<Widget> children,
  }) {
    final divider = Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Divider(
        height: 1,
        thickness: 0.7,
        color: c.border.withValues(alpha: isDark ? 0.16 : 0.22),
      ),
    );

    final spaced = <Widget>[];
    for (int i = 0; i < children.length; i++) {
      spaced.add(children[i]);
      if (i < children.length - 1) spaced.add(divider);
    }

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: c.surfaceHigh.withValues(alpha: isDark ? 0.35 : 0.55),
        borderRadius: BorderRadius.circular(DialogTokens.cardRadius),
        border: Border.fromBorderSide(DialogTokens.borderSide(c, isDark)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: spaced,
      ),
    );
  }

  Widget _buildAllFeaturesTab(
    ThemeColors c,
    bool isId,
    bool isAr,
    bool isDark,
  ) {
    final q = _searchQuery.toLowerCase();
    final List<Widget> sections = [];

    if (q.isEmpty) {
      sections.add(
        AppDialogInfoBanner(
          icon: Icons.tips_and_updates_rounded,
          accentColor: const Color(0xFF10B981),
          textAlign: TextAlign.start,
          text: isId
              ? 'Ketuk fitur mana saja untuk membuka langkah penggunaan lengkapnya. Gunakan kotak pencarian di atas untuk langsung menemukan fitur tertentu.'
              : (isAr
                  ? 'اضغط على أي ميزة لعرض خطوات الاستخدام الكاملة، أو استخدم البحث بالأعلى.'
                  : 'Tap any feature below to expand step-by-step instructions, or use the search bar above.'),
        ),
      );
      sections.add(const SizedBox(height: 10));
    }

    int matchCount = 0;
    for (final cat in _categories) {
      final matchedItems = cat.items.where((item) {
        if (q.isEmpty) return true;
        final haystack =
            '${item.titleId} ${item.titleEn} ${item.titleAr} ${item.summaryId} ${item.summaryEn} ${item.keywords}'
                .toLowerCase();
        return haystack.contains(q);
      }).toList();

      if (matchedItems.isEmpty) continue;
      matchCount += matchedItems.length;

      sections.add(
        Padding(
          padding: const EdgeInsets.only(top: 4, bottom: 7),
          child: Row(
            children: [
              Icon(cat.icon, size: 15.5, color: cat.accent),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  isId ? cat.titleId : (isAr ? cat.titleAr : cat.titleEn),
                  style: TextStyle(
                    color: c.text,
                    fontSize: 12.6,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.1,
                  ),
                ),
              ),
              Text(
                '${matchedItems.length}',
                style: TextStyle(
                  color: cat.accent,
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ),
      );

      sections.add(
        _buildSectionCard(
          c: c,
          isDark: isDark,
          children: [
            for (final item in matchedItems)
              _buildExpandableFeatureRow(
                item: item,
                c: c,
                isId: isId,
                isAr: isAr,
                isDark: isDark,
                forceExpand: q.isNotEmpty,
              ),
          ],
        ),
      );
      sections.add(const SizedBox(height: 10));
    }

    if (matchCount == 0) {
      sections.add(
        Container(
          padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 16),
          alignment: Alignment.center,
          child: Column(
            children: [
              Icon(
                Icons.search_off_rounded,
                size: 36,
                color: c.textSecondary.withValues(alpha: 0.55),
              ),
              const SizedBox(height: 8),
              Text(
                isId
                    ? 'Panduan untuk "$_searchQuery" tidak ditemukan.'
                    : 'No guide found for "$_searchQuery".',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: c.textSecondary,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: sections,
    );
  }

  Widget _buildExpandableFeatureRow({
    required _GuideFeatureItem item,
    required ThemeColors c,
    required bool isId,
    required bool isAr,
    required bool isDark,
    required bool forceExpand,
  }) {
    final bool expanded = forceExpand || _expandedIds.contains(item.id);
    final title = isId ? item.titleId : (isAr ? item.titleAr : item.titleEn);
    final summary =
        isId ? item.summaryId : (isAr ? item.summaryAr : item.summaryEn);
    final steps = isId ? item.stepsId : item.stepsEn;

    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: () {
        setState(() {
          if (_expandedIds.contains(item.id)) {
            _expandedIds.remove(item.id);
          } else {
            _expandedIds.add(item.id);
          }
        });
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    color: item.color.withValues(alpha: 0.13),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  alignment: Alignment.center,
                  child: Icon(item.icon, size: 16.5, color: item.color),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              title,
                              style: TextStyle(
                                color: c.text,
                                fontSize: 12.6,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          if (item.badge != null) ...[
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 5.5,
                                vertical: 1.8,
                              ),
                              decoration: BoxDecoration(
                                color: item.color.withValues(alpha: 0.15),
                                borderRadius: BorderRadius.circular(5),
                                border: Border.all(
                                  color: item.color.withValues(alpha: 0.4),
                                  width: 0.7,
                                ),
                              ),
                              child: Text(
                                item.badge!,
                                style: TextStyle(
                                  color: item.color,
                                  fontSize: 9,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                            ),
                          ],
                          const SizedBox(width: 4),
                          Icon(
                            expanded
                                ? Icons.keyboard_arrow_up_rounded
                                : Icons.keyboard_arrow_down_rounded,
                            size: 18,
                            color: c.textSecondary,
                          ),
                        ],
                      ),
                      const SizedBox(height: 2.5),
                      Text(
                        summary,
                        style: TextStyle(
                          color: c.textSecondary,
                          fontSize: 11.5,
                          height: 1.36,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (expanded) ...[
              const SizedBox(height: 8),
              Container(
                width: double.infinity,
                margin: const EdgeInsets.only(left: 40),
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: item.color.withValues(alpha: isDark ? 0.10 : 0.06),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: item.color.withValues(alpha: isDark ? 0.28 : 0.18),
                    width: 0.8,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isId ? 'Cara Menggunakan:' : 'How to Use:',
                      style: TextStyle(
                        color: isDark ? c.text : item.color,
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 4),
                    for (int i = 0; i < steps.length; i++) ...[
                      if (i > 0) const SizedBox(height: 4),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${i + 1}. ',
                            style: TextStyle(
                              color: item.color,
                              fontSize: 11.2,
                              fontWeight: FontWeight.w800,
                              height: 1.35,
                            ),
                          ),
                          Expanded(
                            child: Text(
                              steps[i],
                              style: TextStyle(
                                color: c.textSecondary,
                                fontSize: 11.2,
                                height: 1.35,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                    if (item.id == 'ai_tracking') ...[
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 5,
                        runSpacing: 4,
                        children: [
                          _buildChip(
                            c.green,
                            isId ? 'Hijau: Benar' : 'Green: Correct',
                            c,
                            isDark,
                          ),
                          _buildChip(
                            c.warning,
                            isId ? 'Kuning: Tajwid' : 'Yellow: Tajweed',
                            c,
                            isDark,
                          ),
                          _buildChip(
                            c.red,
                            isId ? 'Merah: Salah/Lewat' : 'Red: Mistake',
                            c,
                            isDark,
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildVoiceAndTvTab(
    ThemeColors c,
    bool isId,
    bool isAr,
    bool isDark,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppDialogInfoBanner(
          icon: Icons.settings_voice_rounded,
          accentColor: const Color(0xFF0EA5E9),
          textAlign: TextAlign.start,
          text: isId
              ? 'Mi-Qro terintegrasi dengan Apple Siri (iOS 16+), Google Assistant ("Hey Google"), serta Smart TV / Proyektor Masjid.'
              : (isAr
                  ? 'يدعم التطبيق أوامر سيري ومساعد جوجل والبث الفوري للتلفاز.'
                  : 'Mi-Qro integrates with Apple Siri (iOS 16+), Google Assistant ("Hey Google"), and Smart TV / Mosque displays.'),
        ),
        const SizedBox(height: 10),
        _buildSectionCard(
          c: c,
          isDark: isDark,
          children: [
            _buildRow(
              icon: Icons.android_rounded,
              iconColor: const Color(0xFF10B981),
              title: isId
                  ? 'Perintah Suara Google Assistant (Android)'
                  : 'Google Assistant Voice Commands (Android)',
              text: isId
                  ? '• "Hey Google, buka Al-Kahfi ayat 10 di Mi-Qro"\n'
                      '• "Hey Google, putar Al-Mulk di Mi-Qro"\n'
                      '• "Hey Google, cari tafsir tentang sabar di Mi-Qro"\n'
                      '• "Hey Google, mulai ngaji di Mi-Qro"\n'
                      '• Tekan lama ikon aplikasi Mi-Qro di layar utama untuk pintasan cepat (Lanjut Baca, Mulai Ngaji, Murottal, Tanya Tafsir).'
                  : '• "Hey Google, open Al-Kahf verse 10 in Mi-Qro"\n'
                      '• "Hey Google, play Al-Mulk in Mi-Qro"\n'
                      '• "Hey Google, search sabr tafsir in Mi-Qro"\n'
                      '• "Hey Google, start reciting in Mi-Qro"\n'
                      '• Long-press the Mi-Qro app icon for instant Dynamic & Static Shortcuts.',
              c: c,
            ),
            _buildRow(
              icon: Icons.phone_iphone_rounded,
              iconColor: const Color(0xFF6366F1),
              title: isId
                  ? 'Perintah Suara Apple Siri (iOS 16+)'
                  : 'Apple Siri App Shortcuts (iOS 16+)',
              text: isId
                  ? '• "Hey Siri, lanjutkan bacaan di Mi-Qro"\n'
                      '• "Hey Siri, mulai ngaji di Mi-Qro"\n'
                      '• "Hey Siri, putar murottal di Mi-Qro"\n'
                      '• "Hey Siri, buka surah di Mi-Qro"\n'
                      '• "Hey Siri, tanya tafsir di Mi-Qro"\n'
                      '• Juga otomatis tersedia di aplikasi Apple Shortcuts & pencarian Spotlight.'
                  : '• "Hey Siri, continue reading in Mi-Qro"\n'
                      '• "Hey Siri, start reciting in Mi-Qro"\n'
                      '• "Hey Siri, play murottal in Mi-Qro"\n'
                      '• "Hey Siri, open surah in Mi-Qro"\n'
                      '• "Hey Siri, ask tafsir in Mi-Qro"\n'
                      '• Automatically available in Apple Shortcuts & Spotlight Search.',
              c: c,
            ),
            _buildRow(
              icon: Icons.cast_connected_rounded,
              iconColor: const Color(0xFF0D9488),
              title: isId
                  ? 'Panduan Cepat TV Cast & Suara Speaker TV'
                  : 'Quick TV Cast & TV Speaker Audio Guide',
              text: isId
                  ? '1. Di Smart TV / Laptop, buka browser ke alamat mi-qro.vercel.app/cast.\n'
                      '2. Di HP, ketuk ikon Cast (pojok kanan atas Beranda) → Scan QR.\n'
                      '3. Tekan tombol OK sekali di remote TV pada banner kuning agar speaker TV aktif & sinkron 0ms dengan backlight ayat.\n'
                      '4. Pilih mode Mushaf 1 Ayat, Halaman Penuh, Mode Sholat, atau Arena Mad. Pertanyaan AI Tafsir otomatis ikut tampil besar di TV.'
                  : '1. On Smart TV / Laptop browser, open mi-qro.vercel.app/cast.\n'
                      '2. On phone, tap the top-right Cast icon → Scan QR.\n'
                      '3. Press OK once on the TV remote when prompted to unlock TV speaker audio with 0ms local word sync.\n'
                      '4. Switch between Single Ayah, Full Mushaf Page, Prayer Mode, or Madd Arena; AI Tafsir answers mirror automatically.',
              c: c,
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildAntiStuckTab(
    ThemeColors c,
    bool isId,
    bool isAr,
    bool isDark,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppDialogInfoBanner(
          icon: Icons.auto_fix_high_rounded,
          accentColor: const Color(0xFF10B981),
          textAlign: TextAlign.start,
          text: isId
              ? 'AI Mi-Qro membaca bunyi huruf secara berurutan. Ikuti tips berikut agar pelacakan tetap cepat, akurat, dan tidak stuck:'
              : (isAr
                  ? 'يتتبع الذكاء الاصطناعي الحروف بالتسلسل. اتبع هذه النصائح لضمان سلاسة التتبع:'
                  : 'The AI matches phonemes sequentially. Follow these tips to keep tracking smooth and prevent stalls:'),
        ),
        const SizedBox(height: 10),
        _buildSectionCard(
          c: c,
          isDark: isDark,
          children: [
            _buildRow(
              icon: Icons.record_voice_over_rounded,
              iconColor: const Color(0xFF10B981),
              title: isId
                  ? '1. Suara Jelas & Jarak Mic 15–30 cm'
                  : (isAr ? '١. صوت واضح ومسافة مناسبة' : '1. Clear Voice & 15–30 cm Mic Distance'),
              text: isId
                  ? 'Jangan berbisik dan hindari tempat berisik (angin/TV). Suara yang terlalu pelan atau bising membuat huruf mirip sulit dibedakan.'
                  : (isAr
                      ? 'اقرأ بصوت واضح وتجنب الضوضاء الشديدة حتى لا تختلط مخارج الحروف.'
                      : 'Avoid whispering or noisy backgrounds; clear audio prevents phoneme confusion.'),
              c: c,
            ),
            _buildRow(
              icon: Icons.speed_rounded,
              iconColor: const Color(0xFF0EA5E9),
              title: isId
                  ? '2. Tempo Stabil & Ucapkan Akhir Kata'
                  : (isAr ? '٢. وتيرة مستقرة وإتمام أواخر الكلمات' : '2. Steady Pace & Pronounce Word Endings'),
              text: isId
                  ? 'Hindari membaca terlalu cepat atau menelan huruf/harakat akhir kata. Pastikan huruf terakhir sebelum berpindah kata terdengar jelas.'
                  : (isAr
                      ? 'تجنب الإسراع المفرط أو بلع الحرف الأخير من الكلمة قبل الانتقال للتالية.'
                      : 'Avoid rushing or swallowing trailing letters so the AI commits each word cleanly.'),
              c: c,
            ),
            _buildRow(
              icon: Icons.tune_rounded,
              iconColor: const Color(0xFFF59E0B),
              title: isId
                  ? '3. Pahami Mode Tajwid vs Standar'
                  : (isAr ? '٣. الفرق بين وضع التجويد والوضع العادي' : '3. Tajweed vs Standard Mode'),
              text: isId
                  ? '• Tajwid OFF (Standar): Paling toleran dan punya Auto Re-Anchor jika bacaan melompat.\n• Tajwid ON: Menilai mad (2–6 harakat) lebih ketat; baca dengan tempo terukur dan jangan memotong panjang mad.'
                  : (isAr
                      ? '• إيقاف التجويد: أكثر مرونة ويدعم إعادة التموضع التلقائي.\n• تفعيل التجويد: يراقب المدود والمخارج بدقة، فالتزم بزمن المد.'
                      : '• Tajweed OFF: Most forgiving, with automatic re-anchoring.\n• Tajweed ON: Checks Madd timing strictly—keep vowel lengths steady.'),
              c: c,
            ),
            _buildRow(
              icon: Icons.fast_forward_rounded,
              iconColor: const Color(0xFF8B5CF6),
              title: isId
                  ? '4. Cara Cepat Jika Kursor AI Stuck'
                  : (isAr ? '٤. ماذا تفعل إذا توقف المؤشر؟' : '4. Quick Recovery If AI Stalls'),
              text: isId
                  ? '• Ulangi kata yang macet dengan harakat jelas, ATAU terus baca 2–4 kata berikutnya (di mode standar, Auto Re-Anchor otomatis menyusul).\n• Cara tercepat: ketuk langsung ayat di layar untuk memindahkan titik awal AI ke ayat yang sedang Anda baca.'
                  : (isAr
                      ? '• أعد نطق الكلمة بوضوح، أو استمر بقراءة كلمتين إلى ٤ كلمات، أو اضغط مباشرة على الآية لإعادة توجيه التتبع.'
                      : '• Repeat the stalled word clearly, keep reading 2–4 words ahead (auto re-anchor), or tap the verse directly to re-target.'),
              c: c,
            ),
            _buildRow(
              icon: Icons.manage_search_rounded,
              iconColor: const Color(0xFF2563EB),
              title: isId
                  ? '5. Pindah Surat / Ayat Jauh Lewat Menu'
                  : (isAr ? '٥. الانتقال لسورة أو آية بعيدة' : '5. Switching Surah or Distant Verses'),
              text: isId
                  ? 'Jika ingin loncat ke surat/halaman lain, gunakan Daftar Surat atau Voice Search terlebih dulu—jangan langsung membaca surat lain saat AI masih aktif di surat lama.'
                  : (isAr
                      ? 'استخدم قائمة السور أو البحث الصوتي قبل قراءة سورة جديدة بدلاً من القفز المباشر.'
                      : 'Use the Surah list or Voice Search before reciting a different Surah instead of jumping abruptly.'),
              c: c,
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildMistakesTab(
    ThemeColors c,
    bool isId,
    bool isAr,
    bool isDark,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppDialogInfoBanner(
          icon: Icons.hearing_rounded,
          accentColor: const Color(0xFFF43F5E),
          textAlign: TextAlign.start,
          text: isId
              ? 'Saat kata ditandai Merah atau Kuning, jangan panik—semua petunjuk & rekaman suaramu tersimpan otomatis untuk dievaluasi.'
              : (isAr
                  ? 'عند ظهور علامة حمراء أو صفراء، لا تقلق؛ تُحفظ المقاطع والتفاصيل للمراجعة.'
                  : 'When a word turns Red or Yellow, stay calm—audio snippets and details are saved for review.'),
        ),
        const SizedBox(height: 10),
        _buildSectionCard(
          c: c,
          isDark: isDark,
          children: [
            _buildRow(
              icon: Icons.looks_one_rounded,
              iconColor: const Color(0xFFF43F5E),
              title: isId
                  ? 'Saat Masih Membaca (Live)'
                  : (isAr ? 'أثناء التلاوة المباشرة' : 'While Reciting Live'),
              text: isId
                  ? 'Anda boleh terus menyelesaikan ayat/halaman dulu karena cuplikan suara (~4 detik) otomatis tersimpan. Jika ingin langsung mengulang, ketuk ayat tersebut untuk membaca ulang dari awal ayat.'
                  : (isAr
                      ? 'يمكنك إكمال الآية أولاً لأن مقطع صوتك (~٤ ثوانٍ) يُحفظ تلقائياً، أو اضغط على الآية لإعادتها من البداية.'
                      : 'You can finish the verse (your ~4s audio clip is saved automatically), or tap the verse anytime to restart from it.'),
              c: c,
            ),
            _buildRow(
              icon: Icons.compare_arrows_rounded,
              iconColor: const Color(0xFFF43F5E),
              title: isId
                  ? 'Kata Merah → Bandingkan Bacaan'
                  : (isAr ? 'الكلمة الحمراء ← مقارنة التلاوة' : 'Red Word → Compare Audio'),
              text: isId
                  ? 'Ketuk kata berwarna merah atau tombol "Rekaman Salah • Bandingkan" di layar. Putar "Bacaan Kamu (Terekam)" lalu bandingkan langsung dengan contoh Qari Syekh Al-Husary.'
                  : (isAr
                      ? 'اضغط الكلمة الحمراء أو شريط "مقارنة" لتسمع تسجيلك وتقارنه بتلاوة الشيخ الحصري.'
                      : 'Tap any red word or the "Compare" pill to listen to your own voice side-by-side with Sheikh Al-Husary.'),
              c: c,
            ),
            _buildRow(
              icon: Icons.menu_book_outlined,
              iconColor: c.warning,
              title: isId
                  ? 'Kata Kuning → Cek Detail Tajwid'
                  : (isAr ? 'الكلمة الصفراء ← تفاصيل التجويد' : 'Yellow Word → Tajweed Detail'),
              text: isId
                  ? 'Ketuk kata berwarna kuning untuk melihat huruf/hukum mad yang kurang tepat beserta tombol putar audio pengucapan yang benar.'
                  : (isAr
                      ? 'اضغط الكلمة الصفراء لعرض ملاحظة التجويد والاستماع للنطق الصحيح.'
                      : 'Tap any yellow word to view the Tajweed/Madd breakdown and play the correct pronunciation.'),
              c: c,
            ),
            _buildRow(
              icon: Icons.vibration_rounded,
              iconColor: const Color(0xFF10B981),
              title: isId
                  ? 'Atur Suara & Getar Kesalahan'
                  : (isAr ? 'التحكم في صوت واهتزاز التنبيه' : 'Mistake Sound & Vibration'),
              text: isId
                  ? 'Jika bip/getar terasa mengganggu fokus, Anda bisa mematikan "Peringatan Kesalahan (Suara & Getar)" di menu Pengaturan tanpa menonaktifkan penandaan warna.'
                  : (isAr
                      ? 'يمكنك إيقاف صوت واهتزاز التنبيه من الإعدادات مع بقاء التلوين نشطاً.'
                      : 'You can toggle "Mistake Alert (Sound & Vibrate)" in Settings anytime while keeping highlights active.'),
              c: c,
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildChip(Color color, String label, ThemeColors c, bool isDark) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: isDark ? 0.16 : 0.10),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
          color: color.withValues(alpha: isDark ? 0.38 : 0.28),
          width: 0.8,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 5.5,
            height: 5.5,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 4.5),
          Text(
            label,
            style: TextStyle(
              color: isDark ? c.text : color,
              fontSize: 10.6,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRow({
    required IconData icon,
    required Color iconColor,
    required String title,
    required ThemeColors c,
    String? text,
    Widget? extra,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 30,
          height: 30,
          decoration: BoxDecoration(
            color: iconColor.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(8),
          ),
          alignment: Alignment.center,
          child: Icon(icon, size: 16.5, color: iconColor),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                  color: c.text,
                  fontSize: 12.6,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 2.5),
              if (text != null)
                Text(
                  text,
                  style: TextStyle(
                    color: c.textSecondary,
                    fontSize: 11.6,
                    height: 1.38,
                  ),
                ),
              if (extra != null) extra,
            ],
          ),
        ),
      ],
    );
  }
}

/// Backward compatibility alias
typedef WhatsNewDialog = AppGuideDialog;

// ══════════════════════════════════════════════════════════════════════════════
// 2. MAGLIS HOW-TO EXPLANATION DIALOG
// ══════════════════════════════════════════════════════════════════════════════

class MaglisExplanationDialog extends StatelessWidget {
  const MaglisExplanationDialog({super.key});

  /// Displays the explanation dialog and persists that the user has seen it.
  static Future<void> show(BuildContext context) async {
    await showDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierColor: DialogTokens.barrierColor,
      builder: (_) => const MaglisExplanationDialog(),
    );
    final prefs = await SharedPreferences.getInstance();
    AppState.instance.hasSeenMaglisExplanation = true;
    await prefs.setBool('has_seen_maglis_explanation', true);
  }

  @override
  Widget build(BuildContext context) {
    final app = AppState.instance;
    final isId = app.isIndonesian;
    final c = app.colors;

    final purpose = isId
        ? 'Majlis tilawah Al-Qur’an interaktif dengan sambungan suara langsung dan sinkronisasi mushaf bersama (hingga 4 peserta).'
        : 'A live Quran Majlis with open voice & synced Mushaf (up to 4 peers) to recite and correct together.';

    return AppDialog(
      heroIcon: const AppDialogHeroIcon(
        icon: Icons.groups_rounded,
        iconSize: 30,
        padding: 12,
      ),
      title: isId ? 'Majlis Al-Qur’an' : 'The Glorious Quran Majlis',
      banner: AppDialogInfoBanner(
        text: purpose,
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _buildStepRow(
            number: '1',
            title: isId ? 'Kode Majlis (5 Digit)' : '5-Digit Majlis Code',
            body: isId
                ? '• Tuan Rumah: Tekan "Buka Majlis" dan bagikan kode kepada teman.\n• Peserta: Tekan "Gabung Majlis", masukkan kode 5 digit, dan langsung bergabung.'
                : '• Teacher: Taps "Open Majlis" and shares the code.\n• Student: Taps "Join Majlis", types code, and enters instantly.',
            c: c,
          ),
          const SizedBox(height: 10),
          _buildStepRow(
            number: '2',
            title: isId ? 'Tilawah & Saling Memperbaiki' : 'Reciting & Guiding',
            body: isId
                ? '• Panggilan suara aktif secara otomatis untuk saling menyimak dan berbincang.\n• Tekan tombol "Rekam" saat giliran membaca untuk menampilkan mushaf dan bacaan Anda ke semua peserta.'
                : '• Voice call is live for everyone to listen and guide.\n• Tap "Record" to broadcast your recitation and verses live.',
            c: c,
          ),
        ],
      ),
      primaryAction: AppDialogActionItem(
        label: isId ? 'Mengerti, Mulai' : "Got it, let's start",
        onPressed: () {
          Navigator.of(context).pop();
        },
      ),
    );
  }

  Widget _buildStepRow({
    required String number,
    required String title,
    required String body,
    required ThemeColors c,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: c.surfaceHigh,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: c.border.withValues(alpha: 0.35),
          width: 0.9,
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 22,
            height: 22,
            decoration: BoxDecoration(
              color: c.primary,
              shape: BoxShape.circle,
            ),
            alignment: Alignment.center,
            child: Text(
              number,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 12,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    color: c.text,
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  body,
                  style: TextStyle(
                    color: c.muted,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w500,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
