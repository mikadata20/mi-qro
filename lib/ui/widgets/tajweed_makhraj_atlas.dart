import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../audio/quran_audio_service.dart';
import '../../core/app_state.dart';
import '../../iqro/iqro_audio_service.dart';

/// The 5 classical primary Makharijul Huruf groups, ordered from the most
/// tangible (lips & nasal cavity) to throat, tongue, and open oral cavity.
enum MakhrajMajorGroup {
  syafatan, // 1. Bibir (شَفَتَيْنِ)
  khaisyum, // 2. Rongga Hidung (خَيْشُومٌ)
  halq,     // 3. Tenggorokan (حَلْقٌ)
  lisan,    // 4. Lidah (لِسَانٌ)
  jauf,     // 5. Rongga Mulut & Tenggorokan (جَوْفٌ)
}

class MakhrajAtlasEntry {
  final String id;
  final String baseChar;
  final String displayGlyph;
  final String name;
  final String speakText;
  final MakhrajMajorGroup group;
  final String subZoneId;
  final String subZoneEn;
  final String descId;
  final String descEn;
  final List<String> sifatId;
  final List<String> sifatEn;
  final String exampleWordAr;
  final String exampleRef;
  final int exampleSurah;
  final int exampleAyah;
  final int exampleWordIndex;

  /// Offline bundled authentic Saudi Arabic pronunciation MP3 for this letter/makhraj.
  String get audioAssetPath => 'assets/tajweed/makhraj/$id.mp3';

  /// Normalized articulation point on the left sagittal head canvas (0..1, 0..1).
  final Offset sagittalPoint;

  /// Optional normalized articulation point on the right top-down tongue map (0..1, 0..1).
  final Offset? tonguePoint;

  /// True for ض (Dhad) which presses both left & right sides of the tongue.
  final bool dualTongueSides;

  /// True for Khaisyum / nasal letters (مّ, نّ, م, ن) to illuminate Ghunnah cavity.
  final bool highlightNasal;

  /// True for Al-Jauf long vowels (Mad) to illuminate open airflow channel.
  final bool highlightJauf;

  /// True for Khaisyum tiles to display the dotted-circle ghunnah visual cue.
  final bool showDottedCue;

  /// Optional minimal pair id (matches TajweedAcademyScreen._minimalPairs).
  final String? pairId;

  const MakhrajAtlasEntry({
    required this.id,
    required this.baseChar,
    required this.displayGlyph,
    required this.name,
    required this.speakText,
    required this.group,
    required this.subZoneId,
    required this.subZoneEn,
    required this.descId,
    required this.descEn,
    required this.sifatId,
    required this.sifatEn,
    required this.exampleWordAr,
    required this.exampleRef,
    required this.exampleSurah,
    required this.exampleAyah,
    required this.exampleWordIndex,
    required this.sagittalPoint,
    this.tonguePoint,
    this.dualTongueSides = false,
    this.highlightNasal = false,
    this.highlightJauf = false,
    this.showDottedCue = false,
    this.pairId,
  });
}

/// Interactive Dual-View **Atlas Makharijul Huruf** (Penampang Kepala + Peta Lidah
/// Tampak Atas + Grid 5 Zona Makhraj Utama + Sifatul Huruf + Audio).
class TajweedMakhrajAtlas extends StatefulWidget {
  final String selectedEntryId;
  final ValueChanged<MakhrajAtlasEntry> onSelectEntry;
  final ValueChanged<String>? onOpenPair;

  const TajweedMakhrajAtlas({
    super.key,
    required this.selectedEntryId,
    required this.onSelectEntry,
    this.onOpenPair,
  });

  static const List<MakhrajAtlasEntry> catalog = [
    // ── 1. BIBIR (ASY-SYAFATAN) ───────────────────────────────────────────
    MakhrajAtlasEntry(
      id: 'ba',
      baseChar: 'ب',
      displayGlyph: 'ب',
      name: 'Ba',
      speakText: 'بَاءْ',
      group: MakhrajMajorGroup.syafatan,
      subZoneId: 'Dua Bibir Rapat (Bagian Basah)',
      subZoneEn: 'Both Lips Closed (Inner Edge)',
      descId: 'Merapatkan bibir atas dan bawah dengan mantap lalu dilepas. Saat sukun wajib memantul (Qalqalah).',
      descEn: 'Press upper and lower lips firmly together and release. Bounces (Qalqalah) when vowelless.',
      sifatId: ['Tipis', 'Mantul (Qalqalah)', 'Suara Tertahan'],
      sifatEn: ['Light', 'Echo (Qalqalah)', 'Plosive'],
      exampleWordAr: 'بِسْمِ',
      exampleRef: 'Al-Fatihah 1:1',
      exampleSurah: 1,
      exampleAyah: 1,
      exampleWordIndex: 0,
      sagittalPoint: Offset(0.24, 0.56),
    ),
    MakhrajAtlasEntry(
      id: 'fa',
      baseChar: 'ف',
      displayGlyph: 'ف',
      name: 'Fa',
      speakText: 'فَاءْ',
      group: MakhrajMajorGroup.syafatan,
      subZoneId: 'Bibir Bawah & Ujung Gigi Seri Atas',
      subZoneEn: 'Inner Lower Lip & Upper Front Teeth',
      descId: 'Ujung gigi seri atas menyentuh lembut perut bibir bawah disertai hembusan udara halus.',
      descEn: 'Edges of upper front teeth touch the inner lower lip with smooth airflow.',
      sifatId: ['Tipis', 'Napas Mengalir (Hams)', 'Suara Mengalir'],
      sifatEn: ['Light', 'Whispered (Hams)', 'Fricative'],
      exampleWordAr: 'فِيهِ',
      exampleRef: 'Al-Baqarah 2:2',
      exampleSurah: 2,
      exampleAyah: 2,
      exampleWordIndex: 4,
      sagittalPoint: Offset(0.27, 0.55),
    ),
    MakhrajAtlasEntry(
      id: 'mim',
      baseChar: 'م',
      displayGlyph: 'م',
      name: 'Mim',
      speakText: 'مِيمْ',
      group: MakhrajMajorGroup.syafatan,
      subZoneId: 'Dua Bibir Rapat (Bagian Kering) + Hidung',
      subZoneEn: 'Both Lips Gently Closed + Nasal',
      descId: 'Merapatkan kedua bibir dengan lembut sambil mengalirkan resonansi ringan ke rongga hidung.',
      descEn: 'Close both lips gently while allowing light nasal resonance.',
      sifatId: ['Tipis', 'Dengung Ringan', 'Tawassuth'],
      sifatEn: ['Light', 'Light Nasal', 'Moderate Flow'],
      exampleWordAr: 'مَٰلِكِ',
      exampleRef: 'Al-Fatihah 1:4',
      exampleSurah: 1,
      exampleAyah: 4,
      exampleWordIndex: 0,
      sagittalPoint: Offset(0.24, 0.56),
      highlightNasal: true,
    ),
    MakhrajAtlasEntry(
      id: 'waw',
      baseChar: 'و',
      displayGlyph: 'و',
      name: 'Waw',
      speakText: 'وَاوْ',
      group: MakhrajMajorGroup.syafatan,
      subZoneId: 'Dua Bibir Memonyong Terbuka',
      subZoneEn: 'Both Lips Rounded Forward',
      descId: 'Membulatkan kedua bibir ke depan dengan menyisakan celah kecil di tengah untuk aliran suara.',
      descEn: 'Round both lips forward leaving a small central opening for smooth airflow.',
      sifatId: ['Tipis', 'Bibir Bulat', 'Suara Mengalir'],
      sifatEn: ['Light', 'Rounded Lips', 'Flowing'],
      exampleWordAr: 'وَلَا',
      exampleRef: 'Al-Fatihah 1:7',
      exampleSurah: 1,
      exampleAyah: 7,
      exampleWordIndex: 7,
      sagittalPoint: Offset(0.20, 0.55),
    ),

    // ── 2. RONGGA HIDUNG (AL-KHAISYUM) ───────────────────────────────────
    MakhrajAtlasEntry(
      id: 'mim_ghunnah',
      baseChar: 'م',
      displayGlyph: 'مّ',
      name: 'Mim Tasydid (Ghunnah)',
      speakText: 'أَمَّ',
      group: MakhrajMajorGroup.khaisyum,
      subZoneId: 'Rongga Hidung — Ghunnah Musyaddadah',
      subZoneEn: 'Nasal Cavity — Doubled Ghunnah',
      descId: 'Bibir rapat sempurna sambil menahan dengung kuat di pangkal hidung tepat 2 harakat (Ghunnah).',
      descEn: 'Keep lips closed while holding a rich nasal resonance for 2 full counts (Ghunnah).',
      sifatId: ['Dengung 2 Harakat', 'Aliran Hidung', 'Wajib Ghunnah'],
      sifatEn: ['2-Count Nasal', 'Khaisyum Flow', 'Mandatory Ghunnah'],
      exampleWordAr: 'عَمَّ',
      exampleRef: "An-Naba' 78:1",
      exampleSurah: 78,
      exampleAyah: 1,
      exampleWordIndex: 0,
      sagittalPoint: Offset(0.39, 0.34),
      highlightNasal: true,
      showDottedCue: true,
    ),
    MakhrajAtlasEntry(
      id: 'nun_ghunnah',
      baseChar: 'ن',
      displayGlyph: 'نّ',
      name: 'Nun Tasydid (Ghunnah)',
      speakText: 'إِنَّ',
      group: MakhrajMajorGroup.khaisyum,
      subZoneId: 'Rongga Hidung — Ghunnah Musyaddadah',
      subZoneEn: 'Nasal Cavity — Doubled Ghunnah',
      descId: 'Ujung lidah menempel gusi atas sambil mengalirkan dengung jelas dari rongga hidung selama 2 harakat.',
      descEn: 'Tongue tip rests on upper gums while vibrating a clear nasal tone for 2 counts.',
      sifatId: ['Dengung 2 Harakat', 'Aliran Hidung', 'Wajib Ghunnah'],
      sifatEn: ['2-Count Nasal', 'Khaisyum Flow', 'Mandatory Ghunnah'],
      exampleWordAr: 'إِنَّآ',
      exampleRef: 'Al-Kautsar 108:1',
      exampleSurah: 108,
      exampleAyah: 1,
      exampleWordIndex: 0,
      sagittalPoint: Offset(0.39, 0.34),
      tonguePoint: Offset(0.50, 0.62),
      highlightNasal: true,
      showDottedCue: true,
    ),

    // ── 3. TENGGOROKAN (AL-HALQ) ──────────────────────────────────────────
    MakhrajAtlasEntry(
      id: 'hamzah',
      baseChar: 'ا',
      displayGlyph: 'ء',
      name: 'Hamzah',
      speakText: 'هَمْزَةْ',
      group: MakhrajMajorGroup.halq,
      subZoneId: 'Pangkal Tenggorokan (Aqshal Halq)',
      subZoneEn: 'Deepest Throat (Aqshal Halq)',
      descId: 'Keluar tegas dari pangkal tenggorokan paling bawah (pita suara) dengan suara putus bersih, tidak memantul.',
      descEn: 'Produced crisply from the deepest throat (glottal stop) cleanly without bouncing.',
      sifatId: ['Tipis', 'Suara Tertahan (Syiddah)', 'Tegas (Jahr)'],
      sifatEn: ['Light', 'Glottal Stop', 'Voiced'],
      exampleWordAr: 'أَنْعَمْتَ',
      exampleRef: 'Al-Fatihah 1:7',
      exampleSurah: 1,
      exampleAyah: 7,
      exampleWordIndex: 2,
      sagittalPoint: Offset(0.67, 0.85),
      pairId: 'ain_hamzah',
    ),
    MakhrajAtlasEntry(
      id: 'ha_besar',
      baseChar: 'ه',
      displayGlyph: 'هـ',
      name: 'Ha (Besar)',
      speakText: 'هَاءْ',
      group: MakhrajMajorGroup.halq,
      subZoneId: 'Pangkal Tenggorokan (Aqshal Halq)',
      subZoneEn: 'Deepest Throat (Aqshal Halq)',
      descId: 'Hembusan udara lembut dan lapang dari pangkal tenggorokan dekat dada tanpa gesekan pedas.',
      descEn: 'Soft, airy breath from the deepest chest-level throat without sharp friction.',
      sifatId: ['Tipis', 'Napas Mengalir (Hams)', 'Lembut'],
      sifatEn: ['Light', 'Breathy (Hams)', 'Soft'],
      exampleWordAr: 'ٱهْدِنَا',
      exampleRef: 'Al-Fatihah 1:6',
      exampleSurah: 1,
      exampleAyah: 6,
      exampleWordIndex: 0,
      sagittalPoint: Offset(0.66, 0.83),
      pairId: 'ha_haa',
    ),
    MakhrajAtlasEntry(
      id: 'ain',
      baseChar: 'ع',
      displayGlyph: 'ع',
      name: "'Ain",
      speakText: 'عَيْنْ',
      group: MakhrajMajorGroup.halq,
      subZoneId: 'Tengah Tenggorokan (Wasathul Halq)',
      subZoneEn: 'Middle Throat (Wasathul Halq)',
      descId: 'Menyempitkan katup tengah tenggorokan sehingga keluar suara bulat, dalam, dan mengalir lembut (tidak ke hidung).',
      descEn: 'Constrict the middle pharynx for a deep, smooth resonant sound (avoid nasalizing).',
      sifatId: ['Tipis', 'Tawassuth', 'Tengah Tenggorokan'],
      sifatEn: ['Light', 'Moderate Flow', 'Pharyngeal'],
      exampleWordAr: 'نَعْبُدُ',
      exampleRef: 'Al-Fatihah 1:5',
      exampleSurah: 1,
      exampleAyah: 5,
      exampleWordIndex: 1,
      sagittalPoint: Offset(0.66, 0.72),
      pairId: 'ain_hamzah',
    ),
    MakhrajAtlasEntry(
      id: 'ha_pedas',
      baseChar: 'ح',
      displayGlyph: 'ح',
      name: 'Ha (Pedas)',
      speakText: 'حَاءْ',
      group: MakhrajMajorGroup.halq,
      subZoneId: 'Tengah Tenggorokan (Wasathul Halq)',
      subZoneEn: 'Middle Throat (Wasathul Halq)',
      descId: 'Udara mengalir bersih melalui penyempitan tengah tenggorokan sehingga terasa sedikit "pedas" & jernih tanpa serak.',
      descEn: 'Clean, crisp airflow through the narrowed middle throat without harsh raspiness.',
      sifatId: ['Tipis', 'Napas Mengalir (Hams)', 'Jernih'],
      sifatEn: ['Light', 'Whispered (Hams)', 'Crisp Friction'],
      exampleWordAr: 'ٱلْحَمْدُ',
      exampleRef: 'Al-Fatihah 1:2',
      exampleSurah: 1,
      exampleAyah: 2,
      exampleWordIndex: 0,
      sagittalPoint: Offset(0.67, 0.70),
      pairId: 'ha_haa',
    ),
    MakhrajAtlasEntry(
      id: 'ghain',
      baseChar: 'غ',
      displayGlyph: 'غ',
      name: 'Ghain',
      speakText: 'غَيْنْ',
      group: MakhrajMajorGroup.halq,
      subZoneId: 'Ujung Tenggorokan (Adnal Halq)',
      subZoneEn: 'Upper Throat (Adnal Halq)',
      descId: 'Keluar dari tenggorokan paling atas dekat akar lidah dengan getaran halus dan suara tebal (Isti\'la).',
      descEn: 'Upper throat near the tongue root with smooth voiced uvular vibration and heavy tone.',
      sifatId: ['Tebal (Isti\'la)', 'Suara Mengalir', 'Uvular'],
      sifatEn: ['Heavy (Isti\'la)', 'Flowing', 'Uvular'],
      exampleWordAr: 'غَيْرِ',
      exampleRef: 'Al-Fatihah 1:7',
      exampleSurah: 1,
      exampleAyah: 7,
      exampleWordIndex: 4,
      sagittalPoint: Offset(0.65, 0.59),
    ),
    MakhrajAtlasEntry(
      id: 'kha',
      baseChar: 'خ',
      displayGlyph: 'خ',
      name: 'Kha',
      speakText: 'خَاءْ',
      group: MakhrajMajorGroup.halq,
      subZoneId: 'Ujung Tenggorokan (Adnal Halq)',
      subZoneEn: 'Upper Throat (Adnal Halq)',
      descId: 'Dari tenggorokan bagian atas dekat langit-langit lunak dengan hembusan bergesek halus dan suara tebal.',
      descEn: 'Upper throat near the soft palate with gentle breathy friction and heavy tone.',
      sifatId: ['Tebal (Isti\'la)', 'Napas Mengalir (Hams)', 'Suara Mengalir'],
      sifatEn: ['Heavy (Isti\'la)', 'Breathy (Hams)', 'Fricative'],
      exampleWordAr: 'خَٰلِدُونَ',
      exampleRef: 'Al-Baqarah 2:39',
      exampleSurah: 2,
      exampleAyah: 39,
      exampleWordIndex: 9,
      sagittalPoint: Offset(0.64, 0.57),
    ),

    // ── 4. LIDAH (AL-LISAN) ───────────────────────────────────────────────
    MakhrajAtlasEntry(
      id: 'qaf',
      baseChar: 'ق',
      displayGlyph: 'ق',
      name: 'Qaf',
      speakText: 'قَافْ',
      group: MakhrajMajorGroup.lisan,
      subZoneId: 'Pangkal Lidah Paling Belakang & Langit Lunak',
      subZoneEn: 'Deepest Back Tongue & Soft Palate',
      descId: 'Pangkal lidah paling belakang diangkat kuat menempel ke langit-langit lunak (uvula). Suara tebal & memantul saat sukun.',
      descEn: 'Deepest back of the tongue presses the soft palate (uvula). Heavy tone; bounces on sukun.',
      sifatId: ['Tebal (Isti\'la)', 'Mantul (Qalqalah)', 'Suara Tertahan'],
      sifatEn: ['Heavy (Isti\'la)', 'Echo (Qalqalah)', 'Plosive'],
      exampleWordAr: 'ٱلْمُسْتَقِيمَ',
      exampleRef: 'Al-Fatihah 1:6',
      exampleSurah: 1,
      exampleAyah: 6,
      exampleWordIndex: 2,
      sagittalPoint: Offset(0.58, 0.52),
      tonguePoint: Offset(0.50, 0.12),
      pairId: 'qaf_kaf',
    ),
    MakhrajAtlasEntry(
      id: 'kaf',
      baseChar: 'ك',
      displayGlyph: 'ك',
      name: 'Kaf',
      speakText: 'كَافْ',
      group: MakhrajMajorGroup.lisan,
      subZoneId: 'Pangkal Lidah (Sedikit Maju) & Langit Keras',
      subZoneEn: 'Back Tongue (Slightly Forward) & Palate',
      descId: 'Sedikit lebih ke depan dari Qaf, menempel di perbatasan langit-langit lunak & keras. Tipis dengan sedikit hembusan (Hams).',
      descEn: 'Slightly forward from Qaf at the hard-soft palate border. Light with subtle breath release.',
      sifatId: ['Tipis', 'Napas Ringan (Hams)', 'Suara Tertahan'],
      sifatEn: ['Light', 'Subtle Breath (Hams)', 'Plosive'],
      exampleWordAr: 'إِيَّاكَ',
      exampleRef: 'Al-Fatihah 1:5',
      exampleSurah: 1,
      exampleAyah: 5,
      exampleWordIndex: 0,
      sagittalPoint: Offset(0.53, 0.50),
      tonguePoint: Offset(0.50, 0.25),
      pairId: 'qaf_kaf',
    ),
    MakhrajAtlasEntry(
      id: 'jim',
      baseChar: 'ج',
      displayGlyph: 'ج',
      name: 'Jim',
      speakText: 'جِيمْ',
      group: MakhrajMajorGroup.lisan,
      subZoneId: 'Tengah Lidah & Langit-Langit Tengah',
      subZoneEn: 'Middle Tongue & Hard Palate',
      descId: 'Tengah lidah menempel rapat ke langit-langit tengah tanpa desisan angin (bukan "ch"). Memantul saat sukun.',
      descEn: 'Middle tongue presses firmly against the hard palate without excess air. Bounces on sukun.',
      sifatId: ['Tipis', 'Mantul (Qalqalah)', 'Suara Tertahan'],
      sifatEn: ['Light', 'Echo (Qalqalah)', 'Plosive'],
      exampleWordAr: 'جَنَّٰتٍ',
      exampleRef: 'Al-Baqarah 2:25',
      exampleSurah: 2,
      exampleAyah: 25,
      exampleWordIndex: 7,
      sagittalPoint: Offset(0.47, 0.48),
      tonguePoint: Offset(0.50, 0.37),
    ),
    MakhrajAtlasEntry(
      id: 'syin',
      baseChar: 'ش',
      displayGlyph: 'ش',
      name: 'Syin',
      speakText: 'شِينْ',
      group: MakhrajMajorGroup.lisan,
      subZoneId: 'Tengah Lidah (Tafasyi — Udara Menyebar)',
      subZoneEn: 'Middle Tongue (Spread Airflow)',
      descId: 'Tengah lidah naik mendekati langit-langit sehingga hembusan udara menyebar memenuhi rongga mulut (Tafasyi).',
      descEn: 'Middle tongue rises toward the palate letting soft air spread across the mouth.',
      sifatId: ['Tipis', 'Tafasyi (Menyebar)', 'Napas Mengalir'],
      sifatEn: ['Light', 'Spread Air (Tafasyi)', 'Breathy'],
      exampleWordAr: 'شَرِّ',
      exampleRef: 'Al-Falaq 113:2',
      exampleSurah: 113,
      exampleAyah: 2,
      exampleWordIndex: 1,
      sagittalPoint: Offset(0.46, 0.49),
      tonguePoint: Offset(0.36, 0.38),
    ),
    MakhrajAtlasEntry(
      id: 'ya',
      baseChar: 'ي',
      displayGlyph: 'ي',
      name: 'Ya',
      speakText: 'يَاءْ',
      group: MakhrajMajorGroup.lisan,
      subZoneId: 'Tengah Lidah & Langit-Langit',
      subZoneEn: 'Middle Tongue & Palate',
      descId: 'Mengangkat tengah lidah ke arah langit-langit dengan celah udara yang mengalir jernih.',
      descEn: 'Raise the middle tongue toward the palate leaving an open channel for clear voice.',
      sifatId: ['Tipis', 'Suara Mengalir', 'Lembut'],
      sifatEn: ['Light', 'Flowing', 'Smooth'],
      exampleWordAr: 'يَوْمِ',
      exampleRef: 'Al-Fatihah 1:4',
      exampleSurah: 1,
      exampleAyah: 4,
      exampleWordIndex: 1,
      sagittalPoint: Offset(0.48, 0.50),
      tonguePoint: Offset(0.64, 0.38),
    ),
    MakhrajAtlasEntry(
      id: 'dhad',
      baseChar: 'ض',
      displayGlyph: 'ض',
      name: 'Dhad',
      speakText: 'ضَادْ',
      group: MakhrajMajorGroup.lisan,
      subZoneId: 'Tepi Lidah (Kiri/Kanan) & Gigi Geraham Atas',
      subZoneEn: 'Side Edge(s) of Tongue & Upper Molars',
      descId: 'Salah satu atau kedua tepi lidah menekan gigi geraham atas sambil memanjangkan dorongan suara (Istithalah) & tebal.',
      descEn: 'Press one or both tongue edges against upper molars with elongated pressure (Istithalah) and heavy tone.',
      sifatId: ['Tebal (Isti\'la)', 'Istithalah', 'Tepi Lidah'],
      sifatEn: ['Heavy (Isti\'la)', 'Elongated Push', 'Lateral Edge'],
      exampleWordAr: 'ٱلضَّآلِّينَ',
      exampleRef: 'Al-Fatihah 1:7',
      exampleSurah: 1,
      exampleAyah: 7,
      exampleWordIndex: 8,
      sagittalPoint: Offset(0.47, 0.56),
      tonguePoint: Offset(0.14, 0.46),
      dualTongueSides: true,
      pairId: 'dad_dal',
    ),
    MakhrajAtlasEntry(
      id: 'lam',
      baseChar: 'ل',
      displayGlyph: 'ل',
      name: 'Lam',
      speakText: 'لَامْ',
      group: MakhrajMajorGroup.lisan,
      subZoneId: 'Tepi Depan Lidah & Gusi Atas',
      subZoneEn: 'Front Edge of Tongue & Upper Gums',
      descId: 'Tepi depan hingga ujung lidah menempel lengkung gusi atas; tipis pada umumnya, tebal pada Lafzhul Jalalah (اللّٰه) setelah fathah/dhammah.',
      descEn: 'Front edge of the tongue rests on the upper gum arch; light normally, heavy in Allah after a/u.',
      sifatId: ['Tawassuth', 'Inhiraf', 'Tipis / Tebal'],
      sifatEn: ['Moderate Flow', 'Lateral Release', 'Light / Heavy'],
      exampleWordAr: 'لِلَّهِ',
      exampleRef: 'Al-Fatihah 1:2',
      exampleSurah: 1,
      exampleAyah: 2,
      exampleWordIndex: 1,
      sagittalPoint: Offset(0.36, 0.50),
      tonguePoint: Offset(0.50, 0.72),
    ),
    MakhrajAtlasEntry(
      id: 'nun',
      baseChar: 'ن',
      displayGlyph: 'ن',
      name: 'Nun',
      speakText: 'نُونْ',
      group: MakhrajMajorGroup.lisan,
      subZoneId: 'Ujung Lidah & Gusi Atas + Hidung',
      subZoneEn: 'Tongue Tip & Upper Gums + Nasal',
      descId: 'Ujung lidah menempel gusi atas tepat di bawah makhraj Lam disertai resonansi lembut di rongga hidung.',
      descEn: 'Tongue tip touches upper gums just below Lam with gentle nasal resonance.',
      sifatId: ['Tipis', 'Dengung Ringan', 'Tawassuth'],
      sifatEn: ['Light', 'Light Nasal', 'Moderate Flow'],
      exampleWordAr: 'نَسْتَعِينُ',
      exampleRef: 'Al-Fatihah 1:5',
      exampleSurah: 1,
      exampleAyah: 5,
      exampleWordIndex: 3,
      sagittalPoint: Offset(0.34, 0.51),
      tonguePoint: Offset(0.50, 0.62),
      highlightNasal: true,
    ),
    MakhrajAtlasEntry(
      id: 'ra',
      baseChar: 'ر',
      displayGlyph: 'ر',
      name: 'Ra',
      speakText: 'رَاءْ',
      group: MakhrajMajorGroup.lisan,
      subZoneId: 'Punggung Ujung Lidah & Langit Depan',
      subZoneEn: 'Dorsal Tip of Tongue & Front Palate',
      descId: 'Punggung ujung lidah menyentuh ringan gusi depan dengan getaran lembut 1 ketukan (hindari getar berlebihan).',
      descEn: 'Curved back of tongue tip lightly taps the front gums with a single soft trill (avoid rolling excessively).',
      sifatId: ['Tawassuth', 'Takrir Terkendali', 'Tebal / Tipis'],
      sifatEn: ['Moderate Flow', 'Controlled Tap', 'Heavy / Light'],
      exampleWordAr: 'ٱلرَّحْمَٰنِ',
      exampleRef: 'Al-Fatihah 1:3',
      exampleSurah: 1,
      exampleAyah: 3,
      exampleWordIndex: 0,
      sagittalPoint: Offset(0.38, 0.49),
      tonguePoint: Offset(0.50, 0.51),
    ),
    MakhrajAtlasEntry(
      id: 'tha',
      baseChar: 'ط',
      displayGlyph: 'ط',
      name: 'Tha',
      speakText: 'طَاءْ',
      group: MakhrajMajorGroup.lisan,
      subZoneId: 'Ujung Lidah & Pangkal Gigi Seri Atas (Tebal)',
      subZoneEn: 'Tongue Tip & Upper Gum Line (Heavy)',
      descId: 'Ujung lidah menekan pangkal gigi seri atas sambil mengangkat pangkal lidah setinggi-tingginya. Huruf paling kuat & tebal.',
      descEn: 'Tongue tip presses upper gum ridge while elevating the back tongue strongly. Heaviest letter.',
      sifatId: ['Tebal (Ithbaq)', 'Mantul (Qalqalah)', 'Kuat'],
      sifatEn: ['Emphatic (Ithbaq)', 'Echo (Qalqalah)', 'Strong'],
      exampleWordAr: 'ٱلصِّرَٰطَ',
      exampleRef: 'Al-Fatihah 1:6',
      exampleSurah: 1,
      exampleAyah: 6,
      exampleWordIndex: 1,
      sagittalPoint: Offset(0.32, 0.50),
      tonguePoint: Offset(0.48, 0.84),
      pairId: 'ta_tha',
    ),
    MakhrajAtlasEntry(
      id: 'dal',
      baseChar: 'د',
      displayGlyph: 'د',
      name: 'Dal',
      speakText: 'دَالْ',
      group: MakhrajMajorGroup.lisan,
      subZoneId: 'Ujung Lidah & Pangkal Gigi Seri Atas',
      subZoneEn: 'Tongue Tip & Upper Gum Line',
      descId: 'Ujung lidah menempel mantap di pangkal gigi seri atas tanpa hembusan udara berlebih. Memantul saat sukun.',
      descEn: 'Tongue tip presses firmly on the upper gum line without extra breath. Bounces on sukun.',
      sifatId: ['Tipis', 'Mantul (Qalqalah)', 'Suara Tertahan'],
      sifatEn: ['Light', 'Echo (Qalqalah)', 'Plosive'],
      exampleWordAr: 'ٱلدِّينِ',
      exampleRef: 'Al-Fatihah 1:4',
      exampleSurah: 1,
      exampleAyah: 4,
      exampleWordIndex: 2,
      sagittalPoint: Offset(0.32, 0.51),
      tonguePoint: Offset(0.36, 0.84),
      pairId: 'dad_dal',
    ),
    MakhrajAtlasEntry(
      id: 'ta',
      baseChar: 'ت',
      displayGlyph: 'ت',
      name: 'Ta',
      speakText: 'تَاءْ',
      group: MakhrajMajorGroup.lisan,
      subZoneId: 'Ujung Lidah & Pangkal Gigi Seri Atas',
      subZoneEn: 'Tongue Tip & Upper Gum Line',
      descId: 'Ujung lidah menyentuh pangkal gigi seri atas dengan suara tipis diikuti hembusan napas lembut (Hams) saat dilepas.',
      descEn: 'Tongue tip touches the upper gum ridge with light tone and gentle breath release (Hams).',
      sifatId: ['Tipis', 'Napas Ringan (Hams)', 'Suara Tertahan'],
      sifatEn: ['Light', 'Soft Breath (Hams)', 'Plosive'],
      exampleWordAr: 'تَبَّتْ',
      exampleRef: 'Al-Masad 111:1',
      exampleSurah: 111,
      exampleAyah: 1,
      exampleWordIndex: 0,
      sagittalPoint: Offset(0.32, 0.51),
      tonguePoint: Offset(0.24, 0.84),
      pairId: 'ta_tha',
    ),
    MakhrajAtlasEntry(
      id: 'shad',
      baseChar: 'ص',
      displayGlyph: 'ص',
      name: 'Shad',
      speakText: 'صَادْ',
      group: MakhrajMajorGroup.lisan,
      subZoneId: 'Ujung Lidah & Gigi Seri Bawah (Desis Tebal)',
      subZoneEn: 'Tongue Tip & Lower Front Teeth (Heavy Whistle)',
      descId: 'Ujung lidah mengarah ke gigi seri bawah sambil mengangkat pangkal lidah kuat sehingga menghasilkan desisan tebal.',
      descEn: 'Tongue tip near lower teeth while raising the back tongue for a heavy whistling sibilant.',
      sifatId: ['Tebal (Ithbaq)', 'Desis (Shafir)', 'Napas Mengalir'],
      sifatEn: ['Emphatic (Ithbaq)', 'Whistle (Shafir)', 'Breathy'],
      exampleWordAr: 'صِرَٰطَ',
      exampleRef: 'Al-Fatihah 1:7',
      exampleSurah: 1,
      exampleAyah: 7,
      exampleWordIndex: 0,
      sagittalPoint: Offset(0.30, 0.57),
      tonguePoint: Offset(0.68, 0.93),
      pairId: 'sad_sin',
    ),
    MakhrajAtlasEntry(
      id: 'zai',
      baseChar: 'ز',
      displayGlyph: 'ز',
      name: 'Zai',
      speakText: 'زَايْ',
      group: MakhrajMajorGroup.lisan,
      subZoneId: 'Ujung Lidah & Gigi Seri Bawah (Desis Bergetar)',
      subZoneEn: 'Tongue Tip & Lower Teeth (Voiced Buzz)',
      descId: 'Ujung lidah di belakang gigi seri bawah menghasilkan desisan tajam yang bergetar di pita suara (tipis).',
      descEn: 'Tongue tip behind lower front teeth producing a crisp, voiced buzzing sound.',
      sifatId: ['Tipis', 'Desis (Shafir)', 'Bergetar (Jahr)'],
      sifatEn: ['Light', 'Whistle (Shafir)', 'Voiced'],
      exampleWordAr: 'زُلْزِلَتِ',
      exampleRef: 'Az-Zalzalah 99:1',
      exampleSurah: 99,
      exampleAyah: 1,
      exampleWordIndex: 1,
      sagittalPoint: Offset(0.30, 0.57),
      tonguePoint: Offset(0.56, 0.93),
    ),
    MakhrajAtlasEntry(
      id: 'sin',
      baseChar: 'س',
      displayGlyph: 'س',
      name: 'Sin',
      speakText: 'سِينْ',
      group: MakhrajMajorGroup.lisan,
      subZoneId: 'Ujung Lidah & Gigi Seri Bawah (Desis Tipis)',
      subZoneEn: 'Tongue Tip & Lower Front Teeth (Light Whistle)',
      descId: 'Aliran udara berdesis tipis & bersih melewati celah sempit ujung lidah dan gigi seri bawah.',
      descEn: 'Crisp, light sibilant airflow passing between tongue tip and lower front teeth.',
      sifatId: ['Tipis', 'Desis (Shafir)', 'Napas Mengalir'],
      sifatEn: ['Light', 'Whistle (Shafir)', 'Breathy'],
      exampleWordAr: 'بِسْمِ',
      exampleRef: 'Al-Fatihah 1:1',
      exampleSurah: 1,
      exampleAyah: 1,
      exampleWordIndex: 0,
      sagittalPoint: Offset(0.30, 0.57),
      tonguePoint: Offset(0.44, 0.93),
      pairId: 'sad_sin',
    ),
    MakhrajAtlasEntry(
      id: 'zha',
      baseChar: 'ظ',
      displayGlyph: 'ظ',
      name: 'Zha',
      speakText: 'ظَاءْ',
      group: MakhrajMajorGroup.lisan,
      subZoneId: 'Ujung Lidah & Ujung Gigi Seri Atas (Tebal)',
      subZoneEn: 'Tongue Tip & Upper Teeth Edge (Heavy)',
      descId: 'Ujung lidah sedikit menjulur menyentuh ujung gigi seri atas dengan pangkal lidah terangkat tebal dan bergetar.',
      descEn: 'Tongue tip lightly touches upper teeth edge with heavy raised back tongue and voice.',
      sifatId: ['Tebal (Ithbaq)', 'Suara Mengalir', 'Ujung Gigi'],
      sifatEn: ['Emphatic (Ithbaq)', 'Flowing', 'Interdental'],
      exampleWordAr: 'عَظِيمٌ',
      exampleRef: 'Al-Baqarah 2:7',
      exampleSurah: 2,
      exampleAyah: 7,
      exampleWordIndex: 11,
      sagittalPoint: Offset(0.28, 0.54),
      tonguePoint: Offset(0.32, 0.93),
    ),
    MakhrajAtlasEntry(
      id: 'dzal',
      baseChar: 'ذ',
      displayGlyph: 'ذ',
      name: 'Dzal',
      speakText: 'ذَالْ',
      group: MakhrajMajorGroup.lisan,
      subZoneId: 'Ujung Lidah & Ujung Gigi Seri Atas',
      subZoneEn: 'Tongue Tip & Upper Teeth Edge',
      descId: 'Ujung lidah menyentuh ringan tepi ujung gigi seri atas disertai suara bergetar halus (tipis, bukan seperti Zai).',
      descEn: 'Tongue tip gently touches the edge of upper front teeth with smooth voice (not buzzing like Zai).',
      sifatId: ['Tipis', 'Suara Mengalir', 'Bergetar (Jahr)'],
      sifatEn: ['Light', 'Flowing', 'Voiced'],
      exampleWordAr: 'ٱلَّذِينَ',
      exampleRef: 'Al-Fatihah 1:7',
      exampleSurah: 1,
      exampleAyah: 7,
      exampleWordIndex: 1,
      sagittalPoint: Offset(0.28, 0.54),
      tonguePoint: Offset(0.62, 0.84),
    ),
    MakhrajAtlasEntry(
      id: 'tsa',
      baseChar: 'ث',
      displayGlyph: 'ث',
      name: 'Tsa',
      speakText: 'ثَاءْ',
      group: MakhrajMajorGroup.lisan,
      subZoneId: 'Ujung Lidah & Ujung Gigi Seri Atas (Lembut)',
      subZoneEn: 'Tongue Tip & Upper Teeth Edge (Soft)',
      descId: 'Ujung lidah menyentuh lembut tepi gigi seri atas dengan hembusan udara ringan (seperti "th" pada "think").',
      descEn: 'Tongue tip softly touches the upper front teeth edge with gentle breath (like "th" in "think").',
      sifatId: ['Tipis', 'Napas Mengalir (Hams)', 'Suara Mengalir'],
      sifatEn: ['Light', 'Breathy (Hams)', 'Fricative'],
      exampleWordAr: 'ثُمَّ',
      exampleRef: 'Al-Baqarah 2:28',
      exampleSurah: 2,
      exampleAyah: 28,
      exampleWordIndex: 6,
      sagittalPoint: Offset(0.28, 0.54),
      tonguePoint: Offset(0.75, 0.84),
    ),

    // ── 5. RONGGA MULUT & TENGGOROKAN (AL-JAUF) ───────────────────────────
    MakhrajAtlasEntry(
      id: 'alif_jauf',
      baseChar: 'ا',
      displayGlyph: 'ـَا',
      name: 'Alif Mad (Fathah)',
      speakText: 'مَا',
      group: MakhrajMajorGroup.jauf,
      subZoneId: 'Rongga Mulut & Tenggorokan Terbuka',
      subZoneEn: 'Open Oral & Throat Cavity',
      descId: 'Suara panjang (Mad) mengalir bebas dari rongga tenggorokan hingga mulut yang terbuka vertikal tanpa menyentuh hidung.',
      descEn: 'Elongated "aa" flows freely through the open throat and mouth without nasalizing.',
      sifatId: ['Mad ≥ 2 Harakat', 'Mulut Terbuka', 'Bebas Dengung'],
      sifatEn: ['Madd ≥ 2 Counts', 'Open Mouth', 'Non-Nasal'],
      exampleWordAr: 'مَٰلِكِ',
      exampleRef: 'Al-Fatihah 1:4',
      exampleSurah: 1,
      exampleAyah: 4,
      exampleWordIndex: 0,
      sagittalPoint: Offset(0.45, 0.44),
      highlightJauf: true,
    ),
    MakhrajAtlasEntry(
      id: 'waw_jauf',
      baseChar: 'و',
      displayGlyph: 'ـُو',
      name: 'Waw Mad (Dhammah)',
      speakText: 'نُو',
      group: MakhrajMajorGroup.jauf,
      subZoneId: 'Rongga Mulut + Bibir Membulat',
      subZoneEn: 'Open Cavity + Rounded Lips',
      descId: 'Suara panjang "uu" mengalir jernih dari rongga mulut sambil membulatkan bibir ke depan dengan sempurna.',
      descEn: 'Elongated "uu" resonates cleanly through the oral cavity with rounded lips.',
      sifatId: ['Mad ≥ 2 Harakat', 'Bibir Bulat', 'Bebas Dengung'],
      sifatEn: ['Madd ≥ 2 Counts', 'Rounded Lips', 'Non-Nasal'],
      exampleWordAr: 'نُوحٌ',
      exampleRef: 'Hud 11:45',
      exampleSurah: 11,
      exampleAyah: 45,
      exampleWordIndex: 1,
      sagittalPoint: Offset(0.42, 0.45),
      highlightJauf: true,
    ),
    MakhrajAtlasEntry(
      id: 'ya_jauf',
      baseChar: 'ي',
      displayGlyph: 'ـِي',
      name: 'Ya Mad (Kasrah)',
      speakText: 'فِي',
      group: MakhrajMajorGroup.jauf,
      subZoneId: 'Rongga Mulut + Rahang Bawah Turun',
      subZoneEn: 'Open Cavity + Lowered Jaw',
      descId: 'Suara panjang "ii" mengalir bersih dari rongga mulut dengan rahang bawah sedikit turun dan tengah lidah terangkat ringan.',
      descEn: 'Elongated "ii" flows cleanly through the oral cavity with slightly lowered jaw.',
      sifatId: ['Mad ≥ 2 Harakat', 'Rahang Turun', 'Bebas Dengung'],
      sifatEn: ['Madd ≥ 2 Counts', 'Lowered Jaw', 'Non-Nasal'],
      exampleWordAr: 'ٱلرَّحِيمِ',
      exampleRef: 'Al-Fatihah 1:3',
      exampleSurah: 1,
      exampleAyah: 3,
      exampleWordIndex: 1,
      sagittalPoint: Offset(0.44, 0.45),
      highlightJauf: true,
    ),
  ];

  static MakhrajAtlasEntry byId(String id) {
    return catalog.firstWhere(
      (e) => e.id == id,
      orElse: () => catalog.first,
    );
  }

  static MakhrajAtlasEntry byChar(String ch) {
    return catalog.firstWhere(
      (e) => e.baseChar == ch && !e.highlightJauf && !e.showDottedCue,
      orElse: () => catalog.first,
    );
  }

  static List<MakhrajAtlasEntry> entriesForGroup(MakhrajMajorGroup group) {
    return catalog.where((e) => e.group == group).toList();
  }

  static (String titleId, String titleEn, String arName, Color accent) groupMeta(
    MakhrajMajorGroup group,
  ) {
    switch (group) {
      case MakhrajMajorGroup.syafatan:
        return ('1. Bibir', '1. Lips', 'شَفَتَيْنِ', const Color(0xFF0EA5E9));
      case MakhrajMajorGroup.khaisyum:
        return (
          '2. Rongga Hidung',
          '2. Nasal Cavity',
          'خَيْشُومٌ',
          const Color(0xFFF43F5E)
        );
      case MakhrajMajorGroup.halq:
        return (
          '3. Tenggorokan',
          '3. Throat',
          'حَلْقٌ',
          const Color(0xFFF59E0B)
        );
      case MakhrajMajorGroup.lisan:
        return ('4. Lidah', '4. Tongue', 'لِسَانٌ', const Color(0xFF10B981));
      case MakhrajMajorGroup.jauf:
        return (
          '5. Rongga Mulut',
          '5. Oral Cavity (Mad)',
          'جَوْفٌ',
          const Color(0xFF8B5CF6)
        );
    }
  }

  @override
  State<TajweedMakhrajAtlas> createState() => _TajweedMakhrajAtlasState();
}

class _TajweedMakhrajAtlasState extends State<TajweedMakhrajAtlas>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulseCtrl;
  MakhrajMajorGroup? _filterGroup; // null = show all 5 groups
  final IqroAudioService _audio = IqroAudioService.instance;

  @override
  void initState() {
    super.initState();
    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _pulseCtrl.dispose();
    super.dispose();
  }

  void _playLetter(MakhrajAtlasEntry entry) {
    unawaited(
      _audio.playMakhrajAsset(
        entry.audioAssetPath,
        fallbackArabic: entry.speakText,
      ),
    );
  }

  Future<void> _playExampleQori(MakhrajAtlasEntry entry) async {
    HapticFeedback.selectionClick();
    await _audio.stop();
    await QuranAudioService.instance.playWord(
      surah: entry.exampleSurah,
      ayah: entry.exampleAyah,
      wordIndex: entry.exampleWordIndex,
    );
  }

  void _selectAndSpeak(MakhrajAtlasEntry entry) {
    HapticFeedback.selectionClick();
    widget.onSelectEntry(entry);
    _playLetter(entry);
  }

  void _handleDiagramTap(Offset localPos, Size size) {
    final nx = (localPos.dx / size.width).clamp(0.0, 1.0);
    final ny = (localPos.dy / size.height).clamp(0.0, 1.0);

    // Right side (~42%): Top-Down Tongue Map
    if (nx >= 0.58) {
      final tx = ((nx - 0.58) / 0.42).clamp(0.0, 1.0);
      final ty = ny;
      MakhrajAtlasEntry? best;
      double bestDist = double.infinity;
      for (final e in TajweedMakhrajAtlas.catalog) {
        final tp = e.tonguePoint;
        if (tp == null || e.showDottedCue) continue;
        final d1 = (Offset(tx, ty) - tp).distance;
        double d = d1;
        if (e.dualTongueSides) {
          final mirror = Offset(1.0 - tp.dx, tp.dy);
          d = math.min(d1, (Offset(tx, ty) - mirror).distance);
        }
        if (d < bestDist) {
          bestDist = d;
          best = e;
        }
      }
      if (best != null) {
        _selectAndSpeak(best);
      }
      return;
    }

    // Left side (~58%): Sagittal Head Cross-Section
    final sx = (nx / 0.58).clamp(0.0, 1.0);
    final sy = ny;

    // Nasal cavity zone -> Ghunnah (نّ)
    if (sx >= 0.25 && sx <= 0.55 && sy >= 0.20 && sy <= 0.43) {
      _selectAndSpeak(TajweedMakhrajAtlas.byId('nun_ghunnah'));
      return;
    }
    // Lips zone -> Syafatan (ب)
    if (sx <= 0.28 && sy >= 0.46 && sy <= 0.68) {
      _selectAndSpeak(TajweedMakhrajAtlas.byId('ba'));
      return;
    }
    // Throat zone -> closest Halq
    if (sx >= 0.58 && sy >= 0.52) {
      if (sy < 0.64) {
        _selectAndSpeak(TajweedMakhrajAtlas.byId('kha'));
      } else if (sy < 0.77) {
        _selectAndSpeak(TajweedMakhrajAtlas.byId('ha_pedas'));
      } else {
        _selectAndSpeak(TajweedMakhrajAtlas.byId('hamzah'));
      }
      return;
    }
    // Otherwise closest sagittal point
    MakhrajAtlasEntry best = TajweedMakhrajAtlas.catalog.first;
    double bestDist = double.infinity;
    for (final e in TajweedMakhrajAtlas.catalog) {
      final d = (Offset(sx, sy) - e.sagittalPoint).distance;
      if (d < bestDist) {
        bestDist = d;
        best = e;
      }
    }
    _selectAndSpeak(best);
  }

  @override
  Widget build(BuildContext context) {
    final app = AppState.instance;
    final isDark = app.isDarkMode;
    final isId = app.isIndonesian;
    final fg = isDark ? Colors.white : const Color(0xFF0F172A);
    final sub = isDark ? Colors.white70 : const Color(0xFF475569);
    final card = isDark ? const Color(0xFF10202C) : Colors.white;
    final active = TajweedMakhrajAtlas.byId(widget.selectedEntryId);
    final meta = TajweedMakhrajAtlas.groupMeta(active.group);

    final groupsToShow = _filterGroup == null
        ? MakhrajMajorGroup.values
        : [_filterGroup!];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // ── 1. Dual-View Anatomical Stage (Sagittal Head + Top-Down Tongue) ──
        Container(
          decoration: BoxDecoration(
            color: const Color(0xFF06161F),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: meta.$4.withValues(alpha: 0.45),
              width: 1.2,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.35 : 0.14),
                blurRadius: 16,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Stage caption bar
              Container(
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
                color: const Color(0xFF0A2431),
                child: Row(
                  children: [
                    Icon(Icons.graphic_eq_rounded, size: 16, color: meta.$4),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Text(
                        isId
                            ? 'Tempat keluarnya huruf disebut Makhraj (مَخْرَج) • Ketuk diagram atau huruf'
                            : 'Articulation points (Makhraj • مَخْرَج) • Tap diagram or letter',
                        style: const TextStyle(
                          color: Color(0xFFE2F1F8),
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              // Dual anatomical canvas
              LayoutBuilder(
                builder: (context, constraints) {
                  final canvasW = constraints.maxWidth;
                  final canvasH = (canvasW * 0.56).clamp(195.0, 265.0);
                  return GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTapDown: (d) =>
                        _handleDiagramTap(d.localPosition, Size(canvasW, canvasH)),
                    child: SizedBox(
                      width: canvasW,
                      height: canvasH,
                      child: AnimatedBuilder(
                        animation: _pulseCtrl,
                        builder: (_, __) => CustomPaint(
                          painter: _MakhrajDualAtlasPainter(
                            active: active,
                            accent: meta.$4,
                            pulse: _pulseCtrl.value,
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ],
          ),
        ),

        const SizedBox(height: 12),

        // ── 2. Active Letter Detail + Sifatul Huruf + Instant Audio Card ──
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: card,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: meta.$4.withValues(alpha: 0.4)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Big active letter badge
                  InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: () => _playLetter(active),
                    child: Container(
                      width: 64,
                      height: 64,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [
                            meta.$4,
                            meta.$4.withValues(alpha: 0.72),
                          ],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        borderRadius: BorderRadius.circular(16),
                        boxShadow: [
                          BoxShadow(
                            color: meta.$4.withValues(alpha: 0.28),
                            blurRadius: 10,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        active.displayGlyph,
                        textDirection: TextDirection.rtl,
                        style: const TextStyle(
                          fontFamily: 'AmiriQuran',
                          fontFamilyFallback: ['HafsSmart'],
                          fontSize: 32,
                          height: 1.2,
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              active.name,
                              style: TextStyle(
                                color: fg,
                                fontSize: 15.5,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: meta.$4.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                '${isId ? meta.$1 : meta.$2} (${meta.$3})',
                                style: TextStyle(
                                  color: meta.$4,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 3),
                        Text(
                          isId ? active.subZoneId : active.subZoneEn,
                          style: TextStyle(
                            color: fg.withValues(alpha: 0.9),
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          isId ? active.descId : active.descEn,
                          style: TextStyle(
                            color: sub,
                            fontSize: 12,
                            height: 1.4,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 10),

              // Sifatul Huruf Visual Chips
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final tag in (isId ? active.sifatId : active.sifatEn))
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: _sifatColor(tag).withValues(alpha: 0.13),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: _sifatColor(tag).withValues(alpha: 0.35),
                        ),
                      ),
                      child: Text(
                        tag,
                        style: TextStyle(
                          color: _sifatColor(tag),
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                ],
              ),

              const SizedBox(height: 10),

              // Action row: Speak letter + Quran example word + Minimal Pair compare
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: meta.$4,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    onPressed: () => _playLetter(active),
                    icon: const Icon(Icons.volume_up_rounded, size: 17),
                    label: Text(
                      isId ? 'Dengar Huruf' : 'Hear Letter',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: fg,
                      side: BorderSide(color: fg.withValues(alpha: 0.2)),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 11,
                        vertical: 7,
                      ),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    onPressed: () => unawaited(_playExampleQori(active)),
                    icon: const Icon(Icons.play_circle_outline_rounded, size: 16),
                    label: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          active.exampleWordAr,
                          textDirection: TextDirection.rtl,
                          style: TextStyle(
                            fontFamily: 'AmiriQuran',
                            fontFamilyFallback: const ['HafsSmart'],
                            fontSize: 16,
                            color: fg,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          active.exampleRef,
                          style: TextStyle(
                            fontSize: 10.5,
                            color: sub,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (active.pairId != null && widget.onOpenPair != null)
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFF0EA5E9),
                        side: BorderSide(
                          color: const Color(0xFF0EA5E9).withValues(alpha: 0.45),
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 7,
                        ),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      onPressed: () => widget.onOpenPair!(active.pairId!),
                      icon: const Icon(Icons.compare_arrows_rounded, size: 16),
                      label: Text(
                        isId ? 'Bandingkan Mirip' : 'Compare Twin',
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),

        const SizedBox(height: 12),

        // ── 3. Quick Filter Pills for the 5 Makhraj Groups ──
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: ChoiceChip(
                  selected: _filterGroup == null,
                  label: Text(isId ? 'Semua 5 Zona' : 'All 5 Zones'),
                  selectedColor: const Color(0xFF0EA5E9),
                  labelStyle: TextStyle(
                    color: _filterGroup == null ? Colors.white : fg,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                  ),
                  onSelected: (_) {
                    HapticFeedback.selectionClick();
                    setState(() => _filterGroup = null);
                  },
                ),
              ),
              for (final g in MakhrajMajorGroup.values)
                Builder(
                  builder: (_) {
                    final gm = TajweedMakhrajAtlas.groupMeta(g);
                    final sel = _filterGroup == g;
                    return Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        selected: sel,
                        label: Text(isId ? gm.$1 : gm.$2),
                        selectedColor: gm.$4,
                        labelStyle: TextStyle(
                          color: sel ? Colors.white : fg,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                        ),
                        onSelected: (_) {
                          HapticFeedback.selectionClick();
                          setState(() => _filterGroup = g);
                          final first = TajweedMakhrajAtlas.entriesForGroup(g).first;
                          _selectAndSpeak(first);
                        },
                      ),
                    );
                  },
                ),
            ],
          ),
        ),

        const SizedBox(height: 10),

        // ── 4. Grouped Big Letter Tiles per 5 Makhraj Utama ──
        for (final group in groupsToShow) ...[
          _buildGroupSection(
            group: group,
            activeId: active.id,
            isDark: isDark,
            isId: isId,
            fg: fg,
            sub: sub,
          ),
          const SizedBox(height: 14),
        ],
      ],
    );
  }

  Widget _buildGroupSection({
    required MakhrajMajorGroup group,
    required String activeId,
    required bool isDark,
    required bool isId,
    required Color fg,
    required Color sub,
  }) {
    final gm = TajweedMakhrajAtlas.groupMeta(group);
    final entries = TajweedMakhrajAtlas.entriesForGroup(group);
    final bool isWideTile = group == MakhrajMajorGroup.khaisyum;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Section header e.g. "1. Bibir (شَفَتَيْنِ)"
        Row(
          children: [
            Container(
              width: 4,
              height: 18,
              decoration: BoxDecoration(
                color: gm.$4,
                borderRadius: BorderRadius.circular(4),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              '${isId ? gm.$1 : gm.$2}  (${gm.$3})',
              style: TextStyle(
                color: fg,
                fontSize: 14,
                fontWeight: FontWeight.w900,
              ),
            ),
            const Spacer(),
            Text(
              '${entries.length} ${isId ? "huruf" : "letters"}',
              style: TextStyle(
                color: sub,
                fontSize: 11,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Directionality(
          textDirection: TextDirection.rtl,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final w = constraints.maxWidth;
              final int cols = isWideTile
                  ? 2
                  : (entries.length <= 4
                      ? entries.length
                      : (w >= 520 ? 6 : 4));
              const double gap = 8;
              final tileW = (w - gap * (cols - 1)) / cols;
              return Wrap(
                spacing: gap,
                runSpacing: gap,
                children: [
                  for (final entry in entries)
                    _buildLetterTile(
                      entry: entry,
                      width: tileW,
                      accent: gm.$4,
                      isSelected: entry.id == activeId,
                      isDark: isDark,
                    ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildLetterTile({
    required MakhrajAtlasEntry entry,
    required double width,
    required Color accent,
    required bool isSelected,
    required bool isDark,
  }) {
    // Rich ocean-teal / accent card inspired by Learn Quran Tajwid
    final baseBg = isSelected
        ? accent
        : (isDark
            ? Color.lerp(const Color(0xFF0E3446), accent, 0.18)!
            : Color.lerp(const Color(0xFF0B6B8C), accent, 0.16)!);

    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: () => _selectAndSpeak(entry),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        width: width,
        height: entry.showDottedCue ? 92 : 82,
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: isSelected
                ? [accent, Color.lerp(accent, Colors.black, 0.18)!]
                : [baseBg, Color.lerp(baseBg, const Color(0xFF052432), 0.25)!],
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
          ),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: isSelected
                ? Colors.amberAccent
                : Colors.white.withValues(alpha: 0.14),
            width: isSelected ? 2.0 : 1.0,
          ),
          boxShadow: isSelected
              ? [
                  BoxShadow(
                    color: accent.withValues(alpha: 0.35),
                    blurRadius: 10,
                    offset: const Offset(0, 3),
                  ),
                ]
              : null,
        ),
        child: Stack(
          children: [
            Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (entry.showDottedCue)
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        // Dotted-circle visual cue (like Learn Quran Khaisyum cards)
                        CustomPaint(
                          size: const Size(26, 26),
                          painter: _DottedRingPainter(
                            color: Colors.white.withValues(alpha: 0.85),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          entry.displayGlyph,
                          style: const TextStyle(
                            fontFamily: 'AmiriQuran',
                            fontFamilyFallback: ['HafsSmart'],
                            fontSize: 32,
                            height: 1.15,
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    )
                  else
                    Text(
                      entry.displayGlyph,
                      style: const TextStyle(
                        fontFamily: 'AmiriQuran',
                        fontFamilyFallback: ['HafsSmart'],
                        fontSize: 30,
                        height: 1.15,
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  const SizedBox(height: 2),
                  Text(
                    entry.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.86),
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
            if (isSelected)
              Positioned(
                top: 2,
                left: 2,
                child: Container(
                  width: 8,
                  height: 8,
                  decoration: const BoxDecoration(
                    color: Colors.amberAccent,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Color _sifatColor(String tag) {
    final lower = tag.toLowerCase();
    if (lower.contains('tebal') ||
        lower.contains('heavy') ||
        lower.contains('emphatic') ||
        lower.contains('ithbaq')) {
      return const Color(0xFFF59E0B);
    }
    if (lower.contains('dengung') ||
        lower.contains('ghunnah') ||
        lower.contains('nasal') ||
        lower.contains('hidung')) {
      return const Color(0xFFF43F5E);
    }
    if (lower.contains('mantul') || lower.contains('qalqalah')) {
      return const Color(0xFF06B6D4);
    }
    if (lower.contains('hams') ||
        lower.contains('napas') ||
        lower.contains('breath') ||
        lower.contains('desis') ||
        lower.contains('whistle')) {
      return const Color(0xFF38BDF8);
    }
    if (lower.contains('mad')) {
      return const Color(0xFF8B5CF6);
    }
    return const Color(0xFF10B981);
  }
}

/// Paints the small dotted circle beside مّ / نّ on Khaisyum cards.
class _DottedRingPainter extends CustomPainter {
  final Color color;

  const _DottedRingPainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width * 0.42;
    final paint = Paint()..color = color;
    const int dots = 10;
    for (int i = 0; i < dots; i++) {
      final angle = (2 * math.pi * i) / dots;
      final p = Offset(
        center.dx + math.cos(angle) * radius,
        center.dy + math.sin(angle) * radius,
      );
      canvas.drawCircle(p, 1.8, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _DottedRingPainter oldDelegate) =>
      oldDelegate.color != color;
}

/// Dual-View Anatomical Painter:
/// - Left (~58%): Sagittal Vocal Tract (head profile facing left, nasal cavity
///   "Ghunnah", palate, teeth, lips, tongue profile, throat Al-Halq).
/// - Right (~42%): Top-Down Tongue Map (ق ك / ي ج ش / ض sides / ر ن ل / tip).
/// - White connecting arrow from sagittal tongue to top-down tongue map.
class _MakhrajDualAtlasPainter extends CustomPainter {
  final MakhrajAtlasEntry active;
  final Color accent;
  final double pulse;

  const _MakhrajDualAtlasPainter({
    required this.active,
    required this.accent,
    required this.pulse,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    // Subtle radial backdrop glow
    canvas.drawRect(
      Rect.fromLTWH(0, 0, w, h),
      Paint()
        ..shader = const RadialGradient(
          center: Alignment(-0.2, -0.1),
          radius: 1.15,
          colors: [Color(0xFF0B222E), Color(0xFF040D13)],
        ).createShader(Rect.fromLTWH(0, 0, w, h)),
    );

    final leftW = w * 0.58;
    final rightX = leftW;
    final rightW = w - leftW;

    _paintSagittalHead(canvas, Rect.fromLTWH(0, 0, leftW, h));
    _paintTopDownTongue(canvas, Rect.fromLTWH(rightX, 0, rightW, h));
    _paintConnectingArrow(canvas, leftW, h);
  }

  void _paintSagittalHead(Canvas canvas, Rect bounds) {
    final w = bounds.width;
    final h = bounds.height;
    Offset pt(double x, double y) => Offset(bounds.left + x * w, bounds.top + y * h);

    // 1. Head & neck silhouette (facing left — matching Screenshot 1)
    final skinPath = Path()
      ..moveTo(pt(0.78, 0.96).dx, pt(0.78, 0.96).dy)
      ..lineTo(pt(0.76, 0.58).dx, pt(0.76, 0.58).dy)
      ..quadraticBezierTo(
        pt(0.80, 0.16).dx,
        pt(0.80, 0.16).dy,
        pt(0.50, 0.08).dx,
        pt(0.50, 0.08).dy,
      )
      ..quadraticBezierTo(
        pt(0.28, 0.08).dx,
        pt(0.28, 0.08).dy,
        pt(0.23, 0.28).dx,
        pt(0.28, 0.28).dy,
      )
      // Nose bridge & tip
      ..lineTo(pt(0.14, 0.42).dx, pt(0.14, 0.42).dy)
      ..quadraticBezierTo(
        pt(0.12, 0.46).dx,
        pt(0.12, 0.46).dy,
        pt(0.21, 0.47).dx,
        pt(0.21, 0.47).dy,
      )
      // Upper lip
      ..lineTo(pt(0.19, 0.52).dx, pt(0.19, 0.52).dy)
      ..quadraticBezierTo(
        pt(0.18, 0.55).dx,
        pt(0.18, 0.55).dy,
        pt(0.24, 0.55).dx,
        pt(0.24, 0.55).dy,
      )
      // Mouth opening
      ..lineTo(pt(0.24, 0.60).dx, pt(0.24, 0.60).dy)
      // Lower lip & chin
      ..quadraticBezierTo(
        pt(0.18, 0.61).dx,
        pt(0.18, 0.61).dy,
        pt(0.20, 0.66).dx,
        pt(0.20, 0.66).dy,
      )
      ..quadraticBezierTo(
        pt(0.18, 0.76).dx,
        pt(0.18, 0.76).dy,
        pt(0.32, 0.78).dx,
        pt(0.32, 0.78).dy,
      )
      ..lineTo(pt(0.46, 0.80).dx, pt(0.46, 0.80).dy)
      ..lineTo(pt(0.48, 0.96).dx, pt(0.48, 0.96).dy)
      ..close();

    canvas.drawPath(
      skinPath,
      Paint()
        ..shader = LinearGradient(
          colors: const [Color(0xFFF3BA86), Color(0xFFE09760)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ).createShader(bounds),
    );

    // 2. Nasal Cavity (Al-Khaisyum / Ghunnah)
    final nasalPath = Path()
      ..moveTo(pt(0.21, 0.42).dx, pt(0.21, 0.42).dy)
      ..quadraticBezierTo(
        pt(0.34, 0.18).dx,
        pt(0.34, 0.18).dy,
        pt(0.62, 0.25).dx,
        pt(0.62, 0.25).dy,
      )
      ..quadraticBezierTo(
        pt(0.71, 0.34).dx,
        pt(0.71, 0.34).dy,
        pt(0.68, 0.50).dx,
        pt(0.68, 0.50).dy,
      )
      ..lineTo(pt(0.60, 0.47).dx, pt(0.60, 0.47).dy)
      ..quadraticBezierTo(
        pt(0.44, 0.38).dx,
        pt(0.44, 0.38).dy,
        pt(0.21, 0.42).dx,
        pt(0.21, 0.42).dy,
      )
      ..close();

    final nasalColor = active.highlightNasal
        ? Color.lerp(const Color(0xFFB91C4A), const Color(0xFFF43F5E), 0.45 + pulse * 0.45)!
        : const Color(0xFF8C2740);
    canvas.drawPath(nasalPath, Paint()..color = nasalColor);

    if (active.highlightNasal) {
      canvas.drawPath(
        nasalPath,
        Paint()
          ..color = const Color(0xFFFFD166).withValues(alpha: 0.45 + pulse * 0.45)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0,
      );
    }

    // 3. Throat & Oral Cavity Dark Interior
    final cavityPath = Path()
      ..moveTo(pt(0.25, 0.52).dx, pt(0.25, 0.52).dy)
      ..quadraticBezierTo(
        pt(0.42, 0.40).dx,
        pt(0.42, 0.40).dy,
        pt(0.61, 0.48).dx,
        pt(0.61, 0.48).dy,
      )
      ..quadraticBezierTo(
        pt(0.70, 0.56).dx,
        pt(0.70, 0.56).dy,
        pt(0.71, 0.96).dx,
        pt(0.71, 0.96).dy,
      )
      ..lineTo(pt(0.58, 0.96).dx, pt(0.58, 0.96).dy)
      ..lineTo(pt(0.57, 0.72).dx, pt(0.57, 0.72).dy)
      ..lineTo(pt(0.25, 0.62).dx, pt(0.25, 0.62).dy)
      ..close();

    canvas.drawPath(
      cavityPath,
      Paint()
        ..color = active.highlightJauf
            ? const Color(0xFF4C1D95).withValues(alpha: 0.85)
            : const Color(0xFF7B2034),
    );

    // 4. Hard & Soft Palate + Uvula arch
    final palatePaint = Paint()
      ..color = const Color(0xFFE5B17C)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.2
      ..strokeCap = StrokeCap.round;
    final palatePath = Path()
      ..moveTo(pt(0.28, 0.49).dx, pt(0.28, 0.49).dy)
      ..quadraticBezierTo(
        pt(0.46, 0.41).dx,
        pt(0.46, 0.41).dy,
        pt(0.60, 0.51).dx,
        pt(0.60, 0.51).dy,
      );
    canvas.drawPath(palatePath, palatePaint);

    // 5. Tongue Side Profile
    final tonguePath = Path()
      ..moveTo(pt(0.58, 0.74).dx, pt(0.58, 0.74).dy)
      ..quadraticBezierTo(
        pt(0.58, 0.54).dx,
        pt(0.58, 0.54).dy,
        pt(0.43, 0.52).dx,
        pt(0.43, 0.52).dy,
      )
      ..quadraticBezierTo(
        pt(0.31, 0.52).dx,
        pt(0.31, 0.52).dy,
        pt(0.29, 0.58).dx,
        pt(0.29, 0.58).dy,
      )
      ..quadraticBezierTo(
        pt(0.32, 0.66).dx,
        pt(0.32, 0.66).dy,
        pt(0.49, 0.72).dx,
        pt(0.49, 0.72).dy,
      )
      ..close();

    canvas.drawPath(
      tonguePath,
      Paint()
        ..shader = const LinearGradient(
          colors: [Color(0xFFEA7689), Color(0xFFC84E67)],
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ).createShader(bounds),
    );

    // 6. Upper & Lower Front Teeth (crisp ivory white)
    final toothPaint = Paint()..color = const Color(0xFFF8FAFC);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: pt(0.265, 0.515),
          width: w * 0.032,
          height: h * 0.055,
        ),
        const Radius.circular(3),
      ),
      toothPaint,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: pt(0.268, 0.605),
          width: w * 0.028,
          height: h * 0.048,
        ),
        const Radius.circular(3),
      ),
      toothPaint,
    );

    // 7. Animated Al-Jauf airflow ribbon when Mad is selected
    if (active.highlightJauf) {
      final flowPath = Path()
        ..moveTo(pt(0.64, 0.88).dx, pt(0.64, 0.88).dy)
        ..quadraticBezierTo(
          pt(0.63, 0.54).dx,
          pt(0.63, 0.54).dy,
          pt(0.44, 0.47).dx,
          pt(0.44, 0.47).dy,
        )
        ..lineTo(pt(0.14, 0.56).dx, pt(0.14, 0.56).dy);
      canvas.drawPath(
        flowPath,
        Paint()
          ..color = const Color(0xFFC4B5FD).withValues(alpha: 0.55 + pulse * 0.35)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4.0
          ..strokeCap = StrokeCap.round,
      );
    }

    // 8. Animated Ghunnah airflow wave into nasal cavity
    if (active.highlightNasal) {
      final nasalWave = Path()
        ..moveTo(pt(0.62, 0.52).dx, pt(0.62, 0.52).dy)
        ..quadraticBezierTo(
          pt(0.55, 0.30).dx,
          pt(0.55, 0.30).dy,
          pt(0.24, 0.41).dx,
          pt(0.24, 0.41).dy,
        );
      canvas.drawPath(
        nasalWave,
        Paint()
          ..color = const Color(0xFFFFD166).withValues(alpha: 0.45 + pulse * 0.45)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.6
          ..strokeCap = StrokeCap.round,
      );
    }

    // 9. Labels on Sagittal Diagram
    _drawLabel(
      canvas,
      'Ghunnah',
      pt(0.42, 0.31),
      fontSize: (w * 0.058).clamp(10.0, 13.0),
      color: active.highlightNasal
          ? const Color(0xFFFFE082)
          : Colors.white.withValues(alpha: 0.90),
      bold: true,
    );

    // Lip letters (و م ب + ف) with clean connecting bracket
    final bool lipActive = active.group == MakhrajMajorGroup.syafatan;
    final bracketPaint = Paint()
      ..color = lipActive
          ? const Color(0xFF7DD3FC)
          : Colors.white.withValues(alpha: 0.45)
      ..strokeWidth = 1.3
      ..style = PaintingStyle.stroke;
    final bracketPath = Path()
      ..moveTo(pt(0.15, 0.49).dx, pt(0.15, 0.49).dy)
      ..lineTo(pt(0.125, 0.49).dx, pt(0.125, 0.49).dy)
      ..lineTo(pt(0.125, 0.65).dx, pt(0.125, 0.65).dy)
      ..lineTo(pt(0.15, 0.65).dx, pt(0.15, 0.65).dy);
    canvas.drawPath(bracketPath, bracketPaint);
    canvas.drawLine(pt(0.125, 0.57), pt(0.17, 0.57), bracketPaint);

    _drawLabel(
      canvas,
      'و\nم\nب',
      pt(0.075, 0.57),
      fontSize: (w * 0.058).clamp(10.0, 13.0),
      color: lipActive ? const Color(0xFF7DD3FC) : Colors.white70,
      bold: lipActive,
      arabic: true,
    );
    _drawLabel(
      canvas,
      'ف',
      pt(0.18, 0.56),
      fontSize: (w * 0.055).clamp(10.0, 12.5),
      color: active.id == 'fa' ? const Color(0xFF7DD3FC) : Colors.white70,
      bold: active.id == 'fa',
      arabic: true,
    );

    // Throat letters (غ خ / ع ح / ء هـ)
    final bool halqTop = active.id == 'ghain' || active.id == 'kha';
    final bool halqMid = active.id == 'ain' || active.id == 'ha_pedas';
    final bool halqDeep = active.id == 'hamzah' || active.id == 'ha_besar';
    _drawLabel(
      canvas,
      'غ خ',
      pt(0.65, 0.59),
      fontSize: (w * 0.048).clamp(9.0, 11.5),
      color: halqTop ? const Color(0xFFFDE047) : Colors.white70,
      bold: halqTop,
      arabic: true,
    );
    _drawLabel(
      canvas,
      'ع ح',
      pt(0.66, 0.72),
      fontSize: (w * 0.048).clamp(9.0, 11.5),
      color: halqMid ? const Color(0xFFFDE047) : Colors.white70,
      bold: halqMid,
      arabic: true,
    );
    _drawLabel(
      canvas,
      'ء هـ',
      pt(0.66, 0.85),
      fontSize: (w * 0.048).clamp(9.0, 11.5),
      color: halqDeep ? const Color(0xFFFDE047) : Colors.white70,
      bold: halqDeep,
      arabic: true,
    );

    // 10. Pulsing Beacon at Exact Sagittal Articulation Point
    final beacon = pt(active.sagittalPoint.dx, active.sagittalPoint.dy);
    canvas.drawCircle(
      beacon,
      9.0 + pulse * 10.0,
      Paint()..color = accent.withValues(alpha: 0.30 * (1.0 - pulse * 0.45)),
    );
    canvas.drawCircle(
      beacon,
      6.0,
      Paint()..color = accent,
    );
    canvas.drawCircle(
      beacon,
      2.6,
      Paint()..color = Colors.white,
    );
  }

  void _paintTopDownTongue(Canvas canvas, Rect bounds) {
    final w = bounds.width;
    final h = bounds.height;
    Offset pt(double x, double y) => Offset(bounds.left + x * w, bounds.top + y * h);

    // Stylized Top-Down Tongue Shape (rounded top back -> tapering front tip)
    final tonguePath = Path()
      ..moveTo(pt(0.50, 0.14).dx, pt(0.50, 0.14).dy)
      ..cubicTo(
        pt(0.84, 0.14).dx,
        pt(0.84, 0.14).dy,
        pt(0.84, 0.56).dx,
        pt(0.84, 0.56).dy,
        pt(0.64, 0.74).dx,
        pt(0.64, 0.74).dy,
      )
      ..quadraticBezierTo(
        pt(0.50, 0.84).dx,
        pt(0.50, 0.84).dy,
        pt(0.36, 0.74).dx,
        pt(0.36, 0.74).dy,
      )
      ..cubicTo(
        pt(0.16, 0.56).dx,
        pt(0.16, 0.56).dy,
        pt(0.16, 0.14).dx,
        pt(0.16, 0.14).dy,
        pt(0.50, 0.14).dx,
        pt(0.50, 0.14).dy,
      )
      ..close();

    canvas.drawPath(
      tonguePath,
      Paint()
        ..shader = const LinearGradient(
          colors: [Color(0xFFEE7B8E), Color(0xFFD6516C)],
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ).createShader(bounds),
    );

    canvas.drawPath(
      tonguePath,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.22)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4,
    );

    // Subtle median line along tongue
    canvas.drawLine(
      pt(0.50, 0.20),
      pt(0.50, 0.72),
      Paint()
        ..color = Colors.white.withValues(alpha: 0.12)
        ..strokeWidth = 1.2,
    );

    // Active Tongue Spotlight Beacon(s)
    if (active.tonguePoint != null) {
      final p1 = pt(active.tonguePoint!.dx, active.tonguePoint!.dy);
      _drawTongueSpot(canvas, p1);
      if (active.dualTongueSides) {
        final p2 = pt(1.0 - active.tonguePoint!.dx, active.tonguePoint!.dy);
        _drawTongueSpot(canvas, p2);
      }
    }

    // Tongue Letter Map (faithful to Screenshot 1!)
    final double fs = (w * 0.105).clamp(11.0, 14.5);
    void drawChar(String ch, double x, double y, bool isHit) {
      _drawLabel(
        canvas,
        ch,
        pt(x, y),
        fontSize: isHit ? fs * 1.18 : fs,
        color: isHit ? const Color(0xFFFFF59D) : Colors.white.withValues(alpha: 0.92),
        bold: true,
        arabic: true,
      );
    }

    // Back tongue: ق ك
    drawChar('ق', 0.50, 0.12, active.id == 'qaf');
    drawChar('ك', 0.50, 0.25, active.id == 'kaf');

    // Middle tongue: ي ج ش
    drawChar('ي', 0.64, 0.38, active.id == 'ya');
    drawChar('ج', 0.50, 0.38, active.id == 'jim');
    drawChar('ش', 0.36, 0.38, active.id == 'syin');

    // Both sides: ض
    drawChar('ض', 0.14, 0.46, active.id == 'dhad');
    drawChar('ض', 0.86, 0.46, active.id == 'dhad');

    // Front blade: ر ن ل
    drawChar('ر', 0.50, 0.51, active.id == 'ra');
    drawChar('ن', 0.50, 0.62, active.id == 'nun' || active.id == 'nun_ghunnah');
    drawChar('ل', 0.50, 0.73, active.id == 'lam');

    // Tip row 1: ث ذ ط د ت
    drawChar('ث', 0.75, 0.84, active.id == 'tsa');
    drawChar('ذ', 0.62, 0.84, active.id == 'dzal');
    drawChar('ط', 0.48, 0.84, active.id == 'tha');
    drawChar('د', 0.36, 0.84, active.id == 'dal');
    drawChar('ت', 0.24, 0.84, active.id == 'ta');

    // Tip row 2: ص ز س ظ
    drawChar('ص', 0.68, 0.93, active.id == 'shad');
    drawChar('ز', 0.56, 0.93, active.id == 'zai');
    drawChar('س', 0.44, 0.93, active.id == 'sin');
    drawChar('ظ', 0.32, 0.93, active.id == 'zha');
  }

  void _drawTongueSpot(Canvas canvas, Offset center) {
    canvas.drawCircle(
      center,
      11.0 + pulse * 8.0,
      Paint()..color = accent.withValues(alpha: 0.34 * (1.0 - pulse * 0.4)),
    );
    canvas.drawCircle(
      center,
      8.5,
      Paint()
        ..color = Colors.amberAccent.withValues(alpha: 0.85)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0,
    );
  }

  void _paintConnectingArrow(Canvas canvas, double splitX, double h) {
    final start = Offset(splitX * 0.48, h * 0.60);
    final end = Offset(splitX + 8, h * 0.50);
    final paint = Paint()
      ..color = Colors.white.withValues(alpha: 0.82)
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;

    canvas.drawLine(start, end, paint);

    // Arrowhead
    final angle = math.atan2(end.dy - start.dy, end.dx - start.dx);
    const double headLen = 7.0;
    final p1 = Offset(
      end.dx - headLen * math.cos(angle - 0.5),
      end.dy - headLen * math.sin(angle - 0.5),
    );
    final p2 = Offset(
      end.dx - headLen * math.cos(angle + 0.5),
      end.dy - headLen * math.sin(angle + 0.5),
    );
    final arrowPath = Path()
      ..moveTo(end.dx, end.dy)
      ..lineTo(p1.dx, p1.dy)
      ..lineTo(p2.dx, p2.dy)
      ..close();
    canvas.drawPath(arrowPath, Paint()..color = Colors.white.withValues(alpha: 0.88));
  }

  void _drawLabel(
    Canvas canvas,
    String text,
    Offset center, {
    required double fontSize,
    required Color color,
    bool bold = false,
    bool arabic = false,
  }) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontFamily: arabic ? 'AmiriQuran' : 'cairo',
          fontFamilyFallback: arabic ? const ['HafsSmart'] : null,
          fontSize: fontSize,
          height: arabic ? 1.1 : 1.15,
          fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
          color: color,
          shadows: const [
            Shadow(color: Colors.black54, blurRadius: 3),
          ],
        ),
      ),
      textAlign: TextAlign.center,
      textDirection: arabic ? TextDirection.rtl : TextDirection.ltr,
    )..layout();

    tp.paint(
      canvas,
      Offset(center.dx - tp.width / 2, center.dy - tp.height / 2),
    );
  }

  @override
  bool shouldRepaint(covariant _MakhrajDualAtlasPainter oldDelegate) =>
      oldDelegate.active.id != active.id ||
      oldDelegate.accent != accent ||
      oldDelegate.pulse != pulse;
}
