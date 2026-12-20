import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../core/app_state.dart';
import '../../../core/highlighting_controller.dart';
import '../../../core/quran_study_service.dart';
import '../../../core/voice_surah_command_service.dart';
import '../../../maglis/maglis_controller.dart';
import '../../../mushaf/mushaf_provider.dart';
import '../../../iqro/iqro_picker_sheet.dart';
import 'dialog_base.dart';
import 'translation_search_dialog.dart';

// ══════════════════════════════════════════════════════════════════════════════
// 1. SURAH LIST TILE (120 FPS Zero-Allocation Item)
// ══════════════════════════════════════════════════════════════════════════════

/// Ultra-lightweight, 120 FPS single interactive row tile for a Surah.
class SurahListTile extends StatelessWidget {
  final int surahNumber;
  final QuranVerse surahMeta;
  final bool isSelected;
  final VoidCallback onTap;
  final bool isArabic;
  final ThemeColors colors;
  final String arabicDigits;

  const SurahListTile({
    super.key,
    required this.surahNumber,
    required this.surahMeta,
    required this.isSelected,
    required this.onTap,
    required this.isArabic,
    required this.colors,
    required this.arabicDigits,
  });

  @override
  Widget build(BuildContext context) {
    final c = colors;
    final isAr = isArabic;
    final isDark = AppState.instance.isDarkMode;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14.0, vertical: 3.0),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          onTap();
        },
        child: Container(
          height: 64.0,
          padding: const EdgeInsets.symmetric(horizontal: 12.0),
          decoration: BoxDecoration(
            color: isSelected
                ? const Color(0xFF10B981).withValues(alpha: isDark ? 0.16 : 0.10)
                : (isDark
                    ? Colors.white.withValues(alpha: 0.04)
                    : Colors.black.withValues(alpha: 0.03)),
            borderRadius: const BorderRadius.all(Radius.circular(14.0)),
            border: Border.all(
              color: isSelected
                  ? const Color(0xFF10B981).withValues(alpha: isDark ? 0.45 : 0.35)
                  : (isDark
                      ? Colors.white.withValues(alpha: 0.08)
                      : Colors.black.withValues(alpha: 0.06)),
              width: 0.8,
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 38.0,
                height: 38.0,
                decoration: BoxDecoration(
                  color: isSelected
                      ? const Color(0xFF10B981)
                      : (isDark
                          ? Colors.white.withValues(alpha: 0.06)
                          : Colors.white),
                  borderRadius: const BorderRadius.all(Radius.circular(11.0)),
                  border: isSelected
                      ? null
                      : Border.all(
                          color: isDark
                              ? Colors.white.withValues(alpha: 0.10)
                              : Colors.black.withValues(alpha: 0.08),
                          width: 0.8,
                        ),
                ),
                alignment: Alignment.center,
                child: isSelected
                    ? const Icon(
                        Icons.check_rounded,
                        color: Colors.white,
                        size: 20.0,
                      )
                    : Text(
                        isAr ? arabicDigits : '$surahNumber',
                        style: TextStyle(
                          color: isDark ? Colors.white : const Color(0xFF1E293B),
                          fontSize: isAr ? 15.5 : 13.5,
                          fontWeight: FontWeight.w700,
                          height: 1.0,
                        ),
                      ),
              ),
              const SizedBox(width: 12.0),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      surahMeta.surahName,
                      textDirection: TextDirection.rtl,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: isSelected ? const Color(0xFF10B981) : c.text,
                        fontSize: 16.0,
                        fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
                        height: 1.25,
                      ),
                    ),
                    const SizedBox(height: 2.0),
                    Text(
                      surahMeta.surahNameEn,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: c.textSecondary,
                        fontSize: 12.0,
                        fontWeight: FontWeight.w500,
                        height: 1.15,
                      ),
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

// ══════════════════════════════════════════════════════════════════════════════
// 2. SURAH PICKER MODAL BOTTOM SHEET
// ══════════════════════════════════════════════════════════════════════════════

/// Ultra-responsive Surah Navigator Sheet with instant search and voice trigger.
class SurahPickerSheet extends StatefulWidget {
  final int current;
  final void Function(int surah, {int? ayah}) onPick;
  final void Function(int page)? onPickPage;
  final HighlightingController controller;
  final bool isRecording;
  final bool isVoiceSearching;
  final VoidCallback onToggleRecord;
  final VoidCallback onVoiceSearchToggle;
  final int initialTab; // 0 = Surah, 1 = Juz, 2 = Halaman, 3 = Penanda

  const SurahPickerSheet({
    super.key,
    required this.current,
    required this.onPick,
    this.onPickPage,
    required this.controller,
    required this.isRecording,
    required this.isVoiceSearching,
    required this.onToggleRecord,
    required this.onVoiceSearchToggle,
    this.initialTab = 0,
  });

  @override
  State<SurahPickerSheet> createState() => _SurahPickerSheetState();
}

class _SurahPickerSheetState extends State<SurahPickerSheet> {
  static const double _itemExtent = 70.0;

  static final List<int> _allIndices =
      List<int>.generate(114, (i) => i, growable: false);

  static final List<String> _arabicDigits = List<String>.generate(
      114, (i) => QuranTypography.toArabicDigits(i + 1),
      growable: false);

  static List<String>? _cachedNormalizedAr;
  static List<String>? _cachedLowerEn;

  String _query = '';
  late int _activeTab;
  late double _sliderPage;
  final TextEditingController _searchCtrl = TextEditingController();
  final TextEditingController _pageJumpCtrl = TextEditingController();
  late final ScrollController _scrollCtrl;
  late final List<QuranVerse> _surahs;

  bool _isVoiceCmdListening = false;
  String _voiceCmdPartial = '';
  String? _voiceCmdError;
  VoiceJumpTarget? _voiceCmdTarget;

  @override
  void initState() {
    super.initState();
    _activeTab = widget.initialTab.clamp(0, 3);
    final int curPage = QuranMetadata.clampPage(
      AppState.instance.currentMushafPage.value,
    );
    _sliderPage = curPage.toDouble();
    _pageJumpCtrl.text = '$curPage';
    _surahs = widget.controller.repository.surahMetadata;
    final int targetIdx = (widget.current - 1).clamp(0, 113);
    final double initialOffset =
        (targetIdx > 0 ? (targetIdx - 1) * _itemExtent : 0.0);
    _scrollCtrl = ScrollController(initialScrollOffset: initialOffset);

    final svc = VoiceSurahCommandService.instance;
    svc.isListeningNotifier.addListener(_onVoiceCmdChanged);
    svc.partialTextNotifier.addListener(_onVoiceCmdChanged);
    svc.errorCodeNotifier.addListener(_onVoiceCmdChanged);
    svc.matchedTargetNotifier.addListener(_onVoiceCmdChanged);
  }

  @override
  void dispose() {
    final svc = VoiceSurahCommandService.instance;
    svc.isListeningNotifier.removeListener(_onVoiceCmdChanged);
    svc.partialTextNotifier.removeListener(_onVoiceCmdChanged);
    svc.errorCodeNotifier.removeListener(_onVoiceCmdChanged);
    svc.matchedTargetNotifier.removeListener(_onVoiceCmdChanged);
    if (_isVoiceCmdListening) {
      unawaited(svc.stopListening());
    }
    _searchCtrl.dispose();
    _pageJumpCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _onVoiceCmdChanged() {
    if (!mounted) return;
    final svc = VoiceSurahCommandService.instance;
    final err = svc.errorCodeNotifier.value;
    if (err == 'use_ondevice_asr') {
      _openOnDeviceSurahVoiceDialog();
      return;
    }
    setState(() {
      _isVoiceCmdListening = svc.isListeningNotifier.value;
      _voiceCmdPartial = svc.partialTextNotifier.value;
      _voiceCmdError = err;
      if (svc.matchedTargetNotifier.value != null) {
        _voiceCmdTarget = svc.matchedTargetNotifier.value;
      }
    });
  }

  void _openOnDeviceSurahVoiceDialog() {
    AppState.instance.voiceSearchInitialTab = 1;
    if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    }
    widget.onVoiceSearchToggle();
  }

  void _toggleInlineSurahVoiceCommand() {
    HapticFeedback.selectionClick();
    final svc = VoiceSurahCommandService.instance;
    if (!svc.hasDirectSpeechApi) {
      _openOnDeviceSurahVoiceDialog();
      return;
    }
    if (_isVoiceCmdListening) {
      unawaited(svc.finishListening());
      return;
    }
    setState(() {
      _voiceCmdError = null;
      _voiceCmdPartial = '';
      _voiceCmdTarget = null;
    });
    final locale = AppState.instance.isIndonesian
        ? 'id-ID'
        : (AppState.instance.isArabic ? 'ar-SA' : 'en-US');
    unawaited(
      svc.startListening(
        locale: locale,
        onFinalTarget: (target) {
          if (!mounted) return;
          _jumpToVoiceTarget(target);
        },
      ),
    );
  }

  void _jumpToVoiceTarget(VoiceJumpTarget target) {
    HapticFeedback.mediumImpact();
    unawaited(VoiceSurahCommandService.instance.stopListening());
    final app = AppState.instance;
    if (app.isHomeMode) app.setHomeMode(false);
    if (app.isIqroMode) app.setIqroMode(false);
    if (app.isPrayerMode) app.setPrayerMode(false);
    if (!app.isMushafMode) app.setMushafMode(true);
    if (target.kind == VoiceJumpKind.page && target.page != null) {
      _jumpToPage(target.page!);
      return;
    }
    if (target.page != null) {
      app.saveMushafPage(target.page!);
    }
    widget.onPick(target.surah, ayah: target.ayah);
  }

  void _ensureSearchCache() {
    if (_cachedNormalizedAr == null ||
        _cachedNormalizedAr!.length != _surahs.length) {
      final norm = List<String>.filled(_surahs.length, '');
      final lower = List<String>.filled(_surahs.length, '');
      for (int i = 0; i < _surahs.length; i++) {
        norm[i] = _normalizeArabicFast(_surahs[i].surahName);
        lower[i] = _surahs[i].surahNameEn.toLowerCase();
      }
      _cachedNormalizedAr = norm;
      _cachedLowerEn = lower;
    }
  }

  static String _normalizeArabicFast(String text) {
    final sb = StringBuffer();
    for (int i = 0; i < text.length; i++) {
      final code = text.codeUnitAt(i);
      if ((code >= 0x064B && code <= 0x065F) || code == 0x0670) {
        continue;
      }
      switch (code) {
        case 0x0622:
        case 0x0623:
        case 0x0625:
        case 0x0671:
          sb.write('ا');
          break;
        case 0x0629:
          sb.write('ه');
          break;
        case 0x0649:
          sb.write('ي');
          break;
        default:
          sb.writeCharCode(code);
      }
    }
    return sb.toString();
  }

  @override
  Widget build(BuildContext context) {
    final app = AppState.instance;
    final trimmedQuery = _query.trim();
    final List<int> items;
    if (trimmedQuery.isEmpty) {
      items = _allIndices;
    } else {
      _ensureSearchCache();
      final normQuery = _normalizeArabicFast(trimmedQuery);
      final lowerQuery = trimmedQuery.toLowerCase();
      final filtered = <int>[];
      for (int i = 0; i < _surahs.length; i++) {
        final sNum = i + 1;
        if (_cachedNormalizedAr![i].contains(normQuery) ||
            _cachedLowerEn![i].contains(lowerQuery) ||
            '$sNum'.contains(trimmedQuery) ||
            _arabicDigits[i].contains(trimmedQuery)) {
          filtered.add(i);
        }
      }
      items = filtered;
    }

    return AppBottomSheet(
      maxHeightFactor: 0.78,
      isFixed: true,
      headerBuilder: (context, c, isAr, isDark) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 2, 16, 6),
            child: QuranReadingViewSelector(
              c: c,
              popOnPrayerSelect: true,
              popOnMushafOrListSelect: app.isPrayerMode,
              onChanged: () {
                if (mounted) setState(() {});
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: AppSegmentedPillSelector(
              height: 34,
              icons: const [
                Icons.menu_book_rounded,
                Icons.grid_view_rounded,
                Icons.auto_stories_outlined,
                Icons.bookmarks_rounded,
              ],
              labels: isAr
                  ? const ['السور', 'الأجزاء', 'الصفحة', 'العلامات']
                  : (app.isIndonesian
                      ? const ['Surah', 'Juz', 'Hal.', 'Penanda']
                      : const ['Surah', 'Juz', 'Page', 'Pins']),
              selected: _activeTab,
              c: c,
              onSelected: (i) => setState(() => _activeTab = i),
            ),
          ),
          if (_activeTab == 0 && !MaglisController.instance.inSession) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () {
                    Navigator.of(context).pop();
                    IqroPickerSheet.show(context);
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: const Color(0xFF10B981)
                          .withValues(alpha: isDark ? 0.14 : 0.08),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: const Color(0xFF10B981)
                            .withValues(alpha: isDark ? 0.35 : 0.22),
                        width: 1,
                      ),
                    ),
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(6),
                          decoration: BoxDecoration(
                            color: const Color(0xFF10B981)
                                .withValues(alpha: isDark ? 0.26 : 0.16),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: const Icon(
                            Icons.auto_stories_rounded,
                            size: 16,
                            color: Color(0xFF10B981),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Row(
                                children: [
                                  Text(
                                    app.isIndonesian
                                        ? "Buku Iqro' (Jilid 1–6)"
                                        : "Iqro' Books (1–6)",
                                    style: TextStyle(
                                      fontFamily: 'cairo',
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                      color: isDark
                                          ? const Color(0xFF34D399)
                                          : const Color(0xFF047857),
                                    ),
                                  ),
                                  if (app.isIqroMode) ...[
                                    const SizedBox(width: 6),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 6, vertical: 1),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFF10B981),
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: const Text(
                                        'AKTIF',
                                        style: TextStyle(
                                          color: Colors.white,
                                          fontSize: 9,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                              Text(
                                app.isIndonesian
                                    ? 'Belajar huruf Hijaiyah interaktif dengan pengenalan suara AI'
                                    : 'Interactive Hijaiyah learning with AI voice recognition',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11,
                                  color: c.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 6),
                        const Icon(
                          Icons.arrow_forward_ios_rounded,
                          size: 12,
                          color: Color(0xFF10B981),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
          if (_activeTab == 0) ...[
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  Expanded(
                    child: Container(
                      height: 46,
                      decoration: BoxDecoration(
                        color: isDark
                            ? Colors.white.withValues(alpha: 0.05)
                            : Colors.black.withValues(alpha: 0.04),
                        borderRadius: BorderRadius.circular(13),
                        border: Border.all(
                          color: isDark
                              ? Colors.white.withValues(alpha: 0.08)
                              : Colors.black.withValues(alpha: 0.06),
                          width: 0.8,
                        ),
                      ),
                      child: TextField(
                        controller: _searchCtrl,
                        onChanged: (v) => setState(() => _query = v),
                        onSubmitted: (v) {
                          final parsed = VoiceSurahCommandParser.parse(v);
                          if (parsed != null &&
                              (parsed.ayahExplicit ||
                                  parsed.kind != VoiceJumpKind.ayah)) {
                            _jumpToVoiceTarget(parsed);
                          }
                        },
                        style: TextStyle(
                          color: c.text,
                          fontSize: 14.5,
                          fontWeight: FontWeight.w500,
                        ),
                        decoration: InputDecoration(
                          hintText: app.isIndonesian
                              ? 'Surah/ayat (mis. Baqarah 255)...'
                              : 'Surah/ayah (e.g. Baqarah 255)...',
                          hintStyle: TextStyle(
                            color: c.textSecondary,
                            fontSize: 12.5,
                          ),
                          prefixIcon: const Icon(
                            Icons.search_rounded,
                            color: Color(0xFF10B981),
                            size: 20,
                          ),
                          suffixIcon: _query.isNotEmpty
                              ? IconButton(
                                  icon: const Icon(Icons.close_rounded, size: 18),
                                  color: c.textSecondary,
                                  onPressed: () {
                                    _searchCtrl.clear();
                                    setState(() => _query = '');
                                  },
                                )
                              : Tooltip(
                                  message: app.isIndonesian
                                      ? 'Sebut Nama Surah & Ayat'
                                      : 'Speak Surah & Ayah',
                                  child: IconButton(
                                    icon: Icon(
                                      _isVoiceCmdListening
                                          ? Icons.mic_rounded
                                          : Icons.mic_none_rounded,
                                      size: 20,
                                      color: _isVoiceCmdListening
                                          ? const Color(0xFFF59E0B)
                                          : const Color(0xFF10B981),
                                    ),
                                    onPressed: _toggleInlineSurahVoiceCommand,
                                  ),
                                ),
                          border: InputBorder.none,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 12,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Tooltip(
                    message: app.isIndonesian
                        ? 'Cari Kata Terjemahan'
                        : 'Search Translation Keyword',
                    child: InkWell(
                      borderRadius: BorderRadius.circular(13),
                      onTap: () {
                        if (Navigator.of(context).canPop()) {
                          Navigator.pop(context);
                        }
                        unawaited(
                          TranslationSearchSheet.show(
                            context,
                            onSelectVerse: (s, a) => widget.onPick(s, ayah: a),
                          ),
                        );
                      },
                      child: Container(
                        height: 46,
                        width: 44,
                        decoration: BoxDecoration(
                          color: c.primary.withValues(alpha: isDark ? 0.16 : 0.10),
                          borderRadius: BorderRadius.circular(13),
                          border: Border.all(
                            color: c.primary.withValues(alpha: 0.35),
                          ),
                        ),
                        child: Icon(
                          Icons.translate_rounded,
                          color: c.primary,
                          size: 20,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  AppScaleButton(
                    onTap: () {
                      if (Navigator.of(context).canPop()) {
                        Navigator.pop(context);
                      }
                      widget.onVoiceSearchToggle();
                    },
                    child: Container(
                      height: 46,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      decoration: BoxDecoration(
                        color: const Color(0xFF10B981),
                        borderRadius: BorderRadius.circular(13),
                        boxShadow: [
                          BoxShadow(
                            color: const Color(0xFF10B981)
                                .withValues(alpha: isDark ? 0.35 : 0.22),
                            blurRadius: 8,
                            offset: const Offset(0, 2),
                          ),
                        ],
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.graphic_eq_rounded,
                            color: Colors.white,
                            size: 19,
                          ),
                          const SizedBox(width: 5),
                          Text(
                            app.isIndonesian ? 'Suara' : 'Voice',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            // Live Spoken Surah & Ayah Listening Banner OR Smart Typed Quick-Jump Banner
            Builder(
              builder: (_) {
                final typedTarget = trimmedQuery.isNotEmpty
                    ? VoiceSurahCommandParser.parse(trimmedQuery)
                    : null;
                final showTypedJump = typedTarget != null &&
                    (typedTarget.ayahExplicit ||
                        typedTarget.kind != VoiceJumpKind.ayah);

                if (_isVoiceCmdListening ||
                    _voiceCmdPartial.isNotEmpty ||
                    _voiceCmdError != null) {
                  return Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: isDark
                            ? const Color(0xFFF59E0B).withValues(alpha: 0.16)
                            : const Color(0xFFFEF3C7),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: const Color(0xFFFBBF24).withValues(alpha: 0.7),
                          width: 1.1,
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            _isVoiceCmdListening
                                ? Icons.record_voice_over_rounded
                                : Icons.info_outline_rounded,
                            size: 16,
                            color: isDark
                                ? const Color(0xFFFDE047)
                                : const Color(0xFFB45309),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _isVoiceCmdListening
                                  ? (_voiceCmdPartial.isNotEmpty
                                      ? '“$_voiceCmdPartial”'
                                      : (app.isIndonesian
                                          ? 'Sebut surah & ayat (mis. "Al-Baqarah ayat 255")...'
                                          : 'Say surah & ayah (e.g. "Al-Baqarah 255")...'))
                                  : (_voiceCmdTarget != null
                                      ? _voiceCmdTarget!.displayLabel(
                                          isIndonesian: app.isIndonesian,
                                        )
                                      : (app.isIndonesian
                                          ? 'Belum dikenali — tap ikon mic untuk ulangi'
                                          : 'Not recognized — tap mic to retry')),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: isDark
                                    ? const Color(0xFFFDE68A)
                                    : const Color(0xFF92400E),
                              ),
                            ),
                          ),
                          if (_voiceCmdTarget != null)
                            TextButton(
                              style: TextButton.styleFrom(
                                visualDensity: VisualDensity.compact,
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 8),
                              ),
                              onPressed: () =>
                                  _jumpToVoiceTarget(_voiceCmdTarget!),
                              child: Text(
                                app.isIndonesian ? 'Buka' : 'Open',
                                style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  color: isDark
                                      ? const Color(0xFFFDE047)
                                      : const Color(0xFFB45309),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  );
                }

                if (showTypedJump) {
                  return Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                    child: Material(
                      color: Colors.transparent,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: () => _jumpToVoiceTarget(typedTarget),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 9,
                          ),
                          decoration: BoxDecoration(
                            color: isDark
                                ? const Color(0xFFF59E0B).withValues(alpha: 0.18)
                                : const Color(0xFFFEF3C7),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: const Color(0xFFFBBF24),
                              width: 1.2,
                            ),
                          ),
                          child: Row(
                            children: [
                              const Icon(
                                Icons.bolt_rounded,
                                size: 17,
                                color: Color(0xFFF59E0B),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  '${app.isIndonesian ? "Langsung ke Mushaf" : "Jump to Mushaf"}: ${typedTarget.displayLabel(isIndonesian: app.isIndonesian)}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w800,
                                    color: isDark
                                        ? const Color(0xFFFDE68A)
                                        : const Color(0xFF92400E),
                                  ),
                                ),
                              ),
                              Icon(
                                Icons.arrow_forward_rounded,
                                size: 16,
                                color: isDark
                                    ? const Color(0xFFFDE047)
                                    : const Color(0xFFB45309),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                }

                return const SizedBox.shrink();
              },
            ),
            const SizedBox(height: 8),
          ],
        ],
      ),
      builder: (context, c, isAr, isDark) {
        if (_activeTab == 1) {
          return _buildJuzTab(context, c, isAr, isDark);
        }
        if (_activeTab == 2) {
          return _buildPageJumpTab(context, c, isAr, isDark);
        }
        if (_activeTab == 3) {
          return _buildBookmarksTab(context, c, isAr, isDark);
        }
        if (items.isEmpty) {
          return Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.search_off_rounded,
                  size: 40,
                  color: c.textSecondary.withValues(alpha: 0.5),
                ),
                const SizedBox(height: 8),
                Text(
                  app.isIndonesian ? 'Surat tidak ditemukan' : 'No Surahs found',
                  style: TextStyle(
                    color: c.textSecondary,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          );
        }
        return ListView.builder(
          controller: _scrollCtrl,
          physics: const BouncingScrollPhysics(),
          padding: const EdgeInsets.only(bottom: 24, top: 4),
          itemCount: items.length,
          itemExtent: _itemExtent,
          addRepaintBoundaries: true,
          itemBuilder: (context, i) {
            final int idx = items[i];
            final int sNum = idx + 1;
            final bool isSel = widget.current == sNum;
            final QuranVerse surahMeta = _surahs[idx];

            return SurahListTile(
              surahNumber: sNum,
              surahMeta: surahMeta,
              isSelected: isSel,
              isArabic: isAr,
              colors: c,
              arabicDigits: _arabicDigits[idx],
              onTap: () => widget.onPick(sNum),
            );
          },
        );
      },
    );
  }

  void _jumpToPage(int page) {
    final int clamped = QuranMetadata.clampPage(page);
    if (widget.onPickPage != null) {
      if (Navigator.of(context).canPop()) {
        Navigator.of(context).pop();
      }
      widget.onPickPage!(clamped);
      return;
    }
    final first = MushafProvider.instance.getFirstAyahOnPage(clamped);
    AppState.instance.saveMushafPage(clamped);
    if (first != null) {
      widget.onPick(first.$1, ayah: first.$2);
    } else {
      final jInfo = QuranJuzCatalog.getJuz(QuranJuzCatalog.juzForPage(clamped));
      widget.onPick(jInfo.startSurah, ayah: jInfo.startAyah);
    }
  }

  Widget _buildJuzTab(
    BuildContext context,
    ThemeColors c,
    bool isAr,
    bool isDark,
  ) {
    final study = QuranStudyService.instance;
    final juzList = QuranJuzCatalog.getAllJuz();
    final int curJuz = MushafProvider.instance.getJuzForPage(
      AppState.instance.currentMushafPage.value,
    );

    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
      itemCount: juzList.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (context, i) {
        final j = juzList[i];
        final bool isSel = j.juz == curJuz;
        final double prog = study.progressForJuz(j.juz);
        final int donePages = study.readCountForJuz(j.juz);
        final String startSurahName = isAr
            ? QuranMetadata.getSurahNameArabic(j.startSurah)
            : QuranMetadata.getSurahNameEnglish(j.startSurah);

        return Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () {
              AppState.instance.saveMushafPage(j.startPage);
              widget.onPick(j.startSurah, ayah: j.startAyah);
            },
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
              decoration: BoxDecoration(
                color: isSel
                    ? c.primary.withValues(alpha: isDark ? 0.16 : 0.10)
                    : (isDark
                        ? Colors.white.withValues(alpha: 0.04)
                        : Colors.black.withValues(alpha: 0.03)),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: isSel ? c.primary.withValues(alpha: 0.5) : c.border,
                ),
              ),
              child: Row(
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: isSel ? c.primary : c.primary.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      '${j.juz}',
                      style: TextStyle(
                        color: isSel ? Colors.white : c.primary,
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                'Juz ${j.juz} • ${j.nameLatin}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: c.text,
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            Text(
                              j.nameArabic,
                              textDirection: TextDirection.rtl,
                              style: TextStyle(
                                fontFamily: QuranTypography.quranWordsFont,
                                fontSize: 14,
                                color: c.primary,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '$startSurahName : ${j.startAyah}  •  Hal. ${j.startPage}–${j.endPage}  •  $donePages/${j.pageCount} selesai',
                          style: TextStyle(
                            color: c.textSecondary,
                            fontSize: 11.2,
                          ),
                        ),
                        if (donePages > 0) ...[
                          const SizedBox(height: 5),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(3),
                            child: LinearProgressIndicator(
                              value: prog,
                              minHeight: 3.5,
                              backgroundColor: c.border,
                              valueColor:
                                  AlwaysStoppedAnimation<Color>(c.primary),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildPageJumpTab(
    BuildContext context,
    ThemeColors c,
    bool isAr,
    bool isDark,
  ) {
    final app = AppState.instance;
    final study = QuranStudyService.instance;
    final int targetPage = _sliderPage.round().clamp(1, 604);
    final int juz = QuranJuzCatalog.juzForPage(targetPage);

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      children: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: isDark
                ? Colors.white.withValues(alpha: 0.04)
                : Colors.black.withValues(alpha: 0.03),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: c.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _pageJumpCtrl,
                      keyboardType: TextInputType.number,
                      style: TextStyle(
                        color: c.text,
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                      decoration: InputDecoration(
                        labelText: app.isIndonesian
                            ? 'Nomor Halaman (1 – 604)'
                            : 'Page Number (1 – 604)',
                        isDense: true,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      onChanged: (v) {
                        final parsed = int.tryParse(v.trim());
                        if (parsed != null && parsed >= 1 && parsed <= 604) {
                          setState(() => _sliderPage = parsed.toDouble());
                        }
                      },
                      onSubmitted: (v) {
                        final parsed = int.tryParse(v.trim());
                        if (parsed != null) _jumpToPage(parsed);
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  FilledButton.icon(
                    onPressed: () {
                      final parsed =
                          int.tryParse(_pageJumpCtrl.text.trim()) ?? targetPage;
                      _jumpToPage(parsed);
                    },
                    icon: const Icon(Icons.arrow_forward_rounded, size: 18),
                    label: Text(app.isIndonesian ? 'Buka' : 'Go'),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Slider(
                value: _sliderPage,
                min: 1,
                max: 604,
                divisions: 603,
                activeColor: c.primary,
                onChanged: (v) {
                  setState(() {
                    _sliderPage = v;
                    _pageJumpCtrl.text = '${v.round()}';
                  });
                },
              ),
              Text(
                app.isIndonesian
                    ? 'Halaman $targetPage • Juz $juz${study.isPageRead(targetPage) ? " • Sudah dibaca ✓" : ""}'
                    : 'Page $targetPage • Juz $juz',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: c.textSecondary,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Text(
          app.isIndonesian ? 'Lompat Cepat Awal Juz:' : 'Quick Juz Page Jumps:',
          style: TextStyle(
            color: c.text,
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final j in QuranJuzCatalog.getAllJuz())
              ActionChip(
                avatar: study.progressForJuz(j.juz) >= 1.0
                    ? Icon(Icons.check_circle, size: 15, color: c.primary)
                    : null,
                label: Text('J${j.juz} • H.${j.startPage}'),
                onPressed: () => _jumpToPage(j.startPage),
              ),
          ],
        ),
      ],
    );
  }

  Widget _buildBookmarksTab(
    BuildContext context,
    ThemeColors c,
    bool isAr,
    bool isDark,
  ) {
    final app = AppState.instance;
    final study = QuranStudyService.instance;
    final bool isId = app.isIndonesian;

    return ListenableBuilder(
      listenable: study.bookmarksRevision,
      builder: (context, _) {
        final List<QuranBookmark> list = study.bookmarks;
        final int curPage = QuranMetadata.clampPage(app.currentMushafPage.value);
        final int curSurah = widget.current;
        final int curAyah =
            widget.controller.activeAyah.value ?? app.lastAyah;

        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
          children: [
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: BookmarkCategory.khatam.color,
                side: BorderSide(
                  color: BookmarkCategory.khatam.color.withValues(alpha: 0.55),
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                padding: const EdgeInsets.symmetric(vertical: 11),
              ),
              onPressed: () {
                unawaited(
                  study.setPrimaryPin(
                    surah: curSurah,
                    ayah: curAyah,
                    page: curPage,
                  ),
                );
              },
              icon: const Icon(Icons.bookmark_add_rounded, size: 18),
              label: Text(
                isId
                    ? 'Tandai Posisi Ini sebagai Batas Baca (${QuranMetadata.getSurahNameEnglish(curSurah)}:$curAyah • Hal. $curPage)'
                    : 'Pin Current Position (${QuranMetadata.getSurahNameEnglish(curSurah)}:$curAyah • P.$curPage)',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(height: 12),
            if (list.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 12),
                child: Text(
                  isId
                      ? 'Belum ada penanda tersimpan.\nKetuk tombol "Tandai Posisi Ini" di atas atau ketuk ikon Pita di bagian atas Mushaf / detail ayat.'
                      : 'No bookmarks yet. Tap the pin button on the Mushaf bar or any ayah to save a reading pin.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: c.textSecondary,
                    fontSize: 13,
                    height: 1.45,
                  ),
                ),
              )
            else
              for (final bm in list) ...[
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: () {
                        AppState.instance.saveMushafPage(bm.page);
                        widget.onPick(bm.surah, ayah: bm.ayah);
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: bm.isPrimaryPin
                              ? bm.category.color
                                  .withValues(alpha: isDark ? 0.16 : 0.10)
                              : (isDark
                                  ? Colors.white.withValues(alpha: 0.04)
                                  : Colors.black.withValues(alpha: 0.03)),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: bm.isPrimaryPin
                                ? bm.category.color.withValues(alpha: 0.55)
                                : c.border,
                          ),
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 36,
                              height: 36,
                              decoration: BoxDecoration(
                                color: bm.category.color.withValues(alpha: 0.16),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Icon(
                                bm.category.icon,
                                color: bm.category.color,
                                size: 20,
                              ),
                            ),
                            const SizedBox(width: 11),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          'QS. ${QuranMetadata.getSurahNameEnglish(bm.surah)} : ${bm.ayah}  (Hal. ${bm.page})',
                                          style: TextStyle(
                                            color: c.text,
                                            fontSize: 13.2,
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                      ),
                                      if (bm.isPrimaryPin)
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 6,
                                            vertical: 2,
                                          ),
                                          decoration: BoxDecoration(
                                            color: bm.category.color,
                                            borderRadius:
                                                BorderRadius.circular(6),
                                          ),
                                          child: Text(
                                            isId ? 'BATAS BACA' : 'PIN',
                                            style: const TextStyle(
                                              color: Colors.white,
                                              fontSize: 9,
                                              fontWeight: FontWeight.w900,
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    bm.note.isNotEmpty
                                        ? bm.note
                                        : bm.category.label(
                                            isIndonesian: isId,
                                            isArabic: isAr,
                                          ),
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: c.textSecondary,
                                      fontSize: 11.5,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              tooltip: isId ? 'Hapus' : 'Remove',
                              icon: Icon(
                                Icons.delete_outline_rounded,
                                size: 19,
                                color: c.textSecondary,
                              ),
                              onPressed: () =>
                                  unawaited(study.removeBookmark(bm.id)),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
          ],
        );
      },
    );
  }
}
