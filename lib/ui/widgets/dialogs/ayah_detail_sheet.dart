import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import '../../../audio/quran_audio_service.dart';
import '../../../core/app_state.dart';
import '../../../core/highlighting_controller.dart';
import '../../../core/quran_translation_service.dart';
import 'translation_language_sheet.dart';

/// Modal bottom sheet presenting authentic international Translation and Tafsir
/// for any selected Quranic Ayah, with audio audition and sharing affordances.
class AyahDetailSheet extends StatefulWidget {
  final int surah;
  final int ayah;
  final String arabicText;
  final String? surahName;

  const AyahDetailSheet({
    super.key,
    required this.surah,
    required this.ayah,
    required this.arabicText,
    this.surahName,
  });

  static Future<void> show(
    BuildContext context, {
    required int surah,
    required int ayah,
    required String arabicText,
    String? surahName,
  }) {
    HapticFeedback.lightImpact();
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => AyahDetailSheet(
        surah: surah,
        ayah: ayah,
        arabicText: arabicText,
        surahName: surahName,
      ),
    );
  }

  @override
  State<AyahDetailSheet> createState() => _AyahDetailSheetState();
}

class _AyahDetailSheetState extends State<AyahDetailSheet>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;

  String? _translationText;
  bool _isLoadingTranslation = true;

  String? _tafsirText;
  bool _isLoadingTafsir = true;

  bool _isAudioPlaying = false;
  StreamSubscription? _playerSub;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
    _loadTranslation();
    _loadTafsir();
    _initAudioListener();
  }

  @override
  void dispose() {
    _tabController.dispose();
    _playerSub?.cancel();
    super.dispose();
  }

  void _initAudioListener() {
    final audio = QuranAudioService.instance;
    _isAudioPlaying = audio.isPlaying &&
        audio.activeSurah == widget.surah &&
        audio.activeAyah == widget.ayah;

    _playerSub = audio.audioPlayer.playerStateStream.listen((_) {
      if (mounted) {
        setState(() {
          _isAudioPlaying = audio.isPlaying &&
              audio.activeSurah == widget.surah &&
              audio.activeAyah == widget.ayah;
        });
      }
    });
  }

  Future<void> _loadTranslation() async {
    setState(() {
      _isLoadingTranslation = true;
    });
    try {
      final res = await QuranTranslationService.instance.getTranslation(
        widget.surah,
        widget.ayah,
      );
      if (mounted) {
        setState(() {
          _translationText = res;
          _isLoadingTranslation = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _isLoadingTranslation = false;
        });
      }
    }
  }

  Future<void> _loadTafsir() async {
    setState(() {
      _isLoadingTafsir = true;
    });
    try {
      final res = await QuranTranslationService.instance.getTafsir(
        widget.surah,
        widget.ayah,
      );
      if (mounted) {
        setState(() {
          _tafsirText = res;
          _isLoadingTafsir = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _isLoadingTafsir = false;
        });
      }
    }
  }

  void _toggleAudio() async {
    HapticFeedback.selectionClick();
    if (_isAudioPlaying) {
      await QuranAudioService.instance.stop();
    } else {
      await QuranAudioService.instance.play(
        surah: widget.surah,
        ayah: widget.ayah,
        continuous: false,
      );
    }
  }

  void _copyAyah() {
    HapticFeedback.selectionClick();
    final app = AppState.instance;
    final edition = QuranTranslationService.instance.currentEdition;
    final surahLabel = widget.surahName ??
        (app.isArabic
            ? QuranMetadata.getSurahNameArabic(widget.surah)
            : 'Surah ${widget.surah}');

    final buffer = StringBuffer();
    buffer.writeln(widget.arabicText);
    if (_translationText != null && _translationText!.isNotEmpty) {
      buffer.writeln();
      buffer.writeln('"$_translationText"');
      buffer.writeln('(${edition.authorName})');
    }
    buffer.writeln();
    buffer.writeln('— QS. $surahLabel Ayat ${widget.ayah}');

    Clipboard.setData(ClipboardData(text: buffer.toString()));

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          app.isArabic
              ? 'تم نسخ الآية والترجمة إلى الحافظة'
              : (app.isIndonesian
                  ? 'Ayat dan terjemahan berhasil disalin'
                  : 'Ayah & translation copied to clipboard'),
          style: const TextStyle(fontFamily: 'cairo', fontSize: 13),
        ),
        duration: const Duration(seconds: 2),
        backgroundColor: const Color(0xFF10B981),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  void _shareAyah() {
    HapticFeedback.selectionClick();
    final app = AppState.instance;
    final edition = QuranTranslationService.instance.currentEdition;
    final surahLabel = widget.surahName ??
        (app.isArabic
            ? QuranMetadata.getSurahNameArabic(widget.surah)
            : 'Surah ${widget.surah}');

    final buffer = StringBuffer();
    buffer.writeln(widget.arabicText);
    buffer.writeln();
    if (_translationText != null && _translationText!.isNotEmpty) {
      buffer.writeln('"$_translationText"');
      buffer.writeln('(${edition.authorName})');
      buffer.writeln();
    }
    buffer.writeln('— QS. $surahLabel Ayat ${widget.ayah}');
    buffer.writeln('#ngabar #quran #tafsir #tilawah');

    SharePlus.instance.share(
      ShareParams(
        text: buffer.toString(),
        subject: 'QS. $surahLabel : ${widget.ayah}',
      ),
    );
  }

  void _openLanguagePicker() {
    TranslationLanguageSheet.show(
      context,
      onLanguageChanged: () {
        _loadTranslation();
        _loadTafsir();
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final app = AppState.instance;
    final c = app.currentThemeColors;
    final isDark = app.isDarkMode;
    final edition = QuranTranslationService.instance.currentEdition;
    final safeBottom = MediaQuery.of(context).padding.bottom;

    final String arabicSurah =
        QuranMetadata.getSurahNameArabic(widget.surah);
    final String displaySurah = widget.surahName ??
        (app.isArabic ? 'سورة $arabicSurah' : 'QS. $arabicSurah');

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.88,
      ),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        border: Border.all(
          color: c.border.withValues(alpha: 0.6),
          width: 1,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.45 : 0.12),
            blurRadius: 24,
            offset: const Offset(0, -6),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Drag handle
          Container(
            margin: const EdgeInsets.only(top: 10, bottom: 6),
            width: 38,
            height: 4.5,
            decoration: BoxDecoration(
              color: c.border.withValues(alpha: 0.8),
              borderRadius: BorderRadius.circular(4),
            ),
          ),

          // Header Bar
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Row(
              children: [
                // Ayah Badge
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFF10B981)
                        .withValues(alpha: isDark ? 0.22 : 0.12),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: const Color(0xFF10B981).withValues(alpha: 0.4),
                      width: 0.8,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.menu_book_rounded,
                        color: Color(0xFF10B981),
                        size: 15,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        '$displaySurah : ${widget.ayah}',
                        style: const TextStyle(
                          fontFamily: 'cairo',
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF10B981),
                        ),
                      ),
                    ],
                  ),
                ),
                const Spacer(),
                // International Language Button
                InkWell(
                  onTap: _openLanguagePicker,
                  borderRadius: BorderRadius.circular(10),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: c.border.withValues(alpha: 0.3),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: c.border.withValues(alpha: 0.5),
                        width: 0.8,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          edition.flag,
                          style: const TextStyle(fontSize: 16),
                        ),
                        const SizedBox(width: 5),
                        Text(
                          edition.languageCode.toUpperCase(),
                          style: TextStyle(
                            fontFamily: 'cairo',
                            fontSize: 11.5,
                            fontWeight: FontWeight.bold,
                            color: c.text,
                          ),
                        ),
                        const SizedBox(width: 2),
                        Icon(
                          Icons.arrow_drop_down_rounded,
                          size: 18,
                          color: c.textSecondary,
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                IconButton(
                  icon: Icon(Icons.close_rounded, color: c.textSecondary),
                  onPressed: () => Navigator.of(context).pop(),
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                ),
              ],
            ),
          ),

          // Action buttons strip
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: Row(
              children: [
                // 1. Play Audio
                _ActionPill(
                  icon: _isAudioPlaying
                      ? Icons.stop_circle_rounded
                      : Icons.play_circle_filled_rounded,
                  label: _isAudioPlaying
                      ? (app.isArabic ? 'إيقاف' : 'Stop')
                      : (app.isArabic ? 'استماع' : 'Putar Audio'),
                  isActive: _isAudioPlaying,
                  activeColor: const Color(0xFF10B981),
                  c: c,
                  isDark: isDark,
                  onTap: _toggleAudio,
                ),
                const SizedBox(width: 8),
                // 2. Copy
                _ActionPill(
                  icon: Icons.copy_rounded,
                  label: app.isArabic
                      ? 'نسخ'
                      : (app.isIndonesian ? 'Salin' : 'Copy'),
                  c: c,
                  isDark: isDark,
                  onTap: _copyAyah,
                ),
                const SizedBox(width: 8),
                // 3. Share
                _ActionPill(
                  icon: Icons.share_rounded,
                  label: app.isArabic
                      ? 'مشاركة'
                      : (app.isIndonesian ? 'Bagikan' : 'Share'),
                  c: c,
                  isDark: isDark,
                  onTap: _shareAyah,
                ),
              ],
            ),
          ),

          const Divider(height: 1, thickness: 0.7),

          // Main Scrollable Area
          Expanded(
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(16, 12, 16, safeBottom + 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // 1. Arabic Mushaf Text Card
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 18,
                    ),
                    decoration: BoxDecoration(
                      color: isDark
                          ? const Color(0xFF0F172A)
                          : const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: c.border.withValues(alpha: 0.6),
                      ),
                    ),
                    child: Column(
                      children: [
                        Text(
                          '${widget.arabicText} ۝',
                          textDirection: TextDirection.rtl,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontFamily: 'HafsSmart',
                            fontSize: 26,
                            height: 2.1,
                            fontWeight: FontWeight.w600,
                            color: c.text,
                          ),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 14),

                  // 2. Tabs Selector
                  Container(
                    height: 40,
                    decoration: BoxDecoration(
                      color: isDark
                          ? const Color(0xFF1E293B)
                          : const Color(0xFFF1F5F9),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: TabBar(
                      controller: _tabController,
                      indicatorSize: TabBarIndicatorSize.tab,
                      indicator: BoxDecoration(
                        color: const Color(0xFF10B981),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      labelColor: Colors.white,
                      unselectedLabelColor: c.textSecondary,
                      labelStyle: const TextStyle(
                        fontFamily: 'cairo',
                        fontSize: 12.5,
                        fontWeight: FontWeight.bold,
                      ),
                      unselectedLabelStyle: const TextStyle(
                        fontFamily: 'cairo',
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                      dividerColor: Colors.transparent,
                      tabs: [
                        Tab(
                          text: app.isArabic
                              ? 'الترجمة'
                              : (app.isIndonesian
                                  ? 'Terjemahan'
                                  : 'Translation'),
                        ),
                        Tab(
                          text: app.isArabic
                              ? 'التفسير'
                              : (app.isIndonesian ? 'Tafsir' : 'Tafsir'),
                        ),
                        Tab(
                          text: app.isArabic
                              ? 'المفردات'
                              : (app.isIndonesian ? 'Per Kata' : 'Word-by-Word'),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 14),

                  // Tab Views inside AnimatedBuilder
                  AnimatedBuilder(
                    animation: _tabController,
                    builder: (context, _) {
                      final idx = _tabController.index;
                      if (idx == 0) {
                        return _buildTranslationTab(c, isDark, edition);
                      } else if (idx == 1) {
                        return _buildTafsirTab(c, isDark, edition);
                      } else {
                        return _buildWordByWordTab(c, isDark);
                      }
                    },
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTranslationTab(
    ThemeColors c,
    bool isDark,
    TranslationEdition edition,
  ) {
    if (_isLoadingTranslation) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 36),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(
                width: 26,
                height: 26,
                child: CircularProgressIndicator(
                  strokeWidth: 2.5,
                  color: Color(0xFF10B981),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'Memuat terjemahan (${edition.languageName})...',
                style: TextStyle(
                  fontFamily: 'cairo',
                  fontSize: 12,
                  color: c.textSecondary,
                ),
              ),
            ],
          ),
        ),
      );
    }

    final text = _translationText;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: c.border.withValues(alpha: 0.5),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                edition.flag,
                style: const TextStyle(fontSize: 16),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  edition.authorName,
                  style: const TextStyle(
                    fontFamily: 'cairo',
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF10B981),
                  ),
                ),
              ),
              InkWell(
                onTap: _openLanguagePicker,
                child: const Text(
                  'Ganti Bahasa',
                  style: TextStyle(
                    fontFamily: 'cairo',
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF0EA5E9),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            text != null && text.isNotEmpty
                ? text
                : 'Terjemahan untuk ayat ini belum tersedia offline.',
            style: TextStyle(
              fontFamily: 'cairo',
              fontSize: 15,
              height: 1.7,
              fontWeight: FontWeight.w500,
              color: c.text,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTafsirTab(
    ThemeColors c,
    bool isDark,
    TranslationEdition edition,
  ) {
    if (_isLoadingTafsir) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 36),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(
                width: 26,
                height: 26,
                child: CircularProgressIndicator(
                  strokeWidth: 2.5,
                  color: Color(0xFF10B981),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'Memuat tafsir terpercaya...',
                style: TextStyle(
                  fontFamily: 'cairo',
                  fontSize: 12,
                  color: c.textSecondary,
                ),
              ),
            ],
          ),
        ),
      );
    }

    final text = _tafsirText;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: c.border.withValues(alpha: 0.5),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.auto_stories_rounded,
                size: 16,
                color: Color(0xFF10B981),
              ),
              const SizedBox(width: 8),
              Text(
                edition.languageCode == 'id'
                    ? 'Tafsir Kemenag RI (Tahlili & Ringkas)'
                    : 'Tafsir Al-Qur\'an (${edition.languageName})',
                style: const TextStyle(
                  fontFamily: 'cairo',
                  fontSize: 12.5,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF10B981),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            text != null && text.isNotEmpty
                ? text
                : 'Ulasan tafsir untuk ayat ini belum tersedia.',
            style: TextStyle(
              fontFamily: 'cairo',
              fontSize: 14.5,
              height: 1.8,
              fontWeight: FontWeight.w400,
              color: c.text,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildWordByWordTab(ThemeColors c, bool isDark) {
    final words = widget.arabicText
        .replaceAll(RegExp(r'[○●◯۝\.\,\-\–=]+'), ' ')
        .split(' ')
        .where((w) => w.isNotEmpty)
        .toList();

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: c.border.withValues(alpha: 0.5),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.view_module_rounded,
                size: 16,
                color: Color(0xFF10B981),
              ),
              const SizedBox(width: 8),
              Text(
                'Mufrodat / Kata per Kata (${words.length} kata)',
                style: const TextStyle(
                  fontFamily: 'cairo',
                  fontSize: 12.5,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF10B981),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Directionality(
            textDirection: TextDirection.rtl,
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (int i = 0; i < words.length; i++)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: isDark
                          ? const Color(0xFF1E293B)
                          : const Color(0xFFF1F5F9),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: c.border.withValues(alpha: 0.6),
                      ),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          words[i],
                          textDirection: TextDirection.rtl,
                          style: TextStyle(
                            fontFamily: 'HafsSmart',
                            fontSize: 20,
                            color: c.text,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${i + 1}',
                          style: TextStyle(
                            fontFamily: 'cairo',
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                            color: c.textSecondary,
                          ),
                        ),
                      ],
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

class _ActionPill extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final ThemeColors c;
  final bool isDark;
  final bool isActive;
  final Color? activeColor;

  const _ActionPill({
    required this.icon,
    required this.label,
    required this.onTap,
    required this.c,
    required this.isDark,
    this.isActive = false,
    this.activeColor,
  });

  @override
  Widget build(BuildContext context) {
    final effectiveColor = isActive
        ? (activeColor ?? const Color(0xFF10B981))
        : c.border.withValues(alpha: 0.5);

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: isActive
              ? (activeColor ?? const Color(0xFF10B981))
                  .withValues(alpha: isDark ? 0.22 : 0.12)
              : c.border.withValues(alpha: 0.15),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: effectiveColor, width: 0.8),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 16,
              color: isActive
                  ? (activeColor ?? const Color(0xFF10B981))
                  : c.text,
            ),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                fontFamily: 'cairo',
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: isActive
                    ? (activeColor ?? const Color(0xFF10B981))
                    : c.text,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
