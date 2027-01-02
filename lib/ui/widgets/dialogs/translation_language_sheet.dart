import 'package:flutter/material.dart';
import '../../../audio/quran_audio_service.dart';
import '../../../core/app_state.dart';
import '../../../core/quran_translation_service.dart';
import 'dialog_base.dart';

/// Modal sheet for selecting international Quran translation editions.
class TranslationLanguageSheet extends StatefulWidget {
  final VoidCallback? onLanguageChanged;

  const TranslationLanguageSheet({
    super.key,
    this.onLanguageChanged,
  });

  static Future<void> show(
    BuildContext context, {
    VoidCallback? onLanguageChanged,
  }) {
    return showAdaptiveModalSheet<void>(
      context: context,
      clipRadius: 24,
      builder: (ctx) => TranslationLanguageSheet(
        onLanguageChanged: onLanguageChanged,
      ),
    );
  }

  @override
  State<TranslationLanguageSheet> createState() =>
      _TranslationLanguageSheetState();
}

class _TranslationLanguageSheetState extends State<TranslationLanguageSheet> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _filter = '';

  @override
  void initState() {
    super.initState();
    _searchCtrl.addListener(() {
      setState(() {
        _filter = _searchCtrl.text.trim().toLowerCase();
      });
    });
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final app = AppState.instance;
    final c = app.currentThemeColors;
    final isDark = app.isDarkMode;
    final currentEd = QuranTranslationService.instance.currentEdition;

    final allEditions = QuranTranslationService.supportedEditions;
    final filtered = _filter.isEmpty
        ? allEditions
        : allEditions.where((e) {
            return e.languageName.toLowerCase().contains(_filter) ||
                e.englishLanguageName.toLowerCase().contains(_filter) ||
                e.authorName.toLowerCase().contains(_filter) ||
                e.languageCode.toLowerCase().contains(_filter);
          }).toList();

    final safeBottom = MediaQuery.of(context).padding.bottom;

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.82,
      ),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: DialogTokens.modalBorderRadius(context, 24),
        border: Border.all(
          color: c.border.withValues(alpha: 0.6),
          width: 1,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.4 : 0.12),
            blurRadius: 20,
            offset: const Offset(0, -4),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Drag handle
          Container(
            margin: const EdgeInsets.only(top: 10, bottom: 8),
            width: 38,
            height: 4.5,
            decoration: BoxDecoration(
              color: c.border.withValues(alpha: 0.8),
              borderRadius: BorderRadius.circular(4),
            ),
          ),

          // Header
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: const Color(0xFF10B981)
                        .withValues(alpha: isDark ? 0.22 : 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(
                    Icons.language_rounded,
                    color: Color(0xFF10B981),
                    size: 22,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        app.isArabic
                            ? 'لغات الترجمة والتفسير'
                            : (app.isIndonesian
                                ? 'Bahasa Terjemahan & Tafsir'
                                : 'Translation & Tafsir Language'),
                        style: TextStyle(
                          fontFamily: 'cairo',
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: c.text,
                        ),
                      ),
                      Text(
                        app.isArabic
                            ? 'ترجمة نصية وصوتية متعددة اللغات (استوديو + TTS)'
                            : (app.isIndonesian
                                ? 'Teks & Suara Multi-Bahasa (🎙️ Studio + 🔊 TTS)'
                                : 'Multi-Language Text & Voice (🎙️ Studio + 🔊 TTS)'),
                        style: TextStyle(
                          fontFamily: 'cairo',
                          fontSize: 11.5,
                          color: c.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: Icon(Icons.close_rounded, color: c.textSecondary),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
          ),

          // Search Bar
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
            child: Container(
              height: 44,
              decoration: BoxDecoration(
                color: isDark
                    ? const Color(0xFF1E293B)
                    : const Color(0xFFF1F5F9),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: c.border.withValues(alpha: 0.5),
                ),
              ),
              child: TextField(
                controller: _searchCtrl,
                style: TextStyle(
                  fontFamily: 'cairo',
                  fontSize: 13,
                  color: c.text,
                ),
                decoration: InputDecoration(
                  hintText: app.isArabic
                      ? 'بحث عن لغة...'
                      : (app.isIndonesian
                          ? 'Cari bahasa (Indonesia, English, dll)...'
                          : 'Search language...'),
                  hintStyle: TextStyle(
                    fontFamily: 'cairo',
                    fontSize: 12,
                    color: c.textSecondary.withValues(alpha: 0.7),
                  ),
                  prefixIcon: Icon(
                    Icons.search_rounded,
                    size: 20,
                    color: c.textSecondary,
                  ),
                  suffixIcon: _filter.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.clear_rounded, size: 18),
                          onPressed: () => _searchCtrl.clear(),
                        )
                      : null,
                  border: InputBorder.none,
                  contentPadding: const EdgeInsets.symmetric(vertical: 10),
                ),
              ),
            ),
          ),

          const Divider(height: 1, thickness: 0.7),

          // Language list
          Flexible(
            child: ListView.separated(
              padding: EdgeInsets.fromLTRB(12, 8, 12, safeBottom + 16),
              itemCount: filtered.length,
              separatorBuilder: (_, __) => const SizedBox(height: 4),
              itemBuilder: (ctx, idx) {
                final edition = filtered[idx];
                final isSelected = edition.id == currentEd.id;

                return InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () async {
                    await QuranTranslationService.instance.setEdition(edition);
                    widget.onLanguageChanged?.call();
                    if (mounted) {
                      setState(() {});
                      Navigator.of(context).pop();
                    }
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: isSelected
                          ? const Color(0xFF10B981)
                              .withValues(alpha: isDark ? 0.20 : 0.10)
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: isSelected
                            ? const Color(0xFF10B981).withValues(alpha: 0.6)
                            : Colors.transparent,
                        width: 1,
                      ),
                    ),
                    child: Row(
                      children: [
                        // Flag icon
                        Text(
                          edition.flag,
                          style: const TextStyle(fontSize: 24),
                        ),
                        const SizedBox(width: 14),
                        // Language & Translator details
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                edition.languageName,
                                style: TextStyle(
                                  fontFamily: 'cairo',
                                  fontSize: 13.5,
                                  fontWeight: isSelected
                                      ? FontWeight.bold
                                      : FontWeight.w600,
                                  color: isSelected
                                      ? (isDark
                                          ? const Color(0xFF34D399)
                                          : const Color(0xFF047857))
                                      : c.text,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                edition.authorName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontFamily: 'cairo',
                                  fontSize: 11,
                                  color: c.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Builder(
                          builder: (_) {
                            final hasStudio =
                                QuranTranslationAudioCatalog.hasStudioAudio(
                              edition.languageCode,
                            );
                            final badgeColor = hasStudio
                                ? const Color(0xFF10B981)
                                : const Color(0xFF0EA5E9);
                            return Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: badgeColor.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: badgeColor.withValues(alpha: 0.32),
                                ),
                              ),
                              child: Text(
                                hasStudio ? '🎙️ Studio' : '🔊 TTS',
                                style: TextStyle(
                                  fontFamily: 'cairo',
                                  fontSize: 10,
                                  fontWeight: FontWeight.w800,
                                  color: badgeColor,
                                ),
                              ),
                            );
                          },
                        ),
                        if (isSelected) ...[
                          const SizedBox(width: 6),
                          const Icon(
                            Icons.check_circle_rounded,
                            color: Color(0xFF10B981),
                            size: 20,
                          ),
                        ],
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
