import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/app_state.dart';
import '../../../core/islamic_companion_catalog.dart';
import '../../../core/quran_tafsir_chat_service.dart';

// ══════════════════════════════════════════════════════════════════════════════
// 1. ZERO-DEPENDENCY MARKDOWN RENDERER + SMOOTH STREAMING TYPING REVEAL
// ══════════════════════════════════════════════════════════════════════════════

/// Renders Markdown-formatted Islamic study text (`###` headings, `**bold**`,
/// `*italic*`, bullet lists `•`/`-`, numbered lists) with optional progressive
/// streaming typing reveal on newly arrived assistant replies (tap to reveal all).
class AiChatMarkdownText extends StatefulWidget {
  final String text;
  final ThemeColors colors;
  final bool isDark;
  final bool animateReveal;
  final VoidCallback? onRevealProgress;

  const AiChatMarkdownText({
    super.key,
    required this.text,
    required this.colors,
    required this.isDark,
    this.animateReveal = false,
    this.onRevealProgress,
  });

  @override
  State<AiChatMarkdownText> createState() => _AiChatMarkdownTextState();
}

class _AiChatMarkdownTextState extends State<AiChatMarkdownText> {
  Timer? _timer;
  int _visibleChars = 0;

  @override
  void initState() {
    super.initState();
    if (widget.animateReveal && widget.text.length > 24) {
      _visibleChars = 12;
      _startReveal();
    } else {
      _visibleChars = widget.text.length;
    }
  }

  @override
  void didUpdateWidget(covariant AiChatMarkdownText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text) {
      _timer?.cancel();
      if (widget.animateReveal && widget.text.length > 24) {
        _visibleChars = 12;
        _startReveal();
      } else {
        _visibleChars = widget.text.length;
      }
    }
  }

  void _startReveal() {
    _timer?.cancel();
    final total = widget.text.length;
    // Adaptive chunk size so even long Kultum replies finish smoothly in ~1.2s
    final step = (total / 48).ceil().clamp(6, 28);
    _timer = Timer.periodic(const Duration(milliseconds: 22), (t) {
      if (!mounted) {
        t.cancel();
        return;
      }
      final next = (_visibleChars + step).clamp(0, total);
      setState(() => _visibleChars = next);
      if (next >= total) {
        t.cancel();
        widget.onRevealProgress?.call();
      }
    });
  }

  void _finishImmediately() {
    if (_visibleChars < widget.text.length) {
      _timer?.cancel();
      setState(() => _visibleChars = widget.text.length);
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final displayed = _visibleChars >= widget.text.length
        ? widget.text
        : '${widget.text.substring(0, _visibleChars)}▍';
    final lines = displayed.split('\n');
    final c = widget.colors;
    final accentHeading =
        widget.isDark ? const Color(0xFF6EE7B7) : const Color(0xFF065F46);

    final widgets = <Widget>[];
    for (int i = 0; i < lines.length; i++) {
      final rawLine = lines[i];
      final trimmed = rawLine.trim();
      if (trimmed.isEmpty) {
        widgets.add(const SizedBox(height: 6));
        continue;
      }

      if (trimmed.startsWith('### ') || trimmed.startsWith('## ')) {
        final headingText = trimmed.replaceFirst(RegExp(r'^#{2,3}\s+'), '');
        widgets.add(
          Padding(
            padding: EdgeInsets.only(top: i == 0 ? 0 : 6, bottom: 3),
            child: SelectableText.rich(
              TextSpan(
                children: _parseInlineSpans(
                  headingText,
                  baseStyle: TextStyle(
                    color: accentHeading,
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    height: 1.38,
                  ),
                ),
              ),
            ),
          ),
        );
        continue;
      }

      if (trimmed.startsWith('• ') || trimmed.startsWith('- ')) {
        final bulletBody = trimmed.substring(2);
        widgets.add(
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 2, right: 7),
                  child: Text(
                    '•',
                    style: TextStyle(
                      color: const Color(0xFF10B981),
                      fontSize: 14,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
                Expanded(
                  child: SelectableText.rich(
                    TextSpan(
                      children: _parseInlineSpans(
                        bulletBody,
                        baseStyle: TextStyle(
                          color: c.text,
                          fontSize: 13.3,
                          height: 1.5,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
        continue;
      }

      widgets.add(
        Padding(
          padding: const EdgeInsets.only(bottom: 3),
          child: SelectableText.rich(
            TextSpan(
              children: _parseInlineSpans(
                rawLine,
                baseStyle: TextStyle(
                  color: c.text,
                  fontSize: 13.3,
                  height: 1.52,
                ),
              ),
            ),
          ),
        ),
      );
    }

    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: _visibleChars < widget.text.length ? _finishImmediately : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: widgets,
      ),
    );
  }

  static List<InlineSpan> _parseInlineSpans(
    String input, {
    required TextStyle baseStyle,
  }) {
    final spans = <InlineSpan>[];
    final tokenRe = RegExp(r'(\*\*[^*]+\*\*|\*[^*]+\*)');
    int cursor = 0;

    for (final m in tokenRe.allMatches(input)) {
      if (m.start > cursor) {
        spans.add(TextSpan(
          text: input.substring(cursor, m.start),
          style: baseStyle,
        ));
      }
      final tok = m.group(0)!;
      if (tok.startsWith('**') && tok.endsWith('**') && tok.length > 4) {
        spans.add(TextSpan(
          text: tok.substring(2, tok.length - 2),
          style: baseStyle.copyWith(fontWeight: FontWeight.w800),
        ));
      } else if (tok.startsWith('*') && tok.endsWith('*') && tok.length > 2) {
        spans.add(TextSpan(
          text: tok.substring(1, tok.length - 1),
          style: baseStyle.copyWith(fontStyle: FontStyle.italic),
        ));
      } else {
        spans.add(TextSpan(text: tok, style: baseStyle));
      }
      cursor = m.end;
    }

    if (cursor < input.length) {
      spans.add(TextSpan(text: input.substring(cursor), style: baseStyle));
    }
    return spans;
  }
}

// ══════════════════════════════════════════════════════════════════════════════
// 2. AUTHENTIC HISNUL MUSLIM / SUNNAH DUA CARD
// ══════════════════════════════════════════════════════════════════════════════

class AuthenticDuaCardWidget extends StatelessWidget {
  final AuthenticDuaCard dua;
  final ThemeColors colors;
  final bool isDark;
  final bool isId;

  const AuthenticDuaCardWidget({
    super.key,
    required this.dua,
    required this.colors,
    required this.isDark,
    required this.isId,
  });

  @override
  Widget build(BuildContext context) {
    final accent =
        isDark ? const Color(0xFF38BDF8) : const Color(0xFF0369A1);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isDark
            ? const Color(0xFF0C1E2C).withValues(alpha: 0.85)
            : const Color(0xFFF0F9FF),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: const Color(0xFF0EA5E9).withValues(alpha: isDark ? 0.42 : 0.34),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.volunteer_activism_rounded, size: 15, color: accent),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  isId ? dua.titleId : dua.titleEn,
                  style: TextStyle(
                    color: accent,
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () {
                  HapticFeedback.selectionClick();
                  final txt =
                      '${isId ? dua.titleId : dua.titleEn}\n\n${dua.arabic}\n\n${dua.latin}\n\n"${isId ? dua.translationId : dua.translationEn}"\n(${dua.source})';
                  Clipboard.setData(ClipboardData(text: txt));
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(isId ? 'Doa disalin ke clipboard' : 'Dua copied'),
                      duration: const Duration(seconds: 2),
                    ),
                  );
                },
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: Icon(Icons.copy_rounded, size: 15, color: accent),
                ),
              ),
            ],
          ),
          const SizedBox(height: 9),
          Directionality(
            textDirection: TextDirection.rtl,
            child: SelectableText(
              dua.arabic,
              textAlign: TextAlign.right,
              style: TextStyle(
                fontFamily: 'Amiri',
                fontFamilyFallback: const ['AmiriQuran', 'cairo'],
                color: colors.text,
                fontSize: 21,
                height: 1.95,
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            dua.latin,
            style: TextStyle(
              color: accent,
              fontSize: 11.6,
              fontStyle: FontStyle.italic,
              fontWeight: FontWeight.w600,
              height: 1.42,
            ),
          ),
          const SizedBox(height: 5),
          SelectableText(
            '“${isId ? dua.translationId : dua.translationEn}”',
            style: TextStyle(
              color: colors.textSecondary,
              fontSize: 12,
              height: 1.45,
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              const Icon(Icons.verified_rounded, size: 12, color: Color(0xFF10B981)),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  dua.source,
                  style: TextStyle(
                    color: colors.muted,
                    fontSize: 10.3,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ══════════════════════════════════════════════════════════════════════════════
// 3. ZAKAT / FIDYAH RESULT CARD + INTERACTIVE CALCULATOR SHEET
// ══════════════════════════════════════════════════════════════════════════════

class ZakatCalcResultCardWidget extends StatelessWidget {
  final ZakatCalcCard card;
  final ThemeColors colors;
  final bool isDark;
  final bool isId;
  final VoidCallback onRecalculate;

  const ZakatCalcResultCardWidget({
    super.key,
    required this.card,
    required this.colors,
    required this.isDark,
    required this.isId,
    required this.onRecalculate,
  });

  @override
  Widget build(BuildContext context) {
    final badgeColor =
        card.isWajib ? const Color(0xFF10B981) : const Color(0xFFF59E0B);
    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: isDark
            ? const Color(0xFF0E241F).withValues(alpha: 0.9)
            : const Color(0xFFECFDF5),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: badgeColor.withValues(alpha: 0.5),
          width: 1.1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.calculate_rounded, size: 16, color: badgeColor),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  isId ? card.titleId : card.titleEn,
                  style: TextStyle(
                    color: colors.text,
                    fontSize: 12.2,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: badgeColor.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  card.isWajib
                      ? (isId ? 'WAJIB' : 'OBLIGATORY')
                      : (isId ? 'BELUM NISAB' : 'BELOW NISAB'),
                  style: TextStyle(
                    color: badgeColor,
                    fontSize: 10,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            IslamicCompanionCatalog.formatRupiah(card.amountIdr),
            style: TextStyle(
              color: badgeColor,
              fontSize: 22,
              fontWeight: FontWeight.w900,
              letterSpacing: -0.3,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            isId ? card.formulaSummaryId : card.formulaSummaryEn,
            style: TextStyle(
              color: colors.textSecondary,
              fontSize: 11.4,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              onPressed: onRecalculate,
              icon: Icon(Icons.tune_rounded, size: 14, color: badgeColor),
              label: Text(
                isId ? 'Hitung Ulang / Ubah Nominal' : 'Recalculate',
                style: TextStyle(
                  color: badgeColor,
                  fontSize: 11.3,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class ZakatCalculatorBottomSheet extends StatefulWidget {
  final void Function(ZakatCalcCard result, String promptLabel) onSubmitResult;

  const ZakatCalculatorBottomSheet({
    super.key,
    required this.onSubmitResult,
  });

  static Future<void> show(
    BuildContext context, {
    required void Function(ZakatCalcCard result, String promptLabel)
        onSubmitResult,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => ZakatCalculatorBottomSheet(
        onSubmitResult: onSubmitResult,
      ),
    );
  }

  @override
  State<ZakatCalculatorBottomSheet> createState() =>
      _ZakatCalculatorBottomSheetState();
}

class _ZakatCalculatorBottomSheetState
    extends State<ZakatCalculatorBottomSheet> {
  int _tab = 0; // 0: Maal, 1: Penghasilan, 2: Fitrah, 3: Fidyah
  final TextEditingController _primaryCtrl = TextEditingController(text: '150000000');
  final TextEditingController _secondaryCtrl = TextEditingController(text: '0');

  @override
  void dispose() {
    _primaryCtrl.dispose();
    _secondaryCtrl.dispose();
    super.dispose();
  }

  void _selectTab(int idx) {
    setState(() {
      _tab = idx;
      if (idx == 0) {
        _primaryCtrl.text = '150000000';
        _secondaryCtrl.text = '0';
      } else if (idx == 1) {
        _primaryCtrl.text = '12000000';
        _secondaryCtrl.text = '0';
      } else if (idx == 2) {
        _primaryCtrl.text = '4';
        _secondaryCtrl.text = '16000';
      } else {
        _primaryCtrl.text = '7';
        _secondaryCtrl.text = '35000';
      }
    });
  }

  double _parseNum(String raw, {double fallback = 0}) {
    final cleaned = raw.replaceAll(RegExp(r'[^0-9.]'), '');
    return double.tryParse(cleaned) ?? fallback;
  }

  ZakatCalcCard _computePreview() {
    final p = _parseNum(_primaryCtrl.text);
    final s = _parseNum(_secondaryCtrl.text);
    switch (_tab) {
      case 0:
        return IslamicCompanionCatalog.calculateZakatMaal(
          totalAssetIdr: p,
          debtIdr: s,
        );
      case 1:
        return IslamicCompanionCatalog.calculateZakatPenghasilan(
          monthlyIncomeIdr: p,
          monthlyDebtOrNeedIdr: s,
        );
      case 2:
        return IslamicCompanionCatalog.calculateZakatFitrah(
          peopleCount: p.round().clamp(1, 500),
          ricePricePerKgIdr: s > 0 ? s : IslamicCompanionCatalog.defaultRicePriceIdr,
        );
      default:
        return IslamicCompanionCatalog.calculateFidyah(
          missedDays: p.round().clamp(1, 365),
          mealPriceIdr: s > 0 ? s : IslamicCompanionCatalog.defaultMealPriceIdr,
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = AppState.instance;
    final c = app.colors;
    final isDark = app.isDarkMode;
    final isId = !app.isEnglish;
    final preview = _computePreview();

    final tabs = isId
        ? const ['Maal', 'Penghasilan', 'Fitrah', 'Fidyah']
        : const ['Maal', 'Income', 'Fitrah', 'Fidyah'];

    final (String lbl1, String lbl2) = switch (_tab) {
      0 => (
          isId ? 'Total Harta / Tabungan / Emas (Rp)' : 'Total Eligible Assets (IDR)',
          isId ? 'Hutang Jatuh Tempo (Rp)' : 'Short-term Debts (IDR)',
        ),
      1 => (
          isId ? 'Penghasilan per Bulan (Rp)' : 'Monthly Income (IDR)',
          isId ? 'Cicilan / Kebutuhan Pokok (Rp)' : 'Essential Deductions (IDR)',
        ),
      2 => (
          isId ? 'Jumlah Jiwa / Anggota Keluarga' : 'Number of People',
          isId ? 'Harga Beras per Kg (Rp)' : 'Rice Price per Kg (IDR)',
        ),
      _ => (
          isId ? 'Jumlah Hari Puasa Ditinggalkan' : 'Missed Fasting Days',
          isId ? 'Harga 1 Porsi Makan Layak (Rp)' : 'Price per Meal (IDR)',
        ),
    };

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: Container(
        decoration: BoxDecoration(
          color: c.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          border: Border(top: BorderSide(color: c.border.withValues(alpha: 0.35))),
        ),
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 22),
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: c.muted.withValues(alpha: 0.4),
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    const Icon(Icons.calculate_rounded, color: Color(0xFF10B981)),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        isId
                            ? 'Kalkulator Zakat & Fidyah (Offline)'
                            : 'Zakat & Fidyah Calculator (Offline)',
                        style: TextStyle(
                          color: c.text,
                          fontSize: 15.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    IconButton(
                      icon: Icon(Icons.close_rounded, color: c.muted, size: 20),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: List.generate(tabs.length, (i) {
                    final active = _tab == i;
                    return Expanded(
                      child: Padding(
                        padding: EdgeInsets.only(right: i < tabs.length - 1 ? 6 : 0),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(10),
                          onTap: () => _selectTab(i),
                          child: Container(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: active
                                  ? const Color(0xFF10B981)
                                  : (isDark
                                      ? Colors.white.withValues(alpha: 0.06)
                                      : Colors.black.withValues(alpha: 0.05)),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              tabs[i],
                              style: TextStyle(
                                color: active ? Colors.white : c.textSecondary,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  }),
                ),
                const SizedBox(height: 14),
                Text(lbl1,
                    style: TextStyle(
                        color: c.textSecondary,
                        fontSize: 11.8,
                        fontWeight: FontWeight.w700)),
                const SizedBox(height: 5),
                TextField(
                  controller: _primaryCtrl,
                  keyboardType: TextInputType.number,
                  style: TextStyle(
                      color: c.text, fontSize: 16, fontWeight: FontWeight.w700),
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    filled: true,
                    fillColor: isDark
                        ? Colors.white.withValues(alpha: 0.06)
                        : Colors.black.withValues(alpha: 0.04),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide.none,
                    ),
                    contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 11),
                  ),
                ),
                const SizedBox(height: 10),
                Text(lbl2,
                    style: TextStyle(
                        color: c.textSecondary,
                        fontSize: 11.8,
                        fontWeight: FontWeight.w700)),
                const SizedBox(height: 5),
                TextField(
                  controller: _secondaryCtrl,
                  keyboardType: TextInputType.number,
                  style: TextStyle(
                      color: c.text, fontSize: 16, fontWeight: FontWeight.w700),
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    filled: true,
                    fillColor: isDark
                        ? Colors.white.withValues(alpha: 0.06)
                        : Colors.black.withValues(alpha: 0.04),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide.none,
                    ),
                    contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 11),
                  ),
                ),
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFF10B981)
                        .withValues(alpha: isDark ? 0.14 : 0.10),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: const Color(0xFF10B981).withValues(alpha: 0.4),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        preview.isWajib
                            ? (isId ? 'Estimasi Kewajiban:' : 'Estimated Amount:')
                            : (isId ? 'Status Nisab:' : 'Nisab Status:'),
                        style: TextStyle(
                          color: c.textSecondary,
                          fontSize: 11.3,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        IslamicCompanionCatalog.formatRupiah(preview.amountIdr),
                        style: const TextStyle(
                          color: Color(0xFF10B981),
                          fontSize: 22,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        isId ? preview.notesId : preview.notesEn,
                        style: TextStyle(
                          color: c.text,
                          fontSize: 11.8,
                          height: 1.42,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF10B981),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  onPressed: () {
                    final prompt = switch (_tab) {
                      0 => isId
                          ? 'Hitung Zakat Maal (${IslamicCompanionCatalog.formatRupiah(preview.baseValue)})'
                          : 'Calculate Zakat Maal (${IslamicCompanionCatalog.formatRupiah(preview.baseValue)})',
                      1 => isId
                          ? 'Hitung Zakat Penghasilan (${IslamicCompanionCatalog.formatRupiah(preview.baseValue)}/bln)'
                          : 'Calculate Income Zakat (${IslamicCompanionCatalog.formatRupiah(preview.baseValue)}/mo)',
                      2 => isId
                          ? 'Hitung Zakat Fitrah (${preview.baseValue.round()} jiwa)'
                          : 'Calculate Zakat Fitrah (${preview.baseValue.round()} people)',
                      _ => isId
                          ? 'Hitung Fidyah Puasa (${preview.baseValue.round()} hari)'
                          : 'Calculate Fidyah (${preview.baseValue.round()} days)',
                    };
                    Navigator.of(context).pop();
                    widget.onSubmitResult(preview, prompt);
                  },
                  icon: const Icon(Icons.send_rounded, size: 17),
                  label: Text(
                    isId
                        ? 'Kirim Hasil & Dalil ke Chat'
                        : 'Post Result & Dalil to Chat',
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ══════════════════════════════════════════════════════════════════════════════
// 4. MULTI-SESSION HISTORY & SAVED BOOKMARKS BOTTOM SHEET
// ══════════════════════════════════════════════════════════════════════════════

class ChatHistoryAndBookmarksSheet extends StatefulWidget {
  final VoidCallback onSessionChanged;

  const ChatHistoryAndBookmarksSheet({
    super.key,
    required this.onSessionChanged,
  });

  static Future<void> show(
    BuildContext context, {
    required VoidCallback onSessionChanged,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => ChatHistoryAndBookmarksSheet(
        onSessionChanged: onSessionChanged,
      ),
    );
  }

  @override
  State<ChatHistoryAndBookmarksSheet> createState() =>
      _ChatHistoryAndBookmarksSheetState();
}

class _ChatHistoryAndBookmarksSheetState
    extends State<ChatHistoryAndBookmarksSheet> {
  int _tab = 0; // 0: Sesi Riwayat, 1: Kajian Tersimpan

  @override
  Widget build(BuildContext context) {
    final app = AppState.instance;
    final c = app.colors;
    final isDark = app.isDarkMode;
    final isId = !app.isEnglish;
    final svc = QuranTafsirChatService.instance;

    return Container(
      height: MediaQuery.of(context).size.height * 0.72,
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        border: Border(top: BorderSide(color: c.border.withValues(alpha: 0.35))),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          children: [
            const SizedBox(height: 10),
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: c.muted.withValues(alpha: 0.4),
                borderRadius: BorderRadius.circular(4),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 12, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      isId
                          ? 'Riwayat Kajian & Tersimpan'
                          : 'Study History & Saved',
                      style: TextStyle(
                        color: c.text,
                        fontSize: 15.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF10B981),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 11, vertical: 6),
                      minimumSize: Size.zero,
                    ),
                    onPressed: () async {
                      await svc.startNewSession();
                      widget.onSessionChanged();
                      if (context.mounted) Navigator.of(context).pop();
                    },
                    icon: const Icon(Icons.add_rounded, size: 16),
                    label: Text(
                      isId ? 'Chat Baru' : 'New Chat',
                      style: const TextStyle(
                          fontSize: 11.8, fontWeight: FontWeight.w800),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  Expanded(
                    child: _tabPill(
                      active: _tab == 0,
                      label: isId ? 'Riwayat Sesi' : 'Sessions',
                      onTap: () => setState(() => _tab = 0),
                      c: c,
                      isDark: isDark,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: ValueListenableBuilder<List<TafsirChatMessage>>(
                      valueListenable: svc.bookmarkedMessagesNotifier,
                      builder: (_, bms, __) => _tabPill(
                        active: _tab == 1,
                        label: isId
                            ? 'Tersimpan (${bms.length})'
                            : 'Saved (${bms.length})',
                        onTap: () => setState(() => _tab = 1),
                        c: c,
                        isDark: isDark,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            Expanded(
              child: _tab == 0
                  ? _buildSessionsList(svc, c, isDark, isId)
                  : _buildBookmarksList(svc, c, isDark, isId),
            ),
          ],
        ),
      ),
    );
  }

  Widget _tabPill({
    required bool active,
    required String label,
    required VoidCallback onTap,
    required ThemeColors c,
    required bool isDark,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(11),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: active
              ? const Color(0xFF10B981).withValues(alpha: isDark ? 0.24 : 0.14)
              : (isDark
                  ? Colors.white.withValues(alpha: 0.05)
                  : Colors.black.withValues(alpha: 0.04)),
          borderRadius: BorderRadius.circular(11),
          border: Border.all(
            color: active
                ? const Color(0xFF10B981)
                : c.border.withValues(alpha: 0.25),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: active
                ? (isDark ? const Color(0xFF34D399) : const Color(0xFF047857))
                : c.textSecondary,
            fontSize: 12.2,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
    );
  }

  Widget _buildSessionsList(
    QuranTafsirChatService svc,
    ThemeColors c,
    bool isDark,
    bool isId,
  ) {
    return ValueListenableBuilder<List<TafsirChatSession>>(
      valueListenable: svc.sessionsNotifier,
      builder: (context, sessions, _) {
        final activeId = svc.activeSessionIdNotifier.value;
        if (sessions.isEmpty) {
          return Center(
            child: Text(
              isId ? 'Belum ada riwayat sesi.' : 'No sessions yet.',
              style: TextStyle(color: c.muted, fontSize: 13),
            ),
          );
        }
        return ListView.separated(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 18),
          itemCount: sessions.length,
          separatorBuilder: (_, __) => const SizedBox(height: 8),
          itemBuilder: (context, idx) {
            final s = sessions[idx];
            final isActive = s.id == activeId;
            return InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: () async {
                await svc.switchSession(s.id);
                widget.onSessionChanged();
                if (context.mounted) Navigator.of(context).pop();
              },
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: isActive
                      ? const Color(0xFF10B981)
                          .withValues(alpha: isDark ? 0.16 : 0.10)
                      : (isDark
                          ? Colors.white.withValues(alpha: 0.04)
                          : Colors.black.withValues(alpha: 0.03)),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: isActive
                        ? const Color(0xFF10B981)
                        : c.border.withValues(alpha: 0.25),
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      isActive
                          ? Icons.chat_bubble_rounded
                          : Icons.chat_bubble_outline_rounded,
                      size: 18,
                      color: isActive ? const Color(0xFF10B981) : c.muted,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            s.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: c.text,
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${s.persona.label(isId: isId)} • ${s.messages.length} ${isId ? 'pesan' : 'msgs'}',
                            style: TextStyle(
                              color: c.muted,
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: Icon(Icons.delete_outline_rounded,
                          size: 18, color: c.muted),
                      onPressed: () => unawaited(svc.deleteSession(s.id)),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildBookmarksList(
    QuranTafsirChatService svc,
    ThemeColors c,
    bool isDark,
    bool isId,
  ) {
    return ValueListenableBuilder<List<TafsirChatMessage>>(
      valueListenable: svc.bookmarkedMessagesNotifier,
      builder: (context, items, _) {
        if (items.isEmpty) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                isId
                    ? 'Belum ada kajian tersimpan.\nKetuk ikon ⭐ Simpan pada jawaban AI mana saja untuk menyimpannya di sini.'
                    : 'No saved answers yet.\nTap ⭐ Save on any AI response to bookmark it here.',
                textAlign: TextAlign.center,
                style: TextStyle(color: c.muted, fontSize: 12.8, height: 1.5),
              ),
            ),
          );
        }
        return ListView.separated(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 18),
          itemCount: items.length,
          separatorBuilder: (_, __) => const SizedBox(height: 10),
          itemBuilder: (context, idx) {
            final msg = items[idx];
            return Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: isDark
                    ? Colors.white.withValues(alpha: 0.05)
                    : Colors.black.withValues(alpha: 0.03),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: const Color(0xFFF59E0B).withValues(alpha: 0.35),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    msg.text.replaceAll(RegExp(r'#{1,3}\s*'), '').replaceAll('**', ''),
                    maxLines: 4,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: c.text,
                      fontSize: 12.4,
                      height: 1.45,
                    ),
                  ),
                  if (msg.verses.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(
                      msg.verses.map((v) => v.displayRef).join(' • '),
                      style: const TextStyle(
                        color: Color(0xFF10B981),
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                  const SizedBox(height: 6),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TextButton.icon(
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          minimumSize: Size.zero,
                        ),
                        onPressed: () {
                          final formatted =
                              QuranTafsirChatService.formatMessageForShare(
                            msg,
                            isId: isId,
                          );
                          Clipboard.setData(ClipboardData(text: formatted));
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                isId ? 'Kajian disalin' : 'Copied to clipboard',
                              ),
                              duration: const Duration(seconds: 2),
                            ),
                          );
                        },
                        icon: Icon(Icons.copy_rounded, size: 14, color: c.muted),
                        label: Text(isId ? 'Salin' : 'Copy',
                            style: TextStyle(color: c.muted, fontSize: 11.2)),
                      ),
                      TextButton.icon(
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          minimumSize: Size.zero,
                        ),
                        onPressed: () {
                          final formatted =
                              QuranTafsirChatService.formatMessageForShare(
                            msg,
                            isId: isId,
                          );
                          unawaited(
                            SharePlus.instance.share(ShareParams(text: formatted)),
                          );
                        },
                        icon: Icon(Icons.share_rounded, size: 14, color: c.muted),
                        label: Text(isId ? 'Bagikan' : 'Share',
                            style: TextStyle(color: c.muted, fontSize: 11.2)),
                      ),
                      TextButton.icon(
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          minimumSize: Size.zero,
                        ),
                        onPressed: () => unawaited(svc.toggleBookmarkMessage(msg)),
                        icon: const Icon(Icons.bookmark_remove_rounded,
                            size: 14, color: Color(0xFFEF4444)),
                        label: Text(
                          isId ? 'Hapus' : 'Remove',
                          style: const TextStyle(
                              color: Color(0xFFEF4444), fontSize: 11.2),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}
