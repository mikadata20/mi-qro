import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../iqro/iqro_tajweed_service.dart';

/// Vector arrow describing one calligraphic stroke step in normalized `[0..1]` box coords.
class HijaiyahStrokeArrow {
  final Offset start;
  final Offset control;
  final Offset end;

  const HijaiyahStrokeArrow({
    required this.start,
    required this.control,
    required this.end,
  });
}

/// Complete Hijaiyah practice card with connected forms & stroke-order arrows.
class HijaiyahLetterItem {
  final String isolated;
  final String initialForm;
  final String medialForm;
  final String finalForm;
  final String name;
  final String tipId;
  final String tipEn;
  final List<HijaiyahStrokeArrow> arrows;

  const HijaiyahLetterItem({
    required this.isolated,
    required this.initialForm,
    required this.medialForm,
    required this.finalForm,
    required this.name,
    required this.tipId,
    required this.tipEn,
    required this.arrows,
  });

  String tip(bool isId) => isId ? tipId : tipEn;

  /// Full connected-forms training strip (Isolated • Initial • Medial • Final).
  String get formsPracticeText =>
      '$isolated   $initialForm   $medialForm   $finalForm';
}

/// Pedagogical helpers for Kitabah:
/// 1. Tajwid-colored tracing guide TextSpan builder
/// 2. 28-letter Hijaiyah stroke-order & connected-forms catalog
/// 3. Hafiz Cloze Fading (random word masking)
class KitabahPedagogyHelper {
  KitabahPedagogyHelper._();

  /// Builds a Tajwid-colorized [TextSpan] for the Arabic tracing guide.
  /// Keeps exact character sequence & layout metrics while tinting Tajwid words
  /// with standard Mushaf Tajwid colors at [opacity].
  static TextSpan buildTajweedGuideSpan({
    required String arabicText,
    required TextStyle baseStyle,
    required double opacity,
  }) {
    if (arabicText.trim().isEmpty) {
      return TextSpan(text: arabicText, style: baseStyle);
    }
    final words = arabicText.split(' ');
    final svc = IqroTajweedService.instance;
    final children = <InlineSpan>[];

    for (int i = 0; i < words.length; i++) {
      final w = words[i];
      final rule = svc.detectRule(w);
      final Color wordColor = rule != null
          ? Color(rule.badgeColorValue).withValues(alpha: (opacity * 1.45).clamp(0.28, 0.82))
          : (baseStyle.color ?? Colors.black).withValues(alpha: opacity);
      children.add(
        TextSpan(
          text: i < words.length - 1 ? '$w ' : w,
          style: baseStyle.copyWith(color: wordColor),
        ),
      );
    }
    return TextSpan(style: baseStyle, children: children);
  }

  /// Collects unique Tajwid rules detected in [arabicText] for an inline legend strip.
  static List<IqroTajweedRule> detectRulesInText(String arabicText) {
    final svc = IqroTajweedService.instance;
    final seen = <String>{};
    final out = <IqroTajweedRule>[];
    for (final w in arabicText.split(' ')) {
      final r = svc.detectRule(w);
      if (r != null && seen.add(r.id)) {
        out.add(r);
      }
    }
    return out;
  }

  /// Cloze Fading for MI-Hafiz: deterministically masks ~45% of words into
  /// dotted placeholders while keeping anchor words visible to strengthen
  /// visual-motor memorization recall.
  static String buildClozeFadingText(
    String fullArabic, {
    required int surah,
    required int ayah,
  }) {
    final words = fullArabic
        .trim()
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .toList();
    if (words.length <= 2) {
      if (words.isEmpty) return '';
      return '${words.first}  •••••';
    }
    final rng = math.Random(surah * 1009 + ayah * 37);
    final out = <String>[];
    int hiddenCount = 0;
    for (int i = 0; i < words.length; i++) {
      // Keep first word as anchor unless long verse
      final bool hide = i > 0 && (rng.nextDouble() < 0.48);
      if (hide) {
        hiddenCount++;
        out.add('•••••');
      } else {
        out.add(words[i]);
      }
    }
    if (hiddenCount == 0 && words.length > 1) {
      out[words.length ~/ 2] = '•••••';
    }
    return out.join(' ');
  }

  /// Complete 28 Hijaiyah letters with connected forms & directional stroke arrows.
  static const List<HijaiyahLetterItem> hijaiyahCatalog = [
    HijaiyahLetterItem(
      isolated: 'ا',
      initialForm: 'ا',
      medialForm: 'ـا',
      finalForm: 'ـا',
      name: 'Alif',
      tipId: 'Tarik garis lurus dari atas ke bawah sedikit miring ke kiri.',
      tipEn: 'Draw a clean vertical stroke top-to-bottom slightly slanted left.',
      arrows: [
        HijaiyahStrokeArrow(
          start: Offset(0.52, 0.24),
          control: Offset(0.51, 0.50),
          end: Offset(0.50, 0.74),
        ),
      ],
    ),
    HijaiyahLetterItem(
      isolated: 'ب',
      initialForm: 'بـ',
      medialForm: 'ـبـ',
      finalForm: 'ـب',
      name: "Ba'",
      tipId: 'Mulai dari kanan atas, lengkungkan perahu ke kiri, lalu beri 1 titik di bawah.',
      tipEn: 'Start top-right, sweep the boat curve right-to-left, then place 1 dot below.',
      arrows: [
        HijaiyahStrokeArrow(
          start: Offset(0.72, 0.44),
          control: Offset(0.52, 0.64),
          end: Offset(0.28, 0.48),
        ),
        HijaiyahStrokeArrow(
          start: Offset(0.51, 0.70),
          control: Offset(0.50, 0.72),
          end: Offset(0.49, 0.74),
        ),
      ],
    ),
    HijaiyahLetterItem(
      isolated: 'ت',
      initialForm: 'تـ',
      medialForm: 'ـتـ',
      finalForm: 'ـت',
      name: "Ta'",
      tipId: 'Bentuk perahu seperti Ba dari kanan ke kiri, lalu 2 titik sejajar di atas.',
      tipEn: 'Sweep right-to-left boat like Ba, then place 2 dots above.',
      arrows: [
        HijaiyahStrokeArrow(
          start: Offset(0.72, 0.46),
          control: Offset(0.52, 0.64),
          end: Offset(0.28, 0.48),
        ),
        HijaiyahStrokeArrow(
          start: Offset(0.56, 0.34),
          control: Offset(0.50, 0.34),
          end: Offset(0.44, 0.34),
        ),
      ],
    ),
    HijaiyahLetterItem(
      isolated: 'ث',
      initialForm: 'ثـ',
      medialForm: 'ـثـ',
      finalForm: 'ـث',
      name: "Tsa'",
      tipId: 'Bentuk perahu kanan ke kiri, lalu 3 titik segitiga di atas.',
      tipEn: 'Sweep right-to-left boat, then place 3 triangle dots above.',
      arrows: [
        HijaiyahStrokeArrow(
          start: Offset(0.72, 0.46),
          control: Offset(0.52, 0.64),
          end: Offset(0.28, 0.48),
        ),
        HijaiyahStrokeArrow(
          start: Offset(0.56, 0.34),
          control: Offset(0.50, 0.26),
          end: Offset(0.44, 0.34),
        ),
      ],
    ),
    HijaiyahLetterItem(
      isolated: 'ج',
      initialForm: 'جـ',
      medialForm: 'ـجـ',
      finalForm: 'ـج',
      name: 'Jim',
      tipId: 'Tarik kepala dari kiri ke kanan, lalu lengkungkan perut besar ke bawah-kanan + 1 titik di dalam.',
      tipEn: 'Draw top brow left-to-right, curve deep belly down-right, add 1 inner dot.',
      arrows: [
        HijaiyahStrokeArrow(
          start: Offset(0.36, 0.34),
          control: Offset(0.52, 0.30),
          end: Offset(0.66, 0.36),
        ),
        HijaiyahStrokeArrow(
          start: Offset(0.62, 0.38),
          control: Offset(0.26, 0.62),
          end: Offset(0.64, 0.74),
        ),
      ],
    ),
    HijaiyahLetterItem(
      isolated: 'ح',
      initialForm: 'حـ',
      medialForm: 'ـحـ',
      finalForm: 'ـح',
      name: "Ha'",
      tipId: 'Sama persis seperti Jim (kepala lalu perut melengkung), tanpa titik.',
      tipEn: 'Identical head and sweeping belly to Jim, without any dot.',
      arrows: [
        HijaiyahStrokeArrow(
          start: Offset(0.36, 0.34),
          control: Offset(0.52, 0.30),
          end: Offset(0.66, 0.36),
        ),
        HijaiyahStrokeArrow(
          start: Offset(0.62, 0.38),
          control: Offset(0.26, 0.62),
          end: Offset(0.64, 0.74),
        ),
      ],
    ),
    HijaiyahLetterItem(
      isolated: 'خ',
      initialForm: 'خـ',
      medialForm: 'ـخـ',
      finalForm: 'ـخ',
      name: "Kha'",
      tipId: 'Tulis kepala dan perut seperti Ha, lalu beri 1 titik di atas kepala.',
      tipEn: 'Write head and belly like Ha, then place 1 dot above.',
      arrows: [
        HijaiyahStrokeArrow(
          start: Offset(0.36, 0.34),
          control: Offset(0.52, 0.30),
          end: Offset(0.66, 0.36),
        ),
        HijaiyahStrokeArrow(
          start: Offset(0.62, 0.38),
          control: Offset(0.26, 0.62),
          end: Offset(0.64, 0.74),
        ),
      ],
    ),
    HijaiyahLetterItem(
      isolated: 'د',
      initialForm: 'د',
      medialForm: 'ـد',
      finalForm: 'ـد',
      name: 'Dal',
      tipId: 'Lengkungkan dari atas kanan turun lalu belok mendatar ke kiri di atas garis Kursi.',
      tipEn: 'Curve down from top-right then sweep left along the baseline.',
      arrows: [
        HijaiyahStrokeArrow(
          start: Offset(0.56, 0.34),
          control: Offset(0.66, 0.56),
          end: Offset(0.38, 0.60),
        ),
      ],
    ),
    HijaiyahLetterItem(
      isolated: 'ذ',
      initialForm: 'ذ',
      medialForm: 'ـذ',
      finalForm: 'ـذ',
      name: 'Dzal',
      tipId: 'Bentuk lengkung seperti Dal, tambahkan 1 titik di atas.',
      tipEn: 'Same curve as Dal with 1 dot above.',
      arrows: [
        HijaiyahStrokeArrow(
          start: Offset(0.56, 0.34),
          control: Offset(0.66, 0.56),
          end: Offset(0.38, 0.60),
        ),
      ],
    ),
    HijaiyahLetterItem(
      isolated: 'ر',
      initialForm: 'ر',
      medialForm: 'ـر',
      finalForm: 'ـر',
      name: "Ra'",
      tipId: 'Tarik sedikit turun di garis Kursi lalu luncurkan ekor melengkung ke bawah-kiri.',
      tipEn: 'Start slightly above baseline and glide smoothly down-left below the line.',
      arrows: [
        HijaiyahStrokeArrow(
          start: Offset(0.60, 0.42),
          control: Offset(0.58, 0.64),
          end: Offset(0.34, 0.72),
        ),
      ],
    ),
    HijaiyahLetterItem(
      isolated: 'ز',
      initialForm: 'ز',
      medialForm: 'ـز',
      finalForm: 'ـز',
      name: 'Zay',
      tipId: 'Luncuran melengkung seperti Ra dengan 1 titik di atas.',
      tipEn: 'Same downward glide as Ra with 1 dot on top.',
      arrows: [
        HijaiyahStrokeArrow(
          start: Offset(0.60, 0.42),
          control: Offset(0.58, 0.64),
          end: Offset(0.34, 0.72),
        ),
      ],
    ),
    HijaiyahLetterItem(
      isolated: 'س',
      initialForm: 'سـ',
      medialForm: 'ـسـ',
      finalForm: 'ـس',
      name: 'Sin',
      tipId: 'Buat 2 gigi kecil dari kanan ke kiri, lalu mangkuk besar (kasah) turun ke bawah garis.',
      tipEn: 'Draw 2 small teeth right-to-left, then sweep a deep bowl below the baseline.',
      arrows: [
        HijaiyahStrokeArrow(
          start: Offset(0.74, 0.44),
          control: Offset(0.62, 0.54),
          end: Offset(0.52, 0.44),
        ),
        HijaiyahStrokeArrow(
          start: Offset(0.50, 0.46),
          control: Offset(0.38, 0.76),
          end: Offset(0.24, 0.50),
        ),
      ],
    ),
    HijaiyahLetterItem(
      isolated: 'ش',
      initialForm: 'شـ',
      medialForm: 'ـشـ',
      finalForm: 'ـش',
      name: 'Syin',
      tipId: 'Sama seperti Sin, lalu tambahkan 3 titik segitiga di atas gigi.',
      tipEn: 'Same as Sin, then add 3 triangle dots above the teeth.',
      arrows: [
        HijaiyahStrokeArrow(
          start: Offset(0.74, 0.44),
          control: Offset(0.62, 0.54),
          end: Offset(0.52, 0.44),
        ),
        HijaiyahStrokeArrow(
          start: Offset(0.50, 0.46),
          control: Offset(0.38, 0.76),
          end: Offset(0.24, 0.50),
        ),
      ],
    ),
    HijaiyahLetterItem(
      isolated: 'ص',
      initialForm: 'صـ',
      medialForm: 'ـصـ',
      finalForm: 'ـص',
      name: 'Shad',
      tipId: 'Buat kubah lonjong dari kiri ke kanan, tutup ke garis, lalu buat mangkuk besar ke kiri.',
      tipEn: 'Draw oval loop left-to-right, close on baseline, then sweep deep bowl left.',
      arrows: [
        HijaiyahStrokeArrow(
          start: Offset(0.52, 0.52),
          control: Offset(0.72, 0.34),
          end: Offset(0.52, 0.54),
        ),
        HijaiyahStrokeArrow(
          start: Offset(0.50, 0.50),
          control: Offset(0.36, 0.76),
          end: Offset(0.24, 0.50),
        ),
      ],
    ),
    HijaiyahLetterItem(
      isolated: 'ض',
      initialForm: 'ضـ',
      medialForm: 'ـضـ',
      finalForm: 'ـض',
      name: 'Dhad',
      tipId: 'Sama seperti Shad dengan 1 titik di atas kubah.',
      tipEn: 'Same as Shad with 1 dot above the loop.',
      arrows: [
        HijaiyahStrokeArrow(
          start: Offset(0.52, 0.52),
          control: Offset(0.72, 0.34),
          end: Offset(0.52, 0.54),
        ),
        HijaiyahStrokeArrow(
          start: Offset(0.50, 0.50),
          control: Offset(0.36, 0.76),
          end: Offset(0.24, 0.50),
        ),
      ],
    ),
    HijaiyahLetterItem(
      isolated: 'ط',
      initialForm: 'طـ',
      medialForm: 'ـطـ',
      finalForm: 'ـط',
      name: "Tha'",
      tipId: 'Buat kubah lonjong di atas garis Kursi, lalu tarik tiang tegak dari atas ke bawah.',
      tipEn: 'Draw the oval body on the baseline, then pull the vertical stem top-to-bottom.',
      arrows: [
        HijaiyahStrokeArrow(
          start: Offset(0.40, 0.56),
          control: Offset(0.68, 0.38),
          end: Offset(0.36, 0.58),
        ),
        HijaiyahStrokeArrow(
          start: Offset(0.46, 0.24),
          control: Offset(0.46, 0.40),
          end: Offset(0.46, 0.56),
        ),
      ],
    ),
    HijaiyahLetterItem(
      isolated: 'ظ',
      initialForm: 'ظـ',
      medialForm: 'ـظـ',
      finalForm: 'ـظ',
      name: "Zha'",
      tipId: 'Sama seperti Tha dengan tambahan 1 titik di kanan tiang.',
      tipEn: 'Same as Tha plus 1 dot beside the stem.',
      arrows: [
        HijaiyahStrokeArrow(
          start: Offset(0.40, 0.56),
          control: Offset(0.68, 0.38),
          end: Offset(0.36, 0.58),
        ),
        HijaiyahStrokeArrow(
          start: Offset(0.46, 0.24),
          control: Offset(0.46, 0.40),
          end: Offset(0.46, 0.56),
        ),
      ],
    ),
    HijaiyahLetterItem(
      isolated: 'ع',
      initialForm: 'عـ',
      medialForm: 'ـعـ',
      finalForm: 'ـع',
      name: "'Ain",
      tipId: 'Buat kepala c kecil terbuka ke kanan, lalu lengkungkan perut lebar ke bawah-kanan.',
      tipEn: 'Draw a small open C-head facing right, then sweep a wide lower belly.',
      arrows: [
        HijaiyahStrokeArrow(
          start: Offset(0.58, 0.32),
          control: Offset(0.38, 0.38),
          end: Offset(0.60, 0.46),
        ),
        HijaiyahStrokeArrow(
          start: Offset(0.54, 0.46),
          control: Offset(0.28, 0.68),
          end: Offset(0.64, 0.74),
        ),
      ],
    ),
    HijaiyahLetterItem(
      isolated: 'غ',
      initialForm: 'غـ',
      medialForm: 'ـغـ',
      finalForm: 'ـغ',
      name: 'Ghain',
      tipId: 'Sama seperti Ain dengan 1 titik di atas kepala.',
      tipEn: 'Same as Ain with 1 dot above.',
      arrows: [
        HijaiyahStrokeArrow(
          start: Offset(0.58, 0.32),
          control: Offset(0.38, 0.38),
          end: Offset(0.60, 0.46),
        ),
        HijaiyahStrokeArrow(
          start: Offset(0.54, 0.46),
          control: Offset(0.28, 0.68),
          end: Offset(0.64, 0.74),
        ),
      ],
    ),
    HijaiyahLetterItem(
      isolated: 'ف',
      initialForm: 'فـ',
      medialForm: 'ـفـ',
      finalForm: 'ـف',
      name: "Fa'",
      tipId: 'Putar kepala bulat kecil berlawanan arah jarum jam, lanjutkan perahu mendatar + 1 titik.',
      tipEn: 'Loop small round head counter-clockwise, glide flat boat left, add 1 dot.',
      arrows: [
        HijaiyahStrokeArrow(
          start: Offset(0.64, 0.40),
          control: Offset(0.72, 0.56),
          end: Offset(0.28, 0.52),
        ),
      ],
    ),
    HijaiyahLetterItem(
      isolated: 'ق',
      initialForm: 'قـ',
      medialForm: 'ـقـ',
      finalForm: 'ـق',
      name: 'Qaf',
      tipId: 'Putar kepala bulat lalu turun membentuk mangkuk dalam (di bawah garis) + 2 titik di atas.',
      tipEn: 'Loop small round head then drop into a deep bowl below baseline + 2 dots.',
      arrows: [
        HijaiyahStrokeArrow(
          start: Offset(0.62, 0.38),
          control: Offset(0.46, 0.76),
          end: Offset(0.30, 0.52),
        ),
      ],
    ),
    HijaiyahLetterItem(
      isolated: 'ك',
      initialForm: 'كـ',
      medialForm: 'ـكـ',
      finalForm: 'ـك',
      name: 'Kaf',
      tipId: 'Tarik tiang vertikal turun lalu datar ke kiri di atas garis, tambahkan hamzah kecil di dalam.',
      tipEn: 'Pull vertical stem down and sweep flat left on baseline, add inner kaf mark.',
      arrows: [
        HijaiyahStrokeArrow(
          start: Offset(0.66, 0.28),
          control: Offset(0.64, 0.62),
          end: Offset(0.30, 0.58),
        ),
        HijaiyahStrokeArrow(
          start: Offset(0.52, 0.40),
          control: Offset(0.46, 0.46),
          end: Offset(0.50, 0.50),
        ),
      ],
    ),
    HijaiyahLetterItem(
      isolated: 'ل',
      initialForm: 'لـ',
      medialForm: 'ـلـ',
      finalForm: 'ـل',
      name: 'Lam',
      tipId: 'Tarik tiang tinggi dari atas turun melengkung ke bawah garis seperti kail.',
      tipEn: 'Pull tall vertical stem down into a smooth hook below the baseline.',
      arrows: [
        HijaiyahStrokeArrow(
          start: Offset(0.62, 0.24),
          control: Offset(0.56, 0.76),
          end: Offset(0.34, 0.56),
        ),
      ],
    ),
    HijaiyahLetterItem(
      isolated: 'م',
      initialForm: 'مـ',
      medialForm: 'ـمـ',
      finalForm: 'ـم',
      name: 'Mim',
      tipId: 'Buat kepala bulat/segitiga kecil di garis lalu tarik ekor lurus ke bawah.',
      tipEn: 'Draw compact rounded head on the line, then pull straight tail down.',
      arrows: [
        HijaiyahStrokeArrow(
          start: Offset(0.58, 0.44),
          control: Offset(0.44, 0.38),
          end: Offset(0.44, 0.74),
        ),
      ],
    ),
    HijaiyahLetterItem(
      isolated: 'ن',
      initialForm: 'نـ',
      medialForm: 'ـنـ',
      finalForm: 'ـن',
      name: 'Nun',
      tipId: 'Lengkungkan mangkuk dalam dari kanan ke kiri di bawah garis, lalu 1 titik di tengah atas.',
      tipEn: 'Sweep a deep circular bowl right-to-left below the line + 1 center dot.',
      arrows: [
        HijaiyahStrokeArrow(
          start: Offset(0.66, 0.44),
          control: Offset(0.50, 0.76),
          end: Offset(0.32, 0.48),
        ),
      ],
    ),
    HijaiyahLetterItem(
      isolated: 'و',
      initialForm: 'و',
      medialForm: 'ـو',
      finalForm: 'ـو',
      name: 'Waw',
      tipId: 'Putar kepala bulat kecil lalu luncurkan ekor melengkung seperti Ra ke bawah-kiri.',
      tipEn: 'Loop small round head then glide tail down-left like Ra.',
      arrows: [
        HijaiyahStrokeArrow(
          start: Offset(0.58, 0.40),
          control: Offset(0.62, 0.64),
          end: Offset(0.34, 0.72),
        ),
      ],
    ),
    HijaiyahLetterItem(
      isolated: 'ه',
      initialForm: 'هـ',
      medialForm: 'ـهـ',
      finalForm: 'ـه',
      name: "Ha'",
      tipId: 'Buat lengkung oval membulat menutup rapi di atas garis Kursi.',
      tipEn: 'Draw a smooth closed teardrop oval resting on the baseline.',
      arrows: [
        HijaiyahStrokeArrow(
          start: Offset(0.52, 0.36),
          control: Offset(0.68, 0.56),
          end: Offset(0.48, 0.58),
        ),
      ],
    ),
    HijaiyahLetterItem(
      isolated: 'ي',
      initialForm: 'يـ',
      medialForm: 'ـيـ',
      finalForm: 'ـي',
      name: "Ya'",
      tipId: 'Bentuk leher angsa ke kanan lalu mangkuk lebar ke kiri bawah + 2 titik di bawah.',
      tipEn: 'Draw swan-neck curve then wide bowl below baseline + 2 dots underneath.',
      arrows: [
        HijaiyahStrokeArrow(
          start: Offset(0.64, 0.40),
          control: Offset(0.46, 0.76),
          end: Offset(0.28, 0.52),
        ),
      ],
    ),
  ];
}
