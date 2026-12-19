import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/app_state.dart';
import '../../../core/tv_cast_service.dart';
import 'dialog_base.dart';

/// Bottom sheet / adaptive modal for pairing & controlling **Mi-Qro TV Cast**
/// (Smart TV, Projector, or second browser running `/cast`).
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

  bool get _isId => AppState.instance.isIndonesian;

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

  void _copyReceiverLink() {
    HapticFeedback.selectionClick();
    Clipboard.setData(ClipboardData(text: TvCastService.receiverUrl));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          _isId
              ? 'Link TV Cast disalin: ${TvCastService.receiverUrl}'
              : 'TV Cast URL copied: ${TvCastService.receiverUrl}',
        ),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = AppState.instance.isDarkMode;
    final bg = isDark ? const Color(0xFF0B1713) : Colors.white;
    final card = isDark ? const Color(0xFF12251F) : const Color(0xFFF8FAFC);
    final fg = isDark ? Colors.white : const Color(0xFF0F172A);
    final sub = isDark ? const Color(0xFF94A3B8) : const Color(0xFF475569);
    const emerald = Color(0xFF10B981);

    final cast = TvCastService.instance;

    return ListenableBuilder(
      listenable: Listenable.merge([
        cast.isConnectedNotifier,
        cast.isConnectingNotifier,
        cast.roomCodeNotifier,
        cast.activeRelayCountNotifier,
        cast.themeNotifier,
        cast.fontScaleNotifier,
        cast.showTranslationNotifier,
        cast.showWordHighlightNotifier,
      ]),
      builder: (context, _) {
        final bool connected = cast.isConnectedNotifier.value;
        final bool connecting = cast.isConnectingNotifier.value;
        final String? code = cast.roomCodeNotifier.value;
        final int relays = cast.activeRelayCountNotifier.value;
        final TvCastTheme activeTheme = cast.themeNotifier.value;
        final double fontScale = cast.fontScaleNotifier.value;
        final bool showTr = cast.showTranslationNotifier.value;
        final bool showHl = cast.showWordHighlightNotifier.value;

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
                            _isId ? 'Mi-Qro TV Cast' : 'Mi-Qro TV Cast',
                            style: TextStyle(
                              color: fg,
                              fontSize: 16.5,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                          Text(
                            connected
                                ? (_isId
                                    ? 'Terhubung • Kode ${code ?? ""} ($relays relay)'
                                    : 'Connected • Code ${code ?? ""} ($relays relays)')
                                : (_isId
                                    ? 'Tampilkan Mushaf, Tarawih & Tajwid di TV / Proyektor'
                                    : 'Cast Mushaf, Tarawih & Tajweed to any TV / Projector'),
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
                const SizedBox(height: 16),

                if (!connected) ...[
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
                              ? '1. Buka halaman berikut di browser Smart TV / Laptop:'
                              : '1. Open this URL on your Smart TV / Laptop browser:',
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
                              onPressed: _copyReceiverLink,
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
                                    fontWeight: FontWeight.w900),
                              ),
                      ),
                    ],
                  ),
                  if (_errorText != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      _errorText!,
                      style: const TextStyle(
                        color: Color(0xFFEF4444),
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ] else ...[
                  // Connected Live Remote Controls
                  Container(
                    padding: const EdgeInsets.all(13),
                    decoration: BoxDecoration(
                      color: emerald.withValues(alpha: isDark ? 0.15 : 0.10),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: emerald.withValues(alpha: 0.45)),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.tv_rounded, color: emerald, size: 22),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            _isId
                                ? 'Layar TV tersinkron otomatis dengan Mushaf, AI Highlight & Akademi Tajwid.'
                                : 'TV display is auto-synced with Mushaf, AI Highlight & Tajweed Academy.',
                            style: TextStyle(
                              color: fg,
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),

                  // Theme picker
                  Text(
                    _isId ? 'Tema Layar TV' : 'TV Display Theme',
                    style: TextStyle(
                      color: fg,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      for (int i = 0; i < TvCastTheme.values.length; i++) ...[
                        if (i > 0) const SizedBox(width: 6),
                        Expanded(
                          child: _themeTile(
                            theme: TvCastTheme.values[i],
                            selected: activeTheme == TvCastTheme.values[i],
                            fg: fg,
                            onTap: () {
                              HapticFeedback.selectionClick();
                              cast.setTheme(TvCastTheme.values[i]);
                            },
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 14),

                  // Font size presets
                  Text(
                    _isId ? 'Ukuran Teks di TV' : 'TV Text Size',
                    style: TextStyle(
                      color: fg,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      for (final (scale, lbl) in [
                        (0.85, _isId ? 'Kecil' : 'Small'),
                        (1.0, _isId ? 'Standar' : 'Normal'),
                        (1.2, _isId ? 'Besar' : 'Large'),
                        (1.42, 'Tarawih XL'),
                      ])
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.only(right: 5),
                            child: ChoiceChip(
                              selected: (fontScale - scale).abs() < 0.05,
                              label: Text(
                                lbl,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w800,
                                  color: (fontScale - scale).abs() < 0.05
                                      ? Colors.white
                                      : fg,
                                ),
                              ),
                              selectedColor: emerald,
                              onSelected: (_) {
                                HapticFeedback.selectionClick();
                                cast.setFontScale(scale);
                              },
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),

                  // Toggles
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    activeTrackColor: emerald,
                    title: Text(
                      _isId
                          ? 'Tampilkan Terjemahan di TV'
                          : 'Show Translation on TV',
                      style: TextStyle(
                          color: fg, fontSize: 13, fontWeight: FontWeight.w800),
                    ),
                    value: showTr,
                    onChanged: cast.setShowTranslation,
                  ),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    activeTrackColor: emerald,
                    title: Text(
                      _isId
                          ? 'Highlight Kata AI Real-Time'
                          : 'Real-Time AI Word Highlight',
                      style: TextStyle(
                          color: fg, fontSize: 13, fontWeight: FontWeight.w800),
                    ),
                    value: showHl,
                    onChanged: cast.setShowWordHighlight,
                  ),
                  const SizedBox(height: 10),

                  // Sync now & Disconnect buttons
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () {
                            HapticFeedback.selectionClick();
                            unawaited(cast.broadcastCurrentAyahNow());
                          },
                          icon: const Icon(Icons.sync_rounded, size: 18),
                          label: Text(
                            _isId ? 'Kirim Ayat Ini' : 'Sync Ayah',
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFFEF4444),
                          ),
                          onPressed: () async {
                            HapticFeedback.mediumImpact();
                            await cast.disconnect();
                          },
                          icon: const Icon(Icons.cast_rounded, size: 18),
                          label: Text(
                            _isId ? 'Putuskan TV' : 'Disconnect',
                            style: const TextStyle(fontWeight: FontWeight.w900),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _themeTile({
    required TvCastTheme theme,
    required bool selected,
    required Color fg,
    required VoidCallback onTap,
  }) {
    final accent = Color(theme.accentHex);
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
        decoration: BoxDecoration(
          color: Color(theme.previewHex),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected ? accent : fg.withValues(alpha: 0.16),
            width: selected ? 2.2 : 1.0,
          ),
        ),
        child: Column(
          children: [
            Container(
              width: 14,
              height: 14,
              decoration: BoxDecoration(
                color: accent,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(height: 5),
            Text(
              _isId ? theme.labelId : theme.labelEn,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: theme == TvCastTheme.warmMushaf
                    ? const Color(0xFF1C1917)
                    : Colors.white,
                fontSize: 9.5,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TvCastQrScannerDialog extends StatefulWidget {
  final bool isId;
  const _TvCastQrScannerDialog({required this.isId});

  static Future<String?> show(BuildContext context, {required bool isId}) {
    return showAdaptiveModalSheet<String>(
      context: context,
      clipRadius: 24,
      builder: (_) => _TvCastQrScannerDialog(isId: isId),
    );
  }

  @override
  State<_TvCastQrScannerDialog> createState() => _TvCastQrScannerDialogState();
}

class _TvCastQrScannerDialogState extends State<_TvCastQrScannerDialog> {
  final MobileScannerController _scannerCtrl = MobileScannerController(
    detectionSpeed: DetectionSpeed.normal,
    facing: CameraFacing.back,
  );
  bool _done = false;

  @override
  void dispose() {
    _scannerCtrl.dispose();
    super.dispose();
  }

  void _onDetect(BarcodeCapture capture) {
    if (_done) return;
    for (final barcode in capture.barcodes) {
      final code = TvCastService.parseCastCode(barcode.rawValue ?? '');
      if (code != null) {
        _done = true;
        Navigator.of(context).pop(code);
        break;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = AppState.instance.isDarkMode;
    return Container(
      height: MediaQuery.of(context).size.height * 0.65,
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF0B1713) : Colors.white,
        borderRadius: DialogTokens.modalBorderRadius(context, 24),
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 14, 10, 10),
            child: Row(
              children: [
                const Icon(Icons.qr_code_scanner_rounded,
                    color: Color(0xFF10B981)),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    widget.isId
                        ? 'Arahkan kamera ke QR Code di Layar TV'
                        : 'Point camera at the QR Code on your TV',
                    style: TextStyle(
                      color: isDark ? Colors.white : const Color(0xFF0F172A),
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
          ),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(18),
              child: MobileScanner(
                controller: _scannerCtrl,
                onDetect: _onDetect,
              ),
            ),
          ),
          const SizedBox(height: 12),
        ],
      ),
    );
  }
}
