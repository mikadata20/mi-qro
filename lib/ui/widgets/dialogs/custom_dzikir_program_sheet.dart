import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:recite_quran/recite_quran.dart' as rq;

import '../../../core/app_state.dart';
import '../../../core/custom_dzikir_service.dart';
import '../../../core/highlighting_controller.dart';
import '../../../core/quran_translation_service.dart';

/// Result returned when the user saves or deletes a custom dhikr program item.
class CustomDzikirSheetResult {
  final CustomDzikirItem? savedItem;
  final CustomDzikirItem? selectedItem;
  final String? deletedId;

  const CustomDzikirSheetResult({
    this.savedItem,
    this.selectedItem,
    this.deletedId,
  });
}

/// Opens the luxury Midnight-Navy & Ruby/Gold bottom sheet allowing the user to
/// program their own custom Dhikr with any repetition count (`1..10000`),
/// picked from Al-Qur'an (all 114 surahs), curated Sholawat & Sunnah Wirid
/// templates, or completely custom text.
Future<CustomDzikirSheetResult?> showCustomDzikirProgramSheet(
  BuildContext context, {
  CustomDzikirItem? initialItem,
}) {
  return showModalBottomSheet<CustomDzikirSheetResult>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => _CustomDzikirProgramSheet(initialItem: initialItem),
  );
}

class _CustomDzikirProgramSheet extends StatefulWidget {
  final CustomDzikirItem? initialItem;

  const _CustomDzikirProgramSheet({this.initialItem});

  @override
  State<_CustomDzikirProgramSheet> createState() =>
      _CustomDzikirProgramSheetState();
}

class _CustomDzikirProgramSheetState extends State<_CustomDzikirProgramSheet> {
  // 0 = Ayat Al-Qur'an, 1 = Sholawat & Wirid, 2 = Custom Bebas
  int _sourceTab = 0;

  late final TextEditingController _latinCtrl;
  late final TextEditingController _arabicCtrl;
  late final TextEditingController _meaningCtrl;
  late final TextEditingController _targetCtrl;

  CustomDzikirCategory _category = CustomDzikirCategory.custom;
  int _target = 33;

  // Al-Qur'an Verse Picker state
  int _qSurah = 2; // Default Al-Baqarah
  int _qStartAyah = 255; // Default Ayat Kursi
  int _qEndAyah = 255;
  bool _loadingVerse = false;
  String _previewArabic = '';
  String _previewTranslation = '';
  int? _linkedSurah;
  int? _linkedStartAyah;
  int? _linkedEndAyah;

  rq.QuranRepository? _fallbackRepo;
  CustomDzikirItem? _editingItem;

  bool get _isEditing => _editingItem != null;

  @override
  void initState() {
    super.initState();
    _editingItem = widget.initialItem;
    final item = _editingItem;
    _latinCtrl = TextEditingController(text: item?.latin ?? '');
    _arabicCtrl = TextEditingController(text: item?.arabic ?? '');
    _meaningCtrl = TextEditingController(text: item?.meaning ?? '');
    _target = item?.target ?? 33;
    _targetCtrl = TextEditingController(text: '$_target');
    _category = item?.category ?? CustomDzikirCategory.custom;

    unawaited(CustomDzikirService.instance.ensureLoaded());
    if (item != null) {
      _applyEditingSource(item);
    }

    unawaited(_loadQuranPreview());
  }

  void _applyEditingSource(CustomDzikirItem item) {
    if (item.hasQuranRef) {
      _sourceTab = 0;
      _qSurah = item.quranSurah!.clamp(1, 114);
      final maxA = QuranMetadata.getAyahCount(_qSurah);
      _qStartAyah = item.quranStartAyah!.clamp(1, maxA);
      _qEndAyah = (item.quranEndAyah ?? _qStartAyah).clamp(_qStartAyah, maxA);
      _linkedSurah = _qSurah;
      _linkedStartAyah = _qStartAyah;
      _linkedEndAyah = _qEndAyah;
    } else if (item.category == CustomDzikirCategory.sholawat ||
        item.category == CustomDzikirCategory.wirid) {
      _sourceTab = 1;
      _linkedSurah = null;
      _linkedStartAyah = null;
      _linkedEndAyah = null;
    } else {
      _sourceTab = 2;
      _linkedSurah = null;
      _linkedStartAyah = null;
      _linkedEndAyah = null;
    }
  }

  void _startEditingSavedItem(CustomDzikirItem item) {
    HapticFeedback.selectionClick();
    setState(() {
      _editingItem = item;
      _latinCtrl.text = item.latin;
      _arabicCtrl.text = item.arabic;
      _meaningCtrl.text = item.meaning;
      _category = item.category;
      _setTarget(item.target);
      _applyEditingSource(item);
    });
    if (item.hasQuranRef) {
      unawaited(_loadQuranPreview());
    }
  }

  @override
  void dispose() {
    _latinCtrl.dispose();
    _arabicCtrl.dispose();
    _meaningCtrl.dispose();
    _targetCtrl.dispose();
    super.dispose();
  }

  rq.QuranRepository _getRepo() {
    final shared = AppState.instance.highlightingController?.repository;
    if (shared != null) return shared;
    return _fallbackRepo ??= rq.QuranRepository(rq.QuranMetadataService());
  }

  Future<void> _loadQuranPreview() async {
    if (!mounted) return;
    setState(() => _loadingVerse = true);
    final int s = _qSurah;
    final int a1 = _qStartAyah;
    final int a2 = _qEndAyah;

    try {
      final repo = _getRepo();
      await repo.loadSurahAsync(s);
      final arabicBuf = StringBuffer();
      for (int a = a1; a <= a2; a++) {
        final v = repo.getVerse(s, a);
        if (v != null && v.uthmaniWords.isNotEmpty) {
          if (arabicBuf.isNotEmpty) arabicBuf.write(' ۝ ');
          arabicBuf.write(v.uthmaniWords.join(' '));
        }
      }

      if (!mounted || s != _qSurah || a1 != _qStartAyah || a2 != _qEndAyah) {
        return;
      }
      // Show offline Uthmani Arabic text immediately with zero spinner delay.
      final transSvc = QuranTranslationService.instance;
      final cachedBuf = StringBuffer();
      bool allCached = true;
      for (int a = a1; a <= a2; a++) {
        final tr = transSvc.getCachedTranslation(s, a);
        if (tr != null && tr.trim().isNotEmpty) {
          if (cachedBuf.isNotEmpty) cachedBuf.write(' ');
          cachedBuf.write(tr.trim());
        } else {
          allCached = false;
        }
      }
      setState(() {
        _previewArabic = arabicBuf.toString();
        _previewTranslation = cachedBuf.toString();
        _loadingVerse = false;
      });
      if (allCached) return;

      // Lazily fetch translation in background without blocking Arabic preview.
      final transBuf = StringBuffer();
      for (int a = a1; a <= a2; a++) {
        String? tr = transSvc.getCachedTranslation(s, a);
        tr ??= await transSvc
            .getTranslation(s, a)
            .timeout(const Duration(seconds: 3), onTimeout: () => null);
        if (tr != null && tr.trim().isNotEmpty) {
          if (transBuf.isNotEmpty) transBuf.write(' ');
          transBuf.write(tr.trim());
        }
      }

      if (!mounted || s != _qSurah || a1 != _qStartAyah || a2 != _qEndAyah) {
        return;
      }
      if (transBuf.isNotEmpty) {
        setState(() => _previewTranslation = transBuf.toString());
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => _loadingVerse = false);
    }
  }

  void _applyQuranVerseToForm({int? suggestedTarget, String? customLabel}) {
    HapticFeedback.selectionClick();
    final surahName = QuranMetadata.getSurahNameEnglish(_qSurah);
    final rangeStr = _qStartAyah == _qEndAyah
        ? '$_qStartAyah'
        : '$_qStartAyah–$_qEndAyah';
    final title = customLabel ?? 'QS. $surahName : $rangeStr';

    setState(() {
      _latinCtrl.text = title;
      if (_previewArabic.trim().isNotEmpty) {
        _arabicCtrl.text = _previewArabic.trim();
      }
      if (_previewTranslation.trim().isNotEmpty) {
        _meaningCtrl.text = _previewTranslation.trim();
      } else {
        _meaningCtrl.text =
            'QS. $surahName ($_qSurah) ayat $rangeStr';
      }
      _category = CustomDzikirCategory.quran;
      _linkedSurah = _qSurah;
      _linkedStartAyah = _qStartAyah;
      _linkedEndAyah = _qEndAyah;
      if (suggestedTarget != null) {
        _setTarget(suggestedTarget);
      }
    });
  }

  void _applyTemplate(CustomDzikirItem tpl) {
    HapticFeedback.selectionClick();
    setState(() {
      _latinCtrl.text = tpl.latin;
      _arabicCtrl.text = tpl.arabic;
      _meaningCtrl.text = tpl.meaning;
      _category = tpl.category;
      _linkedSurah = null;
      _linkedStartAyah = null;
      _linkedEndAyah = null;
      _setTarget(tpl.target);
    });
  }

  void _setTarget(int val) {
    final clamped = val.clamp(1, 10000);
    _target = clamped;
    _targetCtrl.text = '$clamped';
  }

  Future<void> _save() async {
    final isId = AppState.instance.isIndonesian;

    // If user stayed on Quran tab and pressed Save directly without clicking
    // "Pakai Ayat Ini", auto-fill from the selected Quran preview!
    if (_latinCtrl.text.trim().isEmpty &&
        _arabicCtrl.text.trim().isEmpty &&
        _sourceTab == 0) {
      _applyQuranVerseToForm();
    }

    final String latin = _latinCtrl.text.trim();
    final String arabic = _arabicCtrl.text.trim();
    final String meaning = _meaningCtrl.text.trim();
    final int parsedTarget =
        (int.tryParse(_targetCtrl.text.trim()) ?? _target).clamp(1, 10000);

    if (latin.isEmpty && arabic.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isId
                ? 'Isi nama dzikir / sholawat atau pilih ayat Al-Qur\'an dulu.'
                : 'Enter a dhikr title or select a Quran verse first.',
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    final String safeLatin = latin.isNotEmpty
        ? latin
        : (isId ? 'Dzikir Custom' : 'Custom Dhikr');

    final item = CustomDzikirItem(
      id: _editingItem?.id ??
          'custom_${DateTime.now().microsecondsSinceEpoch}',
      arabic: arabic.isNotEmpty ? arabic : safeLatin,
      latin: safeLatin,
      meaning: meaning.isNotEmpty
          ? meaning
          : '${_category.label(isId)} • ${parsedTarget}×',
      target: parsedTarget,
      category: _category,
      quranSurah: _linkedSurah,
      quranStartAyah: _linkedStartAyah,
      quranEndAyah: _linkedEndAyah,
    );

    if (_isEditing) {
      await CustomDzikirService.instance.updateItem(item);
    } else {
      await CustomDzikirService.instance.addItem(item);
    }

    if (!mounted) return;
    HapticFeedback.mediumImpact();
    Navigator.of(context).pop(CustomDzikirSheetResult(savedItem: item));
  }

  Future<void> _delete() async {
    final existing = _editingItem;
    if (existing == null) return;
    await CustomDzikirService.instance.deleteItem(existing.id);
    if (!mounted) return;
    HapticFeedback.lightImpact();
    Navigator.of(context).pop(CustomDzikirSheetResult(deletedId: existing.id));
  }

  @override
  Widget build(BuildContext context) {
    final bool isId = AppState.instance.isIndonesian;
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.90,
      ),
      decoration: const BoxDecoration(
        color: Color(0xFF0A1228),
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
        border: Border(
          top: BorderSide(color: Color(0x55FBBF24), width: 1.2),
        ),
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 10, 16, 16 + bottomInset),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Drag Handle
            Container(
              width: 42,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.24),
                borderRadius: BorderRadius.circular(999),
              ),
            ),
            const SizedBox(height: 10),

            // Header Row
            Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: const LinearGradient(
                      colors: [Color(0xFFE11D48), Color(0xFF9F1239)],
                    ),
                    border: Border.all(
                      color: const Color(0xFFFDE68A).withValues(alpha: 0.65),
                    ),
                  ),
                  child: const Icon(
                    Icons.auto_awesome_rounded,
                    color: Color(0xFFFEF08A),
                    size: 18,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _isEditing
                            ? (isId
                                ? 'Edit Program Dzikir'
                                : 'Edit Dhikr Program')
                            : (isId
                                ? 'Program Dzikir Sendiri'
                                : 'Custom Dhikr Program'),
                        style: const TextStyle(
                          fontFamily: 'cairo',
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      Text(
                        isId
                            ? 'Ayat Al-Qur\'an, Sholawat, Wirid & jumlah bebas'
                            : 'Quran verses, Salawat, Wirid & custom count',
                        style: TextStyle(
                          fontFamily: 'cairo',
                          color: Colors.white.withValues(alpha: 0.62),
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
                if (_isEditing)
                  IconButton(
                    key: const ValueKey('custom_dzikir_delete_btn'),
                    tooltip: isId ? 'Hapus Dzikir' : 'Delete Dhikr',
                    icon: const Icon(
                      Icons.delete_outline_rounded,
                      color: Color(0xFFFB7185),
                    ),
                    onPressed: _delete,
                  ),
                IconButton(
                  icon: Icon(
                    Icons.close_rounded,
                    color: Colors.white.withValues(alpha: 0.72),
                  ),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
            const SizedBox(height: 10),

            // Saved Custom Programs Quick Strip (always visible when user has saved items!)
            ValueListenableBuilder<List<CustomDzikirItem>>(
              valueListenable: CustomDzikirService.instance.itemsNotifier,
              builder: (context, savedItems, _) {
                if (savedItems.isEmpty) return const SizedBox.shrink();
                return Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
                  decoration: BoxDecoration(
                    color: const Color(0xFF171333),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: const Color(0xFFF43F5E).withValues(alpha: 0.45),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(
                            Icons.bookmarks_rounded,
                            size: 14,
                            color: Color(0xFFFBBF24),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              isId
                                  ? 'Program Saya (${savedItems.length}) • ketuk untuk mulai'
                                  : 'My Programs (${savedItems.length}) • tap to start',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontFamily: 'cairo',
                                color: Color(0xFFFDE68A),
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      SizedBox(
                        height: 36,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          itemCount: savedItems.length,
                          separatorBuilder: (_, __) => const SizedBox(width: 6),
                          itemBuilder: (ctx, idx) {
                            final saved = savedItems[savedItems.length - 1 - idx];
                            final bool isCurrentEdit =
                                _editingItem?.id == saved.id;
                            return Container(
                              decoration: BoxDecoration(
                                color: isCurrentEdit
                                    ? const Color(0xFF9F1239)
                                    : const Color(0xFF1E2A52),
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(
                                  color: isCurrentEdit
                                      ? const Color(0xFFFDE68A)
                                      : const Color(0xFFF43F5E)
                                          .withValues(alpha: 0.55),
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  InkWell(
                                    borderRadius: const BorderRadius.horizontal(
                                      left: Radius.circular(999),
                                    ),
                                    onTap: () {
                                      HapticFeedback.selectionClick();
                                      Navigator.of(context).pop(
                                        CustomDzikirSheetResult(
                                          selectedItem: saved,
                                        ),
                                      );
                                    },
                                    child: Padding(
                                      padding: const EdgeInsets.only(
                                        left: 10,
                                        right: 6,
                                        top: 6,
                                        bottom: 6,
                                      ),
                                      child: Text(
                                        '${saved.latin} • ${saved.target}×',
                                        style: const TextStyle(
                                          fontFamily: 'cairo',
                                          color: Colors.white,
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                    ),
                                  ),
                                  InkWell(
                                    borderRadius: const BorderRadius.horizontal(
                                      right: Radius.circular(999),
                                    ),
                                    onTap: () => _startEditingSavedItem(saved),
                                    child: const Padding(
                                      padding: EdgeInsets.only(
                                        left: 2,
                                        right: 8,
                                        top: 6,
                                        bottom: 6,
                                      ),
                                      child: Icon(
                                        Icons.edit_rounded,
                                        size: 13.5,
                                        color: Color(0xFFFDE68A),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),

            // 3 Source Mode Tabs: Al-Qur'an | Sholawat & Wirid | Custom Bebas
            Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: const Color(0xFF101C3B),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: const Color(0xFF283A6B).withValues(alpha: 0.72),
                ),
              ),
              child: Row(
                children: [
                  _modeTab(
                    key: const ValueKey('custom_dzikir_tab_quran'),
                    index: 0,
                    icon: Icons.menu_book_rounded,
                    label: isId ? 'Al-Qur\'an' : 'Quran',
                  ),
                  _modeTab(
                    key: const ValueKey('custom_dzikir_tab_sholawat'),
                    index: 1,
                    icon: Icons.favorite_rounded,
                    label: isId ? 'Sholawat' : 'Salawat',
                  ),
                  _modeTab(
                    key: const ValueKey('custom_dzikir_tab_custom'),
                    index: 2,
                    icon: Icons.edit_note_rounded,
                    label: 'Custom',
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),

            // Scrollable Body
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_sourceTab == 0) _buildQuranPicker(isId),
                    if (_sourceTab == 1) _buildSholawatTemplates(isId),

                    const SizedBox(height: 10),

                    // Form Editor (always visible so user can refine or type freely)
                    _buildFormSection(isId),

                    const SizedBox(height: 12),

                    // Target Hitungan (Berapa Kali)
                    _buildTargetSection(isId),

                    const SizedBox(height: 14),
                  ],
                ),
              ),
            ),

            // Bottom Save CTA
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                key: const ValueKey('custom_dzikir_save_btn'),
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFFE11D48),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 13),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                onPressed: _save,
                icon: const Icon(Icons.check_circle_rounded, size: 19),
                label: Text(
                  _isEditing
                      ? (isId ? 'Simpan Perubahan' : 'Save Changes')
                      : (isId
                          ? 'Simpan & Mulai Dzikir'
                          : 'Save & Start Dhikr'),
                  style: const TextStyle(
                    fontFamily: 'cairo',
                    fontSize: 14,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _modeTab({
    Key? key,
    required int index,
    required IconData icon,
    required String label,
  }) {
    final bool selected = _sourceTab == index;
    return Expanded(
      child: GestureDetector(
        key: key,
        onTap: () {
          HapticFeedback.selectionClick();
          setState(() => _sourceTab = index);
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            color: selected ? const Color(0xFF1E3264) : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
            border: selected
                ? Border.all(
                    color: const Color(0xFFFDE68A).withValues(alpha: 0.55),
                  )
                : null,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 15,
                color: selected
                    ? const Color(0xFFFBBF24)
                    : Colors.white.withValues(alpha: 0.58),
              ),
              const SizedBox(width: 5),
              Text(
                label,
                style: TextStyle(
                  fontFamily: 'cairo',
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: selected
                      ? Colors.white
                      : Colors.white.withValues(alpha: 0.65),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildQuranPicker(bool isId) {
    final int maxAyah = QuranMetadata.getAyahCount(_qSurah);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFF0E1833),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: const Color(0xFF283A6B).withValues(alpha: 0.72),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Quick 1-tap Popular Quranic Dhikr Shortcuts
          Text(
            isId ? 'Ayat Pilihan Cepat' : 'Popular Verses',
            style: TextStyle(
              fontFamily: 'cairo',
              color: Colors.white.withValues(alpha: 0.75),
              fontSize: 11.5,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 6),
          SizedBox(
            height: 32,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: CustomDzikirService.popularQuranShortcuts.length,
              separatorBuilder: (_, __) => const SizedBox(width: 6),
              itemBuilder: (context, i) {
                final sc = CustomDzikirService.popularQuranShortcuts[i];
                final bool active = _qSurah == sc.surah &&
                    _qStartAyah == sc.startAyah &&
                    _qEndAyah == sc.endAyah;
                return ActionChip(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  backgroundColor: active
                      ? const Color(0xFF9F1239)
                      : const Color(0xFF162447),
                  side: BorderSide(
                    color: active
                        ? const Color(0xFFFDE68A)
                        : const Color(0xFF2C4278),
                  ),
                  label: Text(
                    isId ? sc.labelId : sc.labelEn,
                    style: const TextStyle(
                      fontFamily: 'cairo',
                      color: Colors.white,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  onPressed: () async {
                    setState(() {
                      _qSurah = sc.surah;
                      _qStartAyah = sc.startAyah;
                      _qEndAyah = sc.endAyah;
                    });
                    await _loadQuranPreview();
                    if (mounted) {
                      _applyQuranVerseToForm(
                        suggestedTarget: sc.suggestedTarget,
                        customLabel: isId ? sc.labelId : sc.labelEn,
                      );
                    }
                  },
                );
              },
            ),
          ),
          const SizedBox(height: 10),

          // Surah Dropdown (all 114 Surahs)
          DropdownButtonFormField<int>(
            initialValue: _qSurah,
            isExpanded: true,
            dropdownColor: const Color(0xFF101C3B),
            style: const TextStyle(
              fontFamily: 'cairo',
              color: Colors.white,
              fontSize: 13,
              fontWeight: FontWeight.w700,
            ),
            decoration: _inputDecoration(
              label: isId ? 'Pilih Surah (1–114)' : 'Select Surah (1–114)',
              icon: Icons.auto_stories_rounded,
            ),
            items: List<DropdownMenuItem<int>>.generate(114, (idx) {
              final s = idx + 1;
              return DropdownMenuItem<int>(
                value: s,
                child: Text(
                  '$s. ${QuranMetadata.getSurahNameEnglish(s)} — ${QuranMetadata.getSurahNameArabic(s)} (${QuranMetadata.getAyahCount(s)})',
                  overflow: TextOverflow.ellipsis,
                ),
              );
            }),
            onChanged: (val) {
              if (val == null) return;
              setState(() {
                _qSurah = val;
                _qStartAyah = 1;
                _qEndAyah = 1;
              });
              unawaited(_loadQuranPreview());
            },
          ),
          const SizedBox(height: 8),

          // Start Ayah & End Ayah Steppers
          Row(
            children: [
              Expanded(
                child: _ayahStepper(
                  label: isId ? 'Dari Ayat' : 'From Ayah',
                  value: _qStartAyah,
                  min: 1,
                  max: maxAyah,
                  onChanged: (v) {
                    setState(() {
                      _qStartAyah = v;
                      if (_qEndAyah < v) _qEndAyah = v;
                      if (_qEndAyah - _qStartAyah > 6) {
                        _qEndAyah = (_qStartAyah + 6).clamp(v, maxAyah);
                      }
                    });
                    unawaited(_loadQuranPreview());
                  },
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _ayahStepper(
                  label: isId ? 'Sampai Ayat' : 'To Ayah',
                  value: _qEndAyah,
                  min: _qStartAyah,
                  max: (_qStartAyah + 6).clamp(_qStartAyah, maxAyah),
                  onChanged: (v) {
                    setState(() => _qEndAyah = v);
                    unawaited(_loadQuranPreview());
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),

          // Live Preview of Selected Quran Verse
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: const Color(0xFF091022),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: const Color(0xFFFDE68A).withValues(alpha: 0.25),
              ),
            ),
            child: _loadingVerse
                ? const Center(
                    child: Padding(
                      padding: EdgeInsets.symmetric(vertical: 10),
                      child: SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Color(0xFFFBBF24),
                        ),
                      ),
                    ),
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (_previewArabic.isNotEmpty)
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxHeight: 82),
                          child: SingleChildScrollView(
                            child: Text(
                              _previewArabic,
                              textDirection: TextDirection.rtl,
                              textAlign: TextAlign.right,
                              style: const TextStyle(
                                fontFamily: 'HafsSmart',
                                color: Color(0xFFFDE68A),
                                fontSize: 18,
                                height: 1.5,
                              ),
                            ),
                          ),
                        )
                      else
                        Text(
                          isId
                              ? 'Pratinjau teks Arab tidak tersedia saat ini.'
                              : 'Arabic preview unavailable.',
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.55),
                            fontSize: 11.5,
                          ),
                        ),
                      if (_previewTranslation.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          _previewTranslation,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: 'cairo',
                            color: Colors.white.withValues(alpha: 0.72),
                            fontSize: 11,
                          ),
                        ),
                      ],
                      const SizedBox(height: 8),
                      Align(
                        alignment: Alignment.centerRight,
                        child: FilledButton.tonalIcon(
                          key: const ValueKey('custom_dzikir_apply_quran_btn'),
                          style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFF1F3466),
                            foregroundColor: const Color(0xFFFDE68A),
                            visualDensity: VisualDensity.compact,
                          ),
                          onPressed: () => _applyQuranVerseToForm(),
                          icon: const Icon(Icons.download_done_rounded, size: 16),
                          label: Text(
                            isId ? 'Pakai Ayat Ini' : 'Use This Verse',
                            style: const TextStyle(
                              fontFamily: 'cairo',
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  Widget _ayahStepper({
    required String label,
    required int value,
    required int min,
    required int max,
    required ValueChanged<int> onChanged,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(
        color: const Color(0xFF152347),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFF283A6B)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    fontFamily: 'cairo',
                    color: Colors.white.withValues(alpha: 0.62),
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  '$value',
                  style: const TextStyle(
                    fontFamily: 'cairo',
                    color: Color(0xFFFDE68A),
                    fontSize: 14,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
            icon: const Icon(Icons.remove_circle_outline_rounded,
                size: 18, color: Colors.white70),
            onPressed: value > min ? () => onChanged(value - 1) : null,
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
            icon: const Icon(Icons.add_circle_outline_rounded,
                size: 18, color: Color(0xFFFBBF24)),
            onPressed: value < max ? () => onChanged(value + 1) : null,
          ),
        ],
      ),
    );
  }

  Widget _buildSholawatTemplates(bool isId) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: const Color(0xFF0E1833),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: const Color(0xFF283A6B).withValues(alpha: 0.72),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            isId
                ? 'Ketuk untuk isi otomatis Sholawat & Wirid:'
                : 'Tap to auto-fill Salawat & Sunnah Wirid:',
            style: TextStyle(
              fontFamily: 'cairo',
              color: Colors.white.withValues(alpha: 0.72),
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 158,
            child: ListView.separated(
              itemCount: CustomDzikirService.sholawatAndWiridTemplates.length,
              separatorBuilder: (_, __) => const SizedBox(height: 6),
              itemBuilder: (context, i) {
                final tpl = CustomDzikirService.sholawatAndWiridTemplates[i];
                final bool selected = _latinCtrl.text.trim() == tpl.latin;
                return InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => _applyTemplate(tpl),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: selected
                          ? const Color(0xFF251435)
                          : const Color(0xFF142144),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: selected
                            ? const Color(0xFFE11D48)
                            : const Color(0xFF283A6B).withValues(alpha: 0.65),
                      ),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                tpl.arabic,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                textDirection: TextDirection.rtl,
                                style: const TextStyle(
                                  fontFamily: 'HafsSmart',
                                  color: Color(0xFFFDE68A),
                                  fontSize: 15,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                tpl.latin,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontFamily: 'cairo',
                                  color: Colors.white,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFF9F1239).withValues(alpha: 0.55),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            '${tpl.target}×',
                            style: const TextStyle(
                              fontFamily: 'cairo',
                              color: Color(0xFFFEF08A),
                              fontSize: 11,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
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

  Widget _buildFormSection(bool isId) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          key: const ValueKey('custom_dzikir_latin_field'),
          controller: _latinCtrl,
          style: const TextStyle(
            fontFamily: 'cairo',
            color: Colors.white,
            fontSize: 13.5,
            fontWeight: FontWeight.w700,
          ),
          decoration: _inputDecoration(
            label: isId
                ? 'Nama / Bacaan Dzikir (contoh: Sholawat Jibril)'
                : 'Dhikr Title / Latin (e.g. Salawat Jibril)',
            icon: Icons.title_rounded,
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          key: const ValueKey('custom_dzikir_arabic_field'),
          controller: _arabicCtrl,
          textDirection: TextDirection.rtl,
          maxLines: 2,
          minLines: 1,
          style: const TextStyle(
            fontFamily: 'HafsSmart',
            color: Color(0xFFFDE68A),
            fontSize: 18,
          ),
          decoration: _inputDecoration(
            label: isId ? 'Teks Arab (opsional)' : 'Arabic Text (optional)',
            icon: Icons.translate_rounded,
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          key: const ValueKey('custom_dzikir_meaning_field'),
          controller: _meaningCtrl,
          maxLines: 2,
          minLines: 1,
          style: TextStyle(
            fontFamily: 'cairo',
            color: Colors.white.withValues(alpha: 0.85),
            fontSize: 12.5,
          ),
          decoration: _inputDecoration(
            label: isId
                ? 'Arti / Niat / Catatan (opsional)'
                : 'Meaning / Intention (optional)',
            icon: Icons.notes_rounded,
          ),
        ),
        const SizedBox(height: 8),

        // Category Chips
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final cat in CustomDzikirCategory.values)
              ChoiceChip(
                visualDensity: VisualDensity.compact,
                selected: _category == cat,
                selectedColor: const Color(0xFF9F1239),
                backgroundColor: const Color(0xFF142144),
                side: BorderSide(
                  color: _category == cat
                      ? const Color(0xFFFDE68A)
                      : const Color(0xFF283A6B),
                ),
                label: Text(
                  cat.label(isId),
                  style: TextStyle(
                    fontFamily: 'cairo',
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: _category == cat
                        ? Colors.white
                        : Colors.white.withValues(alpha: 0.72),
                  ),
                ),
                onSelected: (_) => setState(() => _category = cat),
              ),
          ],
        ),
      ],
    );
  }

  Widget _buildTargetSection(bool isId) {
    const List<int> quickTargets = [3, 7, 11, 33, 41, 99, 100, 300, 1000];
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFF0E1833),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: const Color(0xFFFDE68A).withValues(alpha: 0.30),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.repeat_rounded,
                  color: Color(0xFFFBBF24), size: 17),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  isId
                      ? 'Target Hitungan (Berapa Kali)'
                      : 'Target Count (Repetitions)',
                  style: const TextStyle(
                    fontFamily: 'cairo',
                    color: Colors.white,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              SizedBox(
                width: 86,
                child: TextField(
                  key: const ValueKey('custom_dzikir_target_field'),
                  controller: _targetCtrl,
                  keyboardType: TextInputType.number,
                  textAlign: TextAlign.center,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(5),
                  ],
                  style: const TextStyle(
                    fontFamily: 'cairo',
                    color: Color(0xFFFDE68A),
                    fontSize: 14,
                    fontWeight: FontWeight.w900,
                  ),
                  decoration: InputDecoration(
                    isDense: true,
                    suffixText: '×',
                    suffixStyle: const TextStyle(
                      color: Color(0xFFFBBF24),
                      fontWeight: FontWeight.w800,
                    ),
                    filled: true,
                    fillColor: const Color(0xFF162447),
                    contentPadding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: const BorderSide(color: Color(0xFF334C87)),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: const BorderSide(color: Color(0xFF334C87)),
                    ),
                  ),
                  onChanged: (val) {
                    final parsed = int.tryParse(val);
                    if (parsed != null && parsed > 0) {
                      setState(() => _target = parsed.clamp(1, 10000));
                    }
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final t in quickTargets)
                ChoiceChip(
                  visualDensity: VisualDensity.compact,
                  selected: _target == t,
                  selectedColor: const Color(0xFFFDE68A),
                  backgroundColor: const Color(0xFF162447),
                  side: BorderSide(
                    color: _target == t
                        ? const Color(0xFFFBBF24)
                        : const Color(0xFF283A6B),
                  ),
                  label: Text(
                    '$t×',
                    style: TextStyle(
                      fontFamily: 'cairo',
                      fontSize: 11.5,
                      fontWeight: FontWeight.w900,
                      color: _target == t
                          ? const Color(0xFF0A1228)
                          : Colors.white,
                    ),
                  ),
                  onSelected: (_) => setState(() => _setTarget(t)),
                ),
            ],
          ),
        ],
      ),
    );
  }

  InputDecoration _inputDecoration({
    required String label,
    required IconData icon,
  }) {
    return InputDecoration(
      isDense: true,
      labelText: label,
      labelStyle: TextStyle(
        fontFamily: 'cairo',
        color: Colors.white.withValues(alpha: 0.62),
        fontSize: 12,
      ),
      prefixIcon: Icon(icon, size: 17, color: const Color(0xFFFBBF24)),
      filled: true,
      fillColor: const Color(0xFF132042),
      contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Color(0xFF283A6B)),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Color(0xFF283A6B)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Color(0xFFFBBF24)),
      ),
    );
  }
}
