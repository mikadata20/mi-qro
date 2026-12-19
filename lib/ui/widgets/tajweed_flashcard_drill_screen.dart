import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';
import 'package:record/record.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../audio/quran_audio_service.dart';
import '../../core/app_state.dart';
import '../../iqro/iqro_audio_service.dart';

/// A single focused Arabic word/phrase card with partial-letter Tajwid highlighting.
class TajweedDrillCard {
  final String id;
  final String prefixAr;
  final String focusAr;
  final String suffixAr;
  final String latin;
  final String ref;
  final String tipId;
  final String tipEn;

  /// Optional target elongation in harakat (2.0 for Ghunnah/Mad Thabi'i, 4.5 for
  /// Mad Wajib/Jaiz, 6.0 for Mad Lazim). Null for short/non-elongated rules.
  final double? targetHarakat;

  /// Optional Quran word-audio coordinates for real Qori playback.
  final int? surah;
  final int? ayah;
  final int? startWord;
  final int? endWord;

  const TajweedDrillCard({
    required this.id,
    required this.prefixAr,
    required this.focusAr,
    this.suffixAr = '',
    required this.latin,
    required this.ref,
    required this.tipId,
    required this.tipEn,
    this.targetHarakat,
    this.surah,
    this.ayah,
    this.startWord,
    this.endWord,
  });

  String get fullArabic => '$prefixAr$focusAr$suffixAr';
}

class TajweedDrillDeck {
  final String lessonId;
  final String titleId;
  final String titleEn;
  final String titleAr;
  final String formula;
  final Color highlightColor;
  final List<TajweedDrillCard> cards;

  const TajweedDrillDeck({
    required this.lessonId,
    required this.titleId,
    required this.titleEn,
    required this.titleAr,
    required this.formula,
    required this.highlightColor,
    required this.cards,
  });
}

/// Curated multi-card drill banks for every Tajwid topic (90+ authentic cards).
class TajweedDrillCatalog {
  TajweedDrillCatalog._();

  static const String _prefsKey = 'tajweed_drill_practiced_v1';

  static Future<Set<String>> loadPracticedCardIds() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return (prefs.getStringList(_prefsKey) ?? const []).toSet();
    } catch (_) {
      return {};
    }
  }

  static Future<void> savePracticedCardId(String cardId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final set = (prefs.getStringList(_prefsKey) ?? const []).toSet();
      if (set.add(cardId)) {
        await prefs.setStringList(_prefsKey, set.toList());
      }
    } catch (_) {}
  }

  static const Map<String, TajweedDrillDeck> decks = {
    'tanwin_basic': TajweedDrillDeck(
      lessonId: 'tanwin_basic',
      titleId: 'Tanwin (ـً ـٍ ـٌ)',
      titleEn: 'Tanween (ـً ـٍ ـٌ)',
      titleAr: 'تَنْوِينٌ',
      formula: 'ـً (an)  •  ـٍ (in)  •  ـٌ (un)',
      highlightColor: Color(0xFFFF8A00),
      cards: [
        TajweedDrillCard(
          id: 'tanwin_1',
          prefixAr: 'نُو',
          focusAr: 'حٌ',
          latin: 'nuu-hun',
          ref: 'Hud 11:45',
          tipId: 'Dhammatain (ـٌ) pada huruf Ha pedas (حٌ) dibaca jelas berakhiran bunyi "-un": nuu-hun.',
          tipEn: 'Dhammatain (ـٌ) on sharp Ha (حٌ) ends with a clear "-un" sound: nuu-hun.',
        ),
        TajweedDrillCard(
          id: 'tanwin_2',
          prefixAr: 'عَلِي',
          focusAr: 'مٌ',
          latin: "'alii-mun",
          ref: 'Al-Baqarah 2:29',
          tipId: 'Mim berharakat dhammatain (مٌ) dibaca "-mun" dengan dua bibir menutup lalu membuka ke bunyi nun.',
          tipEn: 'Meem with dhammatain (مٌ) reads "-mun" cleanly.',
        ),
        TajweedDrillCard(
          id: 'tanwin_3',
          prefixAr: 'غَفُو',
          focusAr: 'رًا',
          latin: 'ghafuu-ran',
          ref: 'Al-Furqan 25:70',
          tipId: 'Fathatain (ـً) pada Ra dibaca tebal "-ran" (dan dibaca panjang 2 harakat "-raa" jika waqaf / Mad Iwadh).',
          tipEn: 'Fathatain (ـً) on Ra reads heavy "-ran" (or 2-count "-raa" when stopping).',
        ),
        TajweedDrillCard(
          id: 'tanwin_4',
          prefixAr: 'رَحِي',
          focusAr: 'مٍ',
          latin: 'rahii-min',
          ref: 'Yasin 36:58',
          tipId: 'Kasratain (ـٍ) pada Mim (مٍ) dibaca "-min" secara jernih dan ringan.',
          tipEn: 'Kasratain (ـٍ) on Meem (مٍ) ends cleanly with "-min".',
        ),
        TajweedDrillCard(
          id: 'tanwin_5',
          prefixAr: 'سَمِي',
          focusAr: 'عٌ',
          latin: "samii-'un",
          ref: 'Al-Baqarah 2:181',
          tipId: 'Pastikan makhraj \'Ain (عٌ) keluar dari tengah tenggorokan sebelum bunyi tanwin "-un".',
          tipEn: 'Articulate \'Ayn (عٌ) clearly from the middle throat before the "-un" ending.',
        ),
        TajweedDrillCard(
          id: 'tanwin_6',
          prefixAr: 'حَكِي',
          focusAr: 'مًا',
          latin: 'hakii-man',
          ref: 'An-Nisa 4:11',
          tipId: 'Fathatain (مًا) saat washal dibaca "-man", saat berhenti dibaca panjang 2 harakat "-maa".',
          tipEn: 'Fathatain (مًا) reads "-man" continuously, or 2-count "-maa" on pause.',
        ),
        TajweedDrillCard(
          id: 'tanwin_7',
          prefixAr: 'كَرِي',
          focusAr: 'مٍ',
          latin: 'karii-min',
          ref: 'Ad-Dukhan 44:17',
          tipId: 'Kasratain (مٍ) dibaca "-min" dengan rahang turun jelas pada kasrah.',
          tipEn: 'Kasratain (مٍ) reads "-min" with crisp kasrah vowel clarity.',
        ),
        TajweedDrillCard(
          id: 'tanwin_8',
          prefixAr: 'أَحَ',
          focusAr: 'دٌ',
          latin: 'aha-dun',
          ref: 'Al-Ikhlas 112:1',
          surah: 112,
          ayah: 1,
          startWord: 3,
          endWord: 3,
          tipId: 'Dal dhammatain (دٌ) dibaca "-dun" saat washal, dan memantul (Qalqalah) saat waqaf "ahad".',
          tipEn: 'Dal with dhammatain (دٌ) reads "-dun" continuously, or bounces "ahad" when stopping.',
        ),
      ],
    ),

    'izhar_halqi': TajweedDrillDeck(
      lessonId: 'izhar_halqi',
      titleId: 'Izhar Halqi',
      titleEn: 'Izhar Halqi',
      titleAr: 'إِظْهَارٌ حَلْقِيٌّ',
      formula: 'نْ / ً ٍ ٌ  +  ء هـ ع ح غ خ',
      highlightColor: Color(0xFF38BDF8),
      cards: [
        TajweedDrillCard(
          id: 'izhar_1',
          prefixAr: 'مَ',
          focusAr: 'نْ خَ',
          suffixAr: 'شِيَ',
          latin: 'man khasyiya',
          ref: 'Al-Bayyinah 98:8',
          surah: 98,
          ayah: 8,
          startWord: 14,
          endWord: 15,
          tipId: 'Nun sukun bertemu Kha (خ): baca "man" tegas & jelas tanpa menahan dengung.',
          tipEn: 'Noon Sakinah before Kha (خ): pronounce "man" clearly with zero extra nasal hold.',
        ),
        TajweedDrillCard(
          id: 'izhar_2',
          prefixAr: 'أَ',
          focusAr: 'نْعَ',
          suffixAr: 'مْتَ',
          latin: "an-'amta",
          ref: 'Al-Fatihah 1:7',
          surah: 1,
          ayah: 7,
          startWord: 2,
          endWord: 2,
          tipId: 'Nun sukun bertemu \'Ain (ع) dalam 1 kata: bunyi "n" jelas dan langsung masuk ke \'Ain.',
          tipEn: 'Noon Sakinah before \'Ayn (ع) in one word: clear "n" straight into \'Ayn.',
        ),
        TajweedDrillCard(
          id: 'izhar_3',
          prefixAr: 'مِ',
          focusAr: 'نْ خَ',
          suffixAr: 'وْفٍ',
          latin: 'min khaufin',
          ref: 'Quraisy 106:4',
          surah: 106,
          ayah: 4,
          startWord: 7,
          endWord: 8,
          tipId: 'Nun sukun bertemu Kha (خ): ujung lidah menyentuh gusi atas dengan tegas, tidak didengungkan.',
          tipEn: 'Noon Sakinah before Kha (خ): crisp tongue-tip contact, no nasal stretch.',
        ),
        TajweedDrillCard(
          id: 'izhar_4',
          prefixAr: 'فَصَلِّ لِرَبِّكَ وَٱ',
          focusAr: 'نْحَ',
          suffixAr: 'رْ',
          latin: 'wan-har',
          ref: 'Al-Kautsar 108:2',
          surah: 108,
          ayah: 2,
          startWord: 2,
          endWord: 2,
          tipId: 'Nun sukun bertemu Ha pedas (ح): bunyi "n" dibaca putus jelas lalu alirkan huruf ح yang bersih.',
          tipEn: 'Noon Sakinah before sharp Ha (ح): crisp "n" followed by clean pharyngeal Ha.',
        ),
        TajweedDrillCard(
          id: 'izhar_5',
          prefixAr: 'كُفُوً',
          focusAr: 'ا أَ',
          suffixAr: 'حَدٌ',
          latin: 'kufuwan ahad',
          ref: 'Al-Ikhlas 112:4',
          surah: 112,
          ayah: 4,
          startWord: 3,
          endWord: 4,
          tipId: 'Tanwin fathatain bertemu Hamzah (أ): baca "kufuwan" jelas lalu lanjut "ahad" tanpa dengung.',
          tipEn: 'Tanween before Hamzah (أ): pronounce "kufuwan" clearly before "ahad".',
        ),
        TajweedDrillCard(
          id: 'izhar_6',
          prefixAr: 'سَلَٰ',
          focusAr: 'مٌ هِ',
          suffixAr: 'يَ',
          latin: 'salaamun hiya',
          ref: 'Al-Qadr 97:5',
          surah: 97,
          ayah: 5,
          startWord: 0,
          endWord: 1,
          tipId: 'Dhammatain bertemu Ha besar (هـ): bunyi "-mun" dibaca terang tanpa ditahan.',
          tipEn: 'Dhammatain before Ha (هـ): pronounce "-mun" clearly without holding.',
        ),
      ],
    ),

    'idgham_bighunnah': TajweedDrillDeck(
      lessonId: 'idgham_bighunnah',
      titleId: 'Idgham Bighunnah',
      titleEn: 'Idgham Bi Ghunnah',
      titleAr: 'إِدْغَامٌ بِغُنَّةٍ',
      formula: 'نْ / ً ٍ ٌ  +  ي ن م و  (2 Harakat)',
      highlightColor: Color(0xFFEC4899),
      cards: [
        TajweedDrillCard(
          id: 'idg_bi_1',
          prefixAr: 'فَمَ',
          focusAr: 'ن يَ',
          suffixAr: 'عْمَلْ',
          latin: "famay-ya'mal",
          ref: 'Az-Zalzalah 99:7',
          surah: 99,
          ayah: 7,
          startWord: 0,
          endWord: 1,
          targetHarakat: 2.0,
          tipId: 'Nun sukun melebur ke Ya (ي) disertai dengung hidung 2 harakat: "famay-ya\'mal".',
          tipEn: 'Merge Noon into Ya (ي) with 2 counts of nasal resonance: "famay-ya\'mal".',
        ),
        TajweedDrillCard(
          id: 'idg_bi_2',
          prefixAr: 'لَهَ',
          focusAr: 'بٍ وَ',
          suffixAr: 'تَبَّ',
          latin: 'lahabiw-watab',
          ref: 'Al-Masad 111:1',
          surah: 111,
          ayah: 1,
          startWord: 4,
          endWord: 5,
          targetHarakat: 2.0,
          tipId: 'Kasratain bertemu Waw (و): lebur ke Waw dengan bibir membulat & dengung 2 harakat.',
          tipEn: 'Kasratain before Waw (و): merge smoothly into Waw with 2-count nasalization.',
        ),
        TajweedDrillCard(
          id: 'idg_bi_3',
          prefixAr: 'مِ',
          focusAr: 'ن مَّ',
          suffixAr: 'سَدٍ',
          latin: 'mim-masad',
          ref: 'Al-Masad 111:5',
          surah: 111,
          ayah: 5,
          startWord: 3,
          endWord: 4,
          targetHarakat: 2.0,
          tipId: 'Nun sukun bertemu Mim (م): langsung rapatkan bibir menjadi "mim-masad" ditahan 2 harakat.',
          tipEn: 'Noon Sakinah before Meem (م): close lips cleanly for 2 counts: "mim-masad".',
        ),
        TajweedDrillCard(
          id: 'idg_bi_4',
          prefixAr: 'خَيْ',
          focusAr: 'رًا يَ',
          suffixAr: 'رَهُ',
          latin: 'khairay-yarah',
          ref: 'Az-Zalzalah 99:7',
          surah: 99,
          ayah: 7,
          startWord: 4,
          endWord: 5,
          targetHarakat: 2.0,
          tipId: 'Tanwin bertemu Ya (ي): leburkan bunyi tanwin ke Ya disertai dengung 2 harakat.',
          tipEn: 'Tanween merges into Ya (ي) with a 2-count ghunnah.',
        ),
        TajweedDrillCard(
          id: 'idg_bi_5',
          prefixAr: 'عَامِلَ',
          focusAr: 'ةٌ نَّ',
          suffixAr: 'اصِبَةٌ',
          latin: "'aamilatun-naashibah",
          ref: 'Al-Ghasyiyah 88:3',
          surah: 88,
          ayah: 3,
          startWord: 0,
          endWord: 1,
          targetHarakat: 2.0,
          tipId: 'Dhammatain bertemu Nun (ن): lebur sempurna ke Nun bertasydid dengan dengung 2 harakat.',
          tipEn: 'Tanween merges completely into Noon with 2 counts of nasal resonance.',
        ),
        TajweedDrillCard(
          id: 'idg_bi_6',
          prefixAr: 'مِ',
          focusAr: 'ن و',
          suffixAr: 'َلِيٍّ',
          latin: 'miw-waliyyin',
          ref: 'Al-Baqarah 2:107',
          targetHarakat: 2.0,
          tipId: 'Nun sukun bertemu Waw (و): jangan bunyikan "n" keras, lebur lembut ke Waw + dengung 2 harakat.',
          tipEn: 'Noon before Waw (و): blend smoothly into Waw with 2-count ghunnah.',
        ),
      ],
    ),

    'idgham_bilaghunnah': TajweedDrillDeck(
      lessonId: 'idgham_bilaghunnah',
      titleId: 'Idgham Bilaghunnah',
      titleEn: 'Idgham Bila Ghunnah',
      titleAr: 'إِدْغَامٌ بِلَا غُنَّةٍ',
      formula: 'نْ / ً ٍ ٌ  +  ل ر  (Tanpa Dengung)',
      highlightColor: Color(0xFFF97316),
      cards: [
        TajweedDrillCard(
          id: 'idg_bila_1',
          prefixAr: 'مِ',
          focusAr: 'ن رَّ',
          suffixAr: 'بِّهِمْ',
          latin: 'mir-rabbihim',
          ref: 'Al-Baqarah 2:5',
          surah: 2,
          ayah: 5,
          startWord: 3,
          endWord: 4,
          tipId: 'Nun sukun bertemu Ra (ر): langsung masuk ke Ra bertasydid "mir-rabbihim" TANPA dengung.',
          tipEn: 'Noon before Ra (ر): merge straight into doubled Ra with zero nasalization.',
        ),
        TajweedDrillCard(
          id: 'idg_bila_2',
          prefixAr: 'وَيْ',
          focusAr: 'لٌ لِّ',
          suffixAr: 'كُلِّ',
          latin: 'wailul-likulli',
          ref: 'Al-Humazah 104:1',
          surah: 104,
          ayah: 1,
          startWord: 0,
          endWord: 1,
          tipId: 'Dhammatain bertemu Lam (ل): baca "wailul-likulli" mengalir bersih tanpa dengung.',
          tipEn: 'Tanween before Lam (ل): read "wailul-likulli" cleanly without ghunnah.',
        ),
        TajweedDrillCard(
          id: 'idg_bila_3',
          prefixAr: 'هُ',
          focusAr: 'دًى لِّ',
          suffixAr: 'لْمُتَّقِينَ',
          latin: 'hudal-lilmuttaqiin',
          ref: 'Al-Baqarah 2:2',
          surah: 2,
          ayah: 2,
          startWord: 5,
          endWord: 6,
          tipId: 'Tanwin bertemu Lam (ل): langsung lebur ke Lam tanpa suara hidung.',
          tipEn: 'Tanween before Lam (ل): direct clean merge with no nasal resonance.',
        ),
        TajweedDrillCard(
          id: 'idg_bila_4',
          prefixAr: 'غَفُو',
          focusAr: 'رٌ رَّ',
          suffixAr: 'حِيمٌ',
          latin: 'ghafuurur-rahiim',
          ref: 'Al-Baqarah 2:173',
          tipId: 'Dhammatain bertemu Ra (ر): lebur sempurna menjadi "ghafuurur-rahiim" tanpa dengung.',
          tipEn: 'Tanween merges completely into Ra: "ghafuurur-rahiim" with zero ghunnah.',
        ),
        TajweedDrillCard(
          id: 'idg_bila_5',
          prefixAr: 'مِ',
          focusAr: 'ن لَّ',
          suffixAr: 'دُنْهُ',
          latin: 'mil-ladunhu',
          ref: 'Al-Kahfi 18:2',
          tipId: 'Nun sukun bertemu Lam (ل): lebur cepat dan bersih "mil-ladunhu".',
          tipEn: 'Noon before Lam (ل): crisp, clean merge "mil-ladunhu".',
        ),
      ],
    ),

    'iqlab': TajweedDrillDeck(
      lessonId: 'iqlab',
      titleId: 'Iqlab',
      titleEn: 'Iqlab',
      titleAr: 'إِقْلَابٌ',
      formula: 'نْ / ً ٍ ٌ  +  ب  (Mim Ringan 2 Harakat)',
      highlightColor: Color(0xFF6366F1),
      cards: [
        TajweedDrillCard(
          id: 'iqlab_1',
          prefixAr: 'مِ',
          focusAr: 'نۢ بَ',
          suffixAr: 'عْدِ',
          latin: "mim-ba'di",
          ref: 'Al-Baqarah 2:27',
          surah: 2,
          ayah: 27,
          startWord: 5,
          endWord: 6,
          targetHarakat: 2.0,
          tipId: 'Nun sukun bertemu Ba (ب): ubah bunyi nun menjadi Mim ringan di bibir + dengung 2 harakat.',
          tipEn: 'Noon before Ba (ب): convert into soft Meem at the lips with 2-count ghunnah.',
        ),
        TajweedDrillCard(
          id: 'iqlab_2',
          prefixAr: 'لَيُ',
          focusAr: 'نۢبَ',
          suffixAr: 'ذَنَّ',
          latin: 'layum-badzanna',
          ref: 'Al-Humazah 104:4',
          surah: 104,
          ayah: 4,
          startWord: 1,
          endWord: 1,
          targetHarakat: 2.0,
          tipId: 'Tanda mim kecil (ۢ) menandakan Iqlab: rapatkan bibir lembut tanpa ditekan keras selama 2 harakat.',
          tipEn: 'Small Meem (ۢ) signals Iqlab: touch lips softly with 2 counts of nasal resonance.',
        ),
        TajweedDrillCard(
          id: 'iqlab_3',
          prefixAr: 'عَلِي',
          focusAr: 'مٌۢ بِ',
          suffixAr: 'ذَاتِ',
          latin: "'aliimum-bidzaati",
          ref: 'Ali Imran 3:119',
          targetHarakat: 2.0,
          tipId: 'Tanwin bertemu Ba (ب): ubah akhir tanwin menjadi bunyi "m" berdengung 2 harakat.',
          tipEn: 'Tanween before Ba (ب): change tanween ending into a 2-count nasal Meem.',
        ),
        TajweedDrillCard(
          id: 'iqlab_4',
          prefixAr: 'سَمِي',
          focusAr: 'عٌۢ بَ',
          suffixAr: 'صِيرٌ',
          latin: "samii'um-bashiir",
          ref: 'Al-Hajj 22:61',
          targetHarakat: 2.0,
          tipId: 'Dhammatain bertemu Ba (ب): bunyikan "samii\'um-bashiir" dengan dengung 2 harakat.',
          tipEn: 'Read "samii\'um-bashiir" holding soft labial ghunnah for 2 counts.',
        ),
        TajweedDrillCard(
          id: 'iqlab_5',
          prefixAr: 'أَ',
          focusAr: 'نۢبِ',
          suffixAr: 'ئْهُم',
          latin: 'am-bi-hum',
          ref: 'Al-Baqarah 2:33',
          targetHarakat: 2.0,
          tipId: 'Iqlab dalam satu kata: ubah Nun mati sebelum Ba menjadi Mim ringan + dengung 2 harakat.',
          tipEn: 'In-word Iqlab: soft labial Meem before Ba held for 2 counts.',
        ),
      ],
    ),

    'ikhfa_haqiqi': TajweedDrillDeck(
      lessonId: 'ikhfa_haqiqi',
      titleId: 'Ikhfa Haqiqi',
      titleEn: 'Ikhfa Haqiqi',
      titleAr: 'إِخْفَاءٌ حَقِيقِيٌّ',
      formula: 'نْ / ً ٍ ٌ  +  15 Huruf Ikhfa (2 Harakat)',
      highlightColor: Color(0xFF8B5CF6),
      cards: [
        TajweedDrillCard(
          id: 'ikhfa_1',
          prefixAr: 'مِ',
          focusAr: 'ن شَ',
          suffixAr: 'رِّ',
          latin: 'ming-syarri',
          ref: 'Al-Falaq 113:2',
          surah: 113,
          ayah: 2,
          startWord: 0,
          endWord: 1,
          targetHarakat: 2.0,
          tipId: 'Nun sukun bertemu Syin (ش): samarkan bunyi nun sambil bersiap ke makhraj Syin + dengung 2 harakat.',
          tipEn: 'Noon before Sheen (ش): conceal Noon toward Sheen with 2-count nasalization.',
        ),
        TajweedDrillCard(
          id: 'ikhfa_2',
          prefixAr: 'ٱلْإِ',
          focusAr: 'نسَ',
          suffixAr: 'ٰنَ',
          latin: 'al-ing-saana',
          ref: 'Al-Asr 103:2',
          surah: 103,
          ayah: 2,
          startWord: 1,
          endWord: 1,
          targetHarakat: 2.0,
          tipId: 'Nun sukun bertemu Sin (س): lidah tidak menempel gusi, tahan dengung tipis 2 harakat.',
          tipEn: 'Noon before Seen (س): hover tongue near Seen with light 2-count ghunnah.',
        ),
        TajweedDrillCard(
          id: 'ikhfa_3',
          prefixAr: 'مِ',
          focusAr: 'ن قَ',
          suffixAr: 'بْلِ',
          latin: 'ming-qabli',
          ref: 'Al-Baqarah 2:4',
          targetHarakat: 2.0,
          tipId: 'Nun sukun bertemu Qaf (ق): karena Qaf huruf tebal, suara dengung Ikhfa ikut ditebalkan (Tafkhim) 2 harakat.',
          tipEn: 'Noon before heavy Qaf (ق): thicken the 2-count Ikhfa nasal resonance.',
        ),
        TajweedDrillCard(
          id: 'ikhfa_4',
          prefixAr: 'أَ',
          focusAr: 'نتُ',
          suffixAr: 'مْ',
          latin: 'ang-tum',
          ref: 'Al-Kafirun 109:3',
          surah: 109,
          ayah: 3,
          startWord: 1,
          endWord: 1,
          targetHarakat: 2.0,
          tipId: 'Nun sukun bertemu Ta (ت): dengung tipis 2 harakat bersiap di dekat pangkal gigi atas.',
          tipEn: 'Noon before Ta (ت): light 2-count nasal hold poised near Ta.',
        ),
        TajweedDrillCard(
          id: 'ikhfa_5',
          prefixAr: 'يَ',
          focusAr: 'نطِ',
          suffixAr: 'قُونَ',
          latin: 'yang-thiquun',
          ref: 'Al-Mursalat 77:35',
          targetHarakat: 2.0,
          tipId: 'Nun sukun bertemu Tha (ط): dengung Ikhfa ditebalkan 2 harakat mengikuti huruf Tha.',
          tipEn: 'Noon before emphatic Ta (ط): heavy 2-count Ikhfa ghunnah.',
        ),
        TajweedDrillCard(
          id: 'ikhfa_6',
          prefixAr: 'مِ',
          focusAr: 'ن تَ',
          suffixAr: 'حْتِهَا',
          latin: 'ming-tahtihaa',
          ref: 'Al-Baqarah 2:25',
          targetHarakat: 2.0,
          tipId: 'Nun sukun bertemu Ta (ت): samarkan bunyi nun 2 harakat tanpa menempelkan ujung lidah kuat.',
          tipEn: 'Noon before Ta (ت): conceal smoothly for 2 counts.',
        ),
      ],
    ),

    'ghunnah': TajweedDrillDeck(
      lessonId: 'ghunnah',
      titleId: 'Ghunnah Musyaddadah',
      titleEn: 'Ghunnah (Shaddah)',
      titleAr: 'غُنَّةٌ مُشَدَّدَةٌ',
      formula: 'نّ / مّ  (Dengung 2 Harakat)',
      highlightColor: Color(0xFF10B981),
      cards: [
        TajweedDrillCard(
          id: 'ghunnah_1',
          prefixAr: 'إِ',
          focusAr: 'نَّ',
          latin: 'in-na',
          ref: 'Al-Asr 103:2',
          surah: 103,
          ayah: 2,
          startWord: 0,
          endWord: 0,
          targetHarakat: 2.0,
          tipId: 'Nun bertasydid (نَّ): tahan getaran dengung di rongga hidung tepat 2 harakat sebelum lepas.',
          tipEn: 'Doubled Noon (نَّ): hold rich nasal resonance for 2 full counts.',
        ),
        TajweedDrillCard(
          id: 'ghunnah_2',
          prefixAr: 'عَ',
          focusAr: 'مَّ',
          latin: "'am-ma",
          ref: "An-Naba' 78:1",
          surah: 78,
          ayah: 1,
          startWord: 0,
          endWord: 0,
          targetHarakat: 2.0,
          tipId: 'Mim bertasydid (مَّ): rapatkan bibir sambil mendengungkan hidung penuh 2 harakat.',
          tipEn: 'Doubled Meem (مَّ): close lips and hold full nasal resonance for 2 counts.',
        ),
        TajweedDrillCard(
          id: 'ghunnah_3',
          prefixAr: 'ثُ',
          focusAr: 'مَّ',
          latin: 'tsum-ma',
          ref: 'At-Takatsur 102:4',
          surah: 102,
          ayah: 4,
          startWord: 0,
          endWord: 0,
          targetHarakat: 2.0,
          tipId: 'Mim bertasydid (مَّ): rasakan getaran halus di pangkal hidung selama 2 ketukan.',
          tipEn: 'Doubled Meem (مَّ): feel gentle vibration in the nasal bridge for 2 counts.',
        ),
        TajweedDrillCard(
          id: 'ghunnah_4',
          prefixAr: 'ٱل',
          focusAr: 'نَّ',
          suffixAr: 'اسِ',
          latin: 'an-naasi',
          ref: 'An-Nas 114:1',
          surah: 114,
          ayah: 1,
          startWord: 3,
          endWord: 3,
          targetHarakat: 2.0,
          tipId: 'Nun tasydid pada "An-Naas" wajib didengungkan 2 harakat sebelum memanjangkan Mad.',
          tipEn: 'Hold 2-count ghunnah on Noon Shaddah before elongating the Madd.',
        ),
        TajweedDrillCard(
          id: 'ghunnah_5',
          prefixAr: 'فَأُ',
          focusAr: 'مُّ',
          suffixAr: 'هُۥ',
          latin: 'fa-ummuhuu',
          ref: "Al-Qari'ah 101:9",
          surah: 101,
          ayah: 9,
          startWord: 0,
          endWord: 0,
          targetHarakat: 2.0,
          tipId: 'Mim bertasydid berharakat dhammah (مُّ): tahan dengung 2 harakat saat bibir menutup.',
          tipEn: 'Doubled Meem with dhammah: hold 2 counts of nasal resonance.',
        ),
        TajweedDrillCard(
          id: 'ghunnah_6',
          prefixAr: 'جَ',
          focusAr: 'نَّ',
          suffixAr: 'ٰتٍ',
          latin: 'jan-naatin',
          ref: 'Al-Baqarah 2:25',
          targetHarakat: 2.0,
          tipId: 'Tahan ghunnah pada Nun tasydid (نَّ) tepat 2 harakat.',
          tipEn: 'Hold 2 counts cleanly on Noon Shaddah.',
        ),
      ],
    ),

    'ikhfa_syafawi': TajweedDrillDeck(
      lessonId: 'ikhfa_syafawi',
      titleId: 'Ikhfa Syafawi',
      titleEn: 'Ikhfa Shafawi',
      titleAr: 'إِخْفَاءٌ شَفَوِيٌّ',
      formula: 'مْ  +  ب  (2 Harakat di Bibir)',
      highlightColor: Color(0xFF14B8A6),
      cards: [
        TajweedDrillCard(
          id: 'syaf_1',
          prefixAr: 'تَرْمِيهِ',
          focusAr: 'م بِ',
          suffixAr: 'حِجَارَةٍ',
          latin: 'tarmiihim-bihijaarah',
          ref: 'Al-Fil 105:4',
          surah: 105,
          ayah: 4,
          startWord: 0,
          endWord: 1,
          targetHarakat: 2.0,
          tipId: 'Mim sukun bertemu Ba (ب): sentuhkan bibir lembut tanpa ditekan keras + dengung 2 harakat.',
          tipEn: 'Meem Sakinah before Ba (ب): light lip contact with 2-count ghunnah.',
        ),
        TajweedDrillCard(
          id: 'syaf_2',
          prefixAr: 'رَبَّهُ',
          focusAr: 'م بِ',
          suffixAr: 'هِمْ',
          latin: 'rabbahum-bihim',
          ref: 'Al-Adiyat 100:11',
          surah: 100,
          ayah: 11,
          startWord: 1,
          endWord: 2,
          targetHarakat: 2.0,
          tipId: 'Mim sukun bertemu Ba (ب): tahan dengung lembut 2 harakat di bibir dan hidung.',
          tipEn: 'Hold soft 2-count nasalization at the lips before Ba.',
        ),
        TajweedDrillCard(
          id: 'syaf_3',
          prefixAr: 'وَمَا هُ',
          focusAr: 'م بِ',
          suffixAr: 'مُؤْمِنِينَ',
          latin: "wamaa hum-bimu'miniin",
          ref: 'Al-Baqarah 2:8',
          targetHarakat: 2.0,
          tipId: 'Mim sukun bertemu Ba (ب): jangan tergesa-gesa, beri ruang dengung 2 harakat.',
          tipEn: 'Do not rush past Meem before Ba; hold 2-count ghunnah smoothly.',
        ),
        TajweedDrillCard(
          id: 'syaf_4',
          prefixAr: 'كُنتُ',
          focusAr: 'م بِ',
          suffixAr: 'هِۦ',
          latin: 'kuntum-bihii',
          ref: 'Al-Baqarah 2:23',
          targetHarakat: 2.0,
          tipId: 'Perhatikan Mim sukun bertemu Ba (ب): Ikhfa Syafawi 2 harakat.',
          tipEn: 'Meem Sakinah before Ba: 2-count Ikhfa Shafawi.',
        ),
        TajweedDrillCard(
          id: 'syaf_5',
          prefixAr: 'يَعْتَصِ',
          focusAr: 'م بِ',
          suffixAr: 'ٱللَّهِ',
          latin: "ya'tashim-billaah",
          ref: 'Ali Imran 3:101',
          targetHarakat: 2.0,
          tipId: 'Tahan Mim sebelum Ba selama 2 harakat dengan sentuhan bibir ringan.',
          tipEn: 'Hold Meem before Ba for 2 counts with gentle lip touch.',
        ),
      ],
    ),

    'qalqalah': TajweedDrillDeck(
      lessonId: 'qalqalah',
      titleId: 'Qalqalah (Pantulan)',
      titleEn: 'Qalqalah (Bounce)',
      titleAr: 'قَلْقَلَةٌ',
      formula: 'ق ط ب ج د  (Sukun / Waqaf)',
      highlightColor: Color(0xFF0EA5E9),
      cards: [
        TajweedDrillCard(
          id: 'qalq_1',
          prefixAr: 'يَلِ',
          focusAr: 'دْ',
          latin: 'yalid(e)',
          ref: 'Al-Ikhlas 112:3',
          surah: 112,
          ayah: 3,
          startWord: 1,
          endWord: 1,
          tipId: 'Qalqalah Sughra pada Dal sukun (دْ): pantulan ringan & cepat, jangan berubah jadi "yalida".',
          tipEn: 'Minor Qalqalah on Dal (دْ): crisp light bounce without adding a vowel.',
        ),
        TajweedDrillCard(
          id: 'qalq_2',
          prefixAr: 'ٱلْفَلَ',
          focusAr: 'قِ',
          latin: 'al-falaq',
          ref: 'Al-Falaq 113:1',
          surah: 113,
          ayah: 1,
          startWord: 3,
          endWord: 3,
          tipId: 'Qalqalah Kubra pada Qaf saat waqaf: pantulan lebih mantap & tebal dari pangkal lidah.',
          tipEn: 'Major Qalqalah on Qaf when stopping: strong heavy bounce from back tongue.',
        ),
        TajweedDrillCard(
          id: 'qalq_3',
          prefixAr: 'وَقَ',
          focusAr: 'بَ',
          latin: 'waqab',
          ref: 'Al-Falaq 113:3',
          surah: 113,
          ayah: 3,
          startWord: 4,
          endWord: 4,
          tipId: 'Qalqalah Kubra pada Ba saat waqaf: rapatkan kedua bibir lalu lepas mantul bersih.',
          tipEn: 'Major Qalqalah on Ba on pause: firm lip closure then crisp release.',
        ),
        TajweedDrillCard(
          id: 'qalq_4',
          prefixAr: 'نَ',
          focusAr: 'جْ',
          suffixAr: 'عَلِ',
          latin: "naj-'al",
          ref: "An-Naba' 78:6",
          surah: 78,
          ayah: 6,
          startWord: 1,
          endWord: 1,
          tipId: 'Qalqalah Sughra pada Jim sukun (جْ): pantulan bersih dari tengah lidah tanpa desis.',
          tipEn: 'Minor Qalqalah on Jeem (جْ): crisp bounce from middle tongue without air.',
        ),
        TajweedDrillCard(
          id: 'qalq_5',
          prefixAr: 'مُحِي',
          focusAr: 'طٌ',
          latin: 'muhiith',
          ref: 'Al-Buruj 85:20',
          surah: 85,
          ayah: 20,
          startWord: 3,
          endWord: 3,
          tipId: 'Qalqalah Kubra pada Tha saat waqaf: pantulan tebal & tegas.',
          tipEn: 'Major Qalqalah on emphatic Ta when stopping: strong, heavy bounce.',
        ),
        TajweedDrillCard(
          id: 'qalq_6',
          prefixAr: 'وَتَ',
          focusAr: 'بَّ',
          latin: 'watabb',
          ref: 'Al-Masad 111:1',
          surah: 111,
          ayah: 1,
          startWord: 5,
          endWord: 5,
          tipId: 'Qalqalah Akbar (tasydid di akhir waqaf): tahan sejenak di bibir lalu pantulkan kuat!',
          tipEn: 'Akbar Qalqalah (doubled letter at stop): pause briefly at lips then bounce strongly!',
        ),
      ],
    ),

    'alif_lam_syamsiyah': TajweedDrillDeck(
      lessonId: 'alif_lam_syamsiyah',
      titleId: 'Alif Lam Syamsiyah',
      titleEn: 'Al-Shamsiyyah',
      titleAr: 'أَلْ شَمْسِيَّةٌ',
      formula: 'ٱل + Huruf Bertasydid (Lam Lebur)',
      highlightColor: Color(0xFF059669),
      cards: [
        TajweedDrillCard(
          id: 'syam_1',
          prefixAr: 'وَ',
          focusAr: 'ٱلشَّ',
          suffixAr: 'مْسِ',
          latin: 'wasy-syamsi',
          ref: 'Asy-Syams 91:1',
          surah: 91,
          ayah: 1,
          startWord: 0,
          endWord: 0,
          tipId: 'Huruf Lam tidak dibaca; dari Waw langsung tekan ke Syin bertasydid: "wasy-syamsi".',
          tipEn: 'Lam is silent; jump straight from Waw into doubled Sheen: "wasy-syamsi".',
        ),
        TajweedDrillCard(
          id: 'syam_2',
          prefixAr: '',
          focusAr: 'ٱلرَّ',
          suffixAr: 'حْمَٰنِ',
          latin: 'ar-rahmaani',
          ref: 'Al-Fatihah 1:3',
          surah: 1,
          ayah: 3,
          startWord: 0,
          endWord: 0,
          tipId: 'Lam melebur ke Ra bertasydid: baca "ar-rahmaani" (bukan "al-rahmaani").',
          tipEn: 'Lam merges into doubled Ra: "ar-rahmaani" (never "al-rahmaani").',
        ),
        TajweedDrillCard(
          id: 'syam_3',
          prefixAr: '',
          focusAr: 'ٱلدِّ',
          suffixAr: 'ينِ',
          latin: 'ad-diini',
          ref: 'Al-Fatihah 1:4',
          surah: 1,
          ayah: 4,
          startWord: 2,
          endWord: 2,
          tipId: 'Lam melebur sempurna ke Dal bertasydid: "ad-diini".',
          tipEn: 'Lam merges completely into doubled Dal: "ad-diini".',
        ),
        TajweedDrillCard(
          id: 'syam_4',
          prefixAr: 'وَ',
          focusAr: 'ٱلتِّ',
          suffixAr: 'ينِ',
          latin: 'wat-tiini',
          ref: 'At-Tin 95:1',
          surah: 95,
          ayah: 1,
          startWord: 0,
          endWord: 0,
          tipId: 'Lam tidak dilafalkan, langsung lebur ke Ta bertasydid: "wat-tiini".',
          tipEn: 'Silent Lam merging into doubled Ta: "wat-tiini".',
        ),
        TajweedDrillCard(
          id: 'syam_5',
          prefixAr: 'وَ',
          focusAr: 'ٱلضُّ',
          suffixAr: 'حَىٰ',
          latin: 'wadh-dhuhaa',
          ref: 'Ad-Duha 93:1',
          surah: 93,
          ayah: 1,
          startWord: 0,
          endWord: 0,
          tipId: 'Lam melebur ke Dhad bertasydid (tebal): "wadh-dhuhaa".',
          tipEn: 'Silent Lam merging into heavy doubled Dad: "wadh-dhuhaa".',
        ),
      ],
    ),

    'mad_thabii': TajweedDrillDeck(
      lessonId: 'mad_thabii',
      titleId: "Mad Thabi'i (2 Harakat)",
      titleEn: "Madd Tabi'i (2 Counts)",
      titleAr: 'مَدٌّ طَبِيعِيٌّ',
      formula: 'ـَ ا  •  ـُ وْ  •  ـِ يْ  (2 Harakat)',
      highlightColor: Color(0xFFF59E0B),
      cards: [
        TajweedDrillCard(
          id: 'madt_1',
          prefixAr: '',
          focusAr: 'مَٰ',
          suffixAr: 'لِكِ',
          latin: 'maa-liki',
          ref: 'Al-Fatihah 1:4',
          surah: 1,
          ayah: 4,
          startWord: 0,
          endWord: 0,
          targetHarakat: 2.0,
          tipId: 'Fathah tegak pada Mim (مَٰ) dipanjangkan tepat 2 harakat dengan mulut terbuka bersih.',
          tipEn: 'Vertical fathah on Meem (مَٰ): hold cleanly for exactly 2 counts.',
        ),
        TajweedDrillCard(
          id: 'madt_2',
          prefixAr: 'نُو',
          focusAr: 'حِي',
          suffixAr: 'هَا',
          latin: 'nuu-hii-haa',
          ref: 'Hud 11:49',
          targetHarakat: 2.0,
          tipId: 'Kata istimewa yang menghimpun ketiga huruf Mad (و • ي • ا) — masing-masing tepat 2 harakat!',
          tipEn: 'Famous word combining all 3 Madd letters (Waw, Ya, Alif) — 2 counts each!',
        ),
        TajweedDrillCard(
          id: 'madt_3',
          prefixAr: 'ٱلرَّ',
          focusAr: 'حِي',
          suffixAr: 'مِ',
          latin: 'ar-rahii-mi',
          ref: 'Al-Fatihah 1:3',
          surah: 1,
          ayah: 3,
          startWord: 1,
          endWord: 1,
          targetHarakat: 2.0,
          tipId: 'Kasrah bertemu Ya sukun (حِي): panjang 2 harakat saat washal (atau 2/4/6 harakat saat waqaf).',
          tipEn: 'Kasrah + Ya (حِي): 2 counts continuously (or 2/4/6 counts when stopping).',
        ),
        TajweedDrillCard(
          id: 'madt_4',
          prefixAr: 'نَسْتَ',
          focusAr: 'عِي',
          suffixAr: 'نُ',
          latin: "nasta'ii-nu",
          ref: 'Al-Fatihah 1:5',
          surah: 1,
          ayah: 5,
          startWord: 3,
          endWord: 3,
          targetHarakat: 2.0,
          tipId: 'Panjangkan "ii" tepat 2 harakat jernih dari rongga mulut tanpa masuk ke hidung.',
          tipEn: 'Elongate "ii" cleanly through the oral cavity without nasalizing.',
        ),
        TajweedDrillCard(
          id: 'madt_5',
          prefixAr: 'يَ',
          focusAr: 'قُو',
          suffixAr: 'لُ',
          latin: 'yaquu-lu',
          ref: 'Al-Baqarah 2:8',
          targetHarakat: 2.0,
          tipId: 'Dhammah bertemu Waw sukun (قُو): bulatkan bibir sempurna selama 2 harakat.',
          tipEn: 'Dhammah + Waw (قُو): keep lips rounded cleanly for 2 counts.',
        ),
      ],
    ),

    'mad_fari': TajweedDrillDeck(
      lessonId: 'mad_fari',
      titleId: 'Mad Wajib / Jaiz (4–5 Harakat)',
      titleEn: 'Madd Wajib / Jaiz (4–5 Counts)',
      titleAr: 'مَدٌّ مُتَّصِلٌ / مُنْفَصِلٌ',
      formula: 'حرف مد ~ + ء  (4–5 Harakat)',
      highlightColor: Color(0xFFEF4444),
      cards: [
        TajweedDrillCard(
          id: 'madf_1',
          prefixAr: 'إِ',
          focusAr: 'نَّآ أَ',
          suffixAr: 'عْطَيْنَٰكَ',
          latin: "innaaaa a'thainaaka",
          ref: 'Al-Kautsar 108:1',
          surah: 108,
          ayah: 1,
          startWord: 0,
          endWord: 1,
          targetHarakat: 4.5,
          tipId: 'Mad Jaiz Munfashil (mad bertemu hamzah di kata terpisah): panjangkan 4–5 harakat stabil.',
          tipEn: 'Madd Jaiz Munfasil (across two words): hold steadily for 4–5 counts.',
        ),
        TajweedDrillCard(
          id: 'madf_2',
          prefixAr: '',
          focusAr: 'جَآءَ',
          latin: 'jaaaa-a',
          ref: 'An-Nasr 110:1',
          surah: 110,
          ayah: 1,
          startWord: 1,
          endWord: 1,
          targetHarakat: 4.5,
          tipId: 'Mad Wajib Muttashil (mad & hamzah dalam 1 kata): wajib dipanjangkan 4–5 harakat tanpa putus.',
          tipEn: 'Madd Wajib Muttasil (same word): hold steadily for 4–5 counts.',
        ),
        TajweedDrillCard(
          id: 'madf_3',
          prefixAr: 'أُو۟لَٰ',
          focusAr: 'ٓئِ',
          suffixAr: 'كَ',
          latin: 'ulaaaa-ika',
          ref: 'Al-Baqarah 2:5',
          surah: 2,
          ayah: 5,
          startWord: 0,
          endWord: 0,
          targetHarakat: 4.5,
          tipId: 'Mad Wajib Muttashil: tahan suara "aa" murni di rongga mulut sepanjang 4–5 harakat.',
          tipEn: 'Madd Wajib Muttasil: pure open "aa" sustained for 4–5 counts.',
        ),
        TajweedDrillCard(
          id: 'madf_4',
          prefixAr: '',
          focusAr: 'يَٰٓأَ',
          suffixAr: 'يُّهَا',
          latin: 'yaaaa-ayyuhaa',
          ref: 'Al-Kafirun 109:1',
          surah: 109,
          ayah: 1,
          startWord: 1,
          endWord: 1,
          targetHarakat: 4.5,
          tipId: 'Mad Jaiz Munfashil: panjangkan "yaa" 4–5 ketukan stabil lalu masuk tegas ke Hamzah.',
          tipEn: 'Hold "yaa" steadily for 4–5 counts before articulating Hamzah.',
        ),
        TajweedDrillCard(
          id: 'madf_5',
          prefixAr: 'ٱلسَّ',
          focusAr: 'مَآءِ',
          latin: 'as-samaaaa-i',
          ref: 'Al-Baqarah 2:19',
          targetHarakat: 4.5,
          tipId: 'Mad Wajib Muttashil: panjangkan 4–5 harakat lalu akhiri jelas pada Hamzah.',
          tipEn: 'Elongate 4–5 counts then end crisply on Hamzah.',
        ),
      ],
    ),

    'mad_lazim': TajweedDrillDeck(
      lessonId: 'mad_lazim',
      titleId: 'Mad Lazim (6 Harakat)',
      titleEn: 'Madd Lazim (6 Counts)',
      titleAr: 'مَدٌّ لَازِمٌ',
      formula: 'حرف مد ~ + ّ  (Wajib 6 Harakat)',
      highlightColor: Color(0xFFDC2626),
      cards: [
        TajweedDrillCard(
          id: 'madl_1',
          prefixAr: 'ٱل',
          focusAr: 'ضَّآلِّ',
          suffixAr: 'ينَ',
          latin: 'adh-dhaaaaaalliin',
          ref: 'Al-Fatihah 1:7',
          surah: 1,
          ayah: 7,
          startWord: 8,
          endWord: 8,
          targetHarakat: 6.0,
          tipId: 'Mad Lazim Kalimi Mutsaqqal: wajib 6 harakat penuh lalu tekan tasydid Lam (لِّ) dengan mantap!',
          tipEn: 'Madd Lazim: hold a full 6 counts before pressing into doubled Lam (لِّ)!',
        ),
        TajweedDrillCard(
          id: 'madl_2',
          prefixAr: 'ٱلْ',
          focusAr: 'حَآقَّ',
          suffixAr: 'ةُ',
          latin: 'al-haaaaaaqqah',
          ref: 'Al-Haqqah 69:1',
          surah: 69,
          ayah: 1,
          startWord: 0,
          endWord: 0,
          targetHarakat: 6.0,
          tipId: 'Tahan 6 harakat penuh pada Ha (حَآ) sebelum menekan tasydid Qaf (قَّ).',
          tipEn: 'Hold 6 full counts on Ha before landing firmly on doubled Qaf.',
        ),
        TajweedDrillCard(
          id: 'madl_3',
          prefixAr: 'ٱل',
          focusAr: 'صَّآخَّ',
          suffixAr: 'ةُ',
          latin: 'ash-shaaaaaakhkhah',
          ref: "'Abasa 80:33",
          surah: 80,
          ayah: 33,
          startWord: 2,
          endWord: 2,
          targetHarakat: 6.0,
          tipId: 'Panjangkan "shaa" 6 harakat tebal (Isti\'la) lalu tekan Kha bertasydid.',
          tipEn: 'Hold heavy "shaa" for 6 full counts before doubled Kha.',
        ),
        TajweedDrillCard(
          id: 'madl_4',
          prefixAr: 'ٱل',
          focusAr: 'طَّآمَّ',
          suffixAr: 'ةُ',
          latin: 'ath-thaaaaaammah',
          ref: "An-Nazi'at 79:34",
          surah: 79,
          ayah: 34,
          startWord: 2,
          endWord: 2,
          targetHarakat: 6.0,
          tipId: '6 harakat penuh pada Tha lalu langsung masuk Ghunnah 2 harakat pada Mim tasydid (مَّ)!',
          tipEn: '6 full counts on Ta followed by 2-count ghunnah on doubled Meem!',
        ),
        TajweedDrillCard(
          id: 'madl_5',
          prefixAr: '',
          focusAr: 'دَآبَّ',
          suffixAr: 'ةٍ',
          latin: 'daaaaaabbatin',
          ref: 'Al-Baqarah 2:164',
          targetHarakat: 6.0,
          tipId: 'Mad bertemu Ba tasydid: panjangkan tepat 6 harakat sebelum merapatkan bibir pada Ba.',
          tipEn: 'Hold 6 full counts before closing lips firmly onto doubled Ba.',
        ),
      ],
    ),

    'harakat_dasar': TajweedDrillDeck(
      lessonId: 'harakat_dasar',
      titleId: 'Harakat Dasar (Fathah • Kasrah • Dhammah)',
      titleEn: 'Basic Vowels (Fathah • Kasrah • Dhammah)',
      titleAr: 'الْحَرَكَاتُ الثَّلَاثُ',
      formula: 'ـَ (a)  •  ـِ (i)  •  ـُ (u)  (1 Harakat Tegas)',
      highlightColor: Color(0xFF0EA5E9),
      cards: [
        TajweedDrillCard(
          id: 'har_1',
          prefixAr: 'كَ',
          focusAr: 'تَ',
          suffixAr: 'بَ',
          latin: 'ka-ta-ba',
          ref: 'Latihan Fathah',
          tipId: 'Fathah (ـَ): buka mulut secara alami untuk bunyi "a" tepat 1 ketukan, tidak dipanjangkan.',
          tipEn: 'Fathah (ـَ): open mouth naturally for a crisp 1-count "a" sound.',
        ),
        TajweedDrillCard(
          id: 'har_2',
          prefixAr: 'سَ',
          focusAr: 'مِ',
          suffixAr: 'عَ',
          latin: 'sa-mi-‘a',
          ref: 'Al-Mujadilah 58:1',
          tipId: 'Kasrah (ـِ): turunkan rahang bawah dengan jelas agar bunyi "i" jernih (bukan "e").',
          tipEn: 'Kasrah (ـِ): lower the jaw clearly so "i" sounds crisp, never muddy.',
        ),
        TajweedDrillCard(
          id: 'har_3',
          prefixAr: 'كُ',
          focusAr: 'تِ',
          suffixAr: 'بَ',
          latin: 'ku-ti-ba',
          ref: 'Al-Baqarah 2:183',
          tipId: 'Dhammah (ـُ): monyongkan dua bibir membulat sempurna lalu langsung kembali netral saat kasrah.',
          tipEn: 'Dhammah (ـُ): round lips fully for "u", then release cleanly into kasrah.',
        ),
        TajweedDrillCard(
          id: 'har_4',
          prefixAr: 'خُ',
          focusAr: 'لِ',
          suffixAr: 'قَ',
          latin: 'khu-li-qa',
          ref: 'At-Tariq 86:5',
          tipId: 'Latih perpindahan cepat bibir bulat (خُ) → rahang turun (لِ) → buka tebal (قَ), masing-masing 1 harakat.',
          tipEn: 'Practice crisp 1-count transitions: rounded (khu) → lowered (li) → open heavy (qa).',
        ),
        TajweedDrillCard(
          id: 'har_5',
          prefixAr: 'رُ',
          focusAr: 'زِ',
          suffixAr: 'قُ',
          latin: 'ru-zi-qu',
          ref: 'Latihan 3 Harakat',
          tipId: 'Jaga konsistensi tempo 1 ketukan tiap huruf agar tidak terseret menjadi mad.',
          tipEn: 'Keep every single short vowel crisp at 1 count without accidental elongation.',
        ),
      ],
    ),

    'sukun_tasydid': TajweedDrillDeck(
      lessonId: 'sukun_tasydid',
      titleId: 'Sukun & Tasydid',
      titleEn: 'Sukun & Shaddah',
      titleAr: 'السُّكُونُ وَالشَّدَّةُ',
      formula: 'ـْ (Mati/Berhenti)  •  ـّ (Ganda/Ditekan)',
      highlightColor: Color(0xFF14B8A6),
      cards: [
        TajweedDrillCard(
          id: 'suk_1',
          prefixAr: 'ٱلْحَ',
          focusAr: 'مْ',
          suffixAr: 'دُ',
          latin: 'al-ham-du',
          ref: 'Al-Fatihah 1:2',
          surah: 1,
          ayah: 2,
          startWord: 0,
          endWord: 0,
          tipId: 'Mim sukun (مْ): tutup bibir rapi tanpa memantul ("al-ham-du", bukan "al-hame-du").',
          tipEn: 'Meem Sukun (مْ): close lips cleanly without bouncing.',
        ),
        TajweedDrillCard(
          id: 'suk_2',
          prefixAr: 'نَ',
          focusAr: 'عْ',
          suffixAr: 'بُدُ',
          latin: "na'-bu-du",
          ref: 'Al-Fatihah 1:5',
          surah: 1,
          ayah: 5,
          startWord: 1,
          endWord: 1,
          tipId: '\'Ain sukun (عْ): alirkan suara lembut di tengah tenggorokan (Tawassuth), tidak terputus keras.',
          tipEn: '\'Ayn Sukun (عْ): smooth middle-throat flow, never a harsh stop.',
        ),
        TajweedDrillCard(
          id: 'suk_3',
          prefixAr: 'رَ',
          focusAr: 'بِّ',
          latin: 'rab-bi',
          ref: 'Al-Fatihah 1:2',
          surah: 1,
          ayah: 2,
          startWord: 2,
          endWord: 2,
          tipId: 'Ba tasydid (بِّ): terdiri dari Ba mati + Ba kasrah — tahan sebentar di bibir lalu lepaskan tegas.',
          tipEn: 'Doubled Ba (بِّ): hold lips briefly for the first Ba, then release crisply into "bi".',
        ),
        TajweedDrillCard(
          id: 'suk_4',
          prefixAr: 'إِ',
          focusAr: 'يَّ',
          suffixAr: 'اكَ',
          latin: 'iy-yaa-ka',
          ref: 'Al-Fatihah 1:5',
          surah: 1,
          ayah: 5,
          startWord: 0,
          endWord: 0,
          tipId: 'Ya tasydid (يَّ): tekan kuat di tengah lidah (nabr) agar huruf ganda terdengar jelas.',
          tipEn: 'Doubled Ya (يَّ): press middle tongue clearly to emphasize the Shaddah.',
        ),
        TajweedDrillCard(
          id: 'suk_5',
          prefixAr: 'تَ',
          focusAr: 'بَّ',
          suffixAr: 'تْ',
          latin: 'tab-bat',
          ref: 'Al-Masad 111:1',
          surah: 111,
          ayah: 1,
          startWord: 0,
          endWord: 0,
          tipId: 'Kombinasi tasydid pada Ba (بَّ) dan sukun pada Ta (تْ) dengan hembusan hams halus di akhir.',
          tipEn: 'Combines doubled Ba (بَّ) with Ta Sukun (تْ) releasing a light breath (Hams).',
        ),
      ],
    ),

    'idgham_mimi': TajweedDrillDeck(
      lessonId: 'idgham_mimi',
      titleId: 'Idgham Mimi & Izhar Syafawi',
      titleEn: 'Idgham Mimi & Izhar Shafawi',
      titleAr: 'إِدْغَامٌ مِيمِيٌّ وَإِظْهَارٌ شَفَوِيٌّ',
      formula: 'مْ + م (Dengung 2h)  •  مْ + selain م ب (Jelas)',
      highlightColor: Color(0xFF06B6D4),
      cards: [
        TajweedDrillCard(
          id: 'mimi_1',
          prefixAr: 'لَهُ',
          focusAr: 'م مَّ',
          suffixAr: 'غْفِرَةٌ',
          latin: 'lahum-maghfirah',
          ref: 'Al-Mulk 67:12',
          targetHarakat: 2.0,
          tipId: 'Idgham Mimi (مْ + م): lebur jadi satu Mim bertasydid dengan dengung 2 harakat.',
          tipEn: 'Idgham Mimi (مْ + م): merge into a single doubled Meem with 2-count ghunnah.',
        ),
        TajweedDrillCard(
          id: 'mimi_2',
          prefixAr: 'أَطْعَمَهُ',
          focusAr: 'م مِّ',
          suffixAr: 'ن جُوعٍ',
          latin: "ath'amahum-min",
          ref: 'Quraisy 106:4',
          surah: 106,
          ayah: 4,
          startWord: 1,
          endWord: 2,
          targetHarakat: 2.0,
          tipId: 'Mim sukun bertemu Mim (م): rapatkan bibir dan tahan dengung hidung 2 harakat.',
          tipEn: 'Meem Sakinah before Meem: hold closed-lip nasal resonance for 2 counts.',
        ),
        TajweedDrillCard(
          id: 'mimi_3',
          prefixAr: 'عَلَيْهِ',
          focusAr: 'مْ غَ',
          suffixAr: 'يْرِ',
          latin: "'alaihim ghairi",
          ref: 'Al-Fatihah 1:7',
          surah: 1,
          ayah: 7,
          startWord: 3,
          endWord: 4,
          tipId: 'Izhar Syafawi (مْ + غ): baca Mim jelas di bibir tanpa menahan dengung.',
          tipEn: 'Izhar Shafawi (مْ + غ): pronounce Meem clearly with zero extra hold.',
        ),
        TajweedDrillCard(
          id: 'mimi_4',
          prefixAr: 'هُ',
          focusAr: 'مْ فِ',
          suffixAr: 'يهَا',
          latin: 'hum fiihaa',
          ref: 'Al-Baqarah 2:39',
          tipId: 'Izhar Syafawi khusus sebelum Fa (ف) & Waw (و): hati-hati jangan sampai samar/dengung!',
          tipEn: 'Izhar Shafawi before Fa/Waw: be extra careful to keep Meem crisp and un-hidden!',
        ),
        TajweedDrillCard(
          id: 'mimi_5',
          prefixAr: 'كُنتُ',
          focusAr: 'م مُّ',
          suffixAr: 'ؤْمِنِينَ',
          latin: "kuntum-mu'miniin",
          ref: 'Al-Baqarah 2:91',
          targetHarakat: 2.0,
          tipId: 'Idgham Mimi (مْ + م): lebur dengan dengung 2 harakat penuh.',
          tipEn: 'Idgham Mimi: merge cleanly with full 2-count ghunnah.',
        ),
      ],
    ),

    'hukum_ra': TajweedDrillDeck(
      lessonId: 'hukum_ra',
      titleId: "Hukum Ra' (Tafkhim & Tarqiq)",
      titleEn: "Rules of Ra' (Heavy & Light)",
      titleAr: 'أَحْكَامُ الرَّاءِ (تَفْخِيمٌ / تَرْقِيقٌ)',
      formula: 'رَ / رُ Tebal (Tafkhim)  •  رِ Tipis (Tarqiq)',
      highlightColor: Color(0xFFD97706),
      cards: [
        TajweedDrillCard(
          id: 'ra_1',
          prefixAr: '',
          focusAr: 'رَ',
          suffixAr: 'بِّ ٱلْعَٰلَمِينَ',
          latin: 'rab-bil ‘aalamiin',
          ref: 'Al-Fatihah 1:2',
          surah: 1,
          ayah: 2,
          startWord: 2,
          endWord: 3,
          tipId: 'Ra Tafkhim (Tebal): Ra berharakat fathah (رَ) dibaca tebal dengan pangkal lidah terangkat.',
          tipEn: 'Heavy Ra (Tafkhim): Ra with fathah (رَ) raises the back of the tongue.',
        ),
        TajweedDrillCard(
          id: 'ra_2',
          prefixAr: 'ٱل',
          focusAr: 'رَّ',
          suffixAr: 'حْمَٰنِ',
          latin: 'ar-rahmaani',
          ref: 'Al-Fatihah 1:3',
          surah: 1,
          ayah: 3,
          startWord: 0,
          endWord: 0,
          tipId: 'Ra bertasydid fathah (رَّ): dibaca tebal tanpa getaran berlebihan.',
          tipEn: 'Doubled Ra with fathah: heavy tone with a single controlled tap.',
        ),
        TajweedDrillCard(
          id: 'ra_3',
          prefixAr: 'فِ',
          focusAr: 'رْ',
          suffixAr: 'عَوْنَ',
          latin: "fir-'auna",
          ref: 'Al-Fajr 89:10',
          tipId: 'Ra Tarqiq (Tipis): Ra sukun didahului kasrah asli (فِرْ) dibaca tipis & ringan.',
          tipEn: 'Light Ra (Tarqiq): Ra Sukun preceded by an original kasrah reads light.',
        ),
        TajweedDrillCard(
          id: 'ra_4',
          prefixAr: 'شَ',
          focusAr: 'رِّ',
          latin: 'syar-ri',
          ref: 'Al-Falaq 113:2',
          surah: 113,
          ayah: 2,
          startWord: 1,
          endWord: 1,
          tipId: 'Ra Tarqiq (Tipis): Ra berharakat kasrah (رِّ) dibaca tipis sambil tersenyum ringan.',
          tipEn: 'Light Ra: Ra with kasrah (رِّ) is always pronounced light and crisp.',
        ),
        TajweedDrillCard(
          id: 'ra_5',
          prefixAr: 'خَبِي',
          focusAr: 'رٌ',
          latin: 'khabiir (waqaf)',
          ref: 'Al-Baqarah 2:234',
          tipId: 'Ra waqaf didahului Ya sukun (خَبِيرْ): dibaca tipis (Tarqiq) saat berhenti!',
          tipEn: 'Stopping on Ra preceded by Ya Sukun (خَبِيرْ): pronounce light (Tarqiq)!',
        ),
      ],
    ),

    'waqaf_ibtida': TajweedDrillDeck(
      lessonId: 'waqaf_ibtida',
      titleId: "Tanda Waqaf & Ibtida'",
      titleEn: "Waqf (Stopping) Signs",
      titleAr: 'عَلَامَاتُ الْوَقْفِ وَالِابْتِدَاءِ',
      formula: 'مـ Wajib • لا Jangan • ج Boleh • قلى Utama Berhenti • صلى Utama Lanjut',
      highlightColor: Color(0xFF7C3AED),
      cards: [
        TajweedDrillCard(
          id: 'waq_1',
          prefixAr: 'ذَٰلِكَ ٱلْكِتَٰبُ لَا رَيْبَ ',
          focusAr: 'ۛ فِيهِ ۛ',
          suffixAr: ' هُدًى',
          latin: 'laa raiba ۛ fiih ۛ hudan',
          ref: 'Al-Baqarah 2:2 (Mu\'anaqah)',
          surah: 2,
          ayah: 2,
          startWord: 2,
          endWord: 4,
          tipId: 'Waqaf Mu\'anaqah (ۛ  ۛ): berhenti di SALAH SATU tanda titik tiga saja, jangan berhenti di keduanya.',
          tipEn: 'Mu\'anaqah (ۛ  ۛ): pause at ONLY ONE of the two three-dot marks, not both.',
        ),
        TajweedDrillCard(
          id: 'waq_2',
          prefixAr: 'إِنَّمَا يَسْتَجِيبُ ٱلَّذِينَ يَسْمَعُونَ ',
          focusAr: 'ۘ',
          suffixAr: ' وَٱلْمَوْتَىٰ',
          latin: 'yasma\'uun (Waqaf Lazim مـ)',
          ref: "Al-An'am 6:36",
          tipId: 'Waqaf Lazim (مـ / ۘ): WAJIB berhenti di sini agar makna kalimat tidak bercampur & keliru.',
          tipEn: 'Waqf Lazim (مـ): mandatory stop so the verse meaning stays accurate.',
        ),
        TajweedDrillCard(
          id: 'waq_3',
          prefixAr: 'وَمَا يَعْلَمُ تَأْوِيلَهُۥٓ إِلَّا ٱللَّهُ ',
          focusAr: 'ۗ',
          suffixAr: '',
          latin: 'illallaah (Al-Waqfu Aula قلى)',
          ref: 'Ali Imran 3:7',
          tipId: 'Waqaf Aula (قلى / ۗ): lebih utama BERHENTI karena makna kalimat sudah sempurna.',
          tipEn: 'Waqf Aula (قلى): stopping here is preferred as the thought is complete.',
        ),
        TajweedDrillCard(
          id: 'waq_4',
          prefixAr: 'وَلَا تَقْرَبَا هَٰذِهِ ٱلشَّجَرَةَ ',
          focusAr: 'ۖ',
          suffixAr: ' فَتَكُونَا',
          latin: 'asy-syajarata (Al-Washlu Aula صلى)',
          ref: 'Al-Baqarah 2:35',
          tipId: 'Washal Aula (صلى / ۖ): boleh berhenti bila napas habis, namun lebih utama DILANJUTKAN.',
          tipEn: 'Wasl Aula (صلى): continuing is preferred, though pausing is allowed.',
        ),
        TajweedDrillCard(
          id: 'waq_5',
          prefixAr: 'ٱلَّذِينَ تَتَوَفَّىٰهُمُ ٱلْمَلَٰٓئِكَةُ طَيِّبِينَ ',
          focusAr: 'ۙ',
          suffixAr: ' يَقُولُونَ',
          latin: 'thayyibiin (Laa Waqfa لا)',
          ref: 'An-Nahl 16:32',
          tipId: 'Waqaf Mamnu\' (لا / ۙ): JANGAN berhenti di tengah kalimat; jika terpaksa berhenti, ulangi dari kata sebelumnya.',
          tipEn: 'No-Stop (لا): do not stop here; if out of breath, resume from a word earlier.',
        ),
      ],
    ),
  };

  static TajweedDrillDeck? deckForLesson(String lessonId) => decks[lessonId];
}

/// Full-Screen **Zen Tajwid Flashcard Drill** (`< 5/29 >`) inspired by Learn Quran
/// Tajwid, supercharged with mi-qro's real Qori playback, slow-motion speed toggle,
/// live mic recording + A/B self-playback, and voiced harakat duration AI check.
class TajweedFlashcardDrillScreen extends StatefulWidget {
  final TajweedDrillDeck deck;
  final VoidCallback? onLessonCompleted;

  const TajweedFlashcardDrillScreen({
    super.key,
    required this.deck,
    this.onLessonCompleted,
  });

  static Future<void> show(
    BuildContext context, {
    required TajweedDrillDeck deck,
    VoidCallback? onLessonCompleted,
  }) {
    return Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => TajweedFlashcardDrillScreen(
          deck: deck,
          onLessonCompleted: onLessonCompleted,
        ),
      ),
    );
  }

  @override
  State<TajweedFlashcardDrillScreen> createState() =>
      _TajweedFlashcardDrillScreenState();
}

class _TajweedFlashcardDrillScreenState
    extends State<TajweedFlashcardDrillScreen> {
  late final PageController _pageCtrl;
  final QuranAudioService _quranAudio = QuranAudioService.instance;
  final IqroAudioService _iqroAudio = IqroAudioService.instance;

  int _index = 0;
  bool _showLatin = true;
  bool _slowMode = false;
  bool _playingQori = false;

  // Per-card mic recording & AI voice duration feedback
  AudioRecorder? _recorder;
  StreamSubscription<Uint8List>? _recSub;
  bool _isRecording = false;
  final List<int> _pcmSamples = [];
  double _liveRms = 0.0;
  AudioPlayer? _selfPlayer;
  bool _playingSelf = false;

  // Map cardId -> recorded WAV + AI feedback text
  final Map<String, Uint8List> _recordedWavByCard = {};
  final Map<String, _AiVoiceFeedback> _feedbackByCard = {};
  final Set<String> _practicedIds = {};

  @override
  void initState() {
    super.initState();
    _pageCtrl = PageController();
    unawaited(_loadPracticed());
  }

  Future<void> _loadPracticed() async {
    final loaded = await TajweedDrillCatalog.loadPracticedCardIds();
    if (mounted) {
      setState(() => _practicedIds.addAll(loaded));
    }
  }

  @override
  void dispose() {
    _pageCtrl.dispose();
    unawaited(_stopRecording(analyze: false));
    unawaited(_selfPlayer?.dispose());
    unawaited(_quranAudio.stop());
    unawaited(_iqroAudio.stop());
    super.dispose();
  }

  bool get _isId => AppState.instance.isIndonesian;

  TajweedDrillCard get _currentCard =>
      widget.deck.cards[_index.clamp(0, widget.deck.cards.length - 1)];

  void _goTo(int nextIdx) {
    final clamped = nextIdx.clamp(0, widget.deck.cards.length - 1);
    if (clamped == _index) return;
    HapticFeedback.selectionClick();
    if (_isRecording) {
      unawaited(_stopRecording(analyze: false));
    }
    _pageCtrl.animateToPage(
      clamped,
      duration: const Duration(milliseconds: 240),
      curve: Curves.easeOutCubic,
    );
  }

  Future<void> _playQori() async {
    HapticFeedback.selectionClick();
    if (_isRecording) await _stopRecording(analyze: false);
    await _selfPlayer?.stop();
    await _quranAudio.stop();
    await _iqroAudio.stop();

    final card = _currentCard;
    if (mounted) setState(() => _playingQori = true);
    try {
      final prevSpeed = _quranAudio.playbackSpeed;
      if (_slowMode) {
        await _quranAudio.setPlaybackSpeed(0.75);
      } else if (prevSpeed != 1.0) {
        await _quranAudio.setPlaybackSpeed(1.0);
      }

      if (card.surah != null &&
          card.ayah != null &&
          card.startWord != null &&
          card.endWord != null) {
        await _quranAudio.playWord(
          surah: card.surah!,
          ayah: card.ayah!,
          wordIndex: card.startWord!,
          endWordIndex: card.endWord!,
        );
      } else {
        await _iqroAudio.speakArabic(
          card.fullArabic,
          latinText: card.latin,
          inQuran: true,
        );
      }
      await _markPracticed(card.id);
    } finally {
      if (mounted) setState(() => _playingQori = false);
    }
  }

  Future<void> _toggleRecord() async {
    if (_isRecording) {
      await _stopRecording(analyze: true);
      return;
    }
    HapticFeedback.mediumImpact();
    await _quranAudio.stop();
    await _iqroAudio.stop();
    await _selfPlayer?.stop();

    try {
      final rec = AudioRecorder();
      final ok = await rec.hasPermission();
      if (!ok) {
        await rec.dispose();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                _isId ? 'Izin mikrofon ditolak.' : 'Microphone permission denied.',
              ),
            ),
          );
        }
        return;
      }

      final stream = await rec.startStream(
        const RecordConfig(
          encoder: AudioEncoder.pcm16bits,
          sampleRate: 16000,
          numChannels: 1,
        ),
      );

      _recorder = rec;
      _pcmSamples.clear();
      _liveRms = 0.0;
      _isRecording = true;
      _recSub = stream.listen((bytes) {
        if (!_isRecording || bytes.length < 2) return;
        final aligned = bytes.offsetInBytes % 2 != 0
            ? Uint8List.fromList(bytes)
            : bytes;
        final i16 = Int16List.view(
          aligned.buffer,
          aligned.offsetInBytes,
          aligned.lengthInBytes ~/ 2,
        );
        _pcmSamples.addAll(i16);

        // Compute recent chunk RMS for live level ring
        double sumSq = 0.0;
        for (int i = 0; i < i16.length; i++) {
          final v = i16[i] / 32768.0;
          sumSq += v * v;
        }
        final rms = math.sqrt(sumSq / math.max(1, i16.length));
        if (mounted) {
          setState(() => _liveRms = (rms * 5.0).clamp(0.0, 1.0));
        }

        // Auto-stop safety at 7 seconds
        if (_pcmSamples.length >= 16000 * 7) {
          unawaited(_stopRecording(analyze: true));
        }
      });

      if (mounted) setState(() {});
    } catch (e) {
      _isRecording = false;
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Mic error: $e')),
        );
      }
    }
  }

  Future<void> _stopRecording({required bool analyze}) async {
    _isRecording = false;
    _liveRms = 0.0;
    try {
      await _recSub?.cancel();
    } catch (_) {}
    _recSub = null;
    final rec = _recorder;
    _recorder = null;
    if (rec != null) {
      try {
        await rec.stop();
        await rec.dispose();
      } catch (_) {}
    }

    if (analyze && _pcmSamples.length > 1600) {
      final card = _currentCard;
      final wav = _encodeWav16k(_pcmSamples);
      final feedback = _evaluateVoice(_pcmSamples, card);
      _recordedWavByCard[card.id] = wav;
      _feedbackByCard[card.id] = feedback;
      await _markPracticed(card.id);
    }

    if (mounted) setState(() {});
  }

  _AiVoiceFeedback _evaluateVoice(List<int> pcm, TajweedDrillCard card) {
    // Compute voiced frames (20ms windows = 320 samples) above adaptive noise floor
    const int frameSize = 320;
    final List<double> frameRms = [];
    double peak = 0.0;
    for (int i = 0; i + frameSize <= pcm.length; i += frameSize) {
      double sumSq = 0.0;
      for (int j = 0; j < frameSize; j++) {
        final v = pcm[i + j] / 32768.0;
        sumSq += v * v;
      }
      final r = math.sqrt(sumSq / frameSize);
      if (r > peak) peak = r;
      frameRms.add(r);
    }

    if (peak < 0.015) {
      return _AiVoiceFeedback(
        isGood: false,
        titleId: 'Suara terlalu pelan — coba dekatkan mikrofon',
        titleEn: 'Voice too quiet — try speaking closer to the mic',
        detailId: 'Rekam ulang lalu tekan 🔊 untuk mendengar suara Anda.',
        detailEn: 'Record again and tap 🔊 to compare with Qori.',
      );
    }

    final threshold = math.max(0.014, peak * 0.16);
    int voicedFrames = 0;
    int longestRun = 0;
    int curRun = 0;
    for (final r in frameRms) {
      if (r >= threshold) {
        voicedFrames++;
        curRun++;
        if (curRun > longestRun) longestRun = curRun;
      } else {
        curRun = 0;
      }
    }
    final voicedSec = voicedFrames * 0.02;
    // Standard Tadwir pacing: ~0.26s per harakat
    final estHarakat = (longestRun * 0.02) / 0.26;
    final target = card.targetHarakat;

    if (target != null) {
      final low = target * 0.65;
      final high = target * 1.55;
      if (estHarakat >= low && estHarakat <= high) {
        return _AiVoiceFeedback(
          isGood: true,
          titleId:
              'Mantap! Panjang suara ≈ ${estHarakat.toStringAsFixed(1)} harakat (Target ${target.toStringAsFixed(target == 4.5 ? 1 : 0)}h)',
          titleEn:
              'Great! Sustained ≈ ${estHarakat.toStringAsFixed(1)} counts (Target ${target.toStringAsFixed(target == 4.5 ? 1 : 0)})',
          detailId: 'Tekan 🔊 untuk bandingkan kualitas makhraj dengan Qori.',
          detailEn: 'Tap 🔊 to compare pronunciation clarity against the Qori.',
        );
      } else if (estHarakat < low) {
        return _AiVoiceFeedback(
          isGood: false,
          titleId:
              'Terlalu pendek (≈ ${estHarakat.toStringAsFixed(1)}h) — tahan lebih lama ke ${target.toStringAsFixed(target == 4.5 ? 1 : 0)} harakat',
          titleEn:
              'Too short (≈ ${estHarakat.toStringAsFixed(1)}) — hold longer toward ${target.toStringAsFixed(target == 4.5 ? 1 : 0)} counts',
          detailId: 'Dengar ▶ Qori lalu ulangi dengan tempo lebih tenang.',
          detailEn: 'Listen to ▶ Qori then repeat at a calmer pace.',
        );
      } else {
        return _AiVoiceFeedback(
          isGood: true,
          titleId:
              'Suara terekam (${voicedSec.toStringAsFixed(1)} dtk • ≈ ${estHarakat.toStringAsFixed(1)}h)',
          titleEn:
              'Recorded (${voicedSec.toStringAsFixed(1)}s • ≈ ${estHarakat.toStringAsFixed(1)} counts)',
          detailId: 'Tekan 🔊 untuk cek apakah kadar panjang sudah seimbang.',
          detailEn: 'Tap 🔊 to check if your elongation length matches the Qori.',
        );
      }
    }

    return _AiVoiceFeedback(
      isGood: true,
      titleId: 'Terekam jelas (${voicedSec.toStringAsFixed(1)} dtk) ✓',
      titleEn: 'Recorded clearly (${voicedSec.toStringAsFixed(1)}s) ✓',
      detailId: 'Tekan 🔊 untuk dengar suara Anda & bandingkan dengan ▶ Qori.',
      detailEn: 'Tap 🔊 to hear your voice and compare with ▶ Qori.',
    );
  }

  Future<void> _playSelfAudio() async {
    final wav = _recordedWavByCard[_currentCard.id];
    if (wav == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            _isId
                ? 'Tekan ikon 🎙️ dulu untuk merekam bacaan Anda.'
                : 'Tap 🎙️ first to record your pronunciation.',
          ),
        ),
      );
      return;
    }
    HapticFeedback.selectionClick();
    await _quranAudio.stop();
    await _iqroAudio.stop();
    try {
      final player = _selfPlayer ??= AudioPlayer();
      await player.stop();
      await player.setAudioSource(_DrillWavAudioSource(wav));
      if (mounted) setState(() => _playingSelf = true);
      await player.play();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Playback error: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _playingSelf = false);
    }
  }

  Future<void> _markPracticed(String cardId) async {
    if (_practicedIds.add(cardId)) {
      if (mounted) setState(() {});
      await TajweedDrillCatalog.savePracticedCardId(cardId);
      final doneCount = widget.deck.cards
          .where((c) => _practicedIds.contains(c.id))
          .length;
      if (doneCount == widget.deck.cards.length) {
        widget.onLessonCompleted?.call();
      }
    }
  }

  void _showHintSheet() {
    HapticFeedback.selectionClick();
    final card = _currentCard;
    final accent = widget.deck.highlightColor;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF072B3A),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 38,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.white24,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Icon(Icons.lightbulb_rounded, color: accent, size: 22),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _isId
                          ? '${widget.deck.titleId} • Panduan Kartu'
                          : '${widget.deck.titleEn} • Card Guide',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 15.5,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                  Text(
                    widget.deck.titleAr,
                    textDirection: TextDirection.rtl,
                    style: TextStyle(
                      fontFamily: 'HafsSmart',
                      color: accent,
                      fontSize: 18,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.06),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: accent.withValues(alpha: 0.35)),
                ),
                child: Text(
                  '${_isId ? "Rumus" : "Rule"}: ${widget.deck.formula}',
                  style: TextStyle(
                    color: accent,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                _isId ? card.tipId : card.tipEn,
                style: const TextStyle(
                  color: Color(0xFFE2F1F8),
                  fontSize: 13.5,
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  const Icon(Icons.menu_book_rounded,
                      size: 15, color: Colors.white54),
                  const SizedBox(width: 6),
                  Text(
                    '${card.ref}  •  ${card.latin}',
                    style: const TextStyle(
                      color: Colors.white70,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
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

  @override
  Widget build(BuildContext context) {
    final deck = widget.deck;
    final total = deck.cards.length;
    final card = _currentCard;
    final accent = deck.highlightColor;
    final bool hasSelfRecording = _recordedWavByCard.containsKey(card.id);
    final _AiVoiceFeedback? feedback = _feedbackByCard[card.id];
    final int practicedInDeck =
        deck.cards.where((c) => _practicedIds.contains(c.id)).length;

    return Scaffold(
      backgroundColor: const Color(0xFF042A38),
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            colors: [Color(0xFF063242), Color(0xFF031F2B)],
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
          ),
        ),
        child: SafeArea(
          child: Column(
            children: [
              // ── Top Bar ──
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 6, 12, 4),
                child: Row(
                  children: [
                    IconButton(
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.arrow_back_rounded,
                          color: Colors.white),
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _isId ? deck.titleId : deck.titleEn,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 16.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          Text(
                            '${deck.titleAr}  •  $practicedInDeck/$total ${_isId ? "dilatih" : "drilled"}',
                            style: const TextStyle(
                              color: Colors.white60,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                    // Slow speed toggle (0.75x / 1.0x)
                    InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: () {
                        HapticFeedback.selectionClick();
                        setState(() => _slowMode = !_slowMode);
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: _slowMode
                              ? accent.withValues(alpha: 0.25)
                              : Colors.white.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: _slowMode ? accent : Colors.white24,
                          ),
                        ),
                        child: Text(
                          _slowMode ? '0.75×' : '1.0×',
                          style: TextStyle(
                            color: _slowMode ? accent : Colors.white70,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    // Latin transliteration toggle
                    InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: () {
                        HapticFeedback.selectionClick();
                        setState(() => _showLatin = !_showLatin);
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: _showLatin
                              ? Colors.white.withValues(alpha: 0.14)
                              : Colors.white.withValues(alpha: 0.05),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: _showLatin ? Colors.white38 : Colors.white12,
                          ),
                        ),
                        child: Text(
                          'Aa',
                          style: TextStyle(
                            color: _showLatin ? Colors.white : Colors.white38,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              // ── Step Counter Pager (< 5/10 >) ──
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    IconButton(
                      onPressed: _index > 0 ? () => _goTo(_index - 1) : null,
                      icon: Icon(
                        Icons.chevron_left_rounded,
                        size: 30,
                        color: _index > 0 ? Colors.white70 : Colors.white24,
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.06),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: Colors.white24),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '${_index + 1}/$total',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 14,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          if (_practicedIds.contains(card.id)) ...[
                            const SizedBox(width: 6),
                            const Icon(
                              Icons.check_circle_rounded,
                              size: 15,
                              color: Color(0xFF34D399),
                            ),
                          ],
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed:
                          _index < total - 1 ? () => _goTo(_index + 1) : null,
                      icon: Icon(
                        Icons.chevron_right_rounded,
                        size: 30,
                        color: _index < total - 1
                            ? Colors.white70
                            : Colors.white24,
                      ),
                    ),
                  ],
                ),
              ),

              // Subtle progress bar
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 28),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: LinearProgressIndicator(
                    value: (total == 0) ? 0.0 : ((_index + 1) / total),
                    minHeight: 3.5,
                    backgroundColor: Colors.white12,
                    valueColor: AlwaysStoppedAnimation<Color>(accent),
                  ),
                ),
              ),

              // ── Swipeable Giant Arabic Flashcard Area ──
              Expanded(
                child: PageView.builder(
                  controller: _pageCtrl,
                  itemCount: total,
                  onPageChanged: (i) {
                    if (_isRecording) unawaited(_stopRecording(analyze: false));
                    setState(() => _index = i);
                  },
                  itemBuilder: (context, i) {
                    final item = deck.cards[i];
                    final bool isShort = item.fullArabic.length <= 7;
                    final double fontSize = isShort ? 86.0 : 54.0;
                    return Center(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 24),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            // Tap giant word to play Qori
                            GestureDetector(
                              onTap: _playQori,
                              child: Directionality(
                                textDirection: TextDirection.rtl,
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text.rich(
                                    TextSpan(
                                      style: TextStyle(
                                        fontFamily: 'AmiriQuran',
                                        fontFamilyFallback: const ['HafsSmart'],
                                        fontSize: fontSize,
                                        height: 1.45,
                                        color: Colors.white,
                                      ),
                                      children: [
                                        if (item.prefixAr.isNotEmpty)
                                          TextSpan(text: item.prefixAr),
                                        TextSpan(
                                          text: item.focusAr,
                                          style: TextStyle(color: accent),
                                        ),
                                        if (item.suffixAr.isNotEmpty)
                                          TextSpan(text: item.suffixAr),
                                      ],
                                    ),
                                    textAlign: TextAlign.center,
                                  ),
                                ),
                              ),
                            ),
                            if (item.targetHarakat != null) ...[
                              const SizedBox(height: 10),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 11,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: accent.withValues(alpha: 0.16),
                                  borderRadius: BorderRadius.circular(999),
                                  border: Border.all(
                                    color: accent.withValues(alpha: 0.45),
                                  ),
                                ),
                                child: Text(
                                  _isId
                                      ? 'Target Panjang: ${item.targetHarakat == 4.5 ? "4–5" : item.targetHarakat!.toInt()} Harakat'
                                      : 'Target Hold: ${item.targetHarakat == 4.5 ? "4–5" : item.targetHarakat!.toInt()} Counts',
                                  style: TextStyle(
                                    color: accent,
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),

              // ── Live Recording Meter OR AI Voice Feedback Banner ──
              if (_isRecording)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFEF4444).withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: const Color(0xFFEF4444).withValues(alpha: 0.55),
                      ),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.fiber_manual_record_rounded,
                            color: Color(0xFFEF4444), size: 16),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _isId
                                    ? 'Merekam suara... ketuk 🎙️ untuk selesai'
                                    : 'Recording... tap 🎙️ to stop & evaluate',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              const SizedBox(height: 5),
                              ClipRRect(
                                borderRadius: BorderRadius.circular(999),
                                child: LinearProgressIndicator(
                                  value: _liveRms.clamp(0.06, 1.0),
                                  minHeight: 5,
                                  backgroundColor: Colors.white12,
                                  valueColor:
                                      const AlwaysStoppedAnimation<Color>(
                                    Color(0xFF34D399),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                )
              else if (feedback != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: (feedback.isGood
                              ? const Color(0xFF10B981)
                              : const Color(0xFFF59E0B))
                          .withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: (feedback.isGood
                                ? const Color(0xFF10B981)
                                : const Color(0xFFF59E0B))
                            .withValues(alpha: 0.5),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _isId ? feedback.titleId : feedback.titleEn,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          _isId ? feedback.detailId : feedback.detailEn,
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 11.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

              // ── Subtle Latin Transliteration + Reference (Screenshot 2) ──
              if (_showLatin)
                Padding(
                  padding: const EdgeInsets.only(bottom: 14),
                  child: Column(
                    children: [
                      Text(
                        card.latin,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 17,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0.3,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        card.ref,
                        style: const TextStyle(
                          color: Colors.white54,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                )
              else
                const SizedBox(height: 16),

              // ── 4 Bottom Minimalist Action Buttons (▶ 💡   🔊 🎙️) ──
              Padding(
                padding: const EdgeInsets.fromLTRB(26, 4, 26, 22),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        _ZenCircleButton(
                          icon: _playingQori
                              ? Icons.graphic_eq_rounded
                              : Icons.play_arrow_rounded,
                          tooltip: _isId ? 'Putar Qori' : 'Play Qori',
                          bg: const Color(0xFF0E6C8F),
                          fg: Colors.white,
                          onTap: _playQori,
                        ),
                        const SizedBox(width: 14),
                        _ZenCircleButton(
                          icon: Icons.lightbulb_outline_rounded,
                          tooltip: _isId ? 'Penjelasan' : 'Hint',
                          bg: const Color(0xFF0E6C8F),
                          fg: Colors.white,
                          onTap: _showHintSheet,
                        ),
                      ],
                    ),
                    Row(
                      children: [
                        _ZenCircleButton(
                          icon: _playingSelf
                              ? Icons.graphic_eq_rounded
                              : Icons.volume_up_rounded,
                          tooltip: _isId
                              ? 'Putar Rekaman Saya'
                              : 'Play My Recording',
                          bg: hasSelfRecording
                              ? const Color(0xFF10B981)
                              : Colors.white.withValues(alpha: 0.22),
                          fg: hasSelfRecording ? Colors.white : Colors.white54,
                          onTap: _playSelfAudio,
                        ),
                        const SizedBox(width: 14),
                        _ZenCircleButton(
                          icon: _isRecording
                              ? Icons.stop_rounded
                              : Icons.mic_rounded,
                          tooltip: _isId ? 'Rekam & Uji Suara' : 'Record & Test',
                          bg: _isRecording
                              ? const Color(0xFFEF4444)
                              : const Color(0xFF0E6C8F),
                          fg: Colors.white,
                          ringColor: _isRecording ? Colors.amberAccent : null,
                          onTap: _toggleRecord,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AiVoiceFeedback {
  final bool isGood;
  final String titleId;
  final String titleEn;
  final String detailId;
  final String detailEn;

  const _AiVoiceFeedback({
    required this.isGood,
    required this.titleId,
    required this.titleEn,
    required this.detailId,
    required this.detailEn,
  });
}

class _ZenCircleButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final Color bg;
  final Color fg;
  final Color? ringColor;
  final VoidCallback onTap;

  const _ZenCircleButton({
    required this.icon,
    required this.tooltip,
    required this.bg,
    required this.fg,
    this.ringColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          width: 54,
          height: 54,
          decoration: BoxDecoration(
            color: bg,
            shape: BoxShape.circle,
            border: ringColor != null
                ? Border.all(color: ringColor!, width: 2.2)
                : Border.all(color: Colors.white.withValues(alpha: 0.14)),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.25),
                blurRadius: 8,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          alignment: Alignment.center,
          child: Icon(icon, color: fg, size: 26),
        ),
      ),
    );
  }
}

// ignore: experimental_member_use
class _DrillWavAudioSource extends StreamAudioSource {
  final Uint8List _buffer;
  _DrillWavAudioSource(this._buffer);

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
