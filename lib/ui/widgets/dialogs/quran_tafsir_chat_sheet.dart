import 'dart:async';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../../../audio/practice_studio_screen.dart';
import '../../../audio/quran_audio_service.dart';
import '../../../core/app_state.dart';
import '../../../core/highlighting_controller.dart';
import '../../../core/islamic_companion_catalog.dart';
import '../../../core/prayer_flow_models.dart';
import '../../../core/quran_tafsir_chat_service.dart';
import '../../../core/related_hadith_service.dart';
import '../../../core/tv_cast_service.dart';
import '../../../core/voice_surah_command_service.dart';
import '../../../mushaf/mushaf_provider.dart';
import '../../hafiz_studio_screen.dart';
import 'quran_tafsir_chat_extras.dart';
import 'tv_cast_sheet.dart';

/// Hybrid Offline-First & Strict-RAG Muslim Pro AI Companion Full-Screen View.
///
/// Features:
/// - Multi-Turn Conversation Memory (up to 6 turns + verse context inheritance)
/// - Multi-Session History & Saved Kajian Bookmarks
/// - 5 Specialist Modes (Tafsir, Doa & Hati, Asbab & Kisah, Fiqih 4 Mazhab, Kultum 5m)
/// - 10 Daily Life Mood Chips + Verified Hisnul Muslim / Sunnah Dua Cards
/// - Deterministic Offline Zakat & Fidyah Calculator
/// - Voice-to-Chat Mic Dictation + 1-Tap Inline Audio Murottal on Verse Cards
/// - 1-Tap Deep Actions: Buka Mushaf, Hafalkan (Hafiz Studio), Latih Irama, Pasang Sholat, TV Cast
/// - Zero-Dependency Markdown Renderer + Smooth Streaming Typing Reveal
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
  AiChatPersonaMode _persona = AiChatPersonaMode.tafsir;
  bool _isThinking = false;
  bool _isVoiceListening = false;
  String? _latestAnimatedMessageId;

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
    if (_isVoiceListening) {
      unawaited(VoiceSurahCommandService.instance.stopListening());
    }
    _inputCtrl.dispose();
    _scrollCtrl.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  Future<void> _sendQuery(
    String text, {
    TafsirDepthMode? overrideDepth,
    AiChatPersonaMode? overridePersona,
  }) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty || _isThinking) return;
    HapticFeedback.selectionClick();
    _inputCtrl.clear();
    if (overrideDepth != null || overridePersona != null) {
      setState(() {
        if (overrideDepth != null) _depth = overrideDepth;
        if (overridePersona != null) _persona = overridePersona;
      });
    }
    setState(() => _isThinking = true);
    _scrollToBottom();

    try {
      final reply = await QuranTafsirChatService.instance.askQuestion(
        trimmed,
        contextSurah: widget.contextSurah,
        contextAyah: widget.contextAyah,
        depth: overrideDepth ?? _depth,
        persona: overridePersona ?? _persona,
      );
      if (mounted) {
        _latestAnimatedMessageId = reply.id;
      }
    } finally {
      if (mounted) {
        setState(() => _isThinking = false);
        _scrollToBottom();
      }
    }
  }

  Future<void> _toggleVoiceInput(bool isId) async {
    final voiceSvc = VoiceSurahCommandService.instance;
    if (_isVoiceListening) {
      await voiceSvc.stopListening();
      if (mounted) setState(() => _isVoiceListening = false);
      return;
    }

    if (!voiceSvc.hasDirectSpeechApi) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isId
                ? 'Dikte suara tersedia di Android & Chrome/Safari. Silakan ketik pertanyaan Anda.'
                : 'Voice dictation is available on Android & supported browsers.',
          ),
          duration: const Duration(seconds: 3),
        ),
      );
      return;
    }

    HapticFeedback.mediumImpact();
    setState(() => _isVoiceListening = true);
    final started = await voiceSvc.startListening(
      locale: isId ? 'id-ID' : 'en-US',
      onFinalRawText: (rawText) {
        if (!mounted) return;
        setState(() => _isVoiceListening = false);
        final cleaned = rawText.trim();
        if (cleaned.isNotEmpty) {
          _inputCtrl.text = cleaned;
          unawaited(_sendQuery(cleaned));
        }
      },
    );
    if (!started && mounted) {
      setState(() => _isVoiceListening = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isId
                ? 'Gagal memulai mikrofon. Pastikan izin mikrofon aktif.'
                : 'Could not start microphone. Please grant mic permission.',
          ),
          duration: const Duration(seconds: 2),
        ),
      );
    }
  }

  void _openZakatCalculator() {
    HapticFeedback.selectionClick();
    unawaited(
      ZakatCalculatorBottomSheet.show(
        context,
        onSubmitResult: (result, promptLabel) async {
          setState(() => _persona = AiChatPersonaMode.fiqihIbadah);
          final reply = await QuranTafsirChatService.instance
              .postInteractiveZakatResult(result, promptLabel: promptLabel);
          if (mounted) {
            setState(() => _latestAnimatedMessageId = reply.id);
            _scrollToBottom();
          }
        },
      ),
    );
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollCtrl.hasClients) return;
      _scrollCtrl.animateTo(
        _scrollCtrl.position.maxScrollExtent + 180,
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

  void _openInHafizStudio(int surah, int ayah) {
    HapticFeedback.mediumImpact();
    final ctrl = AppState.instance.highlightingController;
    if (ctrl == null) {
      _jumpToMushaf(surah, ayah);
      return;
    }
    final maxA = QuranMetadata.getAyahCount(surah);
    final endA = (ayah + 2).clamp(ayah, maxA);
    unawaited(
      HafizStudioScreen.show(
        context,
        controller: ctrl,
        initialTabIndex: HafizStudioScreen.tabPractice,
        initialTikrarBlock: (surah, ayah, endA),
      ),
    );
  }

  void _openInPracticeStudio(int surah, int ayah) {
    HapticFeedback.mediumImpact();
    unawaited(
      Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (_) => PracticeStudioScreen(
            initialSurah: surah,
            initialAyah: ayah,
          ),
        ),
      ),
    );
  }

  Future<void> _assignToPrayerRakaat(int surah, int ayah, bool isId) async {
    HapticFeedback.mediumImpact();
    final app = AppState.instance;
    final maxA = QuranMetadata.getAyahCount(surah);
    final endA = (ayah + 4).clamp(ayah, maxA);
    final cfg = app.prayerFlowConfig;
    final updatedRakaats = List<RakaatConfig>.from(cfg.rakaats);
    final newR1 = RakaatConfig(
      includeFatihah: true,
      hasSurah: true,
      surahNumber: surah,
      startAyah: ayah,
      endAyah: endA,
      showBasmalah: ayah == 1 && surah != 1 && surah != 9,
    );
    if (updatedRakaats.isEmpty) {
      updatedRakaats.add(newR1);
    } else {
      updatedRakaats[0] = newR1;
    }
    await app.setPrayerFlowConfig(
      cfg.copyWith(enabled: true, rakaats: updatedRakaats),
    );
    if (!mounted) return;
    final name = QuranMetadata.getSurahNameEnglish(surah);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          isId
              ? 'QS. $name ($surah:$ayah–$endA) dipasang ke Rakaat 1 Mode Sholat!'
              : 'QS. $name ($surah:$ayah–$endA) loaded into Prayer Mode Rakaat 1!',
        ),
        duration: const Duration(seconds: 3),
      ),
    );
  }

  void _toggleInlineAudio(int surah, int ayah) {
    HapticFeedback.selectionClick();
    final audio = QuranAudioService.instance;
    final isThisPlaying =
        audio.isPlaying && audio.activeSurah == surah && audio.activeAyah == ayah;
    if (isThisPlaying) {
      unawaited(audio.stop());
    } else {
      unawaited(audio.play(surah: surah, ayah: ayah, continuous: false));
    }
  }

  void _castReplyToTv(TafsirChatMessage msg, List<TafsirChatMessage> all, bool isId) {
    HapticFeedback.selectionClick();
    final tv = TvCastService.instance;
    if (!tv.isConnected) {
      unawaited(TvCastSheet.show(context));
      return;
    }
    String q = '';
    final idx = all.indexWhere((m) => m.id == msg.id);
    if (idx > 0) {
      for (int i = idx - 1; i >= 0; i--) {
        if (all[i].isUser) {
          q = all[i].text;
          break;
        }
      }
    }
    tv.broadcastTafsirChat(question: q, reply: msg);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          isId ? 'Kajian ditampilkan ke layar TV Cast!' : 'Sent to TV Cast screen!',
        ),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final app = AppState.instance;
    final c = app.colors;
    final isDark = app.isDarkMode;
    final isId = !app.isEnglish;
    final isCompact = MediaQuery.sizeOf(context).width < 430;
    final hPad = isCompact ? 11.0 : 16.0;

    return Scaffold(
      backgroundColor: c.surface,
      resizeToAvoidBottomInset: true,
      body: SafeArea(
        child: Column(
          children: [
            _buildHeader(c, isDark, isId, isCompact: isCompact),
            if (widget.contextSurah != null && widget.contextAyah != null)
              _buildActiveAyahContextStrip(c, isDark, isId),
            Divider(height: 1, color: c.border.withValues(alpha: 0.25)),
            Expanded(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 880),
                  child: ValueListenableBuilder<List<TafsirChatMessage>>(
                    valueListenable:
                        QuranTafsirChatService.instance.messagesNotifier,
                    builder: (context, messages, _) {
                      if (messages.isEmpty && !_isThinking) {
                        return _buildEmptyStarterView(c, isDark, isId, hPad: hPad);
                      }
                      return ListView.builder(
                        controller: _scrollCtrl,
                        padding: EdgeInsets.fromLTRB(hPad, 12, hPad, 16),
                        itemCount: messages.length + (_isThinking ? 1 : 0),
                        itemBuilder: (context, idx) {
                          if (idx >= messages.length) {
                            return _buildThinkingBubble(c, isDark, isId);
                          }
                          final isLastAssistant = !messages[idx].isUser &&
                              idx == messages.length - 1;
                          return _buildMessageBubble(
                            messages[idx],
                            allMessages: messages,
                            isLatestAssistant: isLastAssistant,
                            c: c,
                            isDark: isDark,
                            isId: isId,
                            isCompact: isCompact,
                          );
                        },
                      );
                    },
                  ),
                ),
              ),
            ),
            if (_isVoiceListening) _buildVoiceListeningBanner(c, isDark, isId),
            _buildComposerBar(c, isDark, isId, isCompact: isCompact),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader(
    ThemeColors c,
    bool isDark,
    bool isId, {
    required bool isCompact,
  }) {
    final btnConstraints = BoxConstraints.tightFor(
      width: isCompact ? 34 : 38,
      height: isCompact ? 34 : 38,
    );
    return Padding(
      padding: EdgeInsets.fromLTRB(isCompact ? 4 : 6, 6, isCompact ? 6 : 8, 6),
      child: Row(
        children: [
          IconButton(
            tooltip: isId ? 'Kembali' : 'Back',
            icon: Icon(Icons.arrow_back_rounded, size: 21, color: c.text),
            padding: EdgeInsets.zero,
            constraints: btnConstraints,
            visualDensity: VisualDensity.compact,
            onPressed: () => Navigator.of(context).pop(),
          ),
          const SizedBox(width: 2),
          Container(
            width: isCompact ? 31 : 34,
            height: isCompact ? 31 : 34,
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFF10B981), Color(0xFF047857)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(10),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF10B981).withValues(alpha: 0.28),
                  blurRadius: 8,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: Icon(
              Icons.auto_awesome_rounded,
              color: Colors.white,
              size: isCompact ? 17.5 : 19,
            ),
          ),
          SizedBox(width: isCompact ? 7 : 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isId ? 'AI Pendamping Islami' : 'Islamic AI Companion',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: c.text,
                    fontSize: isCompact ? 14.2 : 15,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 1),
                Row(
                  children: [
                    Container(
                      width: 6,
                      height: 6,
                      decoration: const BoxDecoration(
                        color: Color(0xFF10B981),
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 5),
                    Flexible(
                      child: Text(
                        isId
                            ? '0% Halusinasi • ${_persona.label(isId: true)}'
                            : '0% Hallucination • ${_persona.label(isId: false)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: isDark
                              ? const Color(0xFF34D399)
                              : const Color(0xFF047857),
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: isId ? 'Kalkulator Zakat & Fidyah' : 'Zakat Calculator',
            icon: Icon(Icons.calculate_outlined, size: 19.5, color: c.muted),
            padding: EdgeInsets.zero,
            constraints: btnConstraints,
            visualDensity: VisualDensity.compact,
            onPressed: _openZakatCalculator,
          ),
          IconButton(
            tooltip: isId ? 'Riwayat & Tersimpan' : 'History & Saved',
            icon: Icon(Icons.history_rounded, size: 19.5, color: c.muted),
            padding: EdgeInsets.zero,
            constraints: btnConstraints,
            visualDensity: VisualDensity.compact,
            onPressed: () {
              HapticFeedback.selectionClick();
              unawaited(
                ChatHistoryAndBookmarksSheet.show(
                  context,
                  onSessionChanged: () {
                    if (mounted) setState(() => _latestAnimatedMessageId = null);
                  },
                ),
              );
            },
          ),
          IconButton(
            tooltip: isId ? 'Percakapan Baru' : 'New Chat',
            icon: const Icon(
              Icons.add_comment_outlined,
              size: 19.5,
              color: Color(0xFF10B981),
            ),
            padding: EdgeInsets.zero,
            constraints: btnConstraints,
            visualDensity: VisualDensity.compact,
            onPressed: () async {
              HapticFeedback.selectionClick();
              await QuranTafsirChatService.instance
                  .startNewSession(persona: _persona);
              if (mounted) {
                setState(() => _latestAnimatedMessageId = null);
              }
            },
          ),
        ],
      ),
    );
  }

  Widget _buildActiveAyahContextStrip(ThemeColors c, bool isDark, bool isId) {
    final s = widget.contextSurah!;
    final a = widget.contextAyah!;
    final surahName = QuranMetadata.getSurahNameEnglish(s);

    final quickActions = <(String label, String prompt, TafsirDepthMode mode, AiChatPersonaMode p)>[
      (
        isId ? '📖 Ringkas' : '📖 Summary',
        isId
            ? 'Jelaskan tafsir ringkas $surahName ayat $a'
            : 'Explain concise tafsir of $surahName ayah $a',
        TafsirDepthMode.wajiz,
        AiChatPersonaMode.tafsir,
      ),
      (
        isId ? '📚 Ibnu Katsir' : '📚 Ibn Kathir',
        isId
            ? 'Jelaskan tafsir mendalam dan Ibnu Katsir $surahName ayat $a'
            : 'Explain in-depth Ibn Kathir tafsir of $surahName ayah $a',
        TafsirDepthMode.mendalam,
        AiChatPersonaMode.tafsir,
      ),
      (
        isId ? '📜 Asbabun Nuzul' : '📜 Context',
        isId
            ? 'Apa asbabun nuzul dan konteks turunnya $surahName ayat $a?'
            : 'What is the revelation context (Asbabun Nuzul) of $surahName ayah $a?',
        TafsirDepthMode.mendalam,
        AiChatPersonaMode.asbabKisah,
      ),
      (
        isId ? '🎤 Kultum 5m' : '🎤 5m Talk',
        isId
            ? 'Buatkan kerangka kultum 5 menit dari $surahName ayat $a'
            : 'Create a 5-minute reminder outline from $surahName ayah $a',
        TafsirDepthMode.tadabbur,
        AiChatPersonaMode.kultum,
      ),
      (
        isId ? '🎨 Tajwid & Latin' : '🎨 Tajweed',
        isId
            ? 'Jelaskan hukum tajwid dan bacaan latin $surahName ayat $a'
            : 'Explain tajweed rules and transliteration of $surahName ayah $a',
        TafsirDepthMode.wajiz,
        AiChatPersonaMode.tafsir,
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
                    onTap: () => _sendQuery(
                      item.$2,
                      overrideDepth: item.$3,
                      overridePersona: item.$4,
                    ),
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
                          fontSize: 11.4,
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

  Widget _buildEmptyStarterView(
    ThemeColors c,
    bool isDark,
    bool isId, {
    double hPad = 16,
  }) {
    final starters = isId
        ? const [
            'Jelaskan Ayat Kursi & Asbabun Nuzulnya',
            'Sholat jamak qashar safar menurut 4 mazhab',
            'Hitung zakat penghasilan 12 juta per bulan',
            'Buatkan kultum 5 menit tentang sabar & syukur',
            'Kisah Ashabul Kahfi & doa keteguhan iman',
            'Hadits keutamaan membaca Al-Qur\'an (HR. Bukhari)',
          ]
        : const [
            'Explain Ayat Al-Kursi & its context',
            'Travel prayer (Jamak & Qashar) in 4 madhhabs',
            'Calculate monthly income Zakat',
            'Create a 5-min reminder on patience & gratitude',
            'Story of the Companions of the Cave (Al-Kahf)',
            'Authentic Hadith on virtues of reciting Quran',
          ];

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(hPad, 14, hPad, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Mood / Daily Life Companion Strip (Muslim Pro Style)
          Row(
            children: [
              const Icon(Icons.favorite_rounded,
                  size: 16, color: Color(0xFF10B981)),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  isId
                      ? 'Bagaimana Perasaanmu Hari Ini? (Ayat & Doa Shahih)'
                      : 'How Are You Feeling Today? (Quran & Authentic Dua)',
                  style: TextStyle(
                    color: c.text,
                    fontSize: 12.6,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 9),
          Wrap(
            spacing: 7,
            runSpacing: 7,
            children: IslamicCompanionCatalog.moodEntries.map((mood) {
              return InkWell(
                borderRadius: BorderRadius.circular(20),
                onTap: () => _sendQuery(
                  isId
                      ? 'Hati saya sedang ${mood.labelId.toLowerCase()}, ayat Al-Qur\'an dan doa shahih apa yang menenangkan?'
                      : 'I am feeling ${mood.labelEn.toLowerCase()}, what Quran verses and authentic dua can help?',
                  overridePersona: AiChatPersonaMode.doaDzikir,
                ),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 11,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: isDark
                        ? const Color(0xFF10B981).withValues(alpha: 0.12)
                        : const Color(0xFFECFDF5),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: const Color(0xFF10B981)
                          .withValues(alpha: isDark ? 0.38 : 0.30),
                    ),
                  ),
                  child: Text(
                    '${mood.emoji} ${isId ? mood.labelId : mood.labelEn}',
                    style: TextStyle(
                      color: c.text,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
          const SizedBox(height: 16),

          // Quick Utility Card (Zakat Calculator + Specialist Modes)
          InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: _openZakatCalculator,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: isDark
                      ? [
                          const Color(0xFF064E3B).withValues(alpha: 0.55),
                          const Color(0xFF0F172A),
                        ]
                      : [
                          const Color(0xFFD1FAE5),
                          const Color(0xFFECFDF5),
                        ],
                ),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: const Color(0xFF10B981).withValues(alpha: 0.42),
                ),
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: const Color(0xFF10B981).withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(
                      Icons.calculate_rounded,
                      color: Color(0xFF10B981),
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isId
                              ? 'Kalkulator Zakat Maal, Penghasilan, Fitrah & Fidyah'
                              : 'Offline Zakat Maal, Income, Fitrah & Fidyah Calculator',
                          style: TextStyle(
                            color: c.text,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          isId
                              ? 'Hitung instan 100% offline dengan dalil Al-Qur\'an & perbandingan 4 mazhab'
                              : 'Instant offline calculation with verified Quranic evidence',
                          style: TextStyle(
                            color: c.textSecondary,
                            fontSize: 11.2,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(Icons.chevron_right_rounded, color: c.muted),
                ],
              ),
            ),
          ),

          const SizedBox(height: 16),
          Text(
            isId ? 'Mulai Kajian Cepat:' : 'Quick Study Prompts:',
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

          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(13),
            decoration: BoxDecoration(
              color: isDark
                  ? Colors.white.withValues(alpha: 0.04)
                  : const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: c.border.withValues(alpha: 0.3),
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(
                  Icons.verified_user_rounded,
                  size: 17,
                  color: Color(0xFF10B981),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    isId
                        ? 'Jaminan Syariat mi-qro: Ayat Al-Qur\'an, Doa Hisnul Muslim, dan Hadits Shahih diambil 100% dari database terverifikasi (0% karangan AI). Multi-turn memory aktif dalam tiap sesi, namun bukan pengganti fatwa Ustadz/Ulama.'
                        : 'mi-qro Accuracy Guarantee: Quran verses, Hisnul Muslim duas & Sahih Hadiths are 100% locally verified (0% AI fabrication). Designed as a study companion, not a substitute for qualified scholars.',
                    style: TextStyle(
                      color: c.textSecondary,
                      fontSize: 11.4,
                      height: 1.45,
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
            Flexible(
              child: Text(
                isId
                    ? 'Menelaah Mushaf, Tafsir & Hadits Shahih...'
                    : 'Consulting verified Mushaf, Tafsir & Hadiths...',
                style: TextStyle(
                  color: c.textSecondary,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMessageBubble(
    TafsirChatMessage msg, {
    required List<TafsirChatMessage> allMessages,
    required bool isLatestAssistant,
    required ThemeColors c,
    required bool isDark,
    required bool isId,
    bool isCompact = false,
  }) {
    if (msg.isUser) {
      return Align(
        alignment: Alignment.centerRight,
        child: Container(
          margin: EdgeInsets.only(bottom: 10, left: isCompact ? 32 : 48),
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

    final shouldAnimate = msg.id == _latestAnimatedMessageId;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          margin: const EdgeInsets.only(bottom: 8),
          padding: EdgeInsets.all(isCompact ? 11 : 13),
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
              // Origin + Persona Badge Row
              Row(
                children: [
                  Icon(originIcon, size: 13.5, color: originColor),
                  const SizedBox(width: 5),
                  Expanded(
                    child: Text(
                      originLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: originColor,
                        fontSize: 10.7,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                    decoration: BoxDecoration(
                      color: isDark
                          ? Colors.white.withValues(alpha: 0.08)
                          : Colors.black.withValues(alpha: 0.06),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      msg.persona.label(isId: isId),
                      style: TextStyle(
                        color: c.textSecondary,
                        fontSize: 9.8,
                        fontWeight: FontWeight.w700,
                      ),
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
                              ? 'Catatan Adab Syariat: Ini adalah rujukan ilmiah/perbandingan 4 mazhab yang netral, bukan fatwa pribadi. Untuk ketetapan hukum kasus khusus, konsultasikan kepada Ustadz/Ulama/MUI.'
                              : 'Islamic Ethics Notice: This is a neutral scholarly reference, not a personal fatwa. Please consult a qualified scholar for personal rulings.',
                          style: TextStyle(
                            color: isDark
                                ? const Color(0xFFFDE68A)
                                : const Color(0xFF92400E),
                            fontSize: 11.2,
                            fontWeight: FontWeight.w600,
                            height: 1.4,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],

              // Rich Markdown + Smooth Streaming Typing Reveal
              AiChatMarkdownText(
                key: ValueKey('md_${msg.id}'),
                text: msg.text,
                colors: c,
                isDark: isDark,
                animateReveal: shouldAnimate,
                onRevealProgress: shouldAnimate
                    ? () {
                        if (_latestAnimatedMessageId == msg.id) {
                          _latestAnimatedMessageId = null;
                        }
                      }
                    : null,
              ),

              // Deterministic Zakat / Fidyah Result Card (if present)
              if (msg.zakatCalc != null) ...[
                const SizedBox(height: 10),
                ZakatCalcResultCardWidget(
                  card: msg.zakatCalc!,
                  colors: c,
                  isDark: isDark,
                  isId: isId,
                  onRecalculate: _openZakatCalculator,
                ),
              ],

              // Verified Mushaf Verse Cards (100% locally rendered + 1-Tap Audio & Study Actions!)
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

              // Authentic Hisnul Muslim / Sunnah Dua Cards
              if (msg.duas.isNotEmpty) ...[
                const SizedBox(height: 12),
                Row(
                  children: [
                    Icon(
                      Icons.volunteer_activism_rounded,
                      size: 14.5,
                      color: isDark
                          ? const Color(0xFF38BDF8)
                          : const Color(0xFF0369A1),
                    ),
                    const SizedBox(width: 5),
                    Expanded(
                      child: Text(
                        isId
                            ? 'Doa Ma\'tsur Terverifikasi (Hisnul Muslim)'
                            : 'Verified Prophetic Duas (Hisnul Muslim)',
                        style: TextStyle(
                          color: isDark
                              ? const Color(0xFF38BDF8)
                              : const Color(0xFF0369A1),
                          fontSize: 11.4,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
                for (final dua in msg.duas) ...[
                  const SizedBox(height: 7),
                  AuthenticDuaCardWidget(
                    dua: dua,
                    colors: c,
                    isDark: isDark,
                    isId: isId,
                  ),
                ],
              ],

              // Related Authentic Hadith Cards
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
                    Expanded(
                      child: Text(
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
                          fontSize: 10.1,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ],

              // Message Action Toolbar: Copy, Share, Bookmark, TV Cast
              const SizedBox(height: 8),
              Divider(height: 1, color: c.border.withValues(alpha: 0.18)),
              const SizedBox(height: 6),
              _buildMessageActionToolbar(msg, allMessages, c, isDark, isId),
            ],
          ),
        ),

        // Smart Contextual Follow-Up Chips below latest assistant reply
        if (isLatestAssistant && msg.followUpSuggestions.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: msg.followUpSuggestions.map((followUp) {
                return InkWell(
                  borderRadius: BorderRadius.circular(18),
                  onTap: () => _sendQuery(followUp),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: isDark
                          ? const Color(0xFF10B981).withValues(alpha: 0.12)
                          : const Color(0xFFECFDF5),
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(
                        color: const Color(0xFF10B981)
                            .withValues(alpha: isDark ? 0.36 : 0.30),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.subdirectory_arrow_right_rounded,
                          size: 13.5,
                          color: Color(0xFF10B981),
                        ),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            followUp,
                            style: TextStyle(
                              color: isDark
                                  ? const Color(0xFF6EE7B7)
                                  : const Color(0xFF065F46),
                              fontSize: 11.4,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
        ] else
          const SizedBox(height: 6),
      ],
    );
  }

  Widget _buildMessageActionToolbar(
    TafsirChatMessage msg,
    List<TafsirChatMessage> allMessages,
    ThemeColors c,
    bool isDark,
    bool isId,
  ) {
    final svc = QuranTafsirChatService.instance;
    return ValueListenableBuilder<List<TafsirChatMessage>>(
      valueListenable: svc.bookmarkedMessagesNotifier,
      builder: (context, _, __) {
        final saved = svc.isMessageBookmarked(msg.id);
        return Wrap(
          spacing: 4,
          runSpacing: 4,
          children: [
            _actionPill(
              icon: Icons.copy_rounded,
              label: isId ? 'Salin' : 'Copy',
              color: c.muted,
              onTap: () {
                HapticFeedback.selectionClick();
                final formatted = QuranTafsirChatService.formatMessageForShare(
                  msg,
                  isId: isId,
                );
                Clipboard.setData(ClipboardData(text: formatted));
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      isId ? 'Kajian disalin ke clipboard' : 'Copied to clipboard',
                    ),
                    duration: const Duration(seconds: 2),
                  ),
                );
              },
            ),
            _actionPill(
              icon: Icons.share_rounded,
              label: isId ? 'Bagikan' : 'Share',
              color: c.muted,
              onTap: () {
                HapticFeedback.selectionClick();
                final formatted = QuranTafsirChatService.formatMessageForShare(
                  msg,
                  isId: isId,
                );
                unawaited(
                  SharePlus.instance.share(ShareParams(text: formatted)),
                );
              },
            ),
            _actionPill(
              icon: saved ? Icons.bookmark_rounded : Icons.bookmark_border_rounded,
              label: saved
                  ? (isId ? 'Tersimpan' : 'Saved')
                  : (isId ? 'Simpan' : 'Save'),
              color: saved ? const Color(0xFFF59E0B) : c.muted,
              onTap: () async {
                HapticFeedback.selectionClick();
                final nowSaved = await svc.toggleBookmarkMessage(msg);
                if (!context.mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      nowSaved
                          ? (isId
                              ? 'Disimpan ke Kajian Tersimpan ⭐'
                              : 'Saved to Bookmarks ⭐')
                          : (isId
                              ? 'Dihapus dari Kajian Tersimpan'
                              : 'Removed from Bookmarks'),
                    ),
                    duration: const Duration(seconds: 2),
                  ),
                );
              },
            ),
            _actionPill(
              icon: Icons.cast_rounded,
              label: 'TV Cast',
              color: TvCastService.instance.isConnected
                  ? const Color(0xFF10B981)
                  : c.muted,
              onTap: () => _castReplyToTv(msg, allMessages, isId),
            ),
          ],
        );
      },
    );
  }

  Widget _actionPill({
    required IconData icon,
    required String label,
    required Color color,
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: color),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                color: color,
                fontSize: 11,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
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
        (card.tafsirIbnKathir?.isNotEmpty ?? false) ||
        (card.tafsirSecondary?.isNotEmpty ?? false) ||
        (card.asbabunNuzul?.isNotEmpty ?? false);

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
          // Verse Header + 1-Tap Audio Play + Buka Mushaf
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
              // 1-Tap Inline Audio Murottal Button
              ValueListenableBuilder<int>(
                valueListenable:
                    QuranAudioService.instance.audioEventRevisionNotifier,
                builder: (_, __, ___) {
                  final audio = QuranAudioService.instance;
                  final playing = audio.isPlaying &&
                      audio.activeSurah == card.surah &&
                      audio.activeAyah == card.ayah;
                  return InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: () => _toggleInlineAudio(card.surah, card.ayah),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4.5,
                      ),
                      decoration: BoxDecoration(
                        color: playing
                            ? const Color(0xFF10B981)
                            : const Color(0xFF0EA5E9)
                                .withValues(alpha: isDark ? 0.22 : 0.12),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: playing
                              ? const Color(0xFF10B981)
                              : const Color(0xFF0EA5E9).withValues(alpha: 0.45),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            playing
                                ? Icons.stop_rounded
                                : Icons.volume_up_rounded,
                            size: 13.5,
                            color: playing
                                ? Colors.white
                                : const Color(0xFF0EA5E9),
                          ),
                          const SizedBox(width: 3),
                          Text(
                            playing
                                ? (isId ? 'Stop' : 'Stop')
                                : (isId ? 'Putar' : 'Play'),
                            style: TextStyle(
                              color: playing
                                  ? Colors.white
                                  : const Color(0xFF0EA5E9),
                              fontSize: 10.6,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ],
          ),

          // Verified Local Uthmani Arabic Text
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

          // Official Translation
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

          // Actionable 1-Tap mi-qro Integration Row (Buka Mushaf • Hafalkan • Latih Irama • Pasang Sholat)
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              _verseShortcutChip(
                icon: Icons.auto_stories_rounded,
                label: isId ? 'Buka Mushaf' : 'Mushaf',
                color: const Color(0xFF10B981),
                isDark: isDark,
                onTap: () => _jumpToMushaf(card.surah, card.ayah),
              ),
              _verseShortcutChip(
                icon: Icons.star_rounded,
                label: isId ? 'Hafalkan' : 'Memorize',
                color: const Color(0xFFEAB308),
                isDark: isDark,
                onTap: () => _openInHafizStudio(card.surah, card.ayah),
              ),
              _verseShortcutChip(
                icon: Icons.graphic_eq_rounded,
                label: isId ? 'Latih Irama' : 'Maqam',
                color: const Color(0xFF8B5CF6),
                isDark: isDark,
                onTap: () => _openInPracticeStudio(card.surah, card.ayah),
              ),
              _verseShortcutChip(
                icon: Icons.mosque_rounded,
                label: isId ? 'Pasang Sholat' : 'Prayer R1',
                color: const Color(0xFF0EA5E9),
                isDark: isDark,
                onTap: () => unawaited(
                  _assignToPrayerRakaat(card.surah, card.ayah, isId),
                ),
              ),
            ],
          ),

          // Expandable Authentic Raw Tafsir & Asbabun Nuzul Cross-Check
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
                    Expanded(
                      child: Text(
                        isExpanded
                            ? (isId
                                ? 'Sembunyikan Naskah Tafsir Asli'
                                : 'Hide Original Tafsir Text')
                            : (isId
                                ? 'Lihat Tafsir Asli & Asbabun Nuzul (Cross-Check)'
                                : 'View Original Tafsir & Context'),
                        style: TextStyle(
                          color: isDark
                              ? const Color(0xFFFBBF24)
                              : const Color(0xFFB45309),
                          fontSize: 11.3,
                          fontWeight: FontWeight.w700,
                        ),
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
                    if (card.asbabunNuzul?.isNotEmpty == true) ...[
                      Text(
                        'Asbabun Nuzul / Konteks Riwayat',
                        style: TextStyle(
                          color: isDark
                              ? const Color(0xFF6EE7B7)
                              : const Color(0xFF065F46),
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 4),
                      SelectableText(
                        card.asbabunNuzul!,
                        style: TextStyle(
                          color: c.text,
                          fontSize: 11.8,
                          height: 1.5,
                        ),
                      ),
                      const SizedBox(height: 10),
                    ],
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
                    if (card.tafsirSecondary?.isNotEmpty == true) ...[
                      const SizedBox(height: 10),
                      Text(
                        card.tafsirSecondaryLabel ?? 'Tafsir Al-Muyassar',
                        style: TextStyle(
                          color: isDark
                              ? const Color(0xFFFDE68A)
                              : const Color(0xFF92400E),
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Directionality(
                        textDirection: TextDirection.rtl,
                        child: SelectableText(
                          card.tafsirSecondary!,
                          textAlign: TextAlign.right,
                          style: TextStyle(
                            fontFamily: 'Amiri',
                            color: c.text,
                            fontSize: 15,
                            height: 1.75,
                          ),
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

  Widget _verseShortcutChip({
    required IconData icon,
    required String label,
    required Color color,
    required bool isDark,
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8.5, vertical: 4.5),
        decoration: BoxDecoration(
          color: color.withValues(alpha: isDark ? 0.18 : 0.11),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: color.withValues(alpha: 0.4)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 12.5, color: color),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                color: color,
                fontSize: 10.6,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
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
                    Flexible(
                      child: Text(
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
                    ),
                  ],
                ),
              ),
            ),
          ],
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

  Widget _buildVoiceListeningBanner(ThemeColors c, bool isDark, bool isId) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      color: const Color(0xFFEF4444).withValues(alpha: isDark ? 0.18 : 0.10),
      child: Row(
        children: [
          const Icon(Icons.mic_rounded, size: 17, color: Color(0xFFEF4444)),
          const SizedBox(width: 8),
          Expanded(
            child: ValueListenableBuilder<String>(
              valueListenable: VoiceSurahCommandService.instance.partialTextNotifier,
              builder: (_, partial, __) {
                return Text(
                  partial.isNotEmpty
                      ? partial
                      : (isId
                          ? 'Mendengarkan... ucapkan pertanyaan Anda'
                          : 'Listening... speak your question'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: c.text,
                    fontSize: 12.2,
                    fontWeight: FontWeight.w700,
                  ),
                );
              },
            ),
          ),
          TextButton(
            onPressed: () => unawaited(_toggleVoiceInput(isId)),
            child: Text(
              isId ? 'Batal' : 'Cancel',
              style: const TextStyle(
                color: Color(0xFFEF4444),
                fontSize: 11.5,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildComposerBar(
    ThemeColors c,
    bool isDark,
    bool isId, {
    bool isCompact = false,
  }) {
    return Container(
      width: double.infinity,
      padding: EdgeInsets.fromLTRB(
        isCompact ? 10 : 12,
        7,
        isCompact ? 10 : 12,
        10,
      ),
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
              // Specialist Persona Mode Pills + Depth Chips
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final mode in AiChatPersonaMode.values) ...[
                      _buildPersonaChip(mode, c, isDark, isId),
                      const SizedBox(width: 5),
                    ],
                    Container(
                      width: 1,
                      height: 16,
                      margin: const EdgeInsets.symmetric(horizontal: 4),
                      color: c.border.withValues(alpha: 0.4),
                    ),
                    _buildDepthChip(
                      mode: TafsirDepthMode.wajiz,
                      label: isId ? 'Wajiz' : 'Concise',
                      c: c,
                      isDark: isDark,
                    ),
                    const SizedBox(width: 5),
                    _buildDepthChip(
                      mode: TafsirDepthMode.mendalam,
                      label: isId ? 'Mendalam' : 'Deep',
                      c: c,
                      isDark: isDark,
                    ),
                    const SizedBox(width: 5),
                    _buildDepthChip(
                      mode: TafsirDepthMode.tadabbur,
                      label: 'Tadabbur',
                      c: c,
                      isDark: isDark,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  // Voice-to-Chat Mic Button
                  Material(
                    color: _isVoiceListening
                        ? const Color(0xFFEF4444)
                        : (isDark
                            ? Colors.white.withValues(alpha: 0.07)
                            : Colors.black.withValues(alpha: 0.05)),
                    borderRadius: BorderRadius.circular(14),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: () => unawaited(_toggleVoiceInput(isId)),
                      child: SizedBox(
                        width: 42,
                        height: 42,
                        child: Icon(
                          _isVoiceListening
                              ? Icons.stop_rounded
                              : Icons.mic_none_rounded,
                          color: _isVoiceListening ? Colors.white : c.textSecondary,
                          size: 20,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 7),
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
                        // >= 16px on Web prevents iOS Safari/Chrome WKWebView auto-zoom!
                        style: TextStyle(
                          color: c.text,
                          fontSize: kIsWeb ? 16.0 : 14.0,
                        ),
                        decoration: InputDecoration(
                          isDense: true,
                          hintText: isId
                              ? 'Tanya tafsir, doa, fiqih, zakat, kultum...'
                              : 'Ask tafsir, dua, fiqh, zakat, or 5m talk...',
                          hintStyle: TextStyle(
                            color: c.muted.withValues(alpha: 0.8),
                            fontSize: kIsWeb ? 15.0 : 13.0,
                          ),
                          border: InputBorder.none,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                        ),
                        onSubmitted: (val) => _sendQuery(val),
                      ),
                    ),
                  ),
                  const SizedBox(width: 7),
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
                        width: 42,
                        height: 42,
                        child: Icon(
                          Icons.send_rounded,
                          color: Colors.white,
                          size: 19,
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

  Widget _buildPersonaChip(
    AiChatPersonaMode mode,
    ThemeColors c,
    bool isDark,
    bool isId,
  ) {
    final active = _persona == mode;
    final emoji = switch (mode) {
      AiChatPersonaMode.tafsir => '📖',
      AiChatPersonaMode.doaDzikir => '🤲',
      AiChatPersonaMode.asbabKisah => '📜',
      AiChatPersonaMode.fiqihIbadah => '⚖️',
      AiChatPersonaMode.kultum => '🎤',
    };
    return GestureDetector(
      onTap: () {
        HapticFeedback.selectionClick();
        setState(() => _persona = mode);
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 8.5, vertical: 4),
        decoration: BoxDecoration(
          color: active
              ? const Color(0xFF10B981).withValues(alpha: isDark ? 0.25 : 0.16)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: active
                ? const Color(0xFF10B981)
                : c.border.withValues(alpha: 0.3),
          ),
        ),
        child: Text(
          '$emoji ${mode.label(isId: isId)}',
          style: TextStyle(
            color: active
                ? (isDark ? const Color(0xFF34D399) : const Color(0xFF047857))
                : c.textSecondary,
            fontSize: 10.6,
            fontWeight: active ? FontWeight.w800 : FontWeight.w600,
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
        padding: const EdgeInsets.symmetric(horizontal: 8.5, vertical: 4),
        decoration: BoxDecoration(
          color: active
              ? const Color(0xFFF59E0B).withValues(alpha: isDark ? 0.22 : 0.14)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: active
                ? const Color(0xFFF59E0B)
                : c.border.withValues(alpha: 0.3),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: active
                ? (isDark ? const Color(0xFFFBBF24) : const Color(0xFFB45309))
                : c.textSecondary,
            fontSize: 10.6,
            fontWeight: active ? FontWeight.w800 : FontWeight.w600,
          ),
        ),
      ),
    );
  }
}
