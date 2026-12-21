import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/app_state.dart';
import '../../../core/highlighting_controller.dart';
import '../../../core/quran_tafsir_chat_service.dart';
import '../../../core/related_hadith_service.dart';
import '../../../mushaf/mushaf_provider.dart';

/// Hybrid Offline-First & Strict-RAG Quran & Tafsir Chatbot Full-Screen View.
///
/// Anti-Hallucination UI Guarantees:
/// - All Arabic verses and translations are rendered directly from verified local Mushaf data.
/// - Every assistant reply shows its transparent origin badge (Offline Verified / Strict RAG / Cached).
/// - Every verse card includes an expandable "Lihat Naskah Tafsir Asli" cross-check panel
///   and a 1-tap "Buka di Mushaf" button that activates the luminous Ayah Backlight Glow.
class QuranTafsirChatSheet extends StatefulWidget {
  final int? contextSurah;
  final int? contextAyah;
  final String? initialQuestion;
  final void Function(int surah, int ayah)? onJumpToAyah;

  const QuranTafsirChatSheet({
    super.key,
    this.contextSurah,
    this.contextAyah,
    this.initialQuestion,
    this.onJumpToAyah,
  });

  static Future<void> show(
    BuildContext context, {
    int? contextSurah,
    int? contextAyah,
    String? initialQuestion,
    void Function(int surah, int ayah)? onJumpToAyah,
  }) {
    HapticFeedback.lightImpact();
    return Navigator.of(context, rootNavigator: true).push<void>(
      PageRouteBuilder<void>(
        fullscreenDialog: true,
        transitionDuration: const Duration(milliseconds: 240),
        reverseTransitionDuration: const Duration(milliseconds: 200),
        pageBuilder: (_, __, ___) => QuranTafsirChatSheet(
          contextSurah: contextSurah,
          contextAyah: contextAyah,
          initialQuestion: initialQuestion,
          onJumpToAyah: onJumpToAyah,
        ),
        transitionsBuilder: (_, animation, __, child) {
          final curved = CurvedAnimation(
            parent: animation,
            curve: Curves.easeOutCubic,
            reverseCurve: Curves.easeInCubic,
          );
          return FadeTransition(
            opacity: curved,
            child: SlideTransition(
              position: Tween<Offset>(
                begin: const Offset(0, 0.04),
                end: Offset.zero,
              ).animate(curved),
              child: child,
            ),
          );
        },
      ),
    );
  }

  @override
  State<QuranTafsirChatSheet> createState() => _QuranTafsirChatSheetState();
}

class _QuranTafsirChatSheetState extends State<QuranTafsirChatSheet> {
  final TextEditingController _inputCtrl = TextEditingController();
  final ScrollController _scrollCtrl = ScrollController();
  final FocusNode _focusNode = FocusNode();

  TafsirDepthMode _depth = TafsirDepthMode.wajiz;
  bool _isThinking = false;
  final Set<String> _expandedRawTafsirs = {};
  final Set<String> _expandedHadiths = {};

  @override
  void initState() {
    super.initState();
    final initialQ = widget.initialQuestion?.trim();
    unawaited(
      QuranTafsirChatService.instance.ensureInitialized().then((_) {
        if (!mounted) return;
        if (initialQ != null && initialQ.isNotEmpty) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) {
              unawaited(_sendQuery(initialQ));
            }
          });
        }
      }),
    );
  }

  @override
  void dispose() {
    _inputCtrl.dispose();
    _scrollCtrl.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  Future<void> _sendQuery(
    String text, {
    TafsirDepthMode? overrideDepth,
  }) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty || _isThinking) return;
    HapticFeedback.selectionClick();
    _inputCtrl.clear();
    if (overrideDepth != null) {
      setState(() => _depth = overrideDepth);
    }
    setState(() => _isThinking = true);
    _scrollToBottom();

    try {
      await QuranTafsirChatService.instance.askQuestion(
        trimmed,
        contextSurah: widget.contextSurah,
        contextAyah: widget.contextAyah,
        depth: overrideDepth ?? _depth,
      );
    } finally {
      if (mounted) {
        setState(() => _isThinking = false);
        _scrollToBottom();
      }
    }
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollCtrl.hasClients) return;
      _scrollCtrl.animateTo(
        _scrollCtrl.position.maxScrollExtent + 160,
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
      );
    });
  }

  void _jumpToMushaf(int surah, int ayah) {
    HapticFeedback.mediumImpact();
    final app = AppState.instance;
    final page = MushafProvider.instance.getPageForAyah(surah, ayah);
    if (page != null) {
      app.saveMushafPage(page);
    }
    if (app.isHomeMode) app.setHomeMode(false);
    if (app.isIqroMode) app.setIqroMode(false);
    if (app.isPrayerMode) app.setPrayerMode(false);
    if (!app.isMushafMode) app.setMushafMode(true);
    app.triggerMushafAyahSpotlight(surah, ayah);

    if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    }
    if (widget.onJumpToAyah != null) {
      widget.onJumpToAyah!(surah, ayah);
    } else {
      final ctrl = app.highlightingController;
      if (ctrl != null) {
        unawaited(() async {
          await ctrl.setTargetSurah(
            surah,
            preserveOtherSurahStates: true,
            clearTargetSurah: false,
          );
          ctrl.setManualAyah(surah, ayah);
          app.saveLastPosition(surah, ayah);
        }());
      } else {
        app.saveLastPosition(surah, ayah);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = AppState.instance;
    final c = app.colors;
    final isDark = app.isDarkMode;
    final isId = !app.isEnglish;

    return Scaffold(
      backgroundColor: c.surface,
      resizeToAvoidBottomInset: true,
      body: SafeArea(
        child: Column(
          children: [
            // Full-width Top Header Bar
            _buildHeader(c, isDark, isId),

            // Active Ayah Context Quick-Ask Strip
            if (widget.contextSurah != null && widget.contextAyah != null)
              _buildActiveAyahContextStrip(c, isDark, isId),

            Divider(height: 1, color: c.border.withValues(alpha: 0.25)),

            // Full-Screen Chat Messages Area (centered readable column on wide desktop)
            Expanded(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 880),
                  child: ValueListenableBuilder<List<TafsirChatMessage>>(
                    valueListenable:
                        QuranTafsirChatService.instance.messagesNotifier,
                    builder: (context, messages, _) {
                      if (messages.isEmpty && !_isThinking) {
                        return _buildEmptyStarterView(c, isDark, isId);
                      }
                      return ListView.builder(
                        controller: _scrollCtrl,
                        padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
                        itemCount: messages.length + (_isThinking ? 1 : 0),
                        itemBuilder: (context, idx) {
                          if (idx >= messages.length) {
                            return _buildThinkingBubble(c, isDark, isId);
                          }
                          return _buildMessageBubble(
                            messages[idx],
                            c,
                            isDark,
                            isId,
                          );
                        },
                      );
                    },
                  ),
                ),
              ),
            ),

            // Full-width Bottom Depth Selector + Composer
            _buildComposerBar(c, isDark, isId),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader(ThemeColors c, bool isDark, bool isId) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 10, 8),
      child: Row(
        children: [
          IconButton(
            tooltip: isId ? 'Kembali' : 'Back',
            icon: Icon(Icons.arrow_back_rounded, size: 22, color: c.text),
            visualDensity: VisualDensity.compact,
            onPressed: () => Navigator.of(context).pop(),
          ),
          const SizedBox(width: 2),
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFF10B981), Color(0xFF047857)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(11),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF10B981).withValues(alpha: 0.28),
                  blurRadius: 8,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: const Icon(
              Icons.auto_awesome_rounded,
              color: Colors.white,
              size: 20,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isId ? 'Tanya Tafsir Al-Qur\'an' : 'Quran & Tafsir Assistant',
                  style: TextStyle(
                    color: c.text,
                    fontSize: 15.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 1),
                Row(
                  children: [
                    Container(
                      width: 6.5,
                      height: 6.5,
                      decoration: const BoxDecoration(
                        color: Color(0xFF10B981),
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 5),
                    Flexible(
                      child: Text(
                        isId
                            ? 'Anti-Halusinasi • Mushaf Resmi & Tafsir Mu\'tabar'
                            : 'Zero-Hallucination • Verified Mushaf & Tafsir',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: isDark
                              ? const Color(0xFF34D399)
                              : const Color(0xFF047857),
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: isId ? 'Bersihkan Riwayat' : 'Clear Chat',
            icon: Icon(
              Icons.delete_outline_rounded,
              size: 20,
              color: c.muted,
            ),
            visualDensity: VisualDensity.compact,
            onPressed: () {
              HapticFeedback.selectionClick();
              unawaited(QuranTafsirChatService.instance.clearHistory());
            },
          ),
          IconButton(
            tooltip: isId ? 'Tutup' : 'Close',
            icon: Icon(Icons.close_rounded, size: 21, color: c.muted),
            visualDensity: VisualDensity.compact,
            onPressed: () => Navigator.of(context).pop(),
          ),
        ],
      ),
    );
  }

  Widget _buildActiveAyahContextStrip(ThemeColors c, bool isDark, bool isId) {
    final s = widget.contextSurah!;
    final a = widget.contextAyah!;
    final surahName = QuranMetadata.getSurahNameEnglish(s);

    final quickActions = <(String label, String prompt, TafsirDepthMode mode)>[
      (
        isId ? '📖 Ringkas' : '📖 Summary',
        isId
            ? 'Jelaskan tafsir ringkas $surahName ayat $a'
            : 'Explain concise tafsir of $surahName ayah $a',
        TafsirDepthMode.wajiz,
      ),
      (
        isId ? '📚 Ibnu Katsir' : '📚 Ibn Kathir',
        isId
            ? 'Jelaskan tafsir mendalam dan Ibnu Katsir $surahName ayat $a'
            : 'Explain in-depth Ibn Kathir tafsir of $surahName ayah $a',
        TafsirDepthMode.mendalam,
      ),
      (
        isId ? '🌿 Tadabbur' : '🌿 Reflection',
        isId
            ? 'Apa pelajaran dan tadabbur dari $surahName ayat $a?'
            : 'What are the daily tadabbur lessons of $surahName ayah $a?',
        TafsirDepthMode.tadabbur,
      ),
      (
        isId ? '🎨 Tajwid & Latin' : '🎨 Tajweed',
        isId
            ? 'Jelaskan hukum tajwid dan bacaan latin $surahName ayat $a'
            : 'Explain tajweed rules and transliteration of $surahName ayah $a',
        TafsirDepthMode.wajiz,
      ),
    ];

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 6, 14, 9),
      color: isDark
          ? const Color(0xFF10B981).withValues(alpha: 0.08)
          : const Color(0xFFECFDF5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            isId
                ? 'Sedang membaca: QS. $surahName ($s) : $a'
                : 'Active context: QS. $surahName ($s) : $a',
            style: TextStyle(
              color: isDark
                  ? const Color(0xFF6EE7B7)
                  : const Color(0xFF065F46),
              fontSize: 11.2,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: quickActions.map((item) {
                return Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(20),
                    onTap: () => _sendQuery(item.$2, overrideDepth: item.$3),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: isDark
                            ? Colors.white.withValues(alpha: 0.08)
                            : Colors.white,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: const Color(0xFF10B981)
                              .withValues(alpha: isDark ? 0.35 : 0.32),
                        ),
                      ),
                      child: Text(
                        item.$1,
                        style: TextStyle(
                          color: c.text,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyStarterView(ThemeColors c, bool isDark, bool isId) {
    final starters = isId
        ? const [
            'Jelaskan Ayat Kursi (Al-Baqarah 255)',
            'Hadits keutamaan membaca Al-Qur\'an',
            'Ayat penenang saat hati gelisah & sedih',
            'Ayat tentang sabar menghadapi ujian',
            'Ayat tentang rezeki & tawakal',
            'Ayat berbakti kepada orang tua',
            'HR. Bukhari 1',
          ]
        : const [
            'Explain Ayat Al-Kursi (2:255)',
            'Hadith on virtues of reciting the Quran',
            'Verses for anxiety and peace of heart',
            'Verses about patience during trials',
            'Verses about sustenance and tawakkul',
            'Honoring parents in the Quran',
            'HR. Bukhari 1',
          ];

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: isDark
                  ? const Color(0xFF10B981).withValues(alpha: 0.10)
                  : const Color(0xFFF0FDF4),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: const Color(0xFF10B981).withValues(alpha: 0.30),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.verified_user_rounded,
                      size: 18,
                      color: Color(0xFF10B981),
                    ),
                    const SizedBox(width: 7),
                    Text(
                      isId
                          ? 'Jaminan Akurasi & Adab Syariat'
                          : 'Accuracy & Islamic Ethics Guarantee',
                      style: TextStyle(
                        color: isDark
                            ? const Color(0xFF6EE7B7)
                            : const Color(0xFF065F46),
                        fontSize: 12.8,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  isId
                      ? '• Teks Arab & terjemahan diambil 100% langsung dari Mushaf resmi (AI dilarang mengarang ayat).\n'
                          '• Penjelasan bersumber dari Tafsir Kemenag RI & Ibnu Katsir, dilengkapi tombol "Lihat Naskah Asli".\n'
                          '• Dilengkapi Hadits Shahih Bukhari & Muslim terkait (dataset gadingnst/hadith-api) secara Offline & Online.\n'
                          '• Asisten ini adalah alat bantu telaah tafsir, bukan pengganti fatwa Ustadz/Ulama.'
                      : '• Arabic script & translation are rendered 100% from verified local Mushaf data.\n'
                          '• Grounded strictly on authentic Tafsir (Kemenag RI & Ibn Kathir) with original source inspection.\n'
                          '• Enriched with verbatim Sahih Bukhari & Muslim narrations (gadingnst/hadith-api) Offline & Online.\n'
                          '• Designed as a study aid, not a substitute for qualified Islamic scholars.',
                  style: TextStyle(
                    color: c.textSecondary,
                    fontSize: 12,
                    height: 1.48,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Text(
            isId ? 'Mulai Tanya Cepat:' : 'Quick Questions:',
            style: TextStyle(
              color: c.text,
              fontSize: 12.5,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: starters.map((q) {
              return InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () => _sendQuery(q),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: isDark
                        ? Colors.white.withValues(alpha: 0.06)
                        : Colors.black.withValues(alpha: 0.04),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: c.border.withValues(alpha: 0.35),
                    ),
                  ),
                  child: Text(
                    q,
                    style: TextStyle(
                      color: c.text,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
        ],
      ),
    );
  }

  Widget _buildThinkingBubble(ThemeColors c, bool isDark, bool isId) {
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(bottom: 12, right: 48),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        decoration: BoxDecoration(
          color: isDark
              ? Colors.white.withValues(alpha: 0.06)
              : Colors.black.withValues(alpha: 0.04),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 15,
              height: 15,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                valueColor: AlwaysStoppedAnimation<Color>(c.primary),
              ),
            ),
            const SizedBox(width: 10),
            Text(
              isId
                  ? 'Membuka Mushaf & menelaah kitab tafsir...'
                  : 'Checking verified Mushaf & authentic tafsir...',
              style: TextStyle(
                color: c.textSecondary,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMessageBubble(
    TafsirChatMessage msg,
    ThemeColors c,
    bool isDark,
    bool isId,
  ) {
    if (msg.isUser) {
      return Align(
        alignment: Alignment.centerRight,
        child: Container(
          margin: const EdgeInsets.only(bottom: 10, left: 48),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFF10B981), Color(0xFF059669)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: const BorderRadius.only(
              topLeft: Radius.circular(16),
              topRight: Radius.circular(16),
              bottomLeft: Radius.circular(16),
              bottomRight: Radius.circular(4),
            ),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF10B981).withValues(alpha: 0.22),
                blurRadius: 8,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Text(
            msg.text,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
              height: 1.4,
            ),
          ),
        ),
      );
    }

    // Assistant Grounded Message
    final (String originLabel, Color originColor, IconData originIcon) =
        switch (msg.origin) {
      TafsirAnswerOrigin.onlineStrictRag => (
          isId
              ? 'Strict RAG • Kemenag & Ibnu Katsir'
              : 'Strict RAG • Verified Tafsir',
          const Color(0xFFF59E0B),
          Icons.auto_awesome_rounded,
        ),
      TafsirAnswerOrigin.cachedOffline => (
          isId ? 'Cache Offline Terverifikasi' : 'Cached Verified Offline',
          const Color(0xFF0EA5E9),
          Icons.offline_pin_rounded,
        ),
      TafsirAnswerOrigin.offlineVerified => (
          isId
              ? 'Offline Terverifikasi • 0% Halusinasi'
              : 'Verified Offline • 0% Hallucination',
          const Color(0xFF10B981),
          Icons.verified_rounded,
        ),
    };

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: isDark
            ? Colors.white.withValues(alpha: 0.05)
            : Colors.black.withValues(alpha: 0.025),
        borderRadius: const BorderRadius.only(
          topLeft: Radius.circular(16),
          topRight: Radius.circular(16),
          bottomLeft: Radius.circular(4),
          bottomRight: Radius.circular(16),
        ),
        border: Border.all(
          color: c.border.withValues(alpha: isDark ? 0.28 : 0.22),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Origin transparency badge
          Row(
            children: [
              Icon(originIcon, size: 13.5, color: originColor),
              const SizedBox(width: 5),
              Text(
                originLabel,
                style: TextStyle(
                  color: originColor,
                  fontSize: 10.8,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),

          // Anti-Fatwa & Islamic Adab Guardrail Callout
          if (msg.hasFatwaGuardrail) ...[
            Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFFF59E0B)
                    .withValues(alpha: isDark ? 0.14 : 0.10),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: const Color(0xFFF59E0B).withValues(alpha: 0.45),
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(
                    Icons.shield_outlined,
                    size: 16,
                    color: Color(0xFFF59E0B),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      isId
                          ? 'Catatan Adab Syariat: Pertanyaan ini menyentuh ranah hukum fiqih/fatwa. Di bawah ini hanya rujukan ayat & tafsir secara netral; untuk ketetapan hukum kasus pribadi, mohon konsultasikan kepada Ustadz, Ulama, atau MUI setempat.'
                          : 'Islamic Ethics Notice: This topic touches personal fiqh/fatwa. Below is only a neutral Quran & tafsir reference; please consult a qualified scholar for personal rulings.',
                      style: TextStyle(
                        color: isDark
                            ? const Color(0xFFFDE68A)
                            : const Color(0xFF92400E),
                        fontSize: 11.3,
                        fontWeight: FontWeight.w600,
                        height: 1.4,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],

          // Assistant grounded text
          SelectableText(
            msg.text,
            style: TextStyle(
              color: c.text,
              fontSize: 13.3,
              height: 1.52,
            ),
          ),

          // Verified Mushaf Verse Cards (100% locally rendered, NEVER AI-written!)
          for (final card in msg.verses) ...[
            const SizedBox(height: 10),
            _buildVerifiedVerseCard(
              msg.id,
              card,
              showTajwid: msg.showTajwidDetails,
              c: c,
              isDark: isDark,
              isId: isId,
            ),
          ],

          // Related Authentic Hadith Cards (Visually separated Amber/Gold section below Quran cards)
          if (msg.hadiths.isNotEmpty) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                Icon(
                  Icons.history_edu_rounded,
                  size: 14.5,
                  color: isDark
                      ? const Color(0xFFFBBF24)
                      : const Color(0xFFB45309),
                ),
                const SizedBox(width: 5),
                Text(
                  msg.hadiths.every((h) => h.isSahihain)
                      ? (isId
                          ? 'Hadits Shahih Terkait'
                          : 'Related Sahih Hadiths')
                      : (isId ? 'Hadits Terkait' : 'Related Hadiths'),
                  style: TextStyle(
                    color: isDark
                        ? const Color(0xFFFBBF24)
                        : const Color(0xFFB45309),
                    fontSize: 11.4,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.2,
                  ),
                ),
              ],
            ),
            for (final hadith in msg.hadiths) ...[
              const SizedBox(height: 7),
              _buildRelatedHadithCard(
                msg.id,
                hadith,
                c: c,
                isDark: isDark,
                isId: isId,
              ),
            ],
          ],

          // Source pills
          if (msg.sources.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: msg.sources.map((src) {
                return Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: isDark
                        ? Colors.white.withValues(alpha: 0.06)
                        : Colors.black.withValues(alpha: 0.05),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    '📖 $src',
                    style: TextStyle(
                      color: c.textSecondary,
                      fontSize: 10.2,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                );
              }).toList(),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildVerifiedVerseCard(
    String msgId,
    TafsirVerseCard card, {
    required bool showTajwid,
    required ThemeColors c,
    required bool isDark,
    required bool isId,
  }) {
    final expandKey = '${msgId}_${card.referenceKey}';
    final isExpanded = _expandedRawTafsirs.contains(expandKey);
    final hasRawTafsir = (card.tafsirKemenag?.isNotEmpty ?? false) ||
        (card.tafsirIbnKathir?.isNotEmpty ?? false);

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF13222E) : Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: const Color(0xFF10B981).withValues(alpha: isDark ? 0.42 : 0.30),
          width: 1.0,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.25 : 0.05),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Verse Header + Jump to Mushaf button
          Row(
            children: [
              Expanded(
                child: Text(
                  '${card.displayRef} • ${card.surahNameAr}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: isDark
                        ? const Color(0xFFFBBF24)
                        : const Color(0xFF047857),
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: () => _jumpToMushaf(card.surah, card.ayah),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 4.5,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFF10B981)
                        .withValues(alpha: isDark ? 0.22 : 0.12),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: const Color(0xFF10B981).withValues(alpha: 0.45),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.auto_stories_rounded,
                        size: 13,
                        color: Color(0xFF10B981),
                      ),
                      const SizedBox(width: 4),
                      Text(
                        isId ? 'Buka Mushaf' : 'Open Mushaf',
                        style: const TextStyle(
                          color: Color(0xFF10B981),
                          fontSize: 10.8,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),

          // Verified Local Uthmani Arabic Text (HafsSmart PUA glyphs from recite_quran)
          if (card.arabicText.isNotEmpty) ...[
            const SizedBox(height: 10),
            Directionality(
              textDirection: TextDirection.rtl,
              child: SelectableText(
                card.arabicText,
                textAlign: TextAlign.right,
                style: TextStyle(
                  fontFamily: QuranTypography.quranWordsFont,
                  fontFamilyFallback: const ['AmiriQuran', 'Amiri'],
                  color: c.text,
                  fontSize: 24,
                  height: 2.0,
                ),
              ),
            ),
          ],

          // Official Kemenag / Quran.com Translation
          if (card.translation.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              '“${card.translation}”',
              style: TextStyle(
                color: c.textSecondary,
                fontSize: 12.2,
                fontStyle: FontStyle.italic,
                height: 1.48,
              ),
            ),
          ],

          // Optional Deterministic Tajweed Chips
          if (showTajwid && card.tajwidRules.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 5,
              runSpacing: 5,
              children: card.tajwidRules.map((r) {
                return Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: r.color.withValues(alpha: isDark ? 0.22 : 0.12),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: r.color.withValues(alpha: 0.45)),
                  ),
                  child: Text(
                    isId ? r.titleId : r.titleEn,
                    style: TextStyle(
                      color: r.color,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                );
              }).toList(),
            ),
          ],

          // Expandable Authentic Raw Tafsir Source Cross-Check
          if (hasRawTafsir) ...[
            const SizedBox(height: 8),
            InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () {
                HapticFeedback.selectionClick();
                setState(() {
                  if (isExpanded) {
                    _expandedRawTafsirs.remove(expandKey);
                  } else {
                    _expandedRawTafsirs.add(expandKey);
                  }
                });
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    Icon(
                      isExpanded
                          ? Icons.expand_less_rounded
                          : Icons.menu_book_rounded,
                      size: 15,
                      color: isDark
                          ? const Color(0xFFFBBF24)
                          : const Color(0xFFB45309),
                    ),
                    const SizedBox(width: 5),
                    Text(
                      isExpanded
                          ? (isId
                              ? 'Sembunyikan Naskah Tafsir Asli'
                              : 'Hide Original Tafsir Text')
                          : (isId
                              ? 'Lihat Naskah Tafsir Asli (Cross-Check)'
                              : 'View Original Tafsir Text'),
                      style: TextStyle(
                        color: isDark
                            ? const Color(0xFFFBBF24)
                            : const Color(0xFFB45309),
                        fontSize: 11.3,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (isExpanded) ...[
              const SizedBox(height: 6),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: isDark
                      ? Colors.black.withValues(alpha: 0.25)
                      : const Color(0xFFFFFBEB),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: const Color(0xFFF59E0B).withValues(alpha: 0.30),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (card.tafsirKemenag?.isNotEmpty == true) ...[
                      Text(
                        'Tafsir Kemenag RI',
                        style: TextStyle(
                          color: isDark
                              ? const Color(0xFFFDE68A)
                              : const Color(0xFF92400E),
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 4),
                      SelectableText(
                        card.tafsirKemenag!,
                        style: TextStyle(
                          color: c.text,
                          fontSize: 11.8,
                          height: 1.5,
                        ),
                      ),
                    ],
                    if (card.tafsirIbnKathir?.isNotEmpty == true) ...[
                      if (card.tafsirKemenag?.isNotEmpty == true)
                        const SizedBox(height: 10),
                      Text(
                        'Tafsir Ibnu Katsir',
                        style: TextStyle(
                          color: isDark
                              ? const Color(0xFFFDE68A)
                              : const Color(0xFF92400E),
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 4),
                      SelectableText(
                        card.tafsirIbnKathir!,
                        style: TextStyle(
                          color: c.text,
                          fontSize: 11.8,
                          height: 1.5,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }

  Widget _buildRelatedHadithCard(
    String msgId,
    RelatedHadithCard hadith, {
    required ThemeColors c,
    required bool isDark,
    required bool isId,
  }) {
    final expandKey = '${msgId}_h_${hadith.book}_${hadith.number}';
    final bool isLong =
        hadith.translationId.length > 340 || hadith.arab.length > 260;
    final bool isExpanded = !isLong || _expandedHadiths.contains(expandKey);
    final Color amberAccent =
        isDark ? const Color(0xFFFBBF24) : const Color(0xFFB45309);
    final Color gradeColor = hadith.isSahihain
        ? const Color(0xFF10B981)
        : const Color(0xFFF59E0B);

    final String shownTranslation = isExpanded
        ? hadith.translationId
        : '${hadith.translationId.substring(0, hadith.translationId.length.clamp(0, 260)).trimRight()}…';

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isDark
            ? const Color(0xFF1C1917).withValues(alpha: 0.72)
            : const Color(0xFFFFFBEB),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: const Color(0xFFF59E0B).withValues(alpha: isDark ? 0.42 : 0.36),
          width: 1.0,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.22 : 0.04),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Header: Book + Number & Transparent Grade Pill
          Row(
            children: [
              Expanded(
                child: Text(
                  hadith.displayRef,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: amberAccent,
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 3,
                ),
                decoration: BoxDecoration(
                  color: gradeColor.withValues(alpha: isDark ? 0.20 : 0.13),
                  borderRadius: BorderRadius.circular(9),
                  border: Border.all(
                    color: gradeColor.withValues(alpha: 0.48),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      hadith.isSahihain
                          ? Icons.verified_rounded
                          : Icons.info_outline_rounded,
                      size: 11.5,
                      color: gradeColor,
                    ),
                    const SizedBox(width: 3.5),
                    Text(
                      hadith.grade,
                      style: TextStyle(
                        color: gradeColor,
                        fontSize: 10.2,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),

          // Authentic Verbatim Arabic Matn (Standard Unicode Arabic -> full Amiri font)
          if (hadith.arab.isNotEmpty && isExpanded) ...[
            const SizedBox(height: 9),
            Directionality(
              textDirection: TextDirection.rtl,
              child: SelectableText(
                hadith.arab,
                textAlign: TextAlign.right,
                style: TextStyle(
                  fontFamily: 'Amiri',
                  fontFamilyFallback: const ['AmiriQuran', 'cairo'],
                  color: c.text,
                  fontSize: 19,
                  height: 1.9,
                ),
              ),
            ),
          ],

          // Authentic Verbatim Indonesian Translation
          if (shownTranslation.isNotEmpty) ...[
            const SizedBox(height: 8),
            SelectableText(
              '“$shownTranslation”',
              style: TextStyle(
                color: c.textSecondary,
                fontSize: 12.1,
                height: 1.5,
              ),
            ),
          ],

          // Expand / Collapse toggle for longer narrations
          if (isLong) ...[
            const SizedBox(height: 6),
            InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () {
                HapticFeedback.selectionClick();
                setState(() {
                  if (_expandedHadiths.contains(expandKey)) {
                    _expandedHadiths.remove(expandKey);
                  } else {
                    _expandedHadiths.add(expandKey);
                  }
                });
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      isExpanded
                          ? Icons.expand_less_rounded
                          : Icons.expand_more_rounded,
                      size: 15,
                      color: amberAccent,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      isExpanded
                          ? (isId ? 'Ringkas Hadits' : 'Collapse Hadith')
                          : (isId
                              ? 'Baca Matn Arab & Terjemahan Lengkap'
                              : 'Read Full Arabic Matn & Translation'),
                      style: TextStyle(
                        color: amberAccent,
                        fontSize: 11.2,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],

          // Transparent attribution footer
          const SizedBox(height: 6),
          Row(
            children: [
              Icon(
                hadith.isOfflineCurated
                    ? Icons.offline_pin_outlined
                    : Icons.cloud_done_outlined,
                size: 11.5,
                color: c.muted,
              ),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  hadith.isOfflineCurated
                      ? (isId
                          ? 'Offline Shahihain • gadingnst/hadith-api (MIT)'
                          : 'Offline Sahihain • gadingnst/hadith-api (MIT)')
                      : 'gadingnst/hadith-api (MIT)',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: c.muted,
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildComposerBar(ThemeColors c, bool isDark, bool isId) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
      decoration: BoxDecoration(
        color: c.surface,
        border: Border(
          top: BorderSide(color: c.border.withValues(alpha: 0.25)),
        ),
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 880),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Depth Selector Chips
              Row(
                children: [
                  _buildDepthChip(
                    mode: TafsirDepthMode.wajiz,
                    label: isId ? 'Wajiz (Ringkas)' : 'Concise',
                    c: c,
                    isDark: isDark,
                  ),
                  const SizedBox(width: 6),
                  _buildDepthChip(
                    mode: TafsirDepthMode.mendalam,
                    label: isId ? 'Mendalam (Ibnu Katsir)' : 'In-Depth',
                    c: c,
                    isDark: isDark,
                  ),
                  const SizedBox(width: 6),
                  _buildDepthChip(
                    mode: TafsirDepthMode.tadabbur,
                    label: isId ? 'Tadabbur' : 'Tadabbur',
                    c: c,
                    isDark: isDark,
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: Container(
                      decoration: BoxDecoration(
                        color: isDark
                            ? Colors.white.withValues(alpha: 0.06)
                            : Colors.black.withValues(alpha: 0.04),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: c.border.withValues(alpha: 0.35),
                        ),
                      ),
                      child: TextField(
                        controller: _inputCtrl,
                        focusNode: _focusNode,
                        textInputAction: TextInputAction.send,
                        minLines: 1,
                        maxLines: 3,
                        style: TextStyle(color: c.text, fontSize: 13.5),
                        decoration: InputDecoration(
                          hintText: isId
                              ? 'Tanya surah, ayat, tema, tajwid, atau hadits...'
                              : 'Ask about a verse, topic, tajweed, or hadith...',
                          hintStyle: TextStyle(
                            color: c.muted.withValues(alpha: 0.8),
                            fontSize: 13,
                          ),
                          border: InputBorder.none,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 13,
                            vertical: 10,
                          ),
                        ),
                        onSubmitted: (val) => _sendQuery(val),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Material(
                    color: _isThinking
                        ? c.muted.withValues(alpha: 0.3)
                        : const Color(0xFF10B981),
                    borderRadius: BorderRadius.circular(14),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap:
                          _isThinking ? null : () => _sendQuery(_inputCtrl.text),
                      child: const SizedBox(
                        width: 44,
                        height: 44,
                        child: Icon(
                          Icons.send_rounded,
                          color: Colors.white,
                          size: 20,
                        ),
                      ),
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

  Widget _buildDepthChip({
    required TafsirDepthMode mode,
    required String label,
    required ThemeColors c,
    required bool isDark,
  }) {
    final active = _depth == mode;
    return GestureDetector(
      onTap: () {
        HapticFeedback.selectionClick();
        setState(() => _depth = mode);
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        decoration: BoxDecoration(
          color: active
              ? const Color(0xFF10B981).withValues(alpha: isDark ? 0.22 : 0.14)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: active
                ? const Color(0xFF10B981)
                : c.border.withValues(alpha: 0.3),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: active
                ? (isDark ? const Color(0xFF34D399) : const Color(0xFF047857))
                : c.textSecondary,
            fontSize: 10.8,
            fontWeight: active ? FontWeight.w800 : FontWeight.w600,
          ),
        ),
      ),
    );
  }
}
