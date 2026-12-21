import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/app_state.dart';
import '../../../core/highlighting_controller.dart';
import '../../../core/tv_cast_service.dart';
import '../../../core/wearable_control_service.dart';
import 'dialog_base.dart';
import 'wearable_control_sheet.dart';

/// Bottom sheet / adaptive modal for pairing & controlling **Mi-Qro TV Cast**:
/// - 1-Tap Saved Favorite TVs & Permanent Kiosk Links (`?c=XXXXXX`)
/// - 4 TV Display Modes: Mushaf/Karaoke, Asymmetric Tasmi', Tarawih Auto-Dim, Laser Spotlight Tajwid
/// - Teacher Fath Hint ("Bantu 1 Kata"), Tarawih Khusyuk Dimmer, Word-to-TV Laser Zoom
class TvCastSheet extends StatefulWidget {
  const TvCastSheet({super.key});

  static Future<void> show(BuildContext context) {
    return showAdaptiveModalSheet<void>(
      context: context,
      clipRadius: 26,
      builder: (_) => const TvCastSheet(),
    );
  }

  @override
  State<TvCastSheet> createState() => _TvCastSheetState();
}

class _TvCastSheetState extends State<TvCastSheet> {
  final TextEditingController _codeCtrl = TextEditingController();
  String? _errorText;
  bool _playQoriOnSpotlight = true;

  bool get _isId => AppState.instance.isIndonesian;

  @override
  void initState() {
    super.initState();
    unawaited(TvCastService.instance.ensureFavoritesLoaded());
  }

  @override
  void dispose() {
    _codeCtrl.dispose();
    super.dispose();
  }

  Future<void> _connectWithCode(String raw) async {
    final code = TvCastService.parseCastCode(raw);
    if (code == null) {
      setState(() {
        _errorText = _isId
            ? 'Masukkan 6 digit angka kode TV (contoh: 482915).'
            : 'Enter a valid 6-digit TV code (e.g. 482915).';
      });
      return;
    }

    FocusScope.of(context).unfocus();
    setState(() => _errorText = null);
    HapticFeedback.selectionClick();

    final ok = await TvCastService.instance.connect(code);
    if (!mounted) return;
    if (!ok) {
      setState(() {
        _errorText = _isId
            ? 'Gagal terhubung ke relay. Periksa koneksi internet Anda.'
            : 'Unable to reach Cast relays. Check your internet connection.';
      });
    } else {
      HapticFeedback.mediumImpact();
      _codeCtrl.clear();
    }
  }

  Future<void> _scanTvQr() async {
    HapticFeedback.selectionClick();
    final scanned = await _TvCastQrScannerDialog.show(context, isId: _isId);
    if (scanned != null && mounted) {
      _codeCtrl.text = scanned;
      await _connectWithCode(scanned);
    }
  }

  Future<void> _openReceiverInBrowser() async {
    final uri = Uri.parse(TvCastService.receiverUrl);
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {}
  }

  void _copyUrl(String url, String label) {
    HapticFeedback.selectionClick();
    Clipboard.setData(ClipboardData(text: url));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('$label: $url'),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  Future<void> _showSaveFavoriteDialog(String code) async {
    final existing = TvCastService.instance.savedNameFor(code) ?? '';
    final nameCtrl = TextEditingController(
      text: existing.isNotEmpty
          ? existing
          : (_isId ? 'TV Ruang Tamu' : 'Living Room TV'),
    );
    final presets = _isId
        ? const [
            'TV Ruang Tamu',
            'Proyektor Masjid',
            'Kelas Tahsin',
            'TV Kamar',
          ]
        : const [
            'Living Room TV',
            'Masjid Projector',
            'Tahsin Class',
            'Bedroom TV',
          ];

    final savedName = await showDialog<String>(
      context: context,
      builder: (ctx) {
        final isDark = AppState.instance.isDarkMode;
        return AlertDialog(
          backgroundColor: isDark ? const Color(0xFF0E1F19) : Colors.white,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: Text(
            _isId ? 'Simpan TV Favorit' : 'Save Favorite TV',
            style: TextStyle(
              color: isDark ? Colors.white : const Color(0xFF0F172A),
              fontWeight: FontWeight.w900,
              fontSize: 16,
            ),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _isId
                    ? 'Simpan kode $code agar bisa tersambung 1 ketuk tanpa scan QR lagi.'
                    : 'Save code $code for 1-tap instant reconnection.',
                style: TextStyle(
                  color: isDark
                      ? const Color(0xFF94A3B8)
                      : const Color(0xFF475569),
                  fontSize: 12,
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: nameCtrl,
                autofocus: true,
                style: TextStyle(
                  color: isDark ? Colors.white : const Color(0xFF0F172A),
                  fontWeight: FontWeight.w700,
                ),
                decoration: InputDecoration(
                  hintText: _isId ? 'Nama TV / Lokasi' : 'TV Name / Room',
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: presets
                    .map(
                      (p) => ActionChip(
                        label: Text(p, style: const TextStyle(fontSize: 11.5)),
                        onPressed: () => nameCtrl.text = p,
                      ),
                    )
                    .toList(),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: Text(_isId ? 'Batal' : 'Cancel'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF10B981),
              ),
              onPressed: () => Navigator.of(ctx).pop(nameCtrl.text.trim()),
              child: Text(_isId ? 'Simpan' : 'Save'),
            ),
          ],
        );
      },
    );
    nameCtrl.dispose();

    if (savedName != null && savedName.isNotEmpty) {
      await TvCastService.instance.saveFavoriteTv(code, savedName);
      if (!mounted) return;
      HapticFeedback.mediumImpact();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            _isId
                ? 'TV "$savedName" ($code) disimpan ke favorit!'
                : 'Saved "$savedName" ($code) to favorites!',
          ),
          duration: const Duration(seconds: 2),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = AppState.instance.isDarkMode;
    final bg = isDark ? const Color(0xFF0B1713) : Colors.white;
    final card = isDark ? const Color(0xFF12251F) : const Color(0xFFF8FAFC);
    final fg = isDark ? Colors.white : const Color(0xFF0F172A);
    final sub = isDark ? const Color(0xFF94A3B8) : const Color(0xFF475569);
    const emerald = Color(0xFF10B981);
    const gold = Color(0xFFF59E0B);

    final cast = TvCastService.instance;

    return ListenableBuilder(
      listenable: Listenable.merge([
        cast.isConnectedNotifier,
        cast.isConnectingNotifier,
        cast.roomCodeNotifier,
        cast.activeRelayCountNotifier,
        cast.savedTvsNotifier,
        cast.displayModeNotifier,
        cast.themeNotifier,
        cast.fontScaleNotifier,
        cast.showTranslationNotifier,
        cast.showWordHighlightNotifier,
        cast.tvAudioEnabledNotifier,
        cast.mutePhoneWhenTvAudioNotifier,
        cast.tasmiRevealedCountNotifier,
        cast.tasmiTotalWordsNotifier,
        cast.tasmiAccuracyPctNotifier,
        cast.tasmiHintWordIndexNotifier,
        cast.autoDimEnabledNotifier,
        cast.autoDimSecondsNotifier,
        cast.isDimmedNotifier,
        cast.spotlightWordIndexNotifier,
      ]),
      builder: (context, _) {
        final bool connected = cast.isConnectedNotifier.value;
        final bool connecting = cast.isConnectingNotifier.value;
        final String? code = cast.roomCodeNotifier.value;
        final int relays = cast.activeRelayCountNotifier.value;
        final List<SavedCastTv> savedTvs = cast.savedTvsNotifier.value;
        final TvCastDisplayMode activeMode = cast.displayModeNotifier.value;
        final TvCastTheme activeTheme = cast.themeNotifier.value;
        final double fontScale = cast.fontScaleNotifier.value;
        final bool showTr = cast.showTranslationNotifier.value;
        final bool showHl = cast.showWordHighlightNotifier.value;
        final bool tvAudioOn = cast.tvAudioEnabledNotifier.value;
        final bool mutePhoneOn = cast.mutePhoneWhenTvAudioNotifier.value;
        final bool autoDim = cast.autoDimEnabledNotifier.value;
        final int autoDimSec = cast.autoDimSecondsNotifier.value;
        final bool isDimmed = cast.isDimmedNotifier.value;
        final int? spotIdx = cast.spotlightWordIndexNotifier.value;
        final List<String> ayahWords = cast.currentAyahWords;

        final bool isDesktop = !kIsWeb &&
            (defaultTargetPlatform == TargetPlatform.windows ||
                defaultTargetPlatform == TargetPlatform.linux ||
                defaultTargetPlatform == TargetPlatform.macOS);

        return Container(
          decoration: BoxDecoration(
            color: bg,
            borderRadius: DialogTokens.modalBorderRadius(context, 26),
          ),
          padding: EdgeInsets.fromLTRB(
            18,
            14,
            18,
            18 + MediaQuery.of(context).viewInsets.bottom,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Drag handle
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 14),
                    decoration: BoxDecoration(
                      color: fg.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
                ),

                // Header
                Row(
                  children: [
                    Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: connected
                              ? const [Color(0xFF10B981), Color(0xFF059669)]
                              : const [Color(0xFF0EA5E9), Color(0xFF0284C7)],
                        ),
                        borderRadius: BorderRadius.circular(13),
                      ),
                      child: Icon(
                        connected
                            ? Icons.cast_connected_rounded
                            : Icons.cast_rounded,
                        color: Colors.white,
                        size: 22,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Mi-Qro TV Cast',
                            style: TextStyle(
                              color: fg,
                              fontSize: 16.5,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                          Text(
                            connected
                                ? (_isId
                                    ? 'Terhubung • ${cast.savedNameFor(code) ?? "Kode ${code ?? ""}"} ($relays relay)'
                                    : 'Connected • ${cast.savedNameFor(code) ?? "Code ${code ?? ""}"} ($relays relays)')
                                : (_isId
                                    ? 'Mushaf, Tasmi\' Dual-Screen, Tarawih & Tajwid di TV'
                                    : 'Mushaf, Tasmi\' Dual-Screen, Masjid & Tajweed on TV'),
                            style: TextStyle(color: sub, fontSize: 11.5),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.of(context).pop(),
                      icon: Icon(Icons.close_rounded, color: sub),
                    ),
                  ],
                ),
                const SizedBox(height: 14),

                if (!connected) ...[
                  // Saved Favorite TVs (1-Tap Instant Connect)
                  if (savedTvs.isNotEmpty) ...[
                    Text(
                      _isId
                          ? 'TV Favorit (1-Ketuk Sambungkan)'
                          : 'Saved Favorite TVs (1-Tap Connect)',
                      style: TextStyle(
                        color: emerald,
                        fontSize: 12,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 8),
                    ...savedTvs.map((tv) {
                      return Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 9),
                        decoration: BoxDecoration(
                          color: card,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: emerald.withValues(alpha: 0.30),
                          ),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.tv_rounded,
                                color: emerald, size: 22),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    tv.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: fg,
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  Text(
                                    '${tv.code.substring(0, 3)} ${tv.code.substring(3)}',
                                    style: TextStyle(
                                      color: sub,
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              tooltip: _isId
                                  ? 'Salin Link Kiosk Permanen'
                                  : 'Copy Permanent Kiosk Link',
                              onPressed: () => _copyUrl(
                                TvCastService.permanentKioskUrlFor(tv.code,
                                    name: tv.name),
                                _isId ? 'Link Kiosk disalin' : 'Kiosk URL copied',
                              ),
                              icon: Icon(Icons.bookmark_rounded,
                                  color: gold, size: 19),
                            ),
                            IconButton(
                              tooltip: _isId ? 'Hapus' : 'Remove',
                              onPressed: () => cast.removeFavoriteTv(tv.code),
                              icon: Icon(Icons.delete_outline_rounded,
                                  color: sub, size: 19),
                            ),
                            FilledButton(
                              style: FilledButton.styleFrom(
                                backgroundColor: emerald,
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 12, vertical: 8),
                                minimumSize: Size.zero,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                              ),
                              onPressed: connecting
                                  ? null
                                  : () => _connectWithCode(tv.code),
                              child: Text(
                                _isId ? 'Cast' : 'Cast',
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                    }),
                    const SizedBox(height: 8),
                  ],

                  // Step 1: TV URL card
                  Container(
                    padding: const EdgeInsets.all(13),
                    decoration: BoxDecoration(
                      color: card,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: fg.withValues(alpha: 0.10)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _isId
                              ? '1. Buka halaman berikut di browser Smart TV / Proyektor:'
                              : '1. Open this URL on your Smart TV / Projector browser:',
                          style: TextStyle(
                            color: sub,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 10, vertical: 8),
                                decoration: BoxDecoration(
                                  color: emerald.withValues(alpha: 0.10),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Text(
                                  TvCastService.receiverUrl,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: emerald,
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            IconButton.filledTonal(
                              tooltip: _isId ? 'Salin Link' : 'Copy Link',
                              onPressed: () => _copyUrl(
                                TvCastService.receiverUrl,
                                _isId ? 'Link TV Cast disalin' : 'TV Cast URL copied',
                              ),
                              icon: const Icon(Icons.copy_rounded, size: 18),
                            ),
                            IconButton.filledTonal(
                              tooltip: _isId ? 'Buka di Browser' : 'Open URL',
                              onPressed: _openReceiverInBrowser,
                              icon: const Icon(Icons.open_in_new_rounded,
                                  size: 18),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),

                  // Step 2: Scan QR or Enter 6-digit code
                  Text(
                    _isId
                        ? '2. Scan QR di layar TV atau masukkan 6 digit kodenya:'
                        : '2. Scan the TV QR code or enter its 6-digit code:',
                    style: TextStyle(
                      color: sub,
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 10),

                  if (!isDesktop) ...[
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: emerald,
                          padding: const EdgeInsets.symmetric(vertical: 13),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        onPressed: connecting ? null : _scanTvQr,
                        icon: const Icon(Icons.qr_code_scanner_rounded),
                        label: Text(
                          _isId
                              ? 'Pindai QR di Layar TV'
                              : 'Scan TV QR Code',
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],

                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _codeCtrl,
                          keyboardType: TextInputType.number,
                          maxLength: 6,
                          style: TextStyle(
                            color: fg,
                            fontSize: 18,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 4,
                          ),
                          decoration: InputDecoration(
                            counterText: '',
                            hintText: '482915',
                            hintStyle: TextStyle(
                              color: sub.withValues(alpha: 0.45),
                              letterSpacing: 4,
                            ),
                            filled: true,
                            fillColor: card,
                            contentPadding: const EdgeInsets.symmetric(
                                horizontal: 14, vertical: 12),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(14),
                              borderSide: BorderSide(
                                  color: fg.withValues(alpha: 0.14)),
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(14),
                              borderSide: BorderSide(
                                  color: fg.withValues(alpha: 0.14)),
                            ),
                          ),
                          onSubmitted: _connectWithCode,
                        ),
                      ),
                      const SizedBox(width: 10),
                      FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFF0EA5E9),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 18, vertical: 14),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        onPressed: connecting
                            ? null
                            : () => _connectWithCode(_codeCtrl.text),
                        child: connecting
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2.2,
                                  color: Colors.white,
                                ),
                              )
                            : Text(
                                _isId ? 'Hubungkan' : 'Connect',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                      ),
                    ],
                  ),
                  if (_errorText != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      _errorText!,
                      style: const TextStyle(
                        color: Color(0xFFF43F5E),
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ] else ...[
                  // ======================================================
                  // CONNECTED REMOTE CONTROL PANEL
                  // ======================================================
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: emerald.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(16),
                      border:
                          Border.all(color: emerald.withValues(alpha: 0.45)),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.cast_connected_rounded,
                            color: emerald, size: 22),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _isId
                                    ? 'Live • ${cast.savedNameFor(code) ?? "TV $code"}'
                                    : 'Live • ${cast.savedNameFor(code) ?? "TV $code"}',
                                style: TextStyle(
                                  color: fg,
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                              Text(
                                _isId
                                    ? activeMode.descId
                                    : activeMode.descEn,
                                style: TextStyle(color: sub, fontSize: 11.2),
                              ),
                            ],
                          ),
                        ),
                        if (code != null) ...[
                          IconButton(
                            tooltip: _isId
                                ? 'Simpan ke TV Favorit'
                                : 'Save to Favorite TVs',
                            onPressed: () => _showSaveFavoriteDialog(code),
                            icon: Icon(
                              cast.isSavedFavorite(code)
                                  ? Icons.star_rounded
                                  : Icons.star_border_rounded,
                              color: gold,
                              size: 22,
                            ),
                          ),
                          IconButton(
                            tooltip: _isId
                                ? 'Salin Link Kiosk Permanen'
                                : 'Copy Permanent Kiosk Link',
                            onPressed: () => _copyUrl(
                              TvCastService.permanentKioskUrlFor(
                                code,
                                name: cast.savedNameFor(code),
                              ),
                              _isId ? 'Link Kiosk disalin' : 'Kiosk URL copied',
                            ),
                            icon: Icon(Icons.bookmark_add_outlined,
                                color: fg, size: 20),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),

                  // 4-Way Flagship Display Mode Selector
                  Text(
                    _isId ? 'Mode Tampilan Layar TV' : 'TV Display Mode',
                    style: TextStyle(
                      color: sub,
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 8),
                  GridView.count(
                    crossAxisCount: 2,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    mainAxisSpacing: 8,
                    crossAxisSpacing: 8,
                    childAspectRatio: 2.85,
                    children: TvCastDisplayMode.values.map((m) {
                      final selected = activeMode == m;
                      final IconData icon = switch (m) {
                        TvCastDisplayMode.mushaf => Icons.menu_book_rounded,
                        TvCastDisplayMode.mushafPage =>
                          Icons.auto_stories_rounded,
                        TvCastDisplayMode.tasmi => Icons.psychology_alt_rounded,
                        TvCastDisplayMode.tarawih => Icons.mosque_rounded,
                        TvCastDisplayMode.spotlight => Icons.highlight_rounded,
                      };
                      final Color accent = switch (m) {
                        TvCastDisplayMode.mushaf => emerald,
                        TvCastDisplayMode.mushafPage => const Color(0xFF14B8A6),
                        TvCastDisplayMode.tasmi => const Color(0xFF0EA5E9),
                        TvCastDisplayMode.tarawih => gold,
                        TvCastDisplayMode.spotlight => const Color(0xFFA855F7),
                      };
                      return InkWell(
                        borderRadius: BorderRadius.circular(13),
                        onTap: () {
                          HapticFeedback.selectionClick();
                          cast.setDisplayMode(m);
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 8),
                          decoration: BoxDecoration(
                            color: selected
                                ? accent.withValues(alpha: 0.18)
                                : card,
                            borderRadius: BorderRadius.circular(13),
                            border: Border.all(
                              color: selected
                                  ? accent
                                  : fg.withValues(alpha: 0.12),
                              width: selected ? 1.8 : 1,
                            ),
                          ),
                          child: Row(
                            children: [
                              Icon(icon,
                                  color: selected ? accent : sub, size: 19),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  _isId ? m.labelId : m.labelEn,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: selected ? fg : sub,
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 12),

                  // ----------------------------------------------------------
                  // CONTEXTUAL PANEL A: ASYMMETRIC TASMI' DUAL-SCREEN
                  // ----------------------------------------------------------
                  if (activeMode == TvCastDisplayMode.tasmi) ...[
                    Container(
                      padding: const EdgeInsets.all(13),
                      decoration: BoxDecoration(
                        color: const Color(0xFF0EA5E9).withValues(alpha: 0.10),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color:
                              const Color(0xFF0EA5E9).withValues(alpha: 0.40),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Icon(Icons.verified_user_rounded,
                                  color: Color(0xFF38BDF8), size: 18),
                              const SizedBox(width: 7),
                              Expanded(
                                child: Text(
                                  _isId
                                      ? "Ujian Tasmi' • TV Blur, HP Penuh"
                                      : "Tasmi' Exam • TV Masked, Phone Full",
                                  style: TextStyle(
                                    color: fg,
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 8, vertical: 3),
                                decoration: BoxDecoration(
                                  color: emerald.withValues(alpha: 0.18),
                                  borderRadius: BorderRadius.circular(99),
                                ),
                                child: Text(
                                  '${cast.tasmiRevealedCountNotifier.value}/${cast.tasmiTotalWordsNotifier.value} • ${cast.tasmiAccuracyPctNotifier.value}%',
                                  style: const TextStyle(
                                    color: emerald,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Expanded(
                                flex: 3,
                                child: FilledButton.icon(
                                  style: FilledButton.styleFrom(
                                    backgroundColor: gold,
                                    foregroundColor: const Color(0xFF1C1002),
                                    padding: const EdgeInsets.symmetric(
                                        vertical: 11),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                  ),
                                  onPressed: () {
                                    HapticFeedback.mediumImpact();
                                    final hinted = cast.triggerTasmiFathHint();
                                    if (hinted != null && mounted) {
                                      ScaffoldMessenger.of(context)
                                          .showSnackBar(
                                        SnackBar(
                                          content: Text(
                                            _isId
                                                ? '✨ Bantuan Fath dikirim ke TV: $hinted'
                                                : '✨ Fath hint sent to TV: $hinted',
                                          ),
                                          duration: const Duration(seconds: 2),
                                        ),
                                      );
                                    }
                                  },
                                  icon: const Icon(Icons.auto_awesome_rounded,
                                      size: 18),
                                  label: Text(
                                    _isId
                                        ? 'Bantu 1 Kata (Fath)'
                                        : 'Hint 1 Word (Fath)',
                                    style: const TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                flex: 2,
                                child: OutlinedButton.icon(
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: fg,
                                    side: BorderSide(
                                        color: fg.withValues(alpha: 0.22)),
                                    padding: const EdgeInsets.symmetric(
                                        vertical: 11),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                  ),
                                  onPressed: () {
                                    HapticFeedback.selectionClick();
                                    cast.resetTasmiVerse();
                                  },
                                  icon: const Icon(Icons.visibility_off_rounded,
                                      size: 16),
                                  label: Text(
                                    _isId ? 'Ulangi' : 'Reset',
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],

                  // ----------------------------------------------------------
                  // CONTEXTUAL PANEL B: TARAWIH / MASJID AUTO-KHUSYUK DIMMER
                  // ----------------------------------------------------------
                  if (activeMode == TvCastDisplayMode.tarawih) ...[
                    Container(
                      padding: const EdgeInsets.all(13),
                      decoration: BoxDecoration(
                        color: gold.withValues(alpha: 0.10),
                        borderRadius: BorderRadius.circular(16),
                        border:
                            Border.all(color: gold.withValues(alpha: 0.40)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SwitchListTile.adaptive(
                            contentPadding: EdgeInsets.zero,
                            dense: true,
                            activeTrackColor: gold,
                            title: Text(
                              _isId
                                  ? 'Auto-Redup Saat Ruku\' / Sujud'
                                  : 'Auto-Dim on Ruku / Sujud Pause',
                              style: TextStyle(
                                color: fg,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            subtitle: Text(
                              _isId
                                  ? 'Redup otomatis jika hening $autoDimSec detik, menyala saat bacaan lanjut'
                                  : 'Dims after ${autoDimSec}s silence, wakes on recitation',
                              style: TextStyle(color: sub, fontSize: 11),
                            ),
                            value: autoDim,
                            onChanged: cast.setAutoDimEnabled,
                          ),
                          if (autoDim) ...[
                            const SizedBox(height: 6),
                            Row(
                              children: [8, 12, 20].map((sec) {
                                final sel = autoDimSec == sec;
                                return Expanded(
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 3),
                                    child: InkWell(
                                      borderRadius: BorderRadius.circular(10),
                                      onTap: () => cast.setAutoDimSeconds(sec),
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                            vertical: 6),
                                        decoration: BoxDecoration(
                                          color: sel
                                              ? gold.withValues(alpha: 0.24)
                                              : card,
                                          borderRadius:
                                              BorderRadius.circular(10),
                                          border: Border.all(
                                            color: sel
                                                ? gold
                                                : fg.withValues(alpha: 0.12),
                                          ),
                                        ),
                                        alignment: Alignment.center,
                                        child: Text(
                                          _isId ? '$sec dtk' : '${sec}s',
                                          style: TextStyle(
                                            color: sel ? gold : sub,
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                );
                              }).toList(),
                            ),
                          ],
                          const SizedBox(height: 10),
                          SizedBox(
                            width: double.infinity,
                            child: OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                foregroundColor: isDimmed ? emerald : gold,
                                side: BorderSide(
                                  color: (isDimmed ? emerald : gold)
                                      .withValues(alpha: 0.55),
                                ),
                                padding:
                                    const EdgeInsets.symmetric(vertical: 10),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                              onPressed: () {
                                HapticFeedback.selectionClick();
                                cast.setDimmed(!isDimmed);
                              },
                              icon: Icon(
                                isDimmed
                                    ? Icons.wb_sunny_rounded
                                    : Icons.nights_stay_rounded,
                                size: 18,
                              ),
                              label: Text(
                                isDimmed
                                    ? (_isId
                                        ? 'Nyalakan Layar TV Sekarang'
                                        : 'Wake TV Screen Now')
                                    : (_isId
                                        ? 'Redupkan Layar TV (Mode Khusyuk)'
                                        : 'Dim TV Screen (Khusyuk Mode)'),
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],

                  // ----------------------------------------------------------
                  // CONTEXTUAL PANEL C: LASER SPOTLIGHT TAJWID WORD CHIPS
                  // ----------------------------------------------------------
                  if ((activeMode == TvCastDisplayMode.spotlight ||
                          activeMode == TvCastDisplayMode.mushaf ||
                          activeMode == TvCastDisplayMode.mushafPage) &&
                      ayahWords.isNotEmpty) ...[
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFFA855F7).withValues(alpha: 0.09),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color:
                              const Color(0xFFA855F7).withValues(alpha: 0.34),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Icon(Icons.highlight_rounded,
                                  color: Color(0xFFC084FC), size: 17),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  _isId
                                      ? 'Laser Spotlight — Ketuk kata untuk Zoom di TV'
                                      : 'Laser Spotlight — Tap a word to Zoom on TV',
                                  style: TextStyle(
                                    color: fg,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                              if (spotIdx != null)
                                TextButton(
                                  style: TextButton.styleFrom(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 8, vertical: 2),
                                    minimumSize: Size.zero,
                                  ),
                                  onPressed: cast.clearSpotlight,
                                  child: Text(
                                    _isId ? 'Tutup' : 'Clear',
                                    style: const TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Directionality(
                            textDirection: TextDirection.rtl,
                            child: SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: Row(
                                children: List.generate(ayahWords.length, (i) {
                                  final sel = spotIdx == i;
                                  return Padding(
                                    padding: const EdgeInsets.only(left: 6),
                                    child: InkWell(
                                      borderRadius: BorderRadius.circular(12),
                                      onTap: () {
                                        HapticFeedback.selectionClick();
                                        cast.spotlightWord(
                                          i,
                                          playQori: _playQoriOnSpotlight,
                                        );
                                      },
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 12, vertical: 6),
                                        decoration: BoxDecoration(
                                          color: sel
                                              ? const Color(0xFFA855F7)
                                                  .withValues(alpha: 0.28)
                                              : card,
                                          borderRadius:
                                              BorderRadius.circular(12),
                                          border: Border.all(
                                            color: sel
                                                ? const Color(0xFFC084FC)
                                                : fg.withValues(alpha: 0.14),
                                            width: sel ? 1.8 : 1,
                                          ),
                                        ),
                                        child: Text(
                                          ayahWords[i],
                                          style: TextStyle(
                                            fontFamily:
                                                QuranTypography.quranWordsFont,
                                            fontFamilyFallback: const [
                                              'AmiriQuran',
                                              'Amiri',
                                            ],
                                            color: fg,
                                            fontSize: 22,
                                            height: 1.6,
                                          ),
                                        ),
                                      ),
                                    ),
                                  );
                                }),
                              ),
                            ),
                          ),
                          const SizedBox(height: 4),
                          Row(
                            children: [
                              Checkbox(
                                value: _playQoriOnSpotlight,
                                activeColor: const Color(0xFFA855F7),
                                visualDensity: VisualDensity.compact,
                                onChanged: (v) => setState(
                                    () => _playQoriOnSpotlight = v ?? true),
                              ),
                              Text(
                                _isId
                                    ? 'Putar audio Qori saat kata di-zoom'
                                    : 'Play Qori audio when word is zoomed',
                                style: TextStyle(color: sub, fontSize: 11.5),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],

                  // Theme picker
                  Text(
                    _isId ? 'Tema Layar TV' : 'TV Screen Theme',
                    style: TextStyle(
                      color: sub,
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: TvCastTheme.values.map((t) {
                      final selected = activeTheme == t;
                      return InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: () {
                          HapticFeedback.selectionClick();
                          cast.setTheme(t);
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 11, vertical: 8),
                          decoration: BoxDecoration(
                            color: Color(t.previewHex),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: selected
                                  ? Color(t.accentHex)
                                  : fg.withValues(alpha: 0.18),
                              width: selected ? 2.2 : 1,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 10,
                                height: 10,
                                decoration: BoxDecoration(
                                  color: Color(t.accentHex),
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Text(
                                _isId ? t.labelId : t.labelEn,
                                style: TextStyle(
                                  color: t == TvCastTheme.warmMushaf
                                      ? const Color(0xFF1C1917)
                                      : Colors.white,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 12),

                  // Font size presets
                  Text(
                    _isId ? 'Ukuran Huruf Arab di TV' : 'TV Arabic Font Scale',
                    style: TextStyle(
                      color: sub,
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      for (final preset in const [
                        (0.85, 'S'),
                        (1.0, 'M'),
                        (1.2, 'L'),
                        (1.4, 'XL'),
                      ])
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 3),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(12),
                              onTap: () {
                                HapticFeedback.selectionClick();
                                cast.setFontScale(preset.$1);
                              },
                              child: Container(
                                padding:
                                    const EdgeInsets.symmetric(vertical: 9),
                                decoration: BoxDecoration(
                                  color: (fontScale - preset.$1).abs() < 0.06
                                      ? emerald.withValues(alpha: 0.18)
                                      : card,
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: (fontScale - preset.$1).abs() < 0.06
                                        ? emerald
                                        : fg.withValues(alpha: 0.12),
                                  ),
                                ),
                                alignment: Alignment.center,
                                child: Text(
                                  preset.$2,
                                  style: TextStyle(
                                    color: (fontScale - preset.$1).abs() < 0.06
                                        ? emerald
                                        : fg,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),

                  // Audio & 0ms Sync Panel
                  Container(
                    padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
                    decoration: BoxDecoration(
                      color: emerald.withValues(alpha: isDark ? 0.11 : 0.07),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: emerald.withValues(alpha: 0.34),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(Icons.volume_up_rounded,
                                color: emerald, size: 18),
                            const SizedBox(width: 7),
                            Expanded(
                              child: Text(
                                _isId
                                    ? 'Audio Murottal & Sinkronisasi TV (0ms)'
                                    : 'TV Murottal Audio & 0ms Sync',
                                style: TextStyle(
                                  color: fg,
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                            ),
                          ],
                        ),
                        SwitchListTile.adaptive(
                          contentPadding: EdgeInsets.zero,
                          dense: true,
                          activeTrackColor: emerald,
                          title: Text(
                            _isId
                                ? 'Putar Suara Murottal di Speaker TV'
                                : 'Play Murottal Audio on TV Speakers',
                            style: TextStyle(
                                color: fg,
                                fontSize: 12.6,
                                fontWeight: FontWeight.w700),
                          ),
                          subtitle: Text(
                            _isId
                                ? 'TV memutar audio & menggerakkan backlight langsung 0ms'
                                : 'TV plays audio locally for 0ms word highlight sync',
                            style: TextStyle(color: sub, fontSize: 11),
                          ),
                          value: tvAudioOn,
                          onChanged: cast.setTvAudioEnabled,
                        ),
                        if (tvAudioOn)
                          SwitchListTile.adaptive(
                            contentPadding: EdgeInsets.zero,
                            dense: true,
                            activeTrackColor: emerald,
                            title: Text(
                              _isId
                                  ? 'Bisukan Speaker HP saat TV Bersuara'
                                  : 'Mute Phone Speakers While Casting',
                              style: TextStyle(
                                  color: fg,
                                  fontSize: 12.6,
                                  fontWeight: FontWeight.w700),
                            ),
                            subtitle: Text(
                              _isId
                                  ? 'Mencegah suara dobel/gema antara HP & TV'
                                  : 'Prevents double audio echo between phone and TV',
                              style: TextStyle(color: sub, fontSize: 11),
                            ),
                            value: mutePhoneOn,
                            onChanged: cast.setMutePhoneWhenTvAudio,
                          ),
                        Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: Text(
                            _isId
                                ? 'Tips: Jika browser TV memblokir autoplay, klik tombol "🔊 Suara TV" atau tekan OK di remote TV 1x.'
                                : 'Tip: If the TV browser blocks autoplay, click "🔊 TV Audio" or press OK on the TV remote once.',
                            style: TextStyle(
                              color: sub,
                              fontSize: 10.8,
                              fontStyle: FontStyle.italic,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),

                  // Smartwatch Remote shortcut for hands-free TV Cast control
                  ValueListenableBuilder<WearableSkipMode>(
                    valueListenable:
                        WearableControlService.instance.skipModeNotifier,
                    builder: (context, skipMode, _) {
                      const sky = Color(0xFF0EA5E9);
                      return InkWell(
                        borderRadius: BorderRadius.circular(14),
                        onTap: () => WearableControlSheet.show(context),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: sky.withValues(alpha: isDark ? 0.12 : 0.07),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: sky.withValues(alpha: 0.30),
                            ),
                          ),
                          child: Row(
                            children: [
                              const Icon(Icons.watch_rounded,
                                  color: sky, size: 20),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      _isId
                                          ? 'Kontrol TV dari Smartwatch (Aolon / BT)'
                                          : 'Control TV from Smartwatch (Aolon / BT)',
                                      style: TextStyle(
                                        color: fg,
                                        fontSize: 12.2,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                    const SizedBox(height: 1),
                                    Text(
                                      _isId
                                          ? 'Next/Prev di jam ganti surat & layar TV • ${skipMode.shortBadge(true)}'
                                          : 'Watch Next/Prev switches Surah & TV screen • ${skipMode.shortBadge(false)}',
                                      style: TextStyle(
                                        color: sub,
                                        fontSize: 10.8,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const Icon(Icons.chevron_right_rounded,
                                  color: sky, size: 20),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: 8),

                  // Display toggles
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    activeTrackColor: emerald,
                    title: Text(
                      _isId
                          ? 'Tampilkan Terjemahan di TV'
                          : 'Show Translation on TV',
                      style: TextStyle(
                          color: fg,
                          fontSize: 13,
                          fontWeight: FontWeight.w700),
                    ),
                    value: showTr,
                    onChanged: cast.setShowTranslation,
                  ),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    activeTrackColor: emerald,
                    title: Text(
                      _isId
                          ? 'Sorotan Kata AI Real-Time'
                          : 'Real-Time AI Word Highlight',
                      style: TextStyle(
                          color: fg,
                          fontSize: 13,
                          fontWeight: FontWeight.w700),
                    ),
                    value: showHl,
                    onChanged: cast.setShowWordHighlight,
                  ),
                  const SizedBox(height: 10),

                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFFF43F5E),
                        side: BorderSide(
                            color: const Color(0xFFF43F5E)
                                .withValues(alpha: 0.45)),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      onPressed: () async {
                        HapticFeedback.mediumImpact();
                        await cast.disconnect();
                      },
                      icon: const Icon(Icons.cast_rounded),
                      label: Text(
                        _isId ? 'Putuskan Koneksi TV' : 'Disconnect TV Cast',
                        style: const TextStyle(fontWeight: FontWeight.w900),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Full-screen modal QR scanner tuned for `miqro-cast:XXXXXX` codes displayed on `/cast`.
class _TvCastQrScannerDialog extends StatefulWidget {
  final bool isId;
  const _TvCastQrScannerDialog({required this.isId});

  static Future<String?> show(BuildContext context, {required bool isId}) {
    return showDialog<String>(
      context: context,
      barrierColor: Colors.black87,
      builder: (_) => _TvCastQrScannerDialog(isId: isId),
    );
  }

  @override
  State<_TvCastQrScannerDialog> createState() => _TvCastQrScannerDialogState();
}

class _TvCastQrScannerDialogState extends State<_TvCastQrScannerDialog> {
  final MobileScannerController _scannerCtrl = MobileScannerController(
    detectionSpeed: DetectionSpeed.noDuplicates,
  );
  bool _popped = false;

  @override
  void dispose() {
    _scannerCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.black,
      insetPadding: const EdgeInsets.all(16),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      clipBehavior: Clip.antiAlias,
      child: SizedBox(
        height: 430,
        child: Stack(
          fit: StackFit.expand,
          children: [
            MobileScanner(
              controller: _scannerCtrl,
              onDetect: (capture) {
                if (_popped) return;
                for (final barcode in capture.barcodes) {
                  final raw = barcode.rawValue;
                  if (raw == null) continue;
                  final code = TvCastService.parseCastCode(raw);
                  if (code != null) {
                    _popped = true;
                    HapticFeedback.mediumImpact();
                    Navigator.of(context).pop(code);
                    return;
                  }
                }
              },
            ),
            // Target viewfinder
            Center(
              child: Container(
                width: 220,
                height: 220,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(
                    color: const Color(0xFF10B981),
                    width: 3,
                  ),
                ),
              ),
            ),
            Positioned(
              top: 12,
              left: 16,
              right: 12,
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.isId
                          ? 'Arahkan ke QR di layar TV'
                          : 'Point camera at TV QR Code',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        shadows: [Shadow(blurRadius: 8, color: Colors.black)],
                      ),
                    ),
                  ),
                  IconButton.filled(
                    style: IconButton.styleFrom(
                      backgroundColor: Colors.black54,
                      foregroundColor: Colors.white,
                    ),
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
