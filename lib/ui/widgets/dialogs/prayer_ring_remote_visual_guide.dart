import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/platform_utils.dart';
import '../../../core/prayer_ring_remote_service.dart';

/// Visual device model tab shown in [PrayerRingVisualPairingCard].
enum VisualRemoteModel {
  tiktokOval,
  magicseeR1,
}

/// Interactive visual hardware diagram & step-by-step Bluetooth pairing guide
/// for:
/// 1. **TikTok / D-Pad Scroll Remote** (LED, ▲▼◄► ring, center dome, bottom
///    shutter dome, right-side power switch).
/// 2. **Magicsee R1 / Mini Bluetooth Game Controller** (front & rear views with
///    numbered callouts (1)-(7), A/B/C/D buttons, M+A/M+C/M+D mode guide, and
///    Unpair/Re-pair troubleshooting per panduandaring.com/p/7q0Mwz).
///
/// Highlights the exact pressed button LIVE when a real Bluetooth signal arrives.
class PrayerRingVisualPairingCard extends StatefulWidget {
  final bool isDark;
  final bool isId;
  final PrayerRingPreset activePreset;
  final RingSignalEvent? lastSignal;
  final bool pulseActive;
  final bool isConnected;
  final bool invertDirection;
  final VoidCallback? onOpenBluetoothSettings;
  final VoidCallback? onScanWebDevices;

  const PrayerRingVisualPairingCard({
    super.key,
    required this.isDark,
    required this.isId,
    required this.activePreset,
    required this.lastSignal,
    required this.pulseActive,
    required this.isConnected,
    required this.invertDirection,
    this.onOpenBluetoothSettings,
    this.onScanWebDevices,
  });

  @override
  State<PrayerRingVisualPairingCard> createState() =>
      _PrayerRingVisualPairingCardState();
}

class _PrayerRingVisualPairingCardState
    extends State<PrayerRingVisualPairingCard> {
  late VisualRemoteModel _selectedModel;
  bool _userPickedModel = false;
  bool _expanded = true;

  @override
  void initState() {
    super.initState();
    _selectedModel = _modelForPreset(widget.activePreset);
  }

  @override
  void didUpdateWidget(covariant PrayerRingVisualPairingCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_userPickedModel && oldWidget.activePreset != widget.activePreset) {
      _selectedModel = _modelForPreset(widget.activePreset);
    }
  }

  VisualRemoteModel _modelForPreset(PrayerRingPreset preset) {
    if (preset == PrayerRingPreset.tiktokRing) {
      return VisualRemoteModel.tiktokOval;
    }
    return VisualRemoteModel.magicseeR1;
  }

  String? _activeHighlightZone() {
    if (!widget.pulseActive || widget.lastSignal == null) return null;
    final key = widget.lastSignal!.keyId;
    switch (key) {
      case 'SWIPE_UP':
      case 'KEYCODE_DPAD_UP':
      case 'JOYSTICK_UP':
      case 'KEYCODE_PAGE_UP':
      case 'KEYCODE_VOLUME_UP':
        return 'up';
      case 'SWIPE_DOWN':
      case 'KEYCODE_DPAD_DOWN':
      case 'JOYSTICK_DOWN':
      case 'KEYCODE_PAGE_DOWN':
      case 'KEYCODE_VOLUME_DOWN':
        return 'down';
      case 'SWIPE_LEFT':
      case 'KEYCODE_DPAD_LEFT':
      case 'JOYSTICK_LEFT':
      case 'KEYCODE_MEDIA_PREVIOUS':
        return 'left';
      case 'SWIPE_RIGHT':
      case 'KEYCODE_DPAD_RIGHT':
      case 'JOYSTICK_RIGHT':
      case 'KEYCODE_MEDIA_NEXT':
        return 'right';
      case 'BT_POINTER_TAP':
      case 'KEYCODE_DPAD_CENTER':
      case 'KEYCODE_ENTER':
      case 'KEYCODE_MEDIA_PLAY_PAUSE':
      case 'KEYCODE_SPACE':
        return 'center';
      case 'KEYCODE_CAMERA':
      case 'KEYCODE_HEADSETHOOK':
        return 'camera';
      case 'KEYCODE_BUTTON_A':
        return 'A';
      case 'KEYCODE_BUTTON_B':
        return 'B';
      case 'KEYCODE_BUTTON_C':
      case 'KEYCODE_BUTTON_X':
        return 'C';
      case 'KEYCODE_BUTTON_D':
      case 'KEYCODE_BUTTON_Y':
        return 'D';
      case 'KEYCODE_BACK':
      case 'KEYCODE_ESCAPE':
        return 'back';
      default:
        return 'center';
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool dark = widget.isDark;
    final bool isId = widget.isId;
    final Color cardBg = dark ? const Color(0xFF11222C) : Colors.white;
    final Color cardBorder =
        dark ? Colors.white.withValues(alpha: 0.10) : const Color(0xFFE2E8F0);
    final Color ink = dark ? Colors.white : const Color(0xFF0F172A);
    final Color inkSub = dark ? Colors.white60 : const Color(0xFF64748B);
    const Color emerald = Color(0xFF10B981);
    const Color sky = Color(0xFF0284C7);
    final String? highlight = _activeHighlightZone();

    return Container(
      key: const ValueKey('ring_visual_pairing_card'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: widget.pulseActive
              ? emerald
              : sky.withValues(alpha: dark ? 0.35 : 0.28),
          width: widget.pulseActive ? 1.8 : 1.1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Collapsible Header
          InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => setState(() => _expanded = !_expanded),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(7),
                  decoration: BoxDecoration(
                    color: sky.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(
                    Icons.bluetooth_searching_rounded,
                    size: 18,
                    color: sky,
                  ),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        isId
                            ? 'Panduan Visual & Pairing Remote'
                            : 'Visual Remote Diagram & Pairing Guide',
                        style: TextStyle(
                          color: ink,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      Text(
                        isId
                            ? 'Diagram tombol, mode M+A/C/D & langkah Bluetooth'
                            : 'Button layout, M+A/C/D modes & Bluetooth steps',
                        style: TextStyle(color: inkSub, fontSize: 11),
                      ),
                    ],
                  ),
                ),
                Icon(
                  _expanded
                      ? Icons.keyboard_arrow_up_rounded
                      : Icons.keyboard_arrow_down_rounded,
                  color: inkSub,
                ),
              ],
            ),
          ),

          if (_expanded) ...[
            const SizedBox(height: 11),

            // Model Switcher: Remote TikTok Oval vs Magicsee R1 Controller
            Container(
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                color: dark
                    ? Colors.black.withValues(alpha: 0.28)
                    : const Color(0xFFF1F5F9),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  _modelTab(
                    model: VisualRemoteModel.tiktokOval,
                    icon: Icons.control_camera_rounded,
                    label: isId ? 'Remote TikTok ▲▼◄►' : 'TikTok ▲▼◄► Remote',
                    dark: dark,
                    inkSub: inkSub,
                  ),
                  const SizedBox(width: 4),
                  _modelTab(
                    model: VisualRemoteModel.magicseeR1,
                    icon: Icons.sports_esports_rounded,
                    label: isId ? 'Magicsee R1 / Mini' : 'Magicsee R1 / Mini',
                    dark: dark,
                    inkSub: inkSub,
                  ),
                ],
              ),
            ),

            const SizedBox(height: 12),

            // Visual Hardware Diagram Container
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: dark
                      ? const [Color(0xFF0A1922), Color(0xFF0E2330)]
                      : const [Color(0xFFF0F9FF), Color(0xFFECFDF5)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: widget.pulseActive
                      ? emerald
                      : (dark
                          ? Colors.white.withValues(alpha: 0.10)
                          : const Color(0xFFBAE6FD)),
                ),
              ),
              child: Column(
                children: [
                  // Status Pill on Diagram
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Flexible(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: (widget.isConnected ? emerald : sky)
                                .withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 7,
                                height: 7,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: widget.isConnected ? emerald : sky,
                                ),
                              ),
                              const SizedBox(width: 5),
                              Flexible(
                                child: Text(
                                  widget.isConnected
                                      ? (isId
                                          ? 'Terhubung'
                                          : 'Connected')
                                      : (isId
                                          ? 'LED Biru = Mode Pairing'
                                          : 'Blue LED = Pairing Mode'),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: widget.isConnected ? emerald : sky,
                                    fontSize: 10,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      if (highlight != null) ...[
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: emerald,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            isId ? 'Sinyal Aktif!' : 'Live Press!',
                            maxLines: 1,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 10,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 10),

                  // CustomPainted Interactive Hardware Diagram
                  if (_selectedModel == VisualRemoteModel.tiktokOval)
                    SizedBox(
                      height: 205,
                      width: double.infinity,
                      child: CustomPaint(
                        painter: _TikTokOvalRemotePainter(
                          isDark: dark,
                          isConnected: widget.isConnected,
                          highlightZone: highlight,
                        ),
                      ),
                    )
                  else
                    SizedBox(
                      height: 215,
                      width: double.infinity,
                      child: CustomPaint(
                        painter: _MagicseeR1RemotePainter(
                          isDark: dark,
                          isConnected: widget.isConnected,
                          highlightZone: highlight,
                        ),
                      ),
                    ),

                  const SizedBox(height: 8),

                  // Numbered Callout Legend Grid
                  _buildLegendGrid(
                    dark: dark,
                    isId: isId,
                    ink: ink,
                    inkSub: inkSub,
                    cardBorder: cardBorder,
                  ),
                ],
              ),
            ),

            const SizedBox(height: 11),

            // Step-by-Step Visual Pairing Checklist
            _buildPairingSteps(
              dark: dark,
              isId: isId,
              ink: ink,
              inkSub: inkSub,
              cardBorder: cardBorder,
            ),

            // Mode Combination Matrix for Magicsee R1 (from panduandaring.com/p/7q0Mwz)
            if (_selectedModel == VisualRemoteModel.magicseeR1) ...[
              const SizedBox(height: 10),
              _buildR1ModeMatrix(
                dark: dark,
                isId: isId,
                ink: ink,
                inkSub: inkSub,
                cardBorder: cardBorder,
              ),
            ],

            // 1-Tap Open Android Bluetooth Settings Button
            if (PlatformCapabilities.isAndroid &&
                widget.onOpenBluetoothSettings != null) ...[
              const SizedBox(height: 10),
              FilledButton.icon(
                key: const ValueKey('ring_open_bt_settings_btn'),
                style: FilledButton.styleFrom(
                  backgroundColor: sky,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 11),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(13),
                  ),
                ),
                onPressed: () {
                  HapticFeedback.selectionClick();
                  widget.onOpenBluetoothSettings?.call();
                },
                icon: const Icon(Icons.settings_bluetooth_rounded, size: 18),
                label: Text(
                  isId
                      ? 'Buka Pengaturan Bluetooth HP'
                      : 'Open Phone Bluetooth Settings',
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],

            // Web / Vercel Bluetooth Remote Guide & Gamepad Scan Button
            if (kIsWeb) ...[
              const SizedBox(height: 10),
              Container(
                key: const ValueKey('ring_web_remote_guide_box'),
                padding: const EdgeInsets.all(11),
                decoration: BoxDecoration(
                  color: sky.withValues(alpha: dark ? 0.12 : 0.08),
                  borderRadius: BorderRadius.circular(13),
                  border: Border.all(
                    color: sky.withValues(alpha: dark ? 0.34 : 0.28),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.language_rounded, size: 16, color: sky),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            isId
                                ? 'Mode Browser / Web Vercel Aktif'
                                : 'Browser / Web Remote Mode Active',
                            style: TextStyle(
                              color: ink,
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      isId
                          ? '• Pair remote di Pengaturan Bluetooth HP dulu.\n'
                              '• Magicsee R1: tekan M + C (Mode Game) → otomatis terdeteksi via Web Gamepad API tanpa mengubah volume HP.\n'
                              '• Remote TikTok (▲▼◄►): langsung tekan tombol di layar ini (di iPhone aktifkan AssistiveTouch).'
                          : '• Pair the remote in your phone Bluetooth settings first.\n'
                              '• Magicsee R1: press M + C (Game Mode) → auto-detected via Web Gamepad API without changing volume.\n'
                              '• TikTok Remote (▲▼◄►): press any direction on this screen (enable AssistiveTouch on iPhone).',
                      style: TextStyle(
                        color: inkSub,
                        fontSize: 11,
                        height: 1.4,
                      ),
                    ),
                    if (widget.onScanWebDevices != null) ...[
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        key: const ValueKey('ring_scan_web_gamepad_btn'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: sky,
                          side: BorderSide(color: sky.withValues(alpha: 0.55)),
                          padding: const EdgeInsets.symmetric(vertical: 9),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(11),
                          ),
                        ),
                        onPressed: () {
                          HapticFeedback.selectionClick();
                          widget.onScanWebDevices?.call();
                        },
                        icon: const Icon(Icons.sports_esports_rounded, size: 17),
                        label: Text(
                          isId
                              ? 'Scan Gamepad / Remote Web'
                              : 'Scan Web Gamepad / Remote',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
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

  Widget _modelTab({
    required VisualRemoteModel model,
    required IconData icon,
    required String label,
    required bool dark,
    required Color inkSub,
  }) {
    final bool selected = _selectedModel == model;
    return Expanded(
      child: InkWell(
        key: ValueKey('ring_visual_model_${model.name}'),
        borderRadius: BorderRadius.circular(9),
        onTap: () {
          HapticFeedback.selectionClick();
          setState(() {
            _selectedModel = model;
            _userPickedModel = true;
          });
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 7),
          decoration: BoxDecoration(
            color: selected
                ? (dark ? const Color(0xFF0284C7) : Colors.white)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(9),
            boxShadow: selected && !dark
                ? [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.06),
                      blurRadius: 6,
                      offset: const Offset(0, 2),
                    ),
                  ]
                : null,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 14,
                color: selected
                    ? (dark ? Colors.white : const Color(0xFF0284C7))
                    : inkSub,
              ),
              const SizedBox(width: 5),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: selected
                        ? (dark ? Colors.white : const Color(0xFF0284C7))
                        : inkSub,
                    fontSize: 11,
                    fontWeight: selected ? FontWeight.w900 : FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildLegendGrid({
    required bool dark,
    required bool isId,
    required Color ink,
    required Color inkSub,
    required Color cardBorder,
  }) {
    final bool inv = widget.invertDirection;
    final List<(String num, String label)> items =
        _selectedModel == VisualRemoteModel.tiktokOval
            ? [
                (
                  '1',
                  isId
                      ? 'LED Biru (kedip = pairing)'
                      : 'Blue LED (blink = pairing)'
                ),
                (
                  '2',
                  isId
                      ? 'Panah ▲▼◄► (${inv ? "Prev ↔ Next" : "Next / Prev / Tasbih +1"})'
                      : '▲▼◄► Arrows (${inv ? "Prev ↔ Next" : "Next / Prev / +1"})'
                ),
                (
                  '3',
                  isId
                      ? 'Tombol Tengah (Rakaat / Ganti Dzikir)'
                      : 'Center Button (Rakaat / Next Dzikir)'
                ),
                (
                  '4',
                  isId
                      ? 'Tombol Kamera (Toggle Mic / Jeda)'
                      : 'Camera Button (Toggle Mic / Pause)'
                ),
                (
                  '5',
                  isId
                      ? 'Saklar Samping (ON / OFF)'
                      : 'Side Switch (Power ON / OFF)'
                ),
              ]
            : [
                (
                  '1',
                  isId
                      ? 'Tombol Fungsi M (Musik / Video / Mode)'
                      : 'Function M Button (Music / Video / Mode)'
                ),
                ('2', isId ? 'Controller / Joystick 360°' : '360° Joystick'),
                ('3', isId ? 'Tombol Daya (ON / OFF)' : 'Power Switch (ON/OFF)'),
                ('4/5', isId ? 'Port USB Pengisian Daya' : 'USB Charging Port'),
                (
                  '6',
                  isId
                      ? 'Tombol Kembali (Belakang Atas)'
                      : 'Back Button (Rear Top)'
                ),
                (
                  '7',
                  isId
                      ? 'Tombol OK / Trigger (Belakang Bawah)'
                      : 'OK / Trigger Button (Rear Lower)'
                ),
                (
                  'A-D',
                  isId
                      ? 'Tombol A/B/C/D (Pindah Mode + Kontrol)'
                      : 'A/B/C/D Buttons (Mode Switch + Actions)'
                ),
              ];

    return Wrap(
      spacing: 6,
      runSpacing: 5,
      children: [
        for (final entry in items)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7.5, vertical: 4),
            decoration: BoxDecoration(
              color: dark
                  ? Colors.white.withValues(alpha: 0.06)
                  : Colors.white.withValues(alpha: 0.88),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: cardBorder),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                  decoration: BoxDecoration(
                    color: const Color(0xFF0284C7),
                    borderRadius: BorderRadius.circular(5),
                  ),
                  child: Text(
                    entry.$1,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 9.5,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
                const SizedBox(width: 5),
                Flexible(
                  child: Text(
                    entry.$2,
                    style: TextStyle(
                      color: ink,
                      fontSize: 10.3,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildPairingSteps({
    required bool dark,
    required bool isId,
    required Color ink,
    required Color inkSub,
    required Color cardBorder,
  }) {
    final List<(String step, String title, String detail)> steps =
        _selectedModel == VisualRemoteModel.tiktokOval
            ? [
                (
                  '1',
                  isId ? 'Nyalakan Saklar Samping (ON)' : 'Turn Side Switch ON',
                  isId
                      ? 'Geser saklar (5) ke ON sampai lampu LED biru (1) berkedip cepat tanda siap pairing.'
                      : 'Slide side switch (5) ON until blue LED (1) blinks rapidly.',
                ),
                (
                  '2',
                  isId
                      ? 'Hubungkan di Pengaturan Bluetooth HP'
                      : 'Pair in Phone Bluetooth Settings',
                  isId
                      ? 'Cari nama remote (mis. D01 / YX / Remote01 / AB Shutter) → ketuk Pasangkan. Saat terhubung, LED biru berhenti berkedip.'
                      : 'Select remote name (e.g. D01 / YX / Remote01) → Pair. LED stops blinking when connected.',
                ),
                (
                  '3',
                  isId
                      ? 'Pilih Preset "Remote TikTok / Scroll HP"'
                      : 'Select "TikTok / Scroll Remote" Preset',
                  isId
                      ? 'Jika arah panah terasa terbalik (misal di Landscape), gunakan tombol "Auto-Learn" atau "Balik Arah" di bawah.'
                      : 'If arrow directions feel reversed, use Auto-Learn or Invert Direction below.',
                ),
              ]
            : [
                (
                  '1',
                  isId
                      ? 'Geser Tombol Daya (3) ke ON'
                      : 'Slide Power Switch (3) to ON',
                  isId
                      ? 'Lampu LED biru akan menyala & berkedip cepat (5 Hz) — otomatis masuk mode pairing Bluetooth.'
                      : 'Blue LED blinks rapidly (5 Hz), entering Bluetooth pairing mode automatically.',
                ),
                (
                  '2',
                  isId
                      ? 'Pilih "Magicsee R1" di Bluetooth HP'
                      : 'Select "Magicsee R1" in Bluetooth Settings',
                  isId
                      ? 'Buka Pengaturan Bluetooth HP → temukan & hubungkan "Magicsee R1". Setelah terhubung, LED biru akan padam & otomatis di Mode Musik.'
                      : 'Open Phone Bluetooth Settings → connect "Magicsee R1". Blue LED turns off when paired (defaults to Music Mode).',
                ),
                (
                  '3',
                  isId
                      ? 'Pastikan Mode Musik (M + A) atau Shutter (M + C)'
                      : 'Use Music Mode (M + A) or Shutter (M + C)',
                  isId
                      ? 'Tekan kombinasi tombol M + A/C (lampu menyala saat mode berubah). Lalu tekan Joystick/Tombol OK untuk melihat diagram di atas menyala live!'
                      : 'Press M + A or M + C (LED lights up on switch). Press Joystick/OK to see the diagram light up live!',
                ),
              ];

    return Container(
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: dark
            ? Colors.white.withValues(alpha: 0.04)
            : const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: cardBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            isId ? 'Langkah Pairing Bluetooth:' : 'Bluetooth Pairing Steps:',
            style: TextStyle(
              color: ink,
              fontSize: 12,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 8),
          for (int i = 0; i < steps.length; i++) ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 20,
                  height: 20,
                  alignment: Alignment.center,
                  decoration: const BoxDecoration(
                    color: Color(0xFF10B981),
                    shape: BoxShape.circle,
                  ),
                  child: Text(
                    steps[i].$1,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        steps[i].$2,
                        style: TextStyle(
                          color: ink,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 1.5),
                      Text(
                        steps[i].$3,
                        style: TextStyle(
                          color: inkSub,
                          fontSize: 10.6,
                          height: 1.35,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (i < steps.length - 1) const SizedBox(height: 8),
          ],
        ],
      ),
    );
  }

  Widget _buildR1ModeMatrix({
    required bool dark,
    required bool isId,
    required Color ink,
    required Color inkSub,
    required Color cardBorder,
  }) {
    final List<(String combo, String title, String desc, Color color)> modes = [
      (
        'M + A',
        isId ? 'Mode Musik (Disarankan)' : 'Music Mode (Recommended)',
        isId
            ? 'Default saat konek. Cocok untuk Mi-Pray, Tasbih 33×, Android APK & Web!'
            : 'Default on connect. Best for Mi-Pray, 33× Tasbih, Android & Web!',
        const Color(0xFF10B981),
      ),
      (
        'M + C',
        isId ? 'Mode Shutter / PDF (Android)' : 'Shutter / PDF Mode (Android)',
        isId
            ? 'Joystick atas/bawah untuk gulir & pindah ayat / hitung tasbih.'
            : 'Stick up/down scrolls pages & steps ayahs or tasbih.',
        const Color(0xFF0284C7),
      ),
      (
        'M + D',
        isId ? 'Mode Mouse / E-Book' : 'Mouse / E-Book Mode',
        isId
            ? 'Tombol C/D pindah halaman. Jika macet setelah mode mouse → Unpair lalu Pair ulang Magicsee R1.'
            : 'C/D switches pages. If unresponsive after Mouse mode → Unpair & Re-pair Magicsee R1.',
        const Color(0xFFF59E0B),
      ),
    ];

    return Container(
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: dark
            ? const Color(0xFF0B1F2A)
            : const Color(0xFFFFFBEB).withValues(alpha: 0.7),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: const Color(0xFFF59E0B).withValues(alpha: 0.35),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.swap_horiz_rounded,
                  size: 16, color: Color(0xFFF59E0B)),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  isId
                      ? 'Kombinasi Pindah Mode Magicsee R1 (Tombol M + Huruf)'
                      : 'Magicsee R1 Mode Combinations (M + Key)',
                  style: TextStyle(
                    color: ink,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          for (int i = 0; i < modes.length; i++) ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                  decoration: BoxDecoration(
                    color: modes[i].$4.withValues(alpha: dark ? 0.24 : 0.14),
                    borderRadius: BorderRadius.circular(7),
                    border: Border.all(
                      color: modes[i].$4.withValues(alpha: 0.55),
                    ),
                  ),
                  child: Text(
                    modes[i].$1,
                    style: TextStyle(
                      color: modes[i].$4,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        modes[i].$2,
                        style: TextStyle(
                          color: ink,
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        modes[i].$3,
                        style: TextStyle(
                          color: inkSub,
                          fontSize: 10.3,
                          height: 1.32,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (i < modes.length - 1) const SizedBox(height: 6),
          ],
          const SizedBox(height: 7),
          Text(
            isId
                ? '💡 Catatan Pengisian: LED merah menyala saat cas USB dan padam saat penuh.'
                : '💡 Charging Note: Red LED stays on while charging via USB and turns off when full.',
            style: TextStyle(
              color: inkSub,
              fontSize: 10.2,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// CUSTOM PAINTER 1: Oval TikTok / D-Pad Scroll Remote (Image 1)
// ═══════════════════════════════════════════════════════════════════════════
class _TikTokOvalRemotePainter extends CustomPainter {
  final bool isDark;
  final bool isConnected;
  final String? highlightZone;

  const _TikTokOvalRemotePainter({
    required this.isDark,
    required this.isConnected,
    required this.highlightZone,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final double cx = size.width * 0.5;
    final double cy = size.height * 0.5;
    final double bodyW = math.min(106.0, size.width * 0.34);
    final double bodyH = size.height * 0.88;
    final RRect shell = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset(cx, cy), width: bodyW, height: bodyH),
      Radius.circular(bodyW * 0.48),
    );

    // Soft drop shadow
    canvas.drawRRect(
      shell.shift(const Offset(0, 5)),
      Paint()
        ..color = Colors.black.withValues(alpha: isDark ? 0.45 : 0.16)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10),
    );

    // Matte dark charcoal body
    final Paint shellPaint = Paint()
      ..shader = const LinearGradient(
        colors: [Color(0xFF334155), Color(0xFF1E293B), Color(0xFF0F172A)],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      ).createShader(shell.outerRect);
    canvas.drawRRect(shell, shellPaint);

    // Outer metallic rim
    canvas.drawRRect(
      shell.deflate(4),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..color = Colors.white.withValues(alpha: 0.18),
    );

    // Right-side power switch (5)
    final RRect sideSwitch = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: Offset(cx + bodyW * 0.5 + 2.5, cy + bodyH * 0.08),
        width: 6,
        height: 24,
      ),
      const Radius.circular(3),
    );
    canvas.drawRRect(
      sideSwitch,
      Paint()..color = const Color(0xFF475569),
    );

    // Pairing LED top-left (1)
    final Offset ledPos = Offset(cx - bodyW * 0.28, cy - bodyH * 0.33);
    final Color ledCol =
        isConnected ? const Color(0xFF10B981) : const Color(0xFF38BDF8);
    canvas.drawCircle(
      ledPos,
      6.5,
      Paint()
        ..color = ledCol.withValues(alpha: 0.35)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
    );
    canvas.drawCircle(ledPos, 3.2, Paint()..color = ledCol);

    // Upper D-Pad Ring (2)
    final Offset dpadCenter = Offset(cx, cy - bodyH * 0.13);
    final double dpadR = bodyW * 0.37;
    canvas.drawCircle(
      dpadCenter,
      dpadR,
      Paint()
        ..shader = const RadialGradient(
          colors: [Color(0xFF1E293B), Color(0xFF334155)],
        ).createShader(Rect.fromCircle(center: dpadCenter, radius: dpadR)),
    );
    canvas.drawCircle(
      dpadCenter,
      dpadR,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = Colors.white.withValues(alpha: 0.16),
    );

    // Direction arrows ▲ ▼ ◄ ► with live highlight glow
    _drawArrow(canvas, Offset(dpadCenter.dx, dpadCenter.dy - dpadR * 0.67), 0,
        highlightZone == 'up');
    _drawArrow(canvas, Offset(dpadCenter.dx, dpadCenter.dy + dpadR * 0.67),
        math.pi, highlightZone == 'down');
    _drawArrow(canvas, Offset(dpadCenter.dx - dpadR * 0.67, dpadCenter.dy),
        -math.pi / 2, highlightZone == 'left');
    _drawArrow(canvas, Offset(dpadCenter.dx + dpadR * 0.67, dpadCenter.dy),
        math.pi / 2, highlightZone == 'right');

    // Center dome button (3)
    final double centerR = dpadR * 0.42;
    final bool centerHi = highlightZone == 'center';
    if (centerHi) {
      canvas.drawCircle(
        dpadCenter,
        centerR + 5,
        Paint()
          ..color = const Color(0xFF10B981).withValues(alpha: 0.45)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
      );
    }
    canvas.drawCircle(
      dpadCenter,
      centerR,
      Paint()
        ..color = centerHi ? const Color(0xFF10B981) : const Color(0xFF0F172A),
    );
    canvas.drawCircle(
      dpadCenter,
      centerR,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = Colors.white.withValues(alpha: 0.25),
    );

    // Lower Camera / Shutter dome button (4)
    final Offset camCenter = Offset(cx, cy + bodyH * 0.26);
    final double camR = bodyW * 0.17;
    final bool camHi = highlightZone == 'camera';
    if (camHi) {
      canvas.drawCircle(
        camCenter,
        camR + 5,
        Paint()
          ..color = const Color(0xFF10B981).withValues(alpha: 0.45)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
      );
    }
    canvas.drawCircle(
      camCenter,
      camR,
      Paint()
        ..color = camHi ? const Color(0xFF10B981) : const Color(0xFF1E293B),
    );
    canvas.drawCircle(
      camCenter,
      camR,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..color = Colors.white.withValues(alpha: 0.24),
    );

    // Callout badges (1)..(5)
    _drawCallout(
      canvas,
      from: ledPos,
      to: Offset(cx - bodyW * 0.88, cy - bodyH * 0.36),
      number: '1',
      isDark: isDark,
    );
    _drawCallout(
      canvas,
      from: Offset(dpadCenter.dx - dpadR * 0.9, dpadCenter.dy),
      to: Offset(cx - bodyW * 0.88, cy - bodyH * 0.12),
      number: '2',
      isDark: isDark,
    );
    _drawCallout(
      canvas,
      from: Offset(dpadCenter.dx + centerR * 0.8, dpadCenter.dy - 2),
      to: Offset(cx + bodyW * 0.88, cy - bodyH * 0.22),
      number: '3',
      isDark: isDark,
    );
    _drawCallout(
      canvas,
      from: Offset(camCenter.dx - camR, camCenter.dy),
      to: Offset(cx - bodyW * 0.88, cy + bodyH * 0.26),
      number: '4',
      isDark: isDark,
    );
    _drawCallout(
      canvas,
      from: Offset(cx + bodyW * 0.5 + 5, cy + bodyH * 0.08),
      to: Offset(cx + bodyW * 0.88, cy + bodyH * 0.12),
      number: '5',
      isDark: isDark,
    );
  }

  void _drawArrow(
    Canvas canvas,
    Offset center,
    double rotationRad,
    bool highlighted,
  ) {
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(rotationRad);
    if (highlighted) {
      canvas.drawCircle(
        Offset.zero,
        10,
        Paint()
          ..color = const Color(0xFF10B981).withValues(alpha: 0.55)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
      );
    }
    final Path tri = Path()
      ..moveTo(0, -5)
      ..lineTo(5.5, 4)
      ..lineTo(-5.5, 4)
      ..close();
    canvas.drawPath(
      tri,
      Paint()
        ..color = highlighted
            ? const Color(0xFF34D399)
            : Colors.white.withValues(alpha: 0.72),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _TikTokOvalRemotePainter old) =>
      old.isDark != isDark ||
      old.isConnected != isConnected ||
      old.highlightZone != highlightZone;
}

// ═══════════════════════════════════════════════════════════════════════════
// CUSTOM PAINTER 2: Magicsee R1 Front + Rear Controller Diagram (Image 2)
// ═══════════════════════════════════════════════════════════════════════════
class _MagicseeR1RemotePainter extends CustomPainter {
  final bool isDark;
  final bool isConnected;
  final String? highlightZone;

  const _MagicseeR1RemotePainter({
    required this.isDark,
    required this.isConnected,
    required this.highlightZone,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final Color strokeCol = isDark ? Colors.white70 : const Color(0xFF1E293B);
    final Color fillCol =
        isDark ? const Color(0xFF172D3A) : Colors.white.withValues(alpha: 0.92);
    final Paint outline = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..color = strokeCol;
    final Paint bodyFill = Paint()..color = fillCol;

    // ── LEFT: Front View (M switch, 360° Joystick, Power, A/B/C/D, USB) ──
    final double frontCx = size.width * 0.27;
    final double frontCy = size.height * 0.51;
    final double fw = math.min(82.0, size.width * 0.24);
    final double fh = size.height * 0.74;
    final RRect frontRect = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset(frontCx, frontCy), width: fw, height: fh),
      Radius.circular(fw * 0.44),
    );

    canvas.drawRRect(frontRect, bodyFill);
    canvas.drawRRect(frontRect, outline);

    // Side button (1) Left M Mode switch & (3) Right Power switch
    final Rect mBtn = Rect.fromCenter(
      center: Offset(frontCx - fw * 0.5 - 2.5, frontCy - fh * 0.14),
      width: 5,
      height: 18,
    );
    final Rect pwrBtn = Rect.fromCenter(
      center: Offset(frontCx + fw * 0.5 + 2.5, frontCy - fh * 0.14),
      width: 5,
      height: 18,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(mBtn, const Radius.circular(2.5)),
      Paint()..color = const Color(0xFF0284C7),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(pwrBtn, const Radius.circular(2.5)),
      Paint()..color = const Color(0xFF10B981),
    );

    // 360° Joystick (2)
    final Offset joyCenter = Offset(frontCx, frontCy - fh * 0.18);
    final double joyR = fw * 0.29;
    final bool joyHi = highlightZone == 'up' ||
        highlightZone == 'down' ||
        highlightZone == 'left' ||
        highlightZone == 'right';
    if (joyHi) {
      canvas.drawCircle(
        joyCenter,
        joyR + 5,
        Paint()
          ..color = const Color(0xFF10B981).withValues(alpha: 0.42)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
      );
    }
    canvas.drawCircle(joyCenter, joyR, outline);
    canvas.drawCircle(
      joyCenter,
      joyR * 0.62,
      Paint()
        ..color = joyHi
            ? const Color(0xFF10B981)
            : (isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
    );
    canvas.drawCircle(joyCenter, joyR * 0.62, outline);

    // Front A / B / C / D buttons
    final double btnSpacingX = fw * 0.21;
    final double btnTopY = frontCy + fh * 0.14;
    final double btnBotY = frontCy + fh * 0.30;
    _drawLetterButton(
      canvas,
      Offset(frontCx - btnSpacingX, btnTopY),
      'A',
      highlightZone == 'A' || highlightZone == 'right',
      strokeCol,
      isDark,
    );
    _drawLetterButton(
      canvas,
      Offset(frontCx + btnSpacingX, btnTopY),
      'B',
      highlightZone == 'B' || highlightZone == 'left',
      strokeCol,
      isDark,
    );
    _drawLetterButton(
      canvas,
      Offset(frontCx - btnSpacingX, btnBotY),
      'C',
      highlightZone == 'C',
      strokeCol,
      isDark,
    );
    _drawLetterButton(
      canvas,
      Offset(frontCx + btnSpacingX, btnBotY),
      'D',
      highlightZone == 'D',
      strokeCol,
      isDark,
    );

    // Bottom USB port (4)
    final Rect usbFront = Rect.fromCenter(
      center: Offset(frontCx, frontCy + fh * 0.5 - 3),
      width: 14,
      height: 5,
    );
    canvas.drawRect(usbFront, Paint()..color = strokeCol);

    // ── RIGHT: Rear View (Top USB (5), Back Button (6), OK Trigger (7)) ──
    final double rearCx = size.width * 0.74;
    final double rearCy = size.height * 0.52;
    final double rw = math.min(82.0, size.width * 0.24);
    final double rh = size.height * 0.72;
    final RRect rearRect = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset(rearCx, rearCy), width: rw, height: rh),
      Radius.circular(rw * 0.38),
    );
    canvas.drawRRect(rearRect, bodyFill);
    canvas.drawRRect(rearRect, outline);

    // Small top joystick silhouette sticking up on rear view
    final RRect topKnob = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: Offset(rearCx, rearCy - rh * 0.5 - 6),
        width: rw * 0.34,
        height: 11,
      ),
      const Radius.circular(5),
    );
    canvas.drawRRect(topKnob, bodyFill);
    canvas.drawRRect(topKnob, outline);

    // Rear USB Port (5)
    final RRect usbRear = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: Offset(rearCx, rearCy - rh * 0.28),
        width: 18,
        height: 8,
      ),
      const Radius.circular(2),
    );
    canvas.drawRRect(usbRear, outline);

    // Rear Back button (6)
    final Offset backPos = Offset(rearCx, rearCy - rh * 0.04);
    final bool backHi = highlightZone == 'back';
    final RRect backRect = RRect.fromRectAndRadius(
      Rect.fromCenter(center: backPos, width: rw * 0.44, height: 18),
      const Radius.circular(8),
    );
    if (backHi) {
      canvas.drawRRect(
        backRect.inflate(3),
        Paint()
          ..color = const Color(0xFF10B981).withValues(alpha: 0.45)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
      );
    }
    canvas.drawRRect(
      backRect,
      Paint()
        ..color = backHi
            ? const Color(0xFF10B981)
            : (isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
    );
    canvas.drawRRect(backRect, outline);
    _drawCenteredText(
      canvas,
      '↩',
      backPos,
      color: backHi ? Colors.white : strokeCol,
      fontSize: 11,
    );

    // Rear OK / Trigger button (7)
    final Offset okPos = Offset(rearCx, rearCy + rh * 0.23);
    final bool okHi = highlightZone == 'center';
    final RRect okRect = RRect.fromRectAndRadius(
      Rect.fromCenter(center: okPos, width: 18, height: 30),
      const Radius.circular(9),
    );
    if (okHi) {
      canvas.drawRRect(
        okRect.inflate(3),
        Paint()
          ..color = const Color(0xFF10B981).withValues(alpha: 0.45)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
      );
    }
    canvas.drawRRect(
      okRect,
      Paint()
        ..color = okHi
            ? const Color(0xFF10B981)
            : (isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
    );
    canvas.drawRRect(okRect, outline);
    canvas.drawCircle(
      okPos,
      4.5,
      Paint()..color = okHi ? Colors.white : strokeCol,
    );

    // Front / Rear captions
    _drawCenteredText(
      canvas,
      'DEPAN',
      Offset(frontCx, size.height - 9),
      color: isDark ? Colors.white54 : const Color(0xFF64748B),
      fontSize: 9,
      weight: FontWeight.w800,
    );
    _drawCenteredText(
      canvas,
      'BELAKANG',
      Offset(rearCx, size.height - 9),
      color: isDark ? Colors.white54 : const Color(0xFF64748B),
      fontSize: 9,
      weight: FontWeight.w800,
    );

    // Numbered callouts (1)-(7) matching panduandaring.com/p/7q0Mwz
    _drawCallout(
      canvas,
      from: Offset(mBtn.left, mBtn.center.dy),
      to: Offset(frontCx - fw * 0.85, frontCy - fh * 0.24),
      number: '1',
      isDark: isDark,
    );
    _drawCallout(
      canvas,
      from: Offset(joyCenter.dx, joyCenter.dy - joyR),
      to: Offset(frontCx, 14),
      number: '2',
      isDark: isDark,
    );
    _drawCallout(
      canvas,
      from: Offset(pwrBtn.right, pwrBtn.center.dy),
      to: Offset(frontCx + fw * 0.84, frontCy - fh * 0.24),
      number: '3',
      isDark: isDark,
    );
    _drawCallout(
      canvas,
      from: Offset(usbFront.center.dx - 7, usbFront.bottom),
      to: Offset(frontCx - fw * 0.82, frontCy + fh * 0.42),
      number: '4',
      isDark: isDark,
    );
    _drawCallout(
      canvas,
      from: Offset(usbRear.left, usbRear.center.dy),
      to: Offset(rearCx - rw * 0.82, rearCy - rh * 0.30),
      number: '5',
      isDark: isDark,
    );
    _drawCallout(
      canvas,
      from: Offset(backRect.right, backRect.center.dy),
      to: Offset(rearCx + rw * 0.84, rearCy - rh * 0.04),
      number: '6',
      isDark: isDark,
    );
    _drawCallout(
      canvas,
      from: Offset(okRect.right, okRect.center.dy),
      to: Offset(rearCx + rw * 0.84, rearCy + rh * 0.23),
      number: '7',
      isDark: isDark,
    );
  }

  void _drawLetterButton(
    Canvas canvas,
    Offset center,
    String letter,
    bool highlighted,
    Color strokeCol,
    bool isDark,
  ) {
    const double r = 9.5;
    if (highlighted) {
      canvas.drawCircle(
        center,
        r + 4,
        Paint()
          ..color = const Color(0xFF10B981).withValues(alpha: 0.45)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
      );
    }
    canvas.drawCircle(
      center,
      r,
      Paint()
        ..color = highlighted
            ? const Color(0xFF10B981)
            : (isDark ? const Color(0xFF0F172A) : const Color(0xFFF1F5F9)),
    );
    canvas.drawCircle(
      center,
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.3
        ..color = highlighted ? const Color(0xFF34D399) : strokeCol,
    );
    _drawCenteredText(
      canvas,
      letter,
      center,
      color: highlighted ? Colors.white : strokeCol,
      fontSize: 9.5,
      weight: FontWeight.w900,
    );
  }

  @override
  bool shouldRepaint(covariant _MagicseeR1RemotePainter old) =>
      old.isDark != isDark ||
      old.isConnected != isConnected ||
      old.highlightZone != highlightZone;
}

void _drawCallout(
  Canvas canvas, {
  required Offset from,
  required Offset to,
  required String number,
  required bool isDark,
}) {
  canvas.drawLine(
    from,
    to,
    Paint()
      ..color = const Color(0xFF0284C7).withValues(alpha: 0.72)
      ..strokeWidth = 1.25,
  );
  canvas.drawCircle(
    to,
    9.5,
    Paint()..color = const Color(0xFF0284C7),
  );
  canvas.drawCircle(
    to,
    9.5,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..color = isDark ? const Color(0xFF0F172A) : Colors.white,
  );
  _drawCenteredText(
    canvas,
    number,
    to,
    color: Colors.white,
    fontSize: 9.5,
    weight: FontWeight.w900,
  );
}

void _drawCenteredText(
  Canvas canvas,
  String text,
  Offset center, {
  required Color color,
  double fontSize = 10,
  FontWeight weight = FontWeight.w800,
}) {
  final tp = TextPainter(
    text: TextSpan(
      text: text,
      style: TextStyle(
        color: color,
        fontSize: fontSize,
        fontWeight: weight,
        height: 1.0,
      ),
    ),
    textDirection: TextDirection.ltr,
  )..layout();
  tp.paint(
    canvas,
    Offset(center.dx - tp.width / 2, center.dy - tp.height / 2),
  );
}
