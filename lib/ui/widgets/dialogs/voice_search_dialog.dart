import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:recite_quran/recite_quran.dart';
import '../../../core/app_state.dart';
import '../../../core/tv_voice_remote_service.dart';
import '../../../core/voice_surah_command_service.dart';
import '../../../mushaf/mushaf_provider.dart';
import '../../../verse_list/verse_span_builder.dart';
import 'dialog_base.dart';
import 'tv_remote_voice_sheet.dart';

/// Production-ready Voice Search modal dialog for reciting any Ayah across the Quran.
///
/// Features:
/// - Clear Arabic instruction directing the user to recite aloud.
/// - Pulsing microphone and animated rhythmic soundwave visualizer.
/// - Balanced dynamic grace countdown (3s-7s based on candidate count).
/// - One-tap Hold / Resume toggle to freeze countdown and browse at leisure.
/// - Instant 0ms navigation on unique match or direct candidate card tap.
/// - Zero raw phonemes or ASR tokens rendered in the UI.
class VoiceSearchDialog extends StatefulWidget {
  final VoidCallback onStop;
  final ValueListenable<bool>? isLoading;
  final ValueListenable<String>? asrTextNotifier;
  final ValueListenable<VoiceSearchResult?>? searchResultNotifier;
  final void Function(int surah, int ayah)? onSelectCandidate;
  final ValueChanged<bool>? onHoldChanged;

  const VoiceSearchDialog({
    super.key,
    required this.onStop,
    this.isLoading,
    this.asrTextNotifier,
    this.searchResultNotifier,
    this.onSelectCandidate,
    this.onHoldChanged,
  });

  /// Displays the VoiceSearchDialog modal.
  static void show(
    BuildContext context, {
    required VoidCallback onStop,
    ValueListenable<bool>? isLoading,
    ValueListenable<String>? asrTextNotifier,
    ValueListenable<VoiceSearchResult?>? searchResultNotifier,
    void Function(int surah, int ayah)? onSelectCandidate,
    ValueChanged<bool>? onHoldChanged,
  }) {
    showDialog(
      context: context,
      barrierDismissible: false,
      barrierColor: Colors.black.withValues(alpha: 0.55),
      builder: (_) => VoiceSearchDialog(
        onStop: onStop,
        isLoading: isLoading,
        asrTextNotifier: asrTextNotifier,
        searchResultNotifier: searchResultNotifier,
        onSelectCandidate: onSelectCandidate,
        onHoldChanged: onHoldChanged,
      ),
    );
  }

  @override
  State<VoiceSearchDialog> createState() => _VoiceSearchDialogState();
}

class _VoiceSearchDialogState extends State<VoiceSearchDialog>
    with TickerProviderStateMixin {
  late final AnimationController _pulseCtrl;
  late final AnimationController _countdownCtrl;

  VoiceSearchResult? _currentResult;
  bool _hasSelected = false;
  bool _isCountdownPaused = false;
  int _activeGraceSeconds = 4;

  // ── Spoken Surah & Ayah Command Tab (0 = Baca Ayat, 1 = Sebut Surah & Ayat) ──
  int _searchModeTab = 0;
  bool _useOnDeviceAsrForCommand = false;
  final TextEditingController _commandTextCtrl = TextEditingController();
  final FocusNode _commandFocusNode = FocusNode();
  Timer? _autoJumpTimer;
  VoiceJumpTarget? _commandMatch;
  bool _commandListening = false;
  String _commandPartial = '';
  String? _commandError;
  double _commandRms = 0.0;

  /// Balanced grace countdown duration based on the number of candidate Ayahs:
  /// - 1 Ayah: 3s
  /// - 2 Ayahs: 4s
  /// - 3 Ayahs: 5s
  /// - 4 Ayahs: 6s
  /// - 5+ Ayahs: 7s
  int _calculateGraceSeconds(int count) {
    if (count <= 1) return 3;
    if (count == 2) return 4;
    if (count == 3) return 5;
    if (count == 4) return 6;
    return 7;
  }

  @override
  void initState() {
    super.initState();

    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    )..repeat(reverse: true);

    _activeGraceSeconds = _calculateGraceSeconds(
      widget.searchResultNotifier?.value?.candidates.length ?? 2,
    );

    _countdownCtrl = AnimationController(
      vsync: this,
      duration: Duration(seconds: _activeGraceSeconds),
    )..addStatusListener((status) {
        if (status == AnimationStatus.completed) {
          _autoNavigateToTopMatch();
        }
      });

    _currentResult = widget.searchResultNotifier?.value;
    widget.searchResultNotifier?.addListener(_onSearchResultChanged);
    widget.asrTextNotifier?.addListener(_onAsrTextChanged);

    final cmdSvc = VoiceSurahCommandService.instance;
    cmdSvc.isListeningNotifier.addListener(_onCommandServiceChanged);
    cmdSvc.partialTextNotifier.addListener(_onCommandServiceChanged);
    cmdSvc.rmsNotifier.addListener(_onCommandServiceChanged);
    cmdSvc.errorCodeNotifier.addListener(_onCommandServiceChanged);
    cmdSvc.matchedTargetNotifier.addListener(_onCommandServiceChanged);

    final initialTab = AppState.instance.voiceSearchInitialTab;
    AppState.instance.voiceSearchInitialTab = 0;

    if (initialTab == 1) {
      _searchModeTab = 1;
      AppState.instance.voiceSearchSurahCommandActive = true;
      if (!cmdSvc.hasDirectSpeechApi && widget.asrTextNotifier != null) {
        _useOnDeviceAsrForCommand = true;
        _commandListening = true;
        _commandRms = 0.55;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || _hasSelected) return;
          AppState.instance.onResetVoiceSearchAsr?.call();
        });
      } else {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || _hasSelected || _searchModeTab != 1) return;
          widget.onHoldChanged?.call(true);
          unawaited(_startSurahCommandListening());
        });
      }
    } else if (_currentResult != null && _currentResult!.candidates.isNotEmpty) {
      if (_currentResult!.isUnique && _currentResult!.topMatch != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && !_hasSelected) {
            _selectCandidate(
              _currentResult!.topMatch!.surah,
              _currentResult!.topMatch!.ayah,
            );
          }
        });
      } else {
        _startCountdown();
      }
    }
  }

  @override
  void dispose() {
    _autoJumpTimer?.cancel();
    AppState.instance.voiceSearchSurahCommandActive = false;
    _commandTextCtrl.dispose();
    _commandFocusNode.dispose();
    final cmdSvc = VoiceSurahCommandService.instance;
    cmdSvc.isListeningNotifier.removeListener(_onCommandServiceChanged);
    cmdSvc.partialTextNotifier.removeListener(_onCommandServiceChanged);
    cmdSvc.rmsNotifier.removeListener(_onCommandServiceChanged);
    cmdSvc.errorCodeNotifier.removeListener(_onCommandServiceChanged);
    cmdSvc.matchedTargetNotifier.removeListener(_onCommandServiceChanged);
    if (_searchModeTab == 1 && !_useOnDeviceAsrForCommand) {
      unawaited(cmdSvc.stopListening());
    }
    widget.searchResultNotifier?.removeListener(_onSearchResultChanged);
    widget.asrTextNotifier?.removeListener(_onAsrTextChanged);
    _pulseCtrl.dispose();
    _countdownCtrl.dispose();
    super.dispose();
  }

  void _activateOnDeviceSurahAsr() {
    if (!mounted || _hasSelected) return;
    _autoJumpTimer?.cancel();
    unawaited(VoiceSurahCommandService.instance.stopListening());
    AppState.instance.voiceSearchSurahCommandActive = true;
    // Keep the on-device Sherpa-ONNX live microphone actively streaming!
    widget.onHoldChanged?.call(false);
    AppState.instance.onResetVoiceSearchAsr?.call();
    setState(() {
      _useOnDeviceAsrForCommand = true;
      _commandListening = true;
      _commandError = null;
      _commandPartial = '';
      _commandMatch = null;
      _commandRms = 0.55;
    });
  }

  void _onAsrTextChanged() {
    if (!mounted ||
        _hasSelected ||
        _searchModeTab != 1 ||
        !_useOnDeviceAsrForCommand) {
      return;
    }
    final text = (widget.asrTextNotifier?.value ?? '').trim();
    if (text.isEmpty) {
      if (_commandPartial.isNotEmpty) {
        setState(() => _commandPartial = '');
      }
      return;
    }
    final parsed = VoiceSurahCommandParser.parse(text);
    setState(() {
      _commandPartial = text;
      _commandError = null;
      _commandListening = true;
      _commandRms = 0.78;
      if (parsed != null) {
        _commandMatch = parsed;
      }
    });
    if (parsed != null) {
      _scheduleAutoJumpToCommandTarget(
        parsed,
        delayMs: parsed.ayahExplicit ? 950 : 2200,
      );
    }
  }

  void _onCommandServiceChanged() {
    if (!mounted || _hasSelected || _useOnDeviceAsrForCommand) return;
    final svc = VoiceSurahCommandService.instance;
    final newErr = svc.errorCodeNotifier.value;
    // Seamlessly switch to 100% on-device Sherpa-ONNX live mic whenever
    // browser Web Speech API is absent, blocked, or offline!
    if ((newErr == 'use_ondevice_asr' ||
            newErr == 'unavailable' ||
            newErr == 'audio' ||
            newErr == 'network' ||
            newErr == 'failed') &&
        _searchModeTab == 1 &&
        widget.asrTextNotifier != null) {
      _activateOnDeviceSurahAsr();
      return;
    }
    setState(() {
      _commandListening = svc.isListeningNotifier.value;
      _commandPartial = svc.partialTextNotifier.value;
      _commandError = newErr;
      _commandRms = svc.rmsNotifier.value;
      if (svc.matchedTargetNotifier.value != null) {
        _commandMatch = svc.matchedTargetNotifier.value;
      }
    });
  }

  Future<void> _switchSearchMode(int tab) async {
    if (_searchModeTab == tab || _hasSelected) return;
    HapticFeedback.selectionClick();
    _autoJumpTimer?.cancel();

    setState(() {
      _searchModeTab = tab;
      _commandError = null;
      _commandMatch = null;
      _commandPartial = '';
    });

    if (tab == 1) {
      _countdownCtrl.stop();
      AppState.instance.voiceSearchSurahCommandActive = true;

      // On browsers without Web Speech API (Chrome iOS, Firefox, etc.),
      // immediately keep the live on-device Sherpa-ONNX microphone active!
      if (!VoiceSurahCommandService.instance.hasDirectSpeechApi &&
          widget.asrTextNotifier != null) {
        _activateOnDeviceSurahAsr();
        return;
      }

      // Pause Arabic recitation stream and release hardware mic cleanly
      _useOnDeviceAsrForCommand = false;
      widget.onHoldChanged?.call(true);
      if (kIsWeb) {
        // CRITICAL: On Safari/iOS Web, start SpeechRecognition synchronously
        // within the tap gesture so browser user-activation is preserved!
        unawaited(_startSurahCommandListening());
      } else {
        await Future<void>.delayed(const Duration(milliseconds: 180));
        if (!mounted || _searchModeTab != 1 || _hasSelected) return;
        await _startSurahCommandListening();
      }
    } else {
      AppState.instance.voiceSearchSurahCommandActive = false;
      AppState.instance.onResetVoiceSearchAsr?.call();
      final wasOnDevice = _useOnDeviceAsrForCommand;
      _useOnDeviceAsrForCommand = false;
      _commandListening = false;
      if (!wasOnDevice) {
        await VoiceSurahCommandService.instance.stopListening();
        if (!mounted || _hasSelected) return;
        widget.onHoldChanged?.call(false);
      }
    }
  }

  Future<void> _startSurahCommandListening() {
    if (!mounted || _hasSelected) return Future<void>.value();
    if (_useOnDeviceAsrForCommand ||
        (!VoiceSurahCommandService.instance.hasDirectSpeechApi &&
            widget.asrTextNotifier != null)) {
      _activateOnDeviceSurahAsr();
      return Future<void>.value();
    }
    _autoJumpTimer?.cancel();
    setState(() {
      _commandError = null;
      _commandMatch = null;
      _commandPartial = '';
    });
    final locale = AppState.instance.isIndonesian
        ? 'id-ID'
        : (AppState.instance.isArabic ? 'ar-SA' : 'en-US');
    return VoiceSurahCommandService.instance.startListening(
      locale: locale,
      onFinalTarget: (target) {
        if (!mounted || _hasSelected || _searchModeTab != 1) return;
        setState(() => _commandMatch = target);
        _scheduleAutoJumpToCommandTarget(target);
      },
    ).then((started) {
      if (!started &&
          mounted &&
          !_hasSelected &&
          _searchModeTab == 1 &&
          widget.asrTextNotifier != null) {
        _activateOnDeviceSurahAsr();
      }
    });
  }

  void _scheduleAutoJumpToCommandTarget(
    VoiceJumpTarget target, {
    int delayMs = 520,
  }) {
    _autoJumpTimer?.cancel();
    _autoJumpTimer = Timer(Duration(milliseconds: delayMs), () {
      if (!mounted || _hasSelected) return;
      _commitCommandTarget(target);
    });
  }

  void _commitCommandTarget(VoiceJumpTarget target) {
    if (_hasSelected) return;
    HapticFeedback.mediumImpact();
    _autoJumpTimer?.cancel();
    AppState.instance.voiceSearchSurahCommandActive = false;
    if (!_useOnDeviceAsrForCommand) {
      unawaited(VoiceSurahCommandService.instance.stopListening());
    }
    if (target.page != null) {
      AppState.instance.saveMushafPage(target.page!);
    }
    _selectCandidate(target.surah, target.ayah);
  }

  void _onTypedCommandChanged(String value) {
    final parsed = VoiceSurahCommandParser.parse(value);
    setState(() {
      _commandMatch = parsed;
      _commandError = null;
    });
  }

  void _onSearchResultChanged() {
    if (!mounted || _hasSelected || _isCountdownPaused) return;
    final res = widget.searchResultNotifier?.value;
    setState(() => _currentResult = res);

    if (res != null && res.candidates.isNotEmpty) {
      // Unique match navigates instantly unless user explicitly paused
      if (res.isUnique && res.topMatch != null && !_isCountdownPaused) {
        _selectCandidate(res.topMatch!.surah, res.topMatch!.ayah);
        return;
      }
      if (!_isCountdownPaused) {
        _startCountdown();
      }
    } else {
      _countdownCtrl.stop();
      _countdownCtrl.reset();
      _isCountdownPaused = false;
    }
  }

  void _startCountdown() {
    if (_isCountdownPaused) return;

    final int count = _currentResult?.candidates.length ?? 1;
    final int targetSeconds = _calculateGraceSeconds(count);

    if (_countdownCtrl.isAnimating) {
      if (targetSeconds > _activeGraceSeconds) {
        _activeGraceSeconds = targetSeconds;
        _countdownCtrl.duration = Duration(seconds: targetSeconds);
      }
      return;
    }

    _activeGraceSeconds = targetSeconds;
    _countdownCtrl.duration = Duration(seconds: targetSeconds);
    _countdownCtrl.forward(from: 0.0);
  }

  void _togglePauseCountdown() {
    if (!mounted || _hasSelected) return;
    setState(() {
      _isCountdownPaused = !_isCountdownPaused;
      if (_isCountdownPaused) {
        _countdownCtrl.stop();
        _pulseCtrl.stop();
      } else {
        _pulseCtrl.repeat(reverse: true);
        if (_countdownCtrl.value < 1.0) {
          _countdownCtrl.forward();
        } else {
          _autoNavigateToTopMatch();
        }
      }
    });
    widget.onHoldChanged?.call(_isCountdownPaused);
  }

  void _autoNavigateToTopMatch() {
    if (!mounted || _hasSelected || _isCountdownPaused) return;
    final top =
        _currentResult?.topMatch ?? _currentResult?.candidates.firstOrNull;
    if (top != null) {
      _selectCandidate(top.surah, top.ayah);
    }
  }

  void _selectCandidate(int surah, int ayah) {
    if (_hasSelected) return;
    _hasSelected = true;
    AppState.instance.voiceSearchSurahCommandActive = false;
    _countdownCtrl.stop();
    if (Navigator.of(context, rootNavigator: true).canPop()) {
      Navigator.of(context, rootNavigator: true).pop();
    }
    widget.onSelectCandidate?.call(surah, ayah);
  }

  void _cancelSearch() {
    if (_hasSelected) return;
    _hasSelected = true;
    AppState.instance.voiceSearchSurahCommandActive = false;
    _countdownCtrl.stop();
    if (Navigator.of(context, rootNavigator: true).canPop()) {
      Navigator.of(context, rootNavigator: true).pop();
    }
    widget.onStop();
  }

  @override
  Widget build(BuildContext context) {
    final app = AppState.instance;
    final c = app.colors;
    final isId = app.isIndonesian;
    final isDark = app.isDarkMode;
    final size = MediaQuery.sizeOf(context);

    return RepaintBoundary(
      child: Dialog(
        backgroundColor: Colors.transparent,
        elevation: 0,
        insetPadding: DialogTokens.dialogInsetPadding,
        child: Container(
          constraints: BoxConstraints(
            maxWidth: 480,
            maxHeight: size.height * 0.82,
          ),
          decoration: BoxDecoration(
            color: c.surface,
            borderRadius: BorderRadius.circular(DialogTokens.dialogRadius),
            border: Border.fromBorderSide(DialogTokens.borderSide(c, isDark)),
            boxShadow: DialogTokens.dialogShadow(isDark),
          ),
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 18),
              child: widget.isLoading != null
                  ? ValueListenableBuilder<bool>(
                      valueListenable: widget.isLoading!,
                      builder: (_, loading, __) => loading
                          ? _buildLoadingState(c, isId)
                          : _buildContent(c, isId),
                    )
                  : _buildContent(c, isId),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildLoadingState(ThemeColors c, bool isId) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 38,
            height: 38,
            child: CircularProgressIndicator(
              strokeWidth: 2.5,
              valueColor: AlwaysStoppedAnimation<Color>(c.primary),
            ),
          ),
          const SizedBox(height: 20),
          Text(
            isId
                ? 'Menyiapkan indeks pencarian suara...'
                : 'Preparing voice search index...',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: c.text,
              fontSize: 16,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildContent(ThemeColors c, bool isId) {
    final bool hasCandidates =
        _currentResult != null && _currentResult!.candidates.isNotEmpty;
    final bool isDark = AppState.instance.isDarkMode;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // ── Top Bar: 2-Mode Switcher (Baca Ayat | Surah & Ayat) + Close Button ──
        Row(
          children: [
            Expanded(
              child: Container(
                height: 36,
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  color: isDark
                      ? Colors.white.withValues(alpha: 0.06)
                      : Colors.black.withValues(alpha: 0.05),
                  borderRadius: BorderRadius.circular(11),
                  border: Border.all(
                    color: c.border.withValues(alpha: 0.35),
                    width: 0.8,
                  ),
                ),
                child: Row(
                  children: [
                    _buildModeTabPill(
                      index: 0,
                      icon: Icons.graphic_eq_rounded,
                      label: isId ? 'Baca Ayat' : 'Recite Verse',
                      c: c,
                      isDark: isDark,
                    ),
                    _buildModeTabPill(
                      index: 1,
                      icon: Icons.record_voice_over_rounded,
                      label: isId ? 'Surah & Ayat' : 'Surah & Ayah',
                      c: c,
                      isDark: isDark,
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 6),
            IconButton(
              icon: Icon(Icons.close_rounded, color: c.muted, size: 20),
              tooltip: isId ? 'Batal' : 'Cancel',
              visualDensity: VisualDensity.compact,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
              onPressed: () {
                _cancelSearch();
              },
            ),
          ],
        ),
        const SizedBox(height: 10),

        // ── Tab 1: Spoken Surah & Ayah Command Mode ──
        if (_searchModeTab == 1)
          _buildSurahCommandBody(c, isId, isDark)
        // ── Tab 0: Arabic Verse Recitation Mode ──
        else if (!hasCandidates) ...[
          const SizedBox(height: 6),
          _buildHeroListening(c, isId),
          const SizedBox(height: 8),
        ] else ...[
          _buildCompactHeader(c, isId),
          const SizedBox(height: 6),
          _buildCountdownGraceBanner(c, isId),
          const SizedBox(height: 6),
          _buildCandidatesList(c, isId),
          const SizedBox(height: 6),
        ],
      ],
    );
  }

  Widget _buildModeTabPill({
    required int index,
    required IconData icon,
    required String label,
    required ThemeColors c,
    required bool isDark,
  }) {
    final bool active = _searchModeTab == index;
    return Expanded(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => unawaited(_switchSearchMode(index)),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: active
                ? (isDark ? const Color(0xFF10B981) : c.primary)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(8.5),
            boxShadow: active
                ? [
                    BoxShadow(
                      color: const Color(0xFF10B981).withValues(alpha: 0.25),
                      blurRadius: 6,
                      offset: const Offset(0, 1),
                    ),
                  ]
                : null,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 14,
                color: active ? Colors.white : c.textSecondary,
              ),
              const SizedBox(width: 5),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: active ? FontWeight.w800 : FontWeight.w600,
                    color: active ? Colors.white : c.textSecondary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSurahCommandBody(ThemeColors c, bool isId, bool isDark) {
    final bool hasAnyMic =
        VoiceSurahCommandService.instance.hasDirectSpeechApi ||
            widget.asrTextNotifier != null;
    final Color accentGold = const Color(0xFFFBBF24);

    String statusLabel;
    if (_commandMatch != null &&
        (_commandMatch!.ayahExplicit || !_commandListening)) {
      statusLabel = isId
          ? 'Ketemu! Membuka Mushaf...'
          : 'Found! Opening Mushaf...';
    } else if (_commandMatch != null && _useOnDeviceAsrForCommand) {
      statusLabel = isId
          ? 'Ketemu! Sebut nomor ayat atau tap kartu'
          : 'Found! Say ayah number or tap card';
    } else if (_commandPartial == '...') {
      statusLabel = isId ? 'Mengenali ucapan...' : 'Recognizing speech...';
    } else if (_commandListening) {
      if (_commandPartial.isNotEmpty) {
        statusLabel = isId ? 'Mendengar ucapan...' : 'Hearing command...';
      } else if (_useOnDeviceAsrForCommand) {
        statusLabel = isId
            ? 'Mic Aktif • Sebut nama surah & ayat'
            : 'Mic Active • Say surah & ayah';
      } else {
        statusLabel = isId
            ? 'Mendengarkan... Sebut surah & ayat'
            : 'Listening... Say surah & ayah';
      }
    } else if (_commandError == 'permission') {
      statusLabel = isId
          ? 'Izin mikrofon ditolak — aktifkan izin mic di browser'
          : 'Microphone permission denied — allow mic access';
    } else if (_commandError == 'not_understood' || _commandError == 'no_match') {
      statusLabel = isId
          ? 'Belum cocok — tap mic untuk ulangi'
          : 'Not recognized — tap mic to retry';
    } else if (_commandError == 'timeout') {
      statusLabel = isId
          ? 'Tidak ada suara — tap mic untuk mulai'
          : 'No speech detected — tap mic to retry';
    } else if (!hasAnyMic) {
      statusLabel = isId
          ? 'Ketik nama surah & ayat di bawah'
          : 'Type surah name & ayah below';
    } else {
      statusLabel = isId
          ? 'Tap mic lalu sebut surah & ayat'
          : 'Tap mic and say surah & ayah';
    }

    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            isId
                ? 'Sebut Nama Surah & Nomor Ayat'
                : 'Speak Surah Name & Ayah Number',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: c.text,
              fontSize: 16.5,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            isId
                ? 'Contoh: "Al-Baqarah ayat 255", "Yasin ayat 12", "Ayat Kursi", "Juz 30"'
                : 'Example: "Al-Baqarah ayah 255", "Yasin 12", "Juz 30"',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: c.textSecondary,
              fontSize: 11.5,
              height: 1.35,
            ),
          ),
          const SizedBox(height: 14),

          // Interactive Pulsing Mic Button
          Center(
            child: GestureDetector(
              onTap: () {
                HapticFeedback.selectionClick();
                if (_useOnDeviceAsrForCommand) {
                  if (_commandMatch != null) {
                    _commitCommandTarget(_commandMatch!);
                  } else {
                    // Reset buffer to listen fresh
                    _activateOnDeviceSurahAsr();
                  }
                } else if (_commandListening) {
                  unawaited(VoiceSurahCommandService.instance.finishListening());
                } else {
                  unawaited(_startSurahCommandListening());
                }
              },
              child: SizedBox(
                width: 96,
                height: 96,
                child: AnimatedBuilder(
                  animation: _pulseCtrl,
                  builder: (_, __) {
                    final double activeBoost = _commandListening
                        ? (_pulseCtrl.value * 0.16 + _commandRms * 0.14)
                        : 0.0;
                    final Color micColor = _commandMatch != null
                        ? accentGold
                        : (_commandListening
                            ? const Color(0xFF10B981)
                            : c.primary);
                    return Stack(
                      alignment: Alignment.center,
                      children: [
                        if (_commandListening)
                          Transform.scale(
                            scale: 1.0 + activeBoost,
                            child: Container(
                              width: 86,
                              height: 86,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: micColor.withValues(alpha: 0.16),
                              ),
                            ),
                          ),
                        Container(
                          width: 64,
                          height: 64,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: LinearGradient(
                              colors: _commandListening
                                  ? [
                                      const Color(0xFF10B981),
                                      const Color(0xFF059669),
                                    ]
                                  : [
                                      micColor.withValues(alpha: 0.24),
                                      micColor.withValues(alpha: 0.12),
                                    ],
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                            ),
                            border: Border.all(
                              color: micColor.withValues(alpha: 0.65),
                              width: 1.6,
                            ),
                            boxShadow: _commandListening
                                ? [
                                    BoxShadow(
                                      color: const Color(0xFF10B981)
                                          .withValues(alpha: 0.45),
                                      blurRadius: 18,
                                    ),
                                  ]
                                : null,
                          ),
                          child: Icon(
                            _commandListening
                                ? Icons.mic_rounded
                                : Icons.mic_none_rounded,
                            color: _commandListening ? Colors.white : micColor,
                            size: 28,
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
          if (_commandListening) ...[
            const SizedBox(height: 6),
            Center(
              child: SizedBox(
                height: 18,
                child: AnimatedBuilder(
                  animation: _pulseCtrl,
                  builder: (_, __) {
                    final t = _pulseCtrl.value * math.pi * 2;
                    return Row(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: List.generate(7, (idx) {
                        final wave = (math.sin(t + idx * 0.85) + 1) * 0.5;
                        final h = 5.0 + wave * (9.0 + _commandRms * 5.0);
                        return Container(
                          width: 3,
                          height: h.clamp(4.0, 18.0),
                          margin: const EdgeInsets.symmetric(horizontal: 2),
                          decoration: BoxDecoration(
                            color: const Color(0xFF10B981),
                            borderRadius: BorderRadius.circular(2),
                          ),
                        );
                      }),
                    );
                  },
                ),
              ),
            ),
          ],
          const SizedBox(height: 10),

          // Status badge
          Center(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
              decoration: BoxDecoration(
                color: (_commandMatch != null
                        ? accentGold
                        : (_commandListening
                            ? const Color(0xFF10B981)
                            : c.primary))
                    .withValues(alpha: isDark ? 0.16 : 0.10),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: (_commandMatch != null
                          ? accentGold
                          : const Color(0xFF10B981))
                      .withValues(alpha: 0.35),
                ),
              ),
              child: Text(
                statusLabel,
                style: TextStyle(
                  color: _commandMatch != null
                      ? (isDark ? accentGold : const Color(0xFFB45309))
                      : (isDark ? const Color(0xFF34D399) : c.primary),
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),

          // Live recognized transcript box
          if (_commandPartial.trim().isNotEmpty &&
              _commandPartial.trim() != '...') ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: isDark
                    ? Colors.white.withValues(alpha: 0.05)
                    : Colors.black.withValues(alpha: 0.04),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: c.border.withValues(alpha: 0.3)),
              ),
              child: Text(
                '“$_commandPartial”',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: c.text,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  fontStyle: FontStyle.italic,
                ),
              ),
            ),
          ],

          // Matched Target Preview Card (Glowing Gold Accent)
          if (_commandMatch != null) ...[
            const SizedBox(height: 12),
            Material(
              color: Colors.transparent,
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () => _commitCommandTarget(_commandMatch!),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 11,
                  ),
                  decoration: BoxDecoration(
                    color: isDark
                        ? const Color(0xFFF59E0B).withValues(alpha: 0.18)
                        : const Color(0xFFFEF3C7),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: const Color(0xFFFBBF24),
                      width: 1.5,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFFFBBF24)
                            .withValues(alpha: isDark ? 0.30 : 0.22),
                        blurRadius: 12,
                      ),
                    ],
                  ),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF59E0B),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Icon(
                          Icons.auto_stories_rounded,
                          color: Colors.white,
                          size: 18,
                        ),
                      ),
                      const SizedBox(width: 11),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              _commandMatch!.displayLabel(isIndonesian: isId),
                              style: TextStyle(
                                color: isDark
                                    ? const Color(0xFFFDE68A)
                                    : const Color(0xFF92400E),
                                fontSize: 13.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            Text(
                              '${_commandMatch!.surahNameAr} • ${isId ? "Buka di Mushaf" : "Open in Mushaf"}',
                              style: TextStyle(
                                color: isDark
                                    ? Colors.white.withValues(alpha: 0.8)
                                    : const Color(0xFF78350F),
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Icon(
                        Icons.arrow_forward_rounded,
                        color: isDark
                            ? const Color(0xFFFDE047)
                            : const Color(0xFFB45309),
                        size: 20,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],

          // Quick-type fallback input (works offline & on Desktop/Web too)
          const SizedBox(height: 14),
          Container(
            height: 42,
            decoration: BoxDecoration(
              color: isDark
                  ? Colors.white.withValues(alpha: 0.05)
                  : Colors.black.withValues(alpha: 0.04),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: c.border.withValues(alpha: 0.35),
                width: 0.9,
              ),
            ),
            child: Row(
              children: [
                const SizedBox(width: 12),
                Expanded(
                  child: TextField(
                    controller: _commandTextCtrl,
                    focusNode: _commandFocusNode,
                    onChanged: _onTypedCommandChanged,
                    onSubmitted: (val) {
                      final parsed = VoiceSurahCommandParser.parse(val);
                      if (parsed != null) {
                        _commitCommandTarget(parsed);
                      }
                    },
                    style: TextStyle(color: c.text, fontSize: 13),
                    decoration: InputDecoration(
                      isDense: true,
                      border: InputBorder.none,
                      hintText: isId
                          ? 'Atau ketik: Baqarah 255, Yasin 12...'
                          : 'Or type: Baqarah 255, Yasin 12...',
                      hintStyle: TextStyle(
                        color: c.textSecondary,
                        fontSize: 12,
                      ),
                    ),
                  ),
                ),
                if (_commandMatch != null)
                  IconButton(
                    icon: const Icon(
                      Icons.send_rounded,
                      size: 18,
                      color: Color(0xFF10B981),
                    ),
                    onPressed: () => _commitCommandTarget(_commandMatch!),
                  ),
              ],
            ),
          ),

          // Quick example chips
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            alignment: WrapAlignment.center,
            children: [
              for (final sample in const [
                'Al-Baqarah 255',
                'Yasin 12',
                'Al-Mulk 1',
                'Al-Kahfi 10',
                'Juz 30',
              ])
                GestureDetector(
                  onTap: () {
                    final target = VoiceSurahCommandParser.parse(sample);
                    if (target != null) _commitCommandTarget(target);
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 4.5,
                    ),
                    decoration: BoxDecoration(
                      color: isDark
                          ? Colors.white.withValues(alpha: 0.06)
                          : Colors.black.withValues(alpha: 0.045),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: c.border.withValues(alpha: 0.35),
                        width: 0.7,
                      ),
                    ),
                    child: Text(
                      sample,
                      style: TextStyle(
                        color: c.textSecondary,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildHeroListening(ThemeColors c, bool isId) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Primary prompt at top
        Text(
          isId
              ? 'Bacalah potongan ayat Al-Qur’an'
              : 'Recite any verse from The Great Quran',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: c.text,
            fontSize: isId ? 18 : 17,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 22),

        // Pulsing Microphone with rigid 104x104 bounding box (Transform.scale avoids markNeedsLayout)
        RepaintBoundary(
          child: SizedBox(
            width: 104,
            height: 104,
            child: Center(
              child: AnimatedBuilder(
                animation: _pulseCtrl,
                builder: (_, __) {
                  final val = _pulseCtrl.value;
                  return Stack(
                    alignment: Alignment.center,
                    children: [
                      Transform.scale(
                        scale: 1.0 + (val * 0.14),
                        child: Container(
                          width: 88,
                          height: 88,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color:
                                c.primary.withValues(alpha: 0.06 * (1.0 - val)),
                          ),
                        ),
                      ),
                      Transform.scale(
                        scale: 1.0 + (val * 0.08),
                        child: Container(
                          width: 76,
                          height: 76,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: c.primary.withValues(alpha: 0.12),
                          ),
                        ),
                      ),
                      Container(
                        width: 64,
                        height: 64,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: LinearGradient(
                            colors: [
                              c.primary.withValues(alpha: 0.28),
                              c.primary.withValues(alpha: 0.12),
                            ],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                          border: Border.all(
                            color: c.primary.withValues(alpha: 0.45),
                            width: 1.5,
                          ),
                        ),
                        child:
                            Icon(Icons.mic_rounded, color: c.primary, size: 28),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
        const SizedBox(height: 18),

        // Animated soundwave bars with rigid fixed height (prevents dialog waving)
        _buildWaveBars(count: 7, baseHeight: 8, maxHeight: 26, c: c),
        const SizedBox(height: 16),

        // Status badge + Live transcribed speech display
        if (widget.asrTextNotifier != null)
          ValueListenableBuilder<String>(
            valueListenable: widget.asrTextNotifier!,
            builder: (_, asrText, __) {
              final bool isTranscribing = asrText.trim().isNotEmpty;
              return Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 6),
                    decoration: BoxDecoration(
                      color: c.primary.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(20),
                      border:
                          Border.all(color: c.primary.withValues(alpha: 0.2)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 7,
                          height: 7,
                          decoration: BoxDecoration(
                            color: isTranscribing ? c.green : c.primary,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          isTranscribing
                              ? (isId
                                  ? 'Mendeteksi lantunan...'
                                  : 'Transcribing recitation...')
                              : (isId
                                  ? 'Mendengarkan lantunan suara...'
                                  : 'Listening to recitation...'),
                          style: TextStyle(
                            color: c.primary,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (isTranscribing) ...[
                    const SizedBox(height: 14),
                    Container(
                      constraints: const BoxConstraints(maxWidth: 380),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 8),
                      decoration: BoxDecoration(
                        color: c.surfaceHigh.withValues(alpha: 0.5),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: c.primary.withValues(alpha: 0.25),
                          width: 1,
                        ),
                      ),
                      child: Text(
                        asrText,
                        textAlign: TextAlign.center,
                        textDirection: TextDirection.rtl,
                        style: TextStyle(
                          fontFamily: 'cairo',
                          fontSize: 15.5,
                          fontWeight: FontWeight.w600,
                          color: c.primary,
                        ),
                      ),
                    ),
                  ],
                ],
              );
            },
          )
        else
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            decoration: BoxDecoration(
              color: c.primary.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: c.primary.withValues(alpha: 0.2)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 7,
                  height: 7,
                  decoration:
                      BoxDecoration(color: c.primary, shape: BoxShape.circle),
                ),
                const SizedBox(width: 8),
                Text(
                  isId
                      ? 'Mendengarkan lantunan suara...'
                      : 'Listening to recitation...',
                  style: TextStyle(
                    color: c.primary,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        if (AppState.instance.isTvLayoutActive ||
            AppState.instance.layoutMetrics(context).isTv) ...[
          const SizedBox(height: 10),
          ListenableBuilder(
            listenable: Listenable.merge([
              TvVoiceRemoteService.instance.signalLevelNotifier,
              TvVoiceRemoteService.instance.activeSourceLabelNotifier,
              TvVoiceRemoteService.instance.isSilentWarningNotifier,
            ]),
            builder: (context, _) {
              final tv = TvVoiceRemoteService.instance;
              final double signal = tv.signalLevelNotifier.value;
              final bool silentWarn = tv.isSilentWarningNotifier.value;
              final String sourceLabel = tv.activeSourceLabelNotifier.value;
              const Color amber = Color(0xFFF59E0B);
              final Color accent = silentWarn ? amber : c.green;

              return GestureDetector(
                onTap: () => TvRemoteVoiceSheet.show(context),
                child: Container(
                  constraints: const BoxConstraints(maxWidth: 340),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: accent.withValues(alpha: 0.28)),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.settings_voice_rounded,
                            size: 14,
                            color: accent,
                          ),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              '$sourceLabel • ${silentWarn ? (isId ? "Tahan tombol Mic remote" : "Hold Remote Mic key") : (isId ? "Sinyal Remote" : "Remote Signal")}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: accent,
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 5),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(
                          value: signal,
                          minHeight: 4,
                          backgroundColor: c.primary.withValues(alpha: 0.12),
                          valueColor: AlwaysStoppedAnimation<Color>(accent),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ],
      ],
    );
  }

  Widget _buildCompactHeader(ThemeColors c, bool isId) {
    return Row(
      children: [
        Expanded(
          child: Text(
            isId ? 'Ayat yang Cocok' : 'Matching Ayahs',
            style: TextStyle(
              color: c.primary,
              fontSize: 13.5,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
        _buildWaveBars(count: 4, baseHeight: 5, maxHeight: 13, c: c),
      ],
    );
  }

  /// Reusable soundwave equalizer visualizer in a fixed rigid box with RepaintBoundary.
  Widget _buildWaveBars({
    required int count,
    required double baseHeight,
    required double maxHeight,
    required ThemeColors c,
  }) {
    final double width = count * 7.0;
    return RepaintBoundary(
      child: SizedBox(
        width: width,
        height: maxHeight,
        child: AnimatedBuilder(
          animation: _pulseCtrl,
          builder: (_, __) {
            return CustomPaint(
              painter: _VoiceWaveBarsPainter(
                count: count,
                baseHeight: baseHeight,
                maxHeight: maxHeight,
                animationValue: _pulseCtrl.value,
                color: c.primary.withValues(alpha: 0.7),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildCountdownGraceBanner(ThemeColors c, bool isId) {
    return Container(
      decoration: BoxDecoration(
        color: _isCountdownPaused
            ? c.surfaceHigh.withValues(alpha: 0.5)
            : c.primary.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: _isCountdownPaused
              ? c.border.withValues(alpha: 0.25)
              : c.primary.withValues(alpha: 0.18),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
            child: Row(
              children: [
                Icon(
                  _isCountdownPaused
                      ? Icons.pause_circle_outline_rounded
                      : Icons.timer_outlined,
                  size: 14,
                  color: _isCountdownPaused ? c.muted : c.primary,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: AnimatedBuilder(
                    animation: _countdownCtrl,
                    builder: (_, __) {
                      if (_isCountdownPaused) {
                        return Text(
                          isId ? 'Jeda' : 'Paused',
                          style: TextStyle(
                            color: c.text.withValues(alpha: 0.85),
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                        );
                      }
                      final int secRemaining =
                          ((1.0 - _countdownCtrl.value) * _activeGraceSeconds)
                              .ceil()
                              .clamp(1, _activeGraceSeconds);
                      return Text(
                        isId
                            ? 'Menuju ayat: ${secRemaining}d'
                            : 'Jump: ${secRemaining}s',
                        style: TextStyle(
                          color: c.primary,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(width: 8),
                Material(
                  color: Colors.transparent,
                  child: InkWell(
                    onTap: _togglePauseCountdown,
                    borderRadius: BorderRadius.circular(8),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: _isCountdownPaused
                              ? [c.green, c.green.withValues(alpha: 0.85)]
                              : [c.red, c.red.withValues(alpha: 0.85)],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.3),
                          width: 0.9,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: (_isCountdownPaused ? c.green : c.red)
                                .withValues(alpha: 0.35),
                            blurRadius: 5,
                            spreadRadius: 0.5,
                            offset: const Offset(0, 1.5),
                          ),
                        ],
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            _isCountdownPaused
                                ? Icons.play_arrow_rounded
                                : Icons.pause_rounded,
                            size: 14,
                            color: Colors.white,
                          ),
                          const SizedBox(width: 3.5),
                          Text(
                            _isCountdownPaused
                                ? (isId ? 'Lanjut' : 'Resume')
                                : (isId ? 'Tahan' : 'Hold'),
                            style: const TextStyle(
                              fontFamily: 'cairo',
                              color: Colors.white,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.2,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          AnimatedBuilder(
            animation: _countdownCtrl,
            builder: (_, __) {
              return ClipRRect(
                borderRadius:
                    const BorderRadius.vertical(bottom: Radius.circular(9)),
                child: LinearProgressIndicator(
                  value: (1.0 - _countdownCtrl.value).clamp(0.0, 1.0),
                  minHeight: 2,
                  backgroundColor: _isCountdownPaused
                      ? c.border.withValues(alpha: 0.15)
                      : c.primary.withValues(alpha: 0.12),
                  valueColor: AlwaysStoppedAnimation<Color>(
                    _isCountdownPaused ? c.muted : c.primary,
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildCandidatesList(ThemeColors c, bool isId) {
    final candidates = _currentResult!.candidates;

    return Flexible(
      child: ListView.separated(
        physics: const BouncingScrollPhysics(),
        shrinkWrap: true,
        itemCount: candidates.length,
        separatorBuilder: (_, __) => const SizedBox(height: 8),
        itemBuilder: (context, index) {
          final match = candidates[index];
          return _buildCandidateCard(
            context,
            match: match,
            isTop: index == 0,
            c: c,
            isId: isId,
          );
        },
      ),
    );
  }

  Widget _buildCandidateCard(
    BuildContext context, {
    required AyahSearchMatch match,
    required bool isTop,
    required ThemeColors c,
    required bool isId,
  }) {
    final surahMeta = MushafProvider.instance.atlas.surah(match.surah);
    final surahTitle = isId
        ? (surahMeta?.latin.isNotEmpty == true
            ? surahMeta!.latin
            : (surahMeta?.arabic ?? '${match.surah}'))
        : (match.surahNameEn ?? surahMeta?.latin ?? '${match.surah}');

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => _selectCandidate(match.surah, match.ayah),
        borderRadius: BorderRadius.circular(16),
        hoverColor: c.primary.withValues(alpha: 0.08),
        splashColor: c.primary.withValues(alpha: 0.15),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          decoration: BoxDecoration(
            color: isTop
                ? c.surfaceHigh.withValues(alpha: 0.6)
                : c.bg.withValues(alpha: 0.45),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: isTop
                  ? c.primary.withValues(alpha: 0.38)
                  : c.border.withValues(alpha: 0.25),
              width: isTop ? 1.5 : 1,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Directionality(
                textDirection: TextDirection.ltr,
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 6, vertical: 1.5),
                      decoration: BoxDecoration(
                        color: c.primary.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(5),
                        border: Border.all(
                          color: c.primary.withValues(alpha: 0.22),
                          width: 0.8,
                        ),
                      ),
                      child: Text(
                        isId ? 'Ayat ${match.ayah}' : 'Ayah ${match.ayah}',
                        style: TextStyle(
                          fontFamily: 'cairo',
                          fontSize: 9.5,
                          fontWeight: FontWeight.bold,
                          color: c.primary,
                        ),
                      ),
                    ),
                    const Spacer(),
                    Text(
                      surahTitle,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: 'cairo',
                        fontWeight: FontWeight.bold,
                        fontSize: isId ? 13 : 12,
                        color: c.primary,
                      ),
                    ),
                  ],
                ),
              ),
              if (match.textUthmani != null &&
                  match.textUthmani!.isNotEmpty) ...[
                const SizedBox(height: 6),
                Builder(
                  builder: (_) {
                    final preview = VerseSpanBuilder.buildPreviewSpec(
                      rawText: match.textUthmani!,
                      startWord: match.startWordIdx,
                      endWord: match.endWordIdx,
                      startAyah: match.startAyah,
                      endAyah: match.endAyah,
                      currentAyah: match.ayah,
                      defaultColor: c.text.withValues(alpha: 0.75),
                      highlightColor: c.green,
                    );
                    return Text.rich(
                      TextSpan(children: preview.spans),
                      maxLines: preview.maxLines,
                      overflow: TextOverflow.ellipsis,
                      textDirection: TextDirection.rtl,
                      textAlign: TextAlign.right,
                    );
                  },
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _VoiceWaveBarsPainter extends CustomPainter {
  final int count;
  final double baseHeight;
  final double maxHeight;
  final double animationValue;
  final Color color;

  _VoiceWaveBarsPainter({
    required this.count,
    required this.baseHeight,
    required this.maxHeight,
    required this.animationValue,
    required this.color,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.fill;

    const double barWidth = 3.0;
    const double margin = 2.0;
    final double step = barWidth + (margin * 2);
    final double totalWidth = count * step;
    double startX = (size.width - totalWidth) / 2 + margin;
    final double centerY = size.height / 2;
    const rrectRadius = Radius.circular(2.0);

    for (int i = 0; i < count; i++) {
      final double h = (baseHeight +
              (maxHeight - baseHeight) *
                  math.sin((animationValue * math.pi) + (i * 0.7)).abs())
          .clamp(baseHeight, maxHeight);

      final rect = RRect.fromRectAndRadius(
        Rect.fromLTWH(startX, centerY - (h / 2), barWidth, h),
        rrectRadius,
      );
      canvas.drawRRect(rect, paint);
      startX += step;
    }
  }

  @override
  bool shouldRepaint(covariant _VoiceWaveBarsPainter oldDelegate) {
    return oldDelegate.animationValue != animationValue ||
        oldDelegate.color != color ||
        oldDelegate.count != count;
  }
}
