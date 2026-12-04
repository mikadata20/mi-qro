import 'dart:async';
import 'package:flutter/material.dart';
import '../../../audio/quran_audio_service.dart';
import '../../../core/app_state.dart';
import '../../../core/highlighting_controller.dart';
import '../../../core/quran_translation_service.dart';
import 'dialog_base.dart';

/// Keyword search sheet across Quran translations (Indonesian, English, Arabic, etc.)
/// with 1-tap navigation to the matching verse or audio playback.
class TranslationSearchSheet extends StatefulWidget {
  final void Function(int surah, int ayah)? onSelectVerse;

  const TranslationSearchSheet({super.key, this.onSelectVerse});

  static Future<void> show(
    BuildContext context, {
    void Function(int surah, int ayah)? onSelectVerse,
  }) {
    return showAdaptiveModalSheet<void>(
      context: context,
      barrierColor: Colors.black54,
      builder: (_) => TranslationSearchSheet(onSelectVerse: onSelectVerse),
    );
  }

  @override
  State<TranslationSearchSheet> createState() => _TranslationSearchSheetState();
}

class _TranslationSearchSheetState extends State<TranslationSearchSheet> {
  final TextEditingController _ctrl = TextEditingController();
  Timer? _debounce;
  bool _loading = false;
  List<TranslationSearchHit> _hits = const [];
  String _lastQuery = '';

  static const List<String> _idQuickTags = [
    'sabar',
    'shalat',
    'takwa',
    'orang tua',
    'syukur',
    'rezeki',
    'doa',
  ];

  static const List<String> _enQuickTags = [
    'patience',
    'prayer',
    'mercy',
    'parents',
    'gratitude',
    'paradise',
  ];

  @override
  void dispose() {
    _debounce?.cancel();
    _ctrl.dispose();
    super.dispose();
  }

  void _onQueryChanged(String raw) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 420), () {
      unawaited(_runSearch(raw));
    });
    setState(() {});
  }

  Future<void> _runSearch(String raw) async {
    final q = raw.trim();
    if (q.length < 2) {
      if (mounted) {
        setState(() {
          _loading = false;
          _hits = const [];
          _lastQuery = '';
        });
      }
      return;
    }
    setState(() {
      _loading = true;
      _lastQuery = q;
    });
    final res = await QuranTranslationService.instance.searchTranslations(q);
    if (!mounted || _lastQuery != q) return;
    setState(() {
      _loading = false;
      _hits = res;
    });
  }

  @override
  Widget build(BuildContext context) {
    final app = AppState.instance;
    final isId = app.isIndonesian;
    final ed = QuranTranslationService.instance.currentEdition;
    final tags = isId ? _idQuickTags : _enQuickTags;

    return AppBottomSheet(
      maxHeightFactor: 0.86,
      isFixed: true,
      headerBuilder: (context, c, isAr, isDark) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppModalHeader(
            title: isId
                ? 'Cari Kata di Terjemahan'
                : 'Search Quran Translation',
            subtitle: '${ed.flag} ${ed.authorName}',
            leading: Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: c.primary.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(11),
              ),
              child: Icon(Icons.translate_rounded, color: c.primary, size: 20),
            ),
            onClose: () => Navigator.of(context).pop(),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 2, 16, 8),
            child: Container(
              height: 46,
              decoration: BoxDecoration(
                color: isDark
                    ? Colors.white.withValues(alpha: 0.06)
                    : Colors.black.withValues(alpha: 0.04),
                borderRadius: BorderRadius.circular(13),
                border: Border.all(color: c.border),
              ),
              child: TextField(
                controller: _ctrl,
                autofocus: true,
                onChanged: _onQueryChanged,
                onSubmitted: (v) => unawaited(_runSearch(v)),
                style: TextStyle(color: c.text, fontSize: 13.5),
                decoration: InputDecoration(
                  hintText: isId
                      ? 'Ketik kata kunci, mis. sabar, sholat, takwa...'
                      : 'Search keyword, e.g. patience, mercy, prayer...',
                  hintStyle: TextStyle(color: c.textSecondary, fontSize: 12.5),
                  prefixIcon: Icon(Icons.search_rounded, color: c.primary),
                  suffixIcon: _ctrl.text.isNotEmpty
                      ? Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              tooltip: isId ? 'Cari' : 'Search',
                              icon: Icon(Icons.arrow_forward_rounded,
                                  size: 18, color: c.primary),
                              onPressed: () => unawaited(_runSearch(_ctrl.text)),
                            ),
                            IconButton(
                              icon: const Icon(Icons.close_rounded, size: 18),
                              onPressed: () {
                                _ctrl.clear();
                                unawaited(_runSearch(''));
                              },
                            ),
                          ],
                        )
                      : null,
                  border: InputBorder.none,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 12,
                  ),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final tag in tags) ...[
                    ActionChip(
                      label: Text(tag, style: const TextStyle(fontSize: 12)),
                      onPressed: () {
                        _ctrl.text = tag;
                        _ctrl.selection = TextSelection.collapsed(
                          offset: tag.length,
                        );
                        unawaited(_runSearch(tag));
                      },
                    ),
                    const SizedBox(width: 6),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
      builder: (context, c, isAr, isDark) {
        if (_loading) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: CircularProgressIndicator(color: c.primary),
            ),
          );
        }
        if (_lastQuery.isEmpty) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                isId
                    ? 'Ketik minimal 2 huruf atau pilih topik di atas untuk mencari ayat berdasarkan artinya.'
                    : 'Type at least 2 characters or tap a quick topic above to find matching verses.',
                textAlign: TextAlign.center,
                style: TextStyle(color: c.textSecondary, fontSize: 13),
              ),
            ),
          );
        }
        if (_hits.isEmpty) {
          final variants = QuranTranslationService.expandSearchVariants(_lastQuery);
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    isId
                        ? 'Tidak ditemukan ayat untuk kata "$_lastQuery"${variants.length > 1 ? " (${variants.skip(1).join(" / ")})" : ""}.'
                        : 'No verses found matching "$_lastQuery".',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: c.textSecondary, fontSize: 13),
                  ),
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    onPressed: () => unawaited(_runSearch(_lastQuery)),
                    icon: const Icon(Icons.refresh_rounded, size: 16),
                    label: Text(isId ? 'Coba Cari Lagi' : 'Retry Search'),
                  ),
                ],
              ),
            ),
          );
        }

        return ListView.separated(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
          itemCount: _hits.length,
          separatorBuilder: (_, __) => const SizedBox(height: 10),
          itemBuilder: (context, i) {
            final hit = _hits[i];
            final sName = isAr
                ? QuranMetadata.getSurahNameArabic(hit.surah)
                : QuranMetadata.getSurahNameEnglish(hit.surah);

            return Container(
              padding: const EdgeInsets.all(13),
              decoration: BoxDecoration(
                color: isDark
                    ? Colors.white.withValues(alpha: 0.04)
                    : Colors.black.withValues(alpha: 0.025),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: c.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: c.primary.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          'QS. $sName : ${hit.ayah}',
                          style: TextStyle(
                            color: c.primary,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      const Spacer(),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        tooltip: isId ? 'Putar Audio' : 'Play Audio',
                        icon: Icon(
                          Icons.play_circle_outline_rounded,
                          color: c.primary,
                          size: 20,
                        ),
                        onPressed: () {
                          unawaited(
                            QuranAudioService.instance.play(
                              surah: hit.surah,
                              ayah: hit.ayah,
                              continuous: false,
                            ),
                          );
                        },
                      ),
                      if (widget.onSelectVerse != null)
                        FilledButton.tonal(
                          style: FilledButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            minimumSize: const Size(0, 30),
                          ),
                          onPressed: () {
                            Navigator.of(context).pop();
                            widget.onSelectVerse!(hit.surah, hit.ayah);
                          },
                          child: Text(
                            isId ? 'Buka' : 'Open',
                            style: const TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                    ],
                  ),
                  if (hit.arabicText.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(
                      hit.arabicText,
                      textDirection: TextDirection.rtl,
                      textAlign: TextAlign.right,
                      style: TextStyle(
                        fontFamily: QuranTypography.quranWordsFont,
                        fontSize: 19,
                        height: 1.7,
                        color: c.text,
                      ),
                    ),
                  ],
                  const SizedBox(height: 6),
                  Text(
                    hit.translationText,
                    style: TextStyle(
                      color: c.textSecondary,
                      fontSize: 12.8,
                      height: 1.45,
                    ),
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
