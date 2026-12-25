import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';
import 'package:record/record.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../audio/quran_audio_service.dart';
import '../core/app_state.dart';
import '../core/highlighting_controller.dart';
import '../iqro/iqro_audio_service.dart';
import 'kitabah_canvas_screen.dart';
import 'widgets/mad_harakat_arena.dart';
import 'widgets/tajweed_chapter_exam_screen.dart';
import 'widgets/tajweed_five_pack_hub.dart';
import 'widgets/tajweed_flashcard_drill_screen.dart';
import 'widgets/tajweed_makhraj_atlas.dart';

class _TajweedLesson {
  final String id;
  final String level; // 'dasar', 'menengah', 'lanjutan'
  final String categoryId;
  final String titleId;
  final String titleEn;
  final String titleAr;
  final String formula;
  final String descId;
  final String descEn;
  final String exampleAr;
  final String exampleRef;
  final int surah;
  final int ayah;
  final int startWord;
  final int endWord;
  final Color color;

  const _TajweedLesson({
    required this.id,
    this.level = 'menengah',
    required this.categoryId,
    required this.titleId,
    required this.titleEn,
    required this.titleAr,
    required this.formula,
    required this.descId,
    required this.descEn,
    required this.exampleAr,
    required this.exampleRef,
    required this.surah,
    required this.ayah,
    required this.startWord,
    required this.endWord,
    required this.color,
  });
}

class _MinimalPair {
  final String id;
  final String letterA;
  final String letterB;
  final String labelId;
  final String labelEn;
  final String tipId;
  final String tipEn;

  const _MinimalPair({
    required this.id,
    required this.letterA,
    required this.letterB,
    required this.labelId,
    required this.labelEn,
    required this.tipId,
    required this.tipEn,
  });
}

class _TajweedQuizQuestion {
  final String promptAr;
  final String ref;
  final int surah;
  final int ayah;
  final int startWord;
  final int endWord;
  final String correctRuleId;
  final List<String> optionIds;
  final String explanationId;
  final String explanationEn;

  const _TajweedQuizQuestion({
    required this.promptAr,
    required this.ref,
    required this.surah,
    required this.ayah,
    required this.startWord,
    required this.endWord,
    required this.correctRuleId,
    required this.optionIds,
    required this.explanationId,
    required this.explanationEn,
  });
}

/// **Akademi Tajwid Modern** combining top-ranked modern Tajweed learning pillars:
/// 1. Kurikulum Terstruktur (Nun/Mim Sukun, Qalqalah, Alif Lam, Ghunnah, Mad 2–6) + audio Qori
/// 2. Lab Makhraj 28 Huruf + Minimal Pairs (animated vocal tract via `MakhrajVisualizer`)
/// 3. Arena Latihan Harakat Mad & Ghunnah Live (real-time mic RMS duration gauge)
/// 4. Mode Talaqqi Shadowing A/B (Qori vs User playback comparison)
/// 5. Kuis Pendengaran Tajwid (Ear Trainer)
class TajweedAcademyScreen extends StatefulWidget {
  final HighlightingController controller;
  final VoidCallback? onOpenAiTajweedMode;

  const TajweedAcademyScreen({
    super.key,
    required this.controller,
    this.onOpenAiTajweedMode,
  });

  static Future<void> show(
    BuildContext context, {
    required HighlightingController controller,
    VoidCallback? onOpenAiTajweedMode,
  }) {
    return Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => TajweedAcademyScreen(
          controller: controller,
          onOpenAiTajweedMode: onOpenAiTajweedMode,
        ),
      ),
    );
  }

  @override
  State<TajweedAcademyScreen> createState() => _TajweedAcademyScreenState();
}

class _TajweedAcademyScreenState extends State<TajweedAcademyScreen> {
  static const String _masteredPrefsKey = 'tajweed_academy_mastered_v1';

  static const List<_TajweedLesson> _lessons = [
    // ── TINGKAT 1: DASAR ──────────────────────────────────────────────────
    _TajweedLesson(
      id: 'harakat_dasar',
      level: 'dasar',
      categoryId: 'dasar',
      titleId: 'Harakat Dasar (Fathah • Kasrah • Dhammah)',
      titleEn: 'Basic Vowels (Fathah • Kasrah • Dhammah)',
      titleAr: 'الْحَرَكَاتُ الثَّلَاثُ',
      formula: 'ـَ (a)  •  ـِ (i)  •  ـُ (u)  (1 Harakat)',
      descId: 'Menjaga kesempurnaan harakat (Itmamul Harakat): buka mulut pada fathah, turunkan rahang pada kasrah, bulatkan bibir pada dhammah.',
      descEn: 'Perfect short vowels: open mouth for fathah, lower jaw for kasrah, round lips for dhammah.',
      exampleAr: 'خُلِقَ',
      exampleRef: 'At-Tariq 86:5',
      surah: 86,
      ayah: 5,
      startWord: 3,
      endWord: 3,
      color: Color(0xFF0EA5E9),
    ),
    _TajweedLesson(
      id: 'tanwin_basic',
      level: 'dasar',
      categoryId: 'dasar',
      titleId: 'Tanwin (Fathatain • Kasratain • Dhammatain)',
      titleEn: 'Tanween (Double Vowels)',
      titleAr: 'تَنْوِينٌ',
      formula: 'ـً (an)  •  ـٍ (in)  •  ـٌ (un)',
      descId: 'Bunyi nun sukun tambahan yang terucap di akhir kata benda berharakat ganda (ـً ـٍ ـٌ) saat washal.',
      descEn: 'Extra trailing Noon sound pronounced at the end of nouns carrying double vowel signs.',
      exampleAr: 'نُوحٌ',
      exampleRef: 'Hud 11:45',
      surah: 11,
      ayah: 45,
      startWord: 1,
      endWord: 1,
      color: Color(0xFFFF8A00),
    ),
    _TajweedLesson(
      id: 'sukun_tasydid',
      level: 'dasar',
      categoryId: 'dasar',
      titleId: 'Sukun & Tasydid',
      titleEn: 'Sukun & Shaddah',
      titleAr: 'السُّكُونُ وَالشَّدَّةُ',
      formula: 'ـْ (Mati)  •  ـّ (Ganda / Ditekan)',
      descId: 'Sukun mematikan huruf dengan bersih tanpa memantul (kecuali Qalqalah); Tasydid menggabungkan huruf mati + hidup.',
      descEn: 'Sukun stops cleanly on a consonant (except Qalqalah); Shaddah doubles the consonant with emphasis.',
      exampleAr: 'ٱلْحَمْدُ لِلَّهِ رَبِّ',
      exampleRef: 'Al-Fatihah 1:2',
      surah: 1,
      ayah: 2,
      startWord: 0,
      endWord: 2,
      color: Color(0xFF14B8A6),
    ),
    _TajweedLesson(
      id: 'izhar_halqi',
      level: 'menengah',
      categoryId: 'nun',
      titleId: 'Izhar Halqi',
      titleEn: 'Izhar Halqi',
      titleAr: 'إِظْهَارٌ حَلْقِيٌّ',
      formula: 'نْ / ً ٍ ٌ  +  ء هـ ع ح غ خ',
      descId: 'Dibaca jelas tanpa dengung ketika nun mati/tanwin bertemu 6 huruf tenggorokan.',
      descEn: 'Pronounce Noon/Tanween clearly without nasalization before the 6 throat letters.',
      exampleAr: 'مَنْ خَشِيَ',
      exampleRef: 'Al-Bayyinah 98:8',
      surah: 98,
      ayah: 8,
      startWord: 14,
      endWord: 15,
      color: Color(0xFF0284C7),
    ),
    _TajweedLesson(
      id: 'idgham_bighunnah',
      categoryId: 'nun',
      titleId: 'Idgham Bighunnah',
      titleEn: 'Idgham Bi Ghunnah',
      titleAr: 'إِدْغَامٌ بِغُنَّةٍ',
      formula: 'نْ / ً ٍ ٌ  +  ي ن م و',
      descId: 'Dilebur ke huruf berikutnya disertai dengung ditahan 2 harakat.',
      descEn: 'Merge Noon/Tanween into Ya, Noon, Meem, or Waw with 2 counts of nasalization.',
      exampleAr: 'فَمَن يَعْمَلْ',
      exampleRef: 'Az-Zalzalah 99:7',
      surah: 99,
      ayah: 7,
      startWord: 0,
      endWord: 1,
      color: Color(0xFFEC4899),
    ),
    _TajweedLesson(
      id: 'idgham_bilaghunnah',
      categoryId: 'nun',
      titleId: 'Idgham Bilaghunnah',
      titleEn: 'Idgham Bila Ghunnah',
      titleAr: 'إِدْغَامٌ بِلَا غُنَّةٍ',
      formula: 'نْ / ً ٍ ٌ  +  ل ر',
      descId: 'Dilebur sempurna ke huruf Lam atau Ra tanpa suara dengung.',
      descEn: 'Merge smoothly into Lam or Ra with zero nasalization.',
      exampleAr: 'مِن رَّبِّهِمْ',
      exampleRef: 'Al-Baqarah 2:5',
      surah: 2,
      ayah: 5,
      startWord: 3,
      endWord: 4,
      color: Color(0xFFF97316),
    ),
    _TajweedLesson(
      id: 'iqlab',
      categoryId: 'nun',
      titleId: 'Iqlab',
      titleEn: 'Iqlab',
      titleAr: 'إِقْلَابٌ',
      formula: 'نْ / ً ٍ ٌ  +  ب',
      descId: 'Bunyi nun mati/tanwin berubah menjadi mim ringan disertai dengung 2 harakat.',
      descEn: 'Turn Noon/Tanween sound into a light Meem before Ba with 2-count ghunnah.',
      exampleAr: 'مِنۢ بَعْدِ',
      exampleRef: 'Al-Baqarah 2:27',
      surah: 2,
      ayah: 27,
      startWord: 5,
      endWord: 6,
      color: Color(0xFF6366F1),
    ),
    _TajweedLesson(
      id: 'ikhfa_haqiqi',
      categoryId: 'nun',
      titleId: 'Ikhfa Haqiqi',
      titleEn: 'Ikhfa Haqiqi',
      titleAr: 'إِخْفَاءٌ حَقِيقِيٌّ',
      formula: 'نْ / ً ٍ ٌ  +  15 huruf Ikhfa',
      descId: 'Disamarkan antara izhar & idgham dengan dengung 2 harakat bersiap ke makhraj huruf berikutnya.',
      descEn: 'Hide Noon/Tanween halfway between clear and merged with 2-count nasalization.',
      exampleAr: 'مِن شَرِّ',
      exampleRef: 'Al-Falaq 113:2',
      surah: 113,
      ayah: 2,
      startWord: 0,
      endWord: 1,
      color: Color(0xFF8B5CF6),
    ),
    _TajweedLesson(
      id: 'ghunnah',
      categoryId: 'mim',
      titleId: 'Ghunnah Musyaddadah',
      titleEn: 'Ghunnah (Shaddah)',
      titleAr: 'غُنَّةٌ مُشَدَّدَةٌ',
      formula: 'نّ / مّ',
      descId: 'Nun atau Mim bertasydid wajib didengungkan dari pangkal hidung sepanjang 2 harakat.',
      descEn: 'Hold nasal resonance for 2 counts on Noon or Meem with Shaddah.',
      exampleAr: 'إِنَّ ٱلْإِنسَٰنَ',
      exampleRef: 'Al-Asr 103:2',
      surah: 103,
      ayah: 2,
      startWord: 0,
      endWord: 1,
      color: Color(0xFF10B981),
    ),
    _TajweedLesson(
      id: 'ikhfa_syafawi',
      categoryId: 'mim',
      titleId: 'Ikhfa Syafawi',
      titleEn: 'Ikhfa Shafawi',
      titleAr: 'إِخْفَاءٌ شَفَوِيٌّ',
      formula: 'مْ  +  ب',
      descId: 'Mim sukun bertemu Ba disamarkan di dua bibir secara ringan disertai dengung 2 harakat.',
      descEn: 'Lightly conceal Meem Sakinah before Ba at the lips with 2-count nasalization.',
      exampleAr: 'تَرْمِيهِم بِحِجَارَةٍ',
      exampleRef: 'Al-Fil 105:4',
      surah: 105,
      ayah: 4,
      startWord: 0,
      endWord: 1,
      color: Color(0xFF14B8A6),
    ),
    _TajweedLesson(
      id: 'qalqalah',
      categoryId: 'sifat',
      titleId: 'Qalqalah (Pantulan)',
      titleEn: 'Qalqalah (Bounce)',
      titleAr: 'قَلْقَلَةٌ',
      formula: 'ق ط ب ج د  (سكون)',
      descId: 'Memantulkan suara huruf Qaf, Tha, Ba, Jim, Dal saat berharakat sukun atau waqaf.',
      descEn: 'Produce a crisp echo bounce on Qaf, Ta, Ba, Jeem, Dal when Sukun or stopped.',
      exampleAr: 'لَمْ يَلِدْ وَلَمْ يُولَدْ',
      exampleRef: 'Al-Ikhlas 112:3',
      surah: 112,
      ayah: 3,
      startWord: 0,
      endWord: 3,
      color: Color(0xFF0EA5E9),
    ),
    _TajweedLesson(
      id: 'alif_lam_syamsiyah',
      categoryId: 'lam',
      titleId: 'Alif Lam Syamsiyah',
      titleEn: 'Al-Shamsiyyah',
      titleAr: 'أَلْ شَمْسِيَّةٌ',
      formula: 'ٱل + huruf bertasydid',
      descId: 'Lam tidak dilafalkan, melainkan langsung melebur ke huruf Syamsiyah yang bertasydid.',
      descEn: 'Lam is silent and merges directly into the following doubled solar letter.',
      exampleAr: 'وَٱلشَّمْسِ',
      exampleRef: 'Asy-Syams 91:1',
      surah: 91,
      ayah: 1,
      startWord: 0,
      endWord: 0,
      color: Color(0xFF059669),
    ),
    _TajweedLesson(
      id: 'mad_thabii',
      level: 'dasar',
      categoryId: 'mad',
      titleId: "Mad Thabi'i (2 Harakat)",
      titleEn: "Madd Tabi'i (2 Counts)",
      titleAr: 'مَدٌّ طَبِيعِيٌّ',
      formula: 'ـَ ا / ـُ وْ / ـِ يْ',
      descId: 'Bacaan panjang alami tepat 2 harakat (1 alif), tidak lebih dan tidak kurang.',
      descEn: 'Natural elongation held for 2 counts cleanly.',
      exampleAr: 'مَٰلِكِ يَوْمِ ٱلدِّينِ',
      exampleRef: 'Al-Fatihah 1:4',
      surah: 1,
      ayah: 4,
      startWord: 0,
      endWord: 2,
      color: Color(0xFFF59E0B),
    ),
    _TajweedLesson(
      id: 'idgham_mimi',
      level: 'menengah',
      categoryId: 'mim',
      titleId: 'Idgham Mimi & Izhar Syafawi',
      titleEn: 'Idgham Mimi & Izhar Shafawi',
      titleAr: 'إِدْغَامٌ مِيمِيٌّ وَإِظْهَارٌ شَفَوِيٌّ',
      formula: 'مْ + م (Dengung 2h)  •  مْ + selain م ب (Jelas)',
      descId: 'Mim sukun bertemu Mim melebur berdengung 2 harakat; bertemu selain Mim & Ba dibaca jelas di bibir tanpa dengung.',
      descEn: 'Meem Sakinah merges with 2-count ghunnah before Meem; pronounced clearly before all other letters except Ba.',
      exampleAr: 'عَلَيْهِمْ غَيْرِ',
      exampleRef: 'Al-Fatihah 1:7',
      surah: 1,
      ayah: 7,
      startWord: 3,
      endWord: 4,
      color: Color(0xFF06B6D4),
    ),
    // ── TINGKAT 3: LANJUTAN ───────────────────────────────────────────────
    _TajweedLesson(
      id: 'mad_fari',
      level: 'lanjutan',
      categoryId: 'mad',
      titleId: "Mad Wajib / Jaiz (4–5 Harakat)",
      titleEn: "Madd Wajib/Jaiz (4–5 Counts)",
      titleAr: 'مَدٌّ مُتَّصِلٌ / مُنْفَصِلٌ',
      formula: 'حرف مد ~ + ء',
      descId: 'Dipanjangkan 4 hingga 5 harakat ketika huruf mad bertemu hamzah.',
      descEn: 'Elongate 4 to 5 counts when a Madd letter meets Hamzah.',
      exampleAr: 'إِنَّآ أَعْطَيْنَٰكَ',
      exampleRef: 'Al-Kautsar 108:1',
      surah: 108,
      ayah: 1,
      startWord: 0,
      endWord: 1,
      color: Color(0xFFEF4444),
    ),
    _TajweedLesson(
      id: 'mad_lazim',
      level: 'lanjutan',
      categoryId: 'mad',
      titleId: 'Mad Lazim (6 Harakat)',
      titleEn: 'Madd Lazim (6 Counts)',
      titleAr: 'مَدٌّ لَازِمٌ',
      formula: 'حرف مد ~ + ّ (Tasydid)',
      descId: 'Wajib dipanjangkan tepat 6 harakat karena huruf mad bertemu huruf bertasydid.',
      descEn: 'Must be elongated for a full 6 counts before a doubled (Shaddah) letter.',
      exampleAr: 'وَلَا ٱلضَّآلِّينَ',
      exampleRef: 'Al-Fatihah 1:7',
      surah: 1,
      ayah: 7,
      startWord: 7,
      endWord: 8,
      color: Color(0xFFDC2626),
    ),
    _TajweedLesson(
      id: 'hukum_ra',
      level: 'lanjutan',
      categoryId: 'sifat',
      titleId: "Hukum Ra' (Tafkhim & Tarqiq)",
      titleEn: "Rules of Ra' (Heavy & Light)",
      titleAr: 'أَحْكَامُ الرَّاءِ',
      formula: 'رَ / رُ Tebal  •  رِ / يْ رْ Tipis',
      descId: 'Ra dibaca tebal (Tafkhim) saat fathah/dhammah atau sukun setelah fathah/dhammah; dibaca tipis (Tarqiq) saat kasrah atau waqaf setelah Ya sukun.',
      descEn: 'Ra is heavy with fathah/dhammah, and light with kasrah or when stopping after Ya Sukun.',
      exampleAr: 'ٱلرَّحْمَٰنِ ٱلرَّحِيمِ',
      exampleRef: 'Al-Fatihah 1:3',
      surah: 1,
      ayah: 3,
      startWord: 0,
      endWord: 1,
      color: Color(0xFFD97706),
    ),
    _TajweedLesson(
      id: 'waqaf_ibtida',
      level: 'lanjutan',
      categoryId: 'waqaf',
      titleId: "Tanda Waqaf & Ibtida'",
      titleEn: "Waqf & Ibtida' Signs",
      titleAr: 'عَلَامَاتُ الْوَقْفِ',
      formula: 'مـ Wajib • لا Jangan • قلى Utama Berhenti • صلى Utama Lanjut • ۛ ۛ Salah Satu',
      descId: 'Mengatur tempat berhenti (Waqaf) dan memulai kembali bacaan (Ibtida\') agar makna ayat Al-Quran tetap terjaga sempurna.',
      descEn: 'Guides where to pause and resume recitation so the Quranic meaning stays intact.',
      exampleAr: 'لَا رَيْبَ ۛ فِيهِ ۛ',
      exampleRef: 'Al-Baqarah 2:2',
      surah: 2,
      ayah: 2,
      startWord: 2,
      endWord: 4,
      color: Color(0xFF7C3AED),
    ),
  ];

  static const List<_MinimalPair> _minimalPairs = [
    _MinimalPair(
      id: 'qaf_kaf',
      letterA: 'ق',
      letterB: 'ك',
      labelId: 'Qaf (ق) vs Kaf (ك)',
      labelEn: 'Qaf (ق) vs Kaf (ك)',
      tipId: 'Qaf di pangkal lidah paling belakang (berat/tebal), Kaf lebih maju & ringan.',
      tipEn: 'Qaf sits deeper at the back tongue (heavy), Kaf is slightly forward (light).',
    ),
    _MinimalPair(
      id: 'ha_haa',
      letterA: 'ح',
      letterB: 'ه',
      labelId: 'Ha Pedas (ح) vs Ha Besar (هـ)',
      labelEn: 'Sharp Ha (ح) vs Chest Ha (هـ)',
      tipId: 'ح keluar dari tengah tenggorokan (bersih/pedas), هـ dari pangkal tenggorokan bawah.',
      tipEn: 'ح comes from mid-throat (clean friction), هـ from deep lower throat.',
    ),
    _MinimalPair(
      id: 'ain_hamzah',
      letterA: 'ع',
      letterB: 'ا',
      labelId: "'Ain (ع) vs Hamzah (ء)",
      labelEn: "'Ayn (ع) vs Hamzah (ء)",
      tipId: 'ع keluar dari tengah tenggorokan dengan aliran mengalir, tidak putus seperti ء.',
      tipEn: 'ع flows smoothly from mid-throat rather than stopping sharply like ء.',
    ),
    _MinimalPair(
      id: 'sad_sin',
      letterA: 'ص',
      letterB: 'س',
      labelId: 'Shad (ص) vs Sin (س)',
      labelEn: 'Sad (ص) vs Sin (س)',
      tipId: 'Keduanya berdesis, namun ص pangkal lidahnya terangkat tebal (Isti\'la).',
      tipEn: 'Both whistle cleanly, but ص raises the back of the tongue for fullness.',
    ),
    _MinimalPair(
      id: 'ta_tha',
      letterA: 'ط',
      letterB: 'ت',
      labelId: 'Tha (ط) vs Ta (ت)',
      labelEn: 'Ta Heavy (ط) vs Ta Light (ت)',
      tipId: 'ط tebal dan tanpa hembusan nafas berlebih; ت tipis dengan sedikit hams.',
      tipEn: 'ط is heavy without excess breath; ت is light with gentle air release.',
    ),
    _MinimalPair(
      id: 'dad_dal',
      letterA: 'ض',
      letterB: 'د',
      labelId: 'Dhad (ض) vs Dal (د)',
      labelEn: 'Dad (ض) vs Dal (د)',
      tipId: 'ض menggunakan tepi lidah menempel geraham atas (Istithalah), bukan ujung lidah.',
      tipEn: 'ض presses the side of the tongue against upper molars, not the tip.',
    ),
  ];

  static const List<_TajweedQuizQuestion> _quizBank = [
    _TajweedQuizQuestion(
      promptAr: 'إِنَّ ٱلْإِنسَٰنَ',
      ref: 'Al-Asr 103:2',
      surah: 103,
      ayah: 2,
      startWord: 0,
      endWord: 1,
      correctRuleId: 'ghunnah',
      optionIds: ['ghunnah', 'izhar_halqi', 'qalqalah', 'idgham_bilaghunnah'],
      explanationId: 'Terdapat Nun bertasydid (نَّ) pada إِنَّ sehingga wajib didengungkan 2 harakat (Ghunnah).',
      explanationEn: 'Noon has Shaddah (نَّ) in إِنَّ, requiring 2 counts of nasal Ghunnah.',
    ),
    _TajweedQuizQuestion(
      promptAr: 'مِن شَرِّ',
      ref: 'Al-Falaq 113:2',
      surah: 113,
      ayah: 2,
      startWord: 0,
      endWord: 1,
      correctRuleId: 'ikhfa_haqiqi',
      optionIds: ['izhar_halqi', 'ikhfa_haqiqi', 'iqlab', 'idgham_bilaghunnah'],
      explanationId: 'Nun sukun bertemu huruf Syin (ش) termasuk 15 huruf Ikhfa Haqiqi.',
      explanationEn: 'Noon Sakinah before Sheen (ش) is Ikhfa Haqiqi.',
    ),
    _TajweedQuizQuestion(
      promptAr: 'مِنۢ بَعْدِ',
      ref: 'Al-Baqarah 2:27',
      surah: 2,
      ayah: 27,
      startWord: 5,
      endWord: 6,
      correctRuleId: 'iqlab',
      optionIds: ['ikhfa_haqiqi', 'idgham_bighunnah', 'iqlab', 'izhar_halqi'],
      explanationId: 'Nun sukun bertemu huruf Ba (ب) berubah bunyi menjadi Mim disertai dengung (Iqlab).',
      explanationEn: 'Noon Sakinah followed by Ba (ب) converts into Meem with Ghunnah (Iqlab).',
    ),
    _TajweedQuizQuestion(
      promptAr: 'لَمْ يَلِدْ وَلَمْ يُولَدْ',
      ref: 'Al-Ikhlas 112:3',
      surah: 112,
      ayah: 3,
      startWord: 0,
      endWord: 3,
      correctRuleId: 'qalqalah',
      optionIds: ['qalqalah', 'mad_lazim', 'alif_lam_syamsiyah', 'iqlab'],
      explanationId: 'Huruf Dal (د) berharakat sukun di akhir kata termasuk huruf Qalqalah yang memantul.',
      explanationEn: 'Dal (د) with Sukun bounces crisply (Qalqalah).',
    ),
    _TajweedQuizQuestion(
      promptAr: 'وَلَا ٱلضَّآلِّينَ',
      ref: 'Al-Fatihah 1:7',
      surah: 1,
      ayah: 7,
      startWord: 7,
      endWord: 8,
      correctRuleId: 'mad_lazim',
      optionIds: ['mad_thabii', 'mad_fari', 'mad_lazim', 'izhar_halqi'],
      explanationId: 'Tanda mad (~) bertemu Lam bertasydid (لِّ) wajib dibaca panjang 6 harakat (Mad Lazim).',
      explanationEn: 'Madd (~) followed by a Shaddah on Lam requires a full 6-count Madd Lazim.',
    ),
    _TajweedQuizQuestion(
      promptAr: 'فَمَن يَعْمَلْ',
      ref: 'Az-Zalzalah 99:7',
      surah: 99,
      ayah: 7,
      startWord: 0,
      endWord: 1,
      correctRuleId: 'idgham_bighunnah',
      optionIds: ['idgham_bilaghunnah', 'idgham_bighunnah', 'izhar_halqi', 'qalqalah'],
      explanationId: 'Nun sukun bertemu huruf Ya (ي) dilebur disertai dengung 2 harakat (Idgham Bighunnah).',
      explanationEn: 'Noon Sakinah before Ya (ي) merges with 2 counts of Ghunnah (Idgham Bi Ghunnah).',
    ),
  ];

  // null = 5-Pack Colorful Bento Studio Hub; 0..4 = Active Pack Full View
  int? _activePackIndex;
  final QuranAudioService _quranAudio = QuranAudioService.instance;
  final IqroAudioService _iqroAudio = IqroAudioService.instance;

  // Curriculum state
  String _selectedLevel = 'all'; // 'all', 'dasar', 'menengah', 'lanjutan'
  String _selectedCat = 'all';
  final Set<String> _masteredIds = {};
  final Set<String> _drilledCardIds = {};
  final Map<String, int> _examScores = {};

  // Makhraj Lab state
  String _selectedMakhrajEntryId = 'ba';
  String? _activePairId;

  // Talaqqi Shadowing A/B state
  int _talaqqiLessonIdx = 0;
  AudioRecorder? _talaqqiRecorder;
  StreamSubscription<Uint8List>? _talaqqiSub;
  bool _talaqqiRecording = false;
  final List<int> _talaqqiPcm = [];
  List<double> _talaqqiWaveBars = const [];
  AudioPlayer? _talaqqiPlayer;
  bool _talaqqiPlayingSelf = false;
  double _talaqqiUserDurationSec = 0.0;

  // Ear Trainer Quiz state
  int _quizIdx = 0;
  String? _quizPickedId;
  int _quizScore = 0;
  int _quizStreak = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_loadMastered());
  }

  @override
  void dispose() {
    unawaited(_stopTalaqqiRecording(keepAudio: false));
    unawaited(_talaqqiPlayer?.dispose());
    unawaited(_quranAudio.stop());
    unawaited(_iqroAudio.stop());
    super.dispose();
  }

  void _openPack(int index) {
    final target = index.clamp(0, 4);
    if (!mounted) return;
    setState(() => _activePackIndex = target);
  }

  void _returnToPackHub() {
    if (!mounted) return;
    setState(() => _activePackIndex = null);
  }

  bool get _isId => AppState.instance.isIndonesian;

  Future<void> _loadMastered() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final list = prefs.getStringList(_masteredPrefsKey) ?? const [];
      final drilled = await TajweedDrillCatalog.loadPracticedCardIds();
      final scores = await TajweedChapterExamStore.loadAll();
      if (mounted) {
        setState(() {
          _masteredIds.addAll(list);
          _drilledCardIds
            ..clear()
            ..addAll(drilled);
          _examScores
            ..clear()
            ..addAll(scores);
        });
      }
    } catch (_) {}
  }

  Future<void> _openChapterExam(_TajweedLesson lesson) async {
    final deck = TajweedDrillCatalog.deckForLesson(lesson.id);
    if (deck == null) return;
    HapticFeedback.selectionClick();
    final (lvlId, lvlEn, _) = _levelMeta(lesson.level);
    final score = await TajweedChapterExamScreen.show(
      context,
      deck: deck,
      levelLabelId: lvlId,
      levelLabelEn: lvlEn,
    );
    final updatedScores = await TajweedChapterExamStore.loadAll();
    if (mounted) {
      setState(() {
        _examScores
          ..clear()
          ..addAll(updatedScores);
      });
    }
    if (score != null && score >= 80 && !_masteredIds.contains(lesson.id)) {
      await _toggleMastered(lesson.id);
    }
  }

  (String labelId, String labelEn, Color color) _levelMeta(String level) {
    switch (level) {
      case 'dasar':
        return ('Tingkat 1: Dasar', 'Level 1: Basic', const Color(0xFF0EA5E9));
      case 'lanjutan':
        return (
          'Tingkat 3: Lanjutan',
          'Level 3: Advanced',
          const Color(0xFF8B5CF6)
        );
      default:
        return (
          'Tingkat 2: Menengah',
          'Level 2: Intermediate',
          const Color(0xFF10B981)
        );
    }
  }

  Future<void> _openDrillDeck(TajweedDrillDeck deck) async {
    HapticFeedback.selectionClick();
    await TajweedFlashcardDrillScreen.show(
      context,
      deck: deck,
      onLessonCompleted: () {
        if (!_masteredIds.contains(deck.lessonId) &&
            _lessons.any((l) => l.id == deck.lessonId)) {
          unawaited(_toggleMastered(deck.lessonId));
        }
      },
    );
    final drilled = await TajweedDrillCatalog.loadPracticedCardIds();
    if (mounted) {
      setState(() {
        _drilledCardIds
          ..clear()
          ..addAll(drilled);
      });
    }
  }

  Future<void> _toggleMastered(String id) async {
    HapticFeedback.selectionClick();
    setState(() {
      if (_masteredIds.contains(id)) {
        _masteredIds.remove(id);
      } else {
        _masteredIds.add(id);
      }
    });
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_masteredPrefsKey, _masteredIds.toList());
    } catch (_) {}
  }

  Future<void> _playLessonAudio(_TajweedLesson lesson) async {
    HapticFeedback.selectionClick();
    await _quranAudio.playWord(
      surah: lesson.surah,
      ayah: lesson.ayah,
      wordIndex: lesson.startWord,
      endWordIndex: lesson.endWord,
    );
  }

  Future<void> _toggleTalaqqiRecord() async {
    if (_talaqqiRecording) {
      await _stopTalaqqiRecording(keepAudio: true);
      return;
    }
    await _quranAudio.stop();
    await _talaqqiPlayer?.stop();
    try {
      final rec = AudioRecorder();
      final ok = await rec.hasPermission();
      if (!ok) {
        await rec.dispose();
        _showSnack(_isId ? 'Izin mikrofon ditolak.' : 'Mic permission denied.');
        return;
      }
      final stream = await rec.startStream(
        const RecordConfig(
          encoder: AudioEncoder.pcm16bits,
          sampleRate: 16000,
          numChannels: 1,
        ),
      );
      _talaqqiRecorder = rec;
      _talaqqiPcm.clear();
      _talaqqiWaveBars = const [];
      _talaqqiUserDurationSec = 0.0;
      _talaqqiRecording = true;
      _talaqqiSub = stream.listen((bytes) {
        if (!_talaqqiRecording || bytes.length < 2) return;
        final aligned = bytes.offsetInBytes % 2 != 0
            ? Uint8List.fromList(bytes)
            : bytes;
        final i16 = Int16List.view(
          aligned.buffer,
          aligned.offsetInBytes,
          aligned.lengthInBytes ~/ 2,
        );
        _talaqqiPcm.addAll(i16);
        if (mounted) {
          setState(() {
            _talaqqiUserDurationSec = _talaqqiPcm.length / 16000.0;
            _talaqqiWaveBars = _computeWaveBars(_talaqqiPcm, 32);
          });
        }
      });
      if (mounted) setState(() {});
    } catch (e) {
      _talaqqiRecording = false;
      _showSnack('Record error: $e');
    }
  }

  Future<void> _stopTalaqqiRecording({required bool keepAudio}) async {
    _talaqqiRecording = false;
    try {
      await _talaqqiSub?.cancel();
    } catch (_) {}
    _talaqqiSub = null;
    final rec = _talaqqiRecorder;
    _talaqqiRecorder = null;
    if (rec != null) {
      try {
        await rec.stop();
        await rec.dispose();
      } catch (_) {}
    }
    if (!keepAudio) {
      _talaqqiPcm.clear();
      _talaqqiWaveBars = const [];
    } else if (_talaqqiPcm.isNotEmpty) {
      _talaqqiUserDurationSec = _talaqqiPcm.length / 16000.0;
      _talaqqiWaveBars = _computeWaveBars(_talaqqiPcm, 32);
    }
    if (mounted) setState(() {});
  }

  List<double> _computeWaveBars(List<int> samples, int count) {
    if (samples.isEmpty) return const [];
    final int step = math.max(1, samples.length ~/ count);
    final List<double> raw = [];
    double maxR = 0.01;
    for (int b = 0; b < count; b++) {
      final int s = b * step;
      if (s >= samples.length) break;
      final int e = b == count - 1
          ? samples.length
          : math.min(samples.length, s + step);
      double sumSq = 0.0;
      for (int i = s; i < e; i++) {
        final double n = samples[i] / 32768.0;
        sumSq += n * n;
      }
      final double rms = math.sqrt(sumSq / math.max(1, e - s));
      if (rms > maxR) maxR = rms;
      raw.add(rms);
    }
    return raw.map((r) => (r / maxR).clamp(0.08, 1.0)).toList(growable: false);
  }

  Uint8List _encodeWav16k(List<int> pcm16) {
    final int dataSize = pcm16.length * 2;
    final ByteData header = ByteData(44);
    header.setUint8(0, 0x52);
    header.setUint8(1, 0x49);
    header.setUint8(2, 0x46);
    header.setUint8(3, 0x46);
    header.setUint32(4, 36 + dataSize, Endian.little);
    header.setUint8(8, 0x57);
    header.setUint8(9, 0x41);
    header.setUint8(10, 0x56);
    header.setUint8(11, 0x45);
    header.setUint8(12, 0x66);
    header.setUint8(13, 0x6D);
    header.setUint8(14, 0x74);
    header.setUint8(15, 0x20);
    header.setUint32(16, 16, Endian.little);
    header.setUint16(20, 1, Endian.little);
    header.setUint16(22, 1, Endian.little);
    header.setUint32(24, 16000, Endian.little);
    header.setUint32(28, 32000, Endian.little);
    header.setUint16(32, 2, Endian.little);
    header.setUint16(34, 16, Endian.little);
    header.setUint8(36, 0x64);
    header.setUint8(37, 0x61);
    header.setUint8(38, 0x74);
    header.setUint8(39, 0x61);
    header.setUint32(40, dataSize, Endian.little);

    final out = Uint8List(44 + dataSize);
    out.setRange(0, 44, header.buffer.asUint8List());
    final bd = ByteData.sublistView(out, 44);
    for (int i = 0; i < pcm16.length; i++) {
      bd.setInt16(i * 2, pcm16[i], Endian.little);
    }
    return out;
  }

  Future<void> _playTalaqqiUserAudio() async {
    if (_talaqqiPcm.isEmpty) return;
    await _quranAudio.stop();
    try {
      final player = _talaqqiPlayer ??= AudioPlayer();
      await player.stop();
      final wav = _encodeWav16k(_talaqqiPcm);
      await player.setAudioSource(_InMemoryWavSource(wav));
      if (mounted) setState(() => _talaqqiPlayingSelf = true);
      await player.play();
    } catch (e) {
      _showSnack('Playback error: $e');
    } finally {
      if (mounted) setState(() => _talaqqiPlayingSelf = false);
    }
  }

  void _showSnack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Widget _buildActivePackBody({
    required int packIndex,
    required bool isDark,
    required Color card,
    required Color fg,
    required Color sub,
  }) {
    switch (packIndex) {
      case 0:
        return _buildCurriculumTab(isDark: isDark, card: card, fg: fg, sub: sub);
      case 1:
        return _buildMakhrajLabTab(isDark: isDark, card: card, fg: fg, sub: sub);
      case 2:
        return const MadHarakatArena();
      case 3:
        return _buildTalaqqiTab(isDark: isDark, card: card, fg: fg, sub: sub);
      case 4:
      default:
        return _buildEarQuizTab(isDark: isDark, card: card, fg: fg, sub: sub);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = AppState.instance.isDarkMode;
    final bg = isDark ? const Color(0xFF07130F) : const Color(0xFFF3FAF8);
    final card = isDark ? const Color(0xFF0E1F19) : Colors.white;
    final fg = isDark ? Colors.white : const Color(0xFF0F172A);
    final sub = isDark ? const Color(0xFF94A3B8) : const Color(0xFF475569);

    final int? activeIdx = _activePackIndex;
    final TajweedPackMeta? activePack =
        activeIdx != null ? kTajweedPacks[activeIdx] : null;
    final int passedExams =
        _examScores.values.where((score) => score >= 70).length;

    return PopScope(
      canPop: activeIdx == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && activeIdx != null) {
          _returnToPackHub();
        }
      },
      child: Scaffold(
        backgroundColor: bg,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          foregroundColor: Colors.white,
          elevation: 0,
          flexibleSpace: Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: activePack != null
                    ? [activePack.colorStart, activePack.colorEnd]
                    : const [Color(0xFF059669), Color(0xFF0EA5E9)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
            ),
          ),
          leading: IconButton(
            icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
            tooltip: activePack != null
                ? (_isId ? 'Kembali ke 5 Pack' : 'Back to 5 Packs')
                : null,
            onPressed: () {
              if (activePack != null) {
                HapticFeedback.selectionClick();
                _returnToPackHub();
              } else {
                Navigator.of(context).pop();
              }
            },
          ),
          title: activePack == null
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _isId ? 'Akademi Tajwid Modern' : 'Modern Tajweed Academy',
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w900,
                        color: Colors.white,
                      ),
                    ),
                    Text(
                      _isId
                          ? '5 Pack Pro • Kurikulum • Makhraj • Mad • Talaqqi • Kuis'
                          : '5 Pro Packs • Lessons • Makhraj • Mad • Talaqqi • Quiz',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 10.5,
                        color: Colors.white.withValues(alpha: 0.88),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                )
              : Row(
                  children: [
                    Text(activePack.emoji, style: const TextStyle(fontSize: 20)),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Pack ${activePack.index + 1} · ${activePack.title(_isId)}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w900,
                              color: Colors.white,
                            ),
                          ),
                          Text(
                            activePack.subtitle(_isId),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 10.5,
                              color: Colors.white.withValues(alpha: 0.88),
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
          actions: [
            if (widget.onOpenAiTajweedMode != null)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () {
                    Navigator.of(context).pop();
                    widget.onOpenAiTajweedMode!();
                  },
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.22),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.35),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.auto_awesome_rounded,
                          size: 15,
                          color: Color(0xFFFDE047),
                        ),
                        const SizedBox(width: 5),
                        Text(
                          _isId ? 'Mushaf AI' : 'AI Mode',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
        body: AnimatedSwitcher(
          duration: const Duration(milliseconds: 280),
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeInCubic,
          transitionBuilder: (child, anim) => FadeTransition(
            opacity: anim,
            child: SlideTransition(
              position: Tween<Offset>(
                begin: const Offset(0, 0.03),
                end: Offset.zero,
              ).animate(anim),
              child: child,
            ),
          ),
          child: activeIdx == null
              ? KeyedSubtree(
                  key: const ValueKey<String>('tajweed_five_pack_hub'),
                  child: TajweedFivePackHub(
                    masteredCount: _masteredIds.length,
                    totalLessons: _lessons.length,
                    passedExamsCount: passedExams,
                    quizScore: _quizScore,
                    quizStreak: _quizStreak,
                    onSelectPack: _openPack,
                    onOpenAiTajweedMode: widget.onOpenAiTajweedMode != null
                        ? () {
                            Navigator.of(context).pop();
                            widget.onOpenAiTajweedMode!();
                          }
                        : null,
                  ),
                )
              : KeyedSubtree(
                  key: ValueKey<int>(activeIdx),
                  child: _buildActivePackBody(
                    packIndex: activeIdx,
                    isDark: isDark,
                    card: card,
                    fg: fg,
                    sub: sub,
                  ),
                ),
        ),
        bottomNavigationBar: activeIdx != null
            ? TajweedFivePackDock(
                activePackIndex: activeIdx,
                onReturnToHub: _returnToPackHub,
                onSelectPack: _openPack,
              )
            : null,
      ),
    );
  }

  Widget _buildCurriculumTab({
    required bool isDark,
    required Color card,
    required Color fg,
    required Color sub,
  }) {
    final levels = [
      ('all', _isId ? 'Semua' : 'All', const Color(0xFF10B981)),
      ('dasar', _isId ? '1. Dasar' : '1. Basic', const Color(0xFF0EA5E9)),
      (
        'menengah',
        _isId ? '2. Menengah' : '2. Intermediate',
        const Color(0xFF10B981)
      ),
      (
        'lanjutan',
        _isId ? '3. Lanjutan' : '3. Advanced',
        const Color(0xFF8B5CF6)
      ),
    ];
    final cats = [
      ('all', _isId ? 'Semua Topik' : 'All Topics'),
      ('dasar', _isId ? 'Fondasi' : 'Basics'),
      ('nun', _isId ? 'Nun Mati' : 'Noon'),
      ('mim', 'Ghunnah/Mim'),
      ('sifat', 'Qalqalah/Ra'),
      ('lam', 'Alif Lam'),
      ('mad', 'Mad 2–6'),
      ('waqaf', 'Waqaf'),
    ];
    final filtered = _lessons.where((l) {
      final okLvl = _selectedLevel == 'all' || l.level == _selectedLevel;
      final okCat = _selectedCat == 'all' || l.categoryId == _selectedCat;
      return okLvl && okCat;
    }).toList();
    final double progress =
        _lessons.isEmpty ? 0.0 : _masteredIds.length / _lessons.length;

    int countLevelTotal(String lvl) =>
        _lessons.where((l) => l.level == lvl).length;
    int countLevelDone(String lvl) => _lessons
        .where((l) => l.level == lvl && _masteredIds.contains(l.id))
        .length;

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
      children: [
        // Mastery summary banner with 3-Level Progress Strip
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: isDark
                  ? const [Color(0xFF064E3B), Color(0xFF0F2922)]
                  : const [Color(0xFFECFDF5), Color(0xFFD1FAE5)],
            ),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: const Color(0xFF10B981).withValues(alpha: 0.35),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.workspace_premium_rounded,
                      color: Color(0xFF10B981), size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _isId
                          ? 'Kurikulum 3 Tingkat: ${_masteredIds.length}/${_lessons.length} Bab Lulus'
                          : '3-Tier Curriculum: ${_masteredIds.length}/${_lessons.length} Passed',
                      style: TextStyle(
                        color: fg,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: LinearProgressIndicator(
                  value: progress,
                  minHeight: 7,
                  backgroundColor: fg.withValues(alpha: 0.1),
                  valueColor:
                      const AlwaysStoppedAnimation<Color>(Color(0xFF10B981)),
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  for (final (lvlId, label, col) in [
                    ('dasar', _isId ? 'Dasar' : 'Basic', const Color(0xFF0EA5E9)),
                    (
                      'menengah',
                      _isId ? 'Menengah' : 'Interm.',
                      const Color(0xFF10B981)
                    ),
                    (
                      'lanjutan',
                      _isId ? 'Lanjutan' : 'Adv.',
                      const Color(0xFF8B5CF6)
                    ),
                  ])
                    Expanded(
                      child: Container(
                        margin: const EdgeInsets.symmetric(horizontal: 3),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: col.withValues(alpha: isDark ? 0.16 : 0.12),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: col.withValues(alpha: 0.3)),
                        ),
                        child: Column(
                          children: [
                            Text(
                              label,
                              style: TextStyle(
                                color: col,
                                fontSize: 10.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            Text(
                              '${countLevelDone(lvlId)}/${countLevelTotal(lvlId)}',
                              style: TextStyle(
                                color: fg,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),

        // Zen Flashcard Drill Spotlight (Tanwin Dasar — نُوحٌ style)
        Builder(
          builder: (_) {
            final tanwinDeck =
                TajweedDrillCatalog.deckForLesson('tanwin_basic')!;
            final done = tanwinDeck.cards
                .where((c) => _drilledCardIds.contains(c.id))
                .length;
            return InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: () => unawaited(_openDrillDeck(tanwinDeck)),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFF063242), Color(0xFF094B63)],
                    begin: Alignment.centerLeft,
                    end: Alignment.centerRight,
                  ),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: const Color(0xFFFF8A00).withValues(alpha: 0.45),
                  ),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 52,
                      height: 52,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(13),
                      ),
                      alignment: Alignment.center,
                      child: const Directionality(
                        textDirection: TextDirection.rtl,
                        child: Text.rich(
                          TextSpan(
                            style: TextStyle(
                              fontFamily: 'AmiriQuran',
                              fontFamilyFallback: ['HafsSmart'],
                              fontSize: 22,
                              color: Colors.white,
                            ),
                            children: [
                              TextSpan(text: 'نُو'),
                              TextSpan(
                                text: 'حٌ',
                                style: TextStyle(color: Color(0xFFFF8A00)),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _isId
                                ? 'Kartu Fokus Tanwin & Lafal (Zen Drill)'
                                : 'Zen Tanween & Pronunciation Cards',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 13.5,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            _isId
                                ? 'Sorot huruf target • Audio Qori • Rekam & Cek AI ($done/${tanwinDeck.cards.length})'
                                : 'Partial letter highlight • Qori Audio • Mic AI ($done/${tanwinDeck.cards.length})',
                            style: const TextStyle(
                              color: Colors.white70,
                              fontSize: 11.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Icon(
                      Icons.play_circle_filled_rounded,
                      color: Color(0xFFFF8A00),
                      size: 32,
                    ),
                  ],
                ),
              ),
            );
          },
        ),
        const SizedBox(height: 10),

        // 3-Level Selector Chips
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final (lvlId, label, col) in levels)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(
                    selected: _selectedLevel == lvlId,
                    label: Text(label),
                    selectedColor: col,
                    labelStyle: TextStyle(
                      color: _selectedLevel == lvlId ? Colors.white : fg,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w900,
                    ),
                    onSelected: (_) {
                      HapticFeedback.selectionClick();
                      setState(() {
                        _selectedLevel = lvlId;
                        _selectedCat = 'all';
                      });
                    },
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 4),
        // Topic sub-filter chips
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final (id, label) in cats)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: FilterChip(
                    selected: _selectedCat == id,
                    label: Text(label),
                    selectedColor: const Color(0xFF10B981).withValues(alpha: 0.2),
                    checkmarkColor: const Color(0xFF10B981),
                    labelStyle: TextStyle(
                      color: _selectedCat == id
                          ? const Color(0xFF10B981)
                          : sub,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                    onSelected: (_) => setState(() => _selectedCat = id),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        for (final lesson in filtered)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Builder(
              builder: (_) {
                final (lvlId, lvlEn, lvlCol) = _levelMeta(lesson.level);
                final int? bestExam = _examScores[lesson.id];
                final bool examPassed = (bestExam ?? 0) >= 80;
                final deck = TajweedDrillCatalog.deckForLesson(lesson.id);
                final int drilled = deck == null
                    ? 0
                    : deck.cards
                        .where((c) => _drilledCardIds.contains(c.id))
                        .length;
                return Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: card,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: examPassed
                          ? const Color(0xFF10B981).withValues(alpha: 0.55)
                          : lesson.color.withValues(alpha: 0.35),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Level tag + Exam Pass Badge + Mastered toggle
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: lvlCol.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              _isId ? lvlId : lvlEn,
                              style: TextStyle(
                                color: lvlCol,
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          if (bestExam != null) ...[
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: (examPassed
                                        ? const Color(0xFF10B981)
                                        : const Color(0xFFF59E0B))
                                    .withValues(alpha: 0.16),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                examPassed
                                    ? '${_isId ? "Lulus" : "Passed"} $bestExam% ✓'
                                    : '${_isId ? "Tes" : "Exam"} $bestExam%',
                                style: TextStyle(
                                  color: examPassed
                                      ? const Color(0xFF10B981)
                                      : const Color(0xFFF59E0B),
                                  fontSize: 10,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                            ),
                          ],
                          const Spacer(),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            tooltip: _isId ? 'Tandai Paham' : 'Mark Mastered',
                            onPressed: () => _toggleMastered(lesson.id),
                            icon: Icon(
                              _masteredIds.contains(lesson.id)
                                  ? Icons.check_circle_rounded
                                  : Icons.check_circle_outline_rounded,
                              color: _masteredIds.contains(lesson.id)
                                  ? const Color(0xFF10B981)
                                  : sub,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Flexible(
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 9, vertical: 4),
                              decoration: BoxDecoration(
                                color: lesson.color.withValues(alpha: 0.16),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                _isId ? lesson.titleId : lesson.titleEn,
                                style: TextStyle(
                                  color: lesson.color,
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            lesson.titleAr,
                            textDirection: TextDirection.rtl,
                            style: TextStyle(
                              fontFamily: 'HafsSmart',
                              color: fg,
                              fontSize: 15.5,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(
                          color: fg.withValues(alpha: 0.05),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          '${_isId ? "Rumus" : "Rule"}: ${lesson.formula}',
                          style: TextStyle(
                            color: fg,
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        _isId ? lesson.descId : lesson.descEn,
                        style: TextStyle(color: sub, fontSize: 12, height: 1.4),
                      ),
                      const SizedBox(height: 10),
                      // Example box + Qori audio + 3-Step Flow (Kartu Fokus -> Tes Bab -> Talaqqi/Kitabah)
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 10),
                        decoration: BoxDecoration(
                          color: lesson.color.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        lesson.exampleAr,
                                        textDirection: TextDirection.rtl,
                                        style: TextStyle(
                                          fontFamily: 'AmiriQuran',
                                          fontFamilyFallback: const [
                                            'HafsSmart'
                                          ],
                                          color: fg,
                                          fontSize: 24,
                                        ),
                                      ),
                                      Text(
                                        lesson.exampleRef,
                                        style: TextStyle(
                                            color: sub, fontSize: 10.5),
                                      ),
                                    ],
                                  ),
                                ),
                                FilledButton.icon(
                                  style: FilledButton.styleFrom(
                                    backgroundColor: lesson.color,
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 10, vertical: 8),
                                  ),
                                  onPressed: () => _playLessonAudio(lesson),
                                  icon: const Icon(Icons.volume_up_rounded,
                                      size: 16),
                                  label: Text(
                                    _isId ? 'Qori' : 'Listen',
                                    style: const TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w800),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: [
                                if (deck != null)
                                  FilledButton.tonalIcon(
                                    style: FilledButton.styleFrom(
                                      backgroundColor:
                                          lesson.color.withValues(alpha: 0.16),
                                      foregroundColor: lesson.color,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 6,
                                      ),
                                      minimumSize: Size.zero,
                                      tapTargetSize:
                                          MaterialTapTargetSize.shrinkWrap,
                                    ),
                                    onPressed: () =>
                                        unawaited(_openDrillDeck(deck)),
                                    icon: const Icon(Icons.style_rounded,
                                        size: 15),
                                    label: Text(
                                      '${_isId ? "Kartu Fokus" : "Zen Cards"} $drilled/${deck.cards.length}',
                                      style: const TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                if (deck != null)
                                  FilledButton.tonalIcon(
                                    style: FilledButton.styleFrom(
                                      backgroundColor: (examPassed
                                              ? const Color(0xFF10B981)
                                              : const Color(0xFFF59E0B))
                                          .withValues(alpha: 0.18),
                                      foregroundColor: examPassed
                                          ? const Color(0xFF10B981)
                                          : const Color(0xFFD97706),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 6,
                                      ),
                                      minimumSize: Size.zero,
                                      tapTargetSize:
                                          MaterialTapTargetSize.shrinkWrap,
                                    ),
                                    onPressed: () =>
                                        unawaited(_openChapterExam(lesson)),
                                    icon: Icon(
                                      examPassed
                                          ? Icons.verified_rounded
                                          : Icons.quiz_rounded,
                                      size: 15,
                                    ),
                                    label: Text(
                                      examPassed
                                          ? '${_isId ? "Tes Bab" : "Exam"} $bestExam%'
                                          : (_isId ? 'Tes Bab' : 'Chapter Exam'),
                                      style: const TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                OutlinedButton.icon(
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: lesson.color,
                                    side: BorderSide(
                                      color:
                                          lesson.color.withValues(alpha: 0.35),
                                    ),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 9,
                                      vertical: 6,
                                    ),
                                    minimumSize: Size.zero,
                                    tapTargetSize:
                                        MaterialTapTargetSize.shrinkWrap,
                                  ),
                                  onPressed: () {
                                    final idx = _lessons.indexOf(lesson);
                                    setState(() {
                                      _talaqqiLessonIdx = idx;
                                      _activePackIndex = 3;
                                    });
                                  },
                                  icon: const Icon(Icons.mic_rounded, size: 15),
                                  label: const Text(
                                    'Talaqqi A/B',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                                OutlinedButton.icon(
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: lesson.color,
                                    side: BorderSide(
                                      color:
                                          lesson.color.withValues(alpha: 0.35),
                                    ),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 9,
                                      vertical: 6,
                                    ),
                                    minimumSize: Size.zero,
                                    tapTargetSize:
                                        MaterialTapTargetSize.shrinkWrap,
                                  ),
                                  onPressed: () {
                                    unawaited(KitabahCanvasScreen.show(
                                      context,
                                      controller: widget.controller,
                                      initialSurah: lesson.surah,
                                      initialAyah: lesson.ayah,
                                    ));
                                  },
                                  icon:
                                      const Icon(Icons.draw_rounded, size: 15),
                                  label: Text(
                                    _isId ? 'Kitabah' : 'Write',
                                    style: const TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
      ],
    );
  }

  Widget _buildMakhrajLabTab({
    required bool isDark,
    required Color card,
    required Color fg,
    required Color sub,
  }) {
    final _MinimalPair? activePair = _activePairId == null
        ? null
        : _minimalPairs.firstWhere(
            (p) => p.id == _activePairId,
            orElse: () => _minimalPairs.first,
          );

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
      children: [
        // Dual-View Interactive Makhraj Atlas (Sagittal Head + Top-Down Tongue + 5 Grouped Zones)
        TajweedMakhrajAtlas(
          selectedEntryId: _selectedMakhrajEntryId,
          onSelectEntry: (entry) {
            setState(() {
              _selectedMakhrajEntryId = entry.id;
              if (entry.pairId != _activePairId) {
                _activePairId = entry.pairId;
              }
            });
          },
          onOpenPair: (pairId) {
            HapticFeedback.selectionClick();
            setState(() => _activePairId = pairId);
          },
        ),

        // Minimal Pairs Section (Confusable Twins Comparison)
        Text(
          _isId
              ? 'Pasangan Huruf Mirip (Minimal Pairs)'
              : 'Confusable Letter Pairs (Minimal Pairs)',
          style: TextStyle(
            color: fg,
            fontSize: 13.5,
            fontWeight: FontWeight.w900,
          ),
        ),
        const SizedBox(height: 6),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final pair in _minimalPairs)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(
                    selected: _activePairId == pair.id,
                    label: Text(_isId ? pair.labelId : pair.labelEn),
                    selectedColor: const Color(0xFF0EA5E9),
                    labelStyle: TextStyle(
                      color: _activePairId == pair.id ? Colors.white : fg,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w800,
                    ),
                    onSelected: (_) {
                      HapticFeedback.selectionClick();
                      final entryA = TajweedMakhrajAtlas.byChar(pair.letterA);
                      setState(() {
                        _activePairId = pair.id;
                        _selectedMakhrajEntryId = entryA.id;
                      });
                    },
                  ),
                ),
            ],
          ),
        ),
        if (activePair != null) ...[
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: card,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: const Color(0xFF0EA5E9).withValues(alpha: 0.4),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _isId ? activePair.tipId : activePair.tipEn,
                  style: TextStyle(color: sub, fontSize: 12, height: 1.4),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () {
                          final e = TajweedMakhrajAtlas.byChar(activePair.letterA);
                          setState(() => _selectedMakhrajEntryId = e.id);
                          unawaited(_iqroAudio.playMakhrajAsset(
                            e.audioAssetPath,
                            fallbackArabic: e.speakText,
                          ));
                        },
                        icon: const Icon(Icons.volume_up_rounded, size: 17),
                        label: Text(
                          '${activePair.letterA}  ${TajweedMakhrajAtlas.byChar(activePair.letterA).name}',
                          style: const TextStyle(fontWeight: FontWeight.w900),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () {
                          final e = TajweedMakhrajAtlas.byChar(activePair.letterB);
                          setState(() => _selectedMakhrajEntryId = e.id);
                          unawaited(_iqroAudio.playMakhrajAsset(
                            e.audioAssetPath,
                            fallbackArabic: e.speakText,
                          ));
                        },
                        icon: const Icon(Icons.volume_up_rounded, size: 17),
                        label: Text(
                          '${activePair.letterB}  ${TajweedMakhrajAtlas.byChar(activePair.letterB).name}',
                          style: const TextStyle(fontWeight: FontWeight.w900),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildTalaqqiTab({
    required bool isDark,
    required Color card,
    required Color fg,
    required Color sub,
  }) {
    final lesson = _lessons[_talaqqiLessonIdx.clamp(0, _lessons.length - 1)];

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
      children: [
        // Lesson picker dropdown
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          decoration: BoxDecoration(
            color: card,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: fg.withValues(alpha: 0.12)),
          ),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<int>(
              value: _talaqqiLessonIdx,
              isExpanded: true,
              dropdownColor: card,
              style: TextStyle(color: fg, fontSize: 13, fontWeight: FontWeight.w800),
              items: List.generate(_lessons.length, (i) {
                final l = _lessons[i];
                return DropdownMenuItem(
                  value: i,
                  child: Text('${i + 1}. ${l.titleId} — ${l.exampleRef}'),
                );
              }),
              onChanged: (v) {
                if (v != null) {
                  setState(() {
                    _talaqqiLessonIdx = v;
                    _talaqqiPcm.clear();
                    _talaqqiWaveBars = const [];
                    _talaqqiUserDurationSec = 0.0;
                  });
                }
              },
            ),
          ),
        ),
        const SizedBox(height: 12),

        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: card,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: lesson.color.withValues(alpha: 0.45)),
          ),
          child: Column(
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: lesson.color.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '${lesson.titleId} • ${lesson.formula}',
                  style: TextStyle(
                    color: lesson.color,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                lesson.exampleAr,
                textDirection: TextDirection.rtl,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: 'AmiriQuran',
                  fontFamilyFallback: const ['HafsSmart'],
                  color: fg,
                  fontSize: 36,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                _isId ? lesson.descId : lesson.descEn,
                textAlign: TextAlign.center,
                style: TextStyle(color: sub, fontSize: 12),
              ),
              const SizedBox(height: 16),

              // Step 1 & 2 buttons: Listen Qori (A) -> Record Self (B)
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                      onPressed: () => _playLessonAudio(lesson),
                      icon: const Icon(Icons.volume_up_rounded),
                      label: Text(
                        _isId ? '1. Putar Qori (A)' : '1. Play Qari (A)',
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: _talaqqiRecording
                            ? const Color(0xFFEF4444)
                            : const Color(0xFF10B981),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                      onPressed: _toggleTalaqqiRecord,
                      icon: Icon(_talaqqiRecording
                          ? Icons.stop_rounded
                          : Icons.mic_rounded),
                      label: Text(
                        _talaqqiRecording
                            ? (_isId ? 'Stop Rekam' : 'Stop Rec')
                            : (_isId ? '2. Rekam Saya (B)' : '2. Record (B)'),
                        style: const TextStyle(fontWeight: FontWeight.w900),
                      ),
                    ),
                  ),
                ],
              ),

              if (_talaqqiWaveBars.isNotEmpty) ...[
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: fg.withValues(alpha: 0.05),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Column(
                    children: [
                      SizedBox(
                        height: 46,
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            for (final h in _talaqqiWaveBars)
                              Expanded(
                                child: Container(
                                  margin: const EdgeInsets.symmetric(
                                      horizontal: 1.5),
                                  height: 8 + h * 34,
                                  decoration: BoxDecoration(
                                    color: _talaqqiRecording
                                        ? const Color(0xFFEF4444)
                                        : const Color(0xFF10B981),
                                    borderRadius: BorderRadius.circular(99),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Text(
                            '${_isId ? "Durasi Anda" : "Your Duration"}: ${_talaqqiUserDurationSec.toStringAsFixed(1)}s',
                            style: TextStyle(
                                color: sub,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700),
                          ),
                          const Spacer(),
                          FilledButton.icon(
                            style: FilledButton.styleFrom(
                              backgroundColor: const Color(0xFF0EA5E9),
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 12, vertical: 8),
                            ),
                            onPressed: _talaqqiRecording
                                ? null
                                : _playTalaqqiUserAudio,
                            icon: Icon(
                              _talaqqiPlayingSelf
                                  ? Icons.graphic_eq_rounded
                                  : Icons.play_arrow_rounded,
                              size: 18,
                            ),
                            label: Text(
                              _isId ? 'Putar Suara Saya (B)' : 'Play Mine (B)',
                              style: const TextStyle(
                                  fontSize: 12, fontWeight: FontWeight.w800),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildEarQuizTab({
    required bool isDark,
    required Color card,
    required Color fg,
    required Color sub,
  }) {
    final q = _quizBank[_quizIdx % _quizBank.length];
    final bool answered = _quizPickedId != null;
    final bool isCorrect = _quizPickedId == q.correctRuleId;

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
      children: [
        // Scoreboard
        Row(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: const Color(0xFF10B981).withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                '${_isId ? "Skor" : "Score"}: $_quizScore  •  Streak: $_quizStreak',
                style: const TextStyle(
                  color: Color(0xFF10B981),
                  fontSize: 12,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
            const Spacer(),
            Text(
              '${_quizIdx + 1}/${_quizBank.length}',
              style: TextStyle(color: sub, fontWeight: FontWeight.w800),
            ),
          ],
        ),
        const SizedBox(height: 12),

        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: card,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: fg.withValues(alpha: 0.10)),
          ),
          child: Column(
            children: [
              Text(
                _isId
                    ? 'Dengarkan potongan ayat ini & tebak hukum Tajwid utamanya:'
                    : 'Listen to this snippet and identify the main Tajweed rule:',
                textAlign: TextAlign.center,
                style: TextStyle(
                    color: sub, fontSize: 12.5, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 12),
              Text(
                q.promptAr,
                textDirection: TextDirection.rtl,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: 'AmiriQuran',
                  fontFamilyFallback: const ['HafsSmart'],
                  color: fg,
                  fontSize: 34,
                ),
              ),
              Text(q.ref, style: TextStyle(color: sub, fontSize: 11)),
              const SizedBox(height: 12),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF10B981),
                ),
                onPressed: () {
                  unawaited(_quranAudio.playWord(
                    surah: q.surah,
                    ayah: q.ayah,
                    wordIndex: q.startWord,
                    endWordIndex: q.endWord,
                  ));
                },
                icon: const Icon(Icons.volume_up_rounded),
                label: Text(_isId ? 'Putar Audio Qori' : 'Play Qari Audio'),
              ),
              const SizedBox(height: 16),

              for (final optId in q.optionIds)
                Builder(builder: (_) {
                  final lesson = _lessons.firstWhere(
                    (l) => l.id == optId,
                    orElse: () => _lessons.first,
                  );
                  final bool pickedThis = _quizPickedId == optId;
                  final bool rightOpt = optId == q.correctRuleId;
                  Color borderCol = fg.withValues(alpha: 0.14);
                  Color fillCol = Colors.transparent;
                  if (answered) {
                    if (rightOpt) {
                      borderCol = const Color(0xFF10B981);
                      fillCol = const Color(0xFF10B981).withValues(alpha: 0.16);
                    } else if (pickedThis) {
                      borderCol = const Color(0xFFEF4444);
                      fillCol = const Color(0xFFEF4444).withValues(alpha: 0.16);
                    }
                  }
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: answered
                          ? null
                          : () {
                              HapticFeedback.selectionClick();
                              setState(() {
                                _quizPickedId = optId;
                                if (optId == q.correctRuleId) {
                                  _quizScore += 10;
                                  _quizStreak++;
                                } else {
                                  _quizStreak = 0;
                                }
                              });
                            },
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 12),
                        decoration: BoxDecoration(
                          color: fillCol,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: borderCol, width: 1.4),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                _isId ? lesson.titleId : lesson.titleEn,
                                style: TextStyle(
                                  color: fg,
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                            Text(
                              lesson.formula,
                              style: TextStyle(color: sub, fontSize: 11),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                }),

              if (answered) ...[
                const SizedBox(height: 8),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: (isCorrect
                            ? const Color(0xFF10B981)
                            : const Color(0xFFF59E0B))
                        .withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    _isId ? q.explanationId : q.explanationEn,
                    style: TextStyle(
                        color: fg, fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: () {
                    setState(() {
                      _quizIdx = (_quizIdx + 1) % _quizBank.length;
                      _quizPickedId = null;
                    });
                  },
                  icon: const Icon(Icons.arrow_forward_rounded),
                  label: Text(_isId ? 'Soal Berikutnya' : 'Next Question'),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

// ignore: experimental_member_use
class _InMemoryWavSource extends StreamAudioSource {
  final Uint8List _buffer;
  _InMemoryWavSource(this._buffer) : super(tag: 'talaqqi_clip');

  @override
  // ignore: experimental_member_use
  Future<StreamAudioResponse> request([int? start, int? end]) async {
    start ??= 0;
    end ??= _buffer.length;
    // ignore: experimental_member_use
    return StreamAudioResponse(
      sourceLength: _buffer.length,
      contentLength: end - start,
      offset: start,
      stream: Stream.value(_buffer.sublist(start, end)),
      contentType: 'audio/wav',
    );
  }
}
