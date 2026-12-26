import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/app_state.dart';
import '../../../core/highlighting_controller.dart';
import '../../../core/prayer_ring_remote_service.dart';

/// Opens the Mi-Pray Bluetooth Ring Remote Configuration & Live Connection Tester sheet.
Future<void> showPrayerRingRemoteSheet(
  BuildContext context, {
  bool? forceDark,
}) async {
  await PrayerRingRemoteService.instance.ensureLoaded();
  if (!context.mounted) return;
  final bool isDark =
      forceDark ?? (Theme.of(context).brightness == Brightness.dark);

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => PrayerRingRemoteSheet(isDark: isDark),
  );
}

class PrayerRingRemoteSheet extends StatefulWidget {
  final bool isDark;

  const PrayerRingRemoteSheet({
    super.key,
    required this.isDark,
  });

  @override
  State<PrayerRingRemoteSheet> createState() => _PrayerRingRemoteSheetState();
}

class _PrayerRingRemoteSheetState extends State<PrayerRingRemoteSheet> {
  static const List<String> _previewAyahs = [
    'بِسْمِ ٱللَّهِ ٱلرَّحْمَـٰنِ ٱلرَّحِيمِ',
    'ٱلْحَمْدُ لِلَّهِ رَبِّ ٱلْعَـٰلَمِينَ',
    'ٱلرَّحْمَـٰنِ ٱلرَّحِيمِ',
    'مَـٰلِكِ يَوْمِ ٱلدِّينِ',
    'إِيَّاكَ نَعْبُدُ وَإِيَّاكَ نَسْتَعِينُ',
    'ٱهْدِنَا ٱلصِّرَٰطَ ٱلْمُسْتَقِيمَ',
    'صِرَٰطَ ٱلَّذِينَ أَنْعَمْتَ عَلَيْهِمْ غَيْرِ ٱلْمَغْضُوبِ عَلَيْهِمْ وَلَا ٱلضَّآلِّينَ',
  ];

  final PrayerRingRemoteService _ring = PrayerRingRemoteService.instance;

  int _previewRakaat = 1;
  int _previewAyahIndex = 0; // 0..6
  bool _previewMicOn = true;
  bool _pulseActive = false;
  String? _lastActionFeedback;
  Timer? _pulseTimer;
  bool _refreshingDevices = false;

  bool get _isId => AppState.instance.isIndonesian;
  bool get _dark => widget.isDark;

  Color get _sheetBg => _dark ? const Color(0xFF0A1419) : const Color(0xFFF1FBF8);
  Color get _cardBg => _dark ? const Color(0xFF11222C) : Colors.white;
  Color get _cardBorder =>
      _dark ? Colors.white.withValues(alpha: 0.10) : const Color(0xFFE2E8F0);
  Color get _ink => _dark ? Colors.white : const Color(0xFF0F172A);
  Color get _inkSub => _dark ? Colors.white60 : const Color(0xFF64748B);

  @override
  void initState() {
    super.initState();
    _ring.onTesterSignal = _handleLiveTesterSignal;
    unawaited(_ring.setTesterSheetActive(true));
  }

  @override
  void dispose() {
    _pulseTimer?.cancel();
    if (identical(_ring.onTesterSignal, _handleLiveTesterSignal)) {
      _ring.onTesterSignal = null;
    }
    unawaited(_ring.setTesterSheetActive(false));
    super.dispose();
  }

  void _handleLiveTesterSignal(PrayerRingAction action, RingSignalEvent event) {
    if (!mounted) return;
    _pulseTimer?.cancel();
    setState(() {
      _pulseActive = true;
      switch (action) {
        case PrayerRingAction.nextAyah:
          if (_previewAyahIndex < _previewAyahs.length - 1) {
            _previewAyahIndex++;
          } else {
            _previewAyahIndex = 0;
            _previewRakaat = _previewRakaat >= 4 ? 1 : _previewRakaat + 1;
          }
          _lastActionFeedback = _isId
              ? '▶ Ayat ${_previewAyahIndex + 1} (Rakaat $_previewRakaat)'
              : '▶ Ayah ${_previewAyahIndex + 1} (Rakaat $_previewRakaat)';
          break;
        case PrayerRingAction.prevAyah:
          if (_previewAyahIndex > 0) {
            _previewAyahIndex--;
          } else {
            _previewAyahIndex = _previewAyahs.length - 1;
          }
          _lastActionFeedback = _isId
              ? '◀ Kembali ke Ayat ${_previewAyahIndex + 1}'
              : '◀ Back to Ayah ${_previewAyahIndex + 1}';
          break;
        case PrayerRingAction.nextRakaat:
          _previewRakaat = _previewRakaat >= 4 ? 1 : _previewRakaat + 1;
          _previewAyahIndex = 0;
          _lastActionFeedback = _isId
              ? '⏭ Lanjut ke Rakaat $_previewRakaat'
              : '⏭ Jumped to Rakaat $_previewRakaat';
          break;
        case PrayerRingAction.toggleMic:
          _previewMicOn = !_previewMicOn;
          _lastActionFeedback = _previewMicOn
              ? (_isId ? '🎙 Mic Suara AI: AKTIF' : '🎙 Voice AI Mic: ON')
              : (_isId ? '🔇 Mic Suara AI: MATI' : '🔇 Voice AI Mic: OFF');
          break;
        case PrayerRingAction.none:
          _lastActionFeedback = null;
          break;
      }
    });
    _pulseTimer = Timer(const Duration(milliseconds: 520), () {
      if (mounted) setState(() => _pulseActive = false);
    });
  }

  Future<void> _refreshDevices() async {
    if (_refreshingDevices) return;
    setState(() => _refreshingDevices = true);
    await _ring.refreshConnectedDevices();
    if (mounted) setState(() => _refreshingDevices = false);
  }

  @override
  Widget build(BuildContext context) {
    final maxH = MediaQuery.of(context).size.height * 0.92;
    return Container(
      constraints: BoxConstraints(maxHeight: maxH),
      decoration: BoxDecoration(
        color: _sheetBg,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Drag handle
          Container(
            margin: const EdgeInsets.only(top: 10, bottom: 6),
            width: 42,
            height: 4.5,
            decoration: BoxDecoration(
              color: _dark ? Colors.white24 : const Color(0xFFCBD5E1),
              borderRadius: BorderRadius.circular(999),
            ),
          ),

          // Header
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 12, 10),
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Color(0xFF10B981), Color(0xFF0284C7)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(14),
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFF10B981).withValues(alpha: 0.32),
                        blurRadius: 10,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: const Icon(
                    Icons.bluetooth_connected_rounded,
                    color: Colors.white,
                    size: 24,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _isId
                            ? 'Ring Remote Bluetooth'
                            : 'Bluetooth Ring Remote',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: _ink,
                          fontSize: 16,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _isId
                            ? 'Ganti ayat & rakaat Mi-Pray lewat R1 Ring / Cincin BT'
                            : 'Step ayahs & rakaats hands-free with R1 / BT Ring',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: _inkSub, fontSize: 11.5),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: _isId ? 'Tutup' : 'Close',
                  onPressed: () => Navigator.of(context).pop(),
                  icon: Icon(Icons.close_rounded, color: _inkSub),
                ),
              ],
            ),
          ),

          const Divider(height: 1),

          // Scrollable Body
          Expanded(
            child: ListenableBuilder(
              listenable: Listenable.merge([
                _ring.inputModeNotifier,
                _ring.presetNotifier,
                _ring.debounceMsNotifier,
                _ring.blockVolumeNotifier,
                _ring.blockBackNotifier,
                _ring.hapticFeedbackNotifier,
                _ring.connectedDevicesNotifier,
                _ring.lastSignalNotifier,
                _ring.recentSignalsNotifier,
                _ring.totalSignalsCountNotifier,
                _ring.customBindingsNotifier,
                _ring.learningTargetNotifier,
              ]),
              builder: (context, _) {
                return ListView(
                  padding: const EdgeInsets.fromLTRB(14, 14, 14, 28),
                  children: [
                    _buildLiveConnectionTesterCard(),
                    const SizedBox(height: 14),
                    _buildInputModeSection(),
                    const SizedBox(height: 14),
                    _buildPresetSection(),
                    const SizedBox(height: 14),
                    _buildAutoLearnSection(),
                    const SizedBox(height: 14),
                    _buildPrayerProtectionSection(),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  // ═══════════════════════════════════════════════════════════════
  // 1. LIVE CONNECTION & SIGNAL TESTER CARD
  // ═══════════════════════════════════════════════════════════════
  Widget _buildLiveConnectionTesterCard() {
    final devices = _ring.connectedDevicesNotifier.value;
    final lastSig = _ring.lastSignalNotifier.value;
    final recent = _ring.recentSignalsNotifier.value;
    final totalCount = _ring.totalSignalsCountNotifier.value;
    final bool hasDevice = devices.isNotEmpty;
    final bool hasSignal = lastSig != null;

    final Color statusColor = (hasDevice || hasSignal)
        ? const Color(0xFF10B981)
        : const Color(0xFF0EA5E9);
    final String statusText = hasDevice
        ? (_isId
            ? 'Terhubung • ${devices.first.name}'
            : 'Connected • ${devices.first.name}')
        : (hasSignal
            ? (_isId
                ? 'Sinyal Terdeteksi • ${lastSig.deviceName}'
                : 'Signal Detected • ${lastSig.deviceName}')
            : (_isId
                ? 'Menunggu Tekanan Tombol Ring...'
                : 'Waiting for Ring Button Press...'));

    return Container(
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: _cardBg,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: _pulseActive
              ? const Color(0xFF10B981)
              : statusColor.withValues(alpha: _dark ? 0.45 : 0.35),
          width: _pulseActive ? 2.0 : 1.3,
        ),
        boxShadow: _dark
            ? null
            : [
                BoxShadow(
                  color: statusColor.withValues(alpha: _pulseActive ? 0.22 : 0.08),
                  blurRadius: _pulseActive ? 20 : 14,
                  offset: const Offset(0, 6),
                ),
              ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Section Title + Refresh Devices
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(7),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  Icons.radar_rounded,
                  size: 18,
                  color: statusColor,
                ),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _isId
                          ? 'Tes Koneksi & Sinyal Ring (Live)'
                          : 'Live Ring Connection & Signal Tester',
                      style: TextStyle(
                        color: _ink,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    Text(
                      statusText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: statusColor,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton.filledTonal(
                visualDensity: VisualDensity.compact,
                tooltip: _isId ? 'Scan Ulang Perangkat' : 'Rescan Devices',
                onPressed: _refreshingDevices ? null : _refreshDevices,
                icon: _refreshingDevices
                    ? const SizedBox(
                        width: 15,
                        height: 15,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.refresh_rounded, size: 18),
              ),
            ],
          ),
          const SizedBox(height: 10),

          // Detected HID Devices Chips OR Pairing Guide
          if (devices.isNotEmpty) ...[
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final dev in devices)
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: const Color(0xFF10B981)
                          .withValues(alpha: _dark ? 0.18 : 0.10),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: const Color(0xFF10B981).withValues(alpha: 0.45),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          dev.hasJoystick || dev.hasGamepad
                              ? Icons.sports_esports_rounded
                              : Icons.bluetooth_connected_rounded,
                          size: 14,
                          color: const Color(0xFF10B981),
                        ),
                        const SizedBox(width: 5),
                        Flexible(
                          child: Text(
                            '${dev.name} (${dev.sourcesLabel})',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: _dark
                                  ? const Color(0xFF6EE7B7)
                                  : const Color(0xFF065F46),
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 10),
          ] else ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
              decoration: BoxDecoration(
                color: _dark
                    ? Colors.white.withValues(alpha: 0.05)
                    : const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(13),
                border: Border.all(color: _cardBorder),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(
                    Icons.info_outline_rounded,
                    size: 16,
                    color: Color(0xFF0284C7),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _isId
                          ? 'Cara Pairing R1 Ring: Hubungkan Bluetooth di Pengaturan HP → tekan tombol M + A/B (Mode Musik/Gamepad) → lalu klik tombol/joystick R1 sekarang untuk tes!'
                          : 'Pairing R1 Ring: Connect in Phone Bluetooth Settings → press M + A/B (Music/Gamepad mode) → press any ring button/joystick now to test!',
                      style: TextStyle(
                        color: _inkSub,
                        fontSize: 11,
                        height: 1.35,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
          ],

          // Live Signal Readout Box + Mini Ayah Simulator
          AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            padding: const EdgeInsets.all(13),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: _pulseActive
                    ? (_dark
                        ? const [Color(0xFF064E3B), Color(0xFF0F2F28)]
                        : const [Color(0xFFD1FAE5), Color(0xFFECFDF5)])
                    : (_dark
                        ? const [Color(0xFF0D1D26), Color(0xFF09151C)]
                        : const [Color(0xFFF8FAFC), Color(0xFFF1F5F9)]),
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: _pulseActive
                    ? const Color(0xFF10B981)
                    : _cardBorder,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Top Mini-Status: Rakaat + Ayah + Signal Count
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Flexible(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 9, vertical: 4),
                        decoration: BoxDecoration(
                          color: const Color(0xFF10B981).withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          _isId
                              ? 'Simulasi: Rakaat $_previewRakaat • Ayat ${_previewAyahIndex + 1}/7'
                              : 'Preview: Rakaat $_previewRakaat • Ayah ${_previewAyahIndex + 1}/7',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: _dark
                                ? const Color(0xFF34D399)
                                : const Color(0xFF047857),
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      _isId ? 'Sinyal: $totalCount×' : 'Signals: $totalCount×',
                      style: TextStyle(
                        color: _inkSub,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),

                // Live Arabic Verse Preview (changes on real physical ring press!)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
                  decoration: BoxDecoration(
                    color: _cardBg,
                    borderRadius: BorderRadius.circular(13),
                    border: Border.all(
                      color: _pulseActive
                          ? const Color(0xFF10B981).withValues(alpha: 0.7)
                          : _cardBorder,
                    ),
                  ),
                  child: Column(
                    children: [
                      Text(
                        _previewAyahs[_previewAyahIndex],
                        textAlign: TextAlign.center,
                        textDirection: TextDirection.rtl,
                        style: TextStyle(
                          fontFamily: QuranTypography.quranWordsFont,
                          fontSize: 22,
                          height: 1.55,
                          color: _ink,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _lastActionFeedback ??
                            (_isId
                                ? 'Tekan tombol/joystick cincin Bluetooth Anda — ayat ini akan berpindah otomatis'
                                : 'Press your Bluetooth ring button/joystick — this ayah will step live'),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: _lastActionFeedback != null
                              ? const Color(0xFF059669)
                              : _inkSub,
                          fontSize: 11,
                          fontWeight: _lastActionFeedback != null
                              ? FontWeight.w800
                              : FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),

                // Raw Signal Diagnostic Pill (KeyCode + Mapped Action)
                Row(
                  children: [
                    Expanded(
                      child: _signalMetricBox(
                        label: _isId ? 'Tombol Terakhir' : 'Last Key',
                        value: lastSig != null
                            ? lastSig.displayName
                            : (_isId ? 'Belum ada' : 'None yet'),
                        sub: lastSig != null ? lastSig.keyId : '—',
                        accent: const Color(0xFF0284C7),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _signalMetricBox(
                        label: _isId ? 'Aksi Mi-Pray' : 'Mi-Pray Action',
                        value: lastSig != null
                            ? (lastSig.wasDebounced
                                ? (_isId
                                    ? 'Ditahan (Anti-Kepencet)'
                                    : 'Debounced')
                                : lastSig.mappedAction.label(_isId))
                            : (_isId ? 'Siap Menerima' : 'Ready'),
                        sub: lastSig != null
                            ? '${lastSig.actionType} • ${lastSig.source}'
                            : (_previewMicOn
                                ? (_isId ? 'Mic: Aktif' : 'Mic: On')
                                : (_isId ? 'Mic: Mati' : 'Mic: Off')),
                        accent: lastSig?.wasDebounced == true
                            ? const Color(0xFFF59E0B)
                            : const Color(0xFF10B981),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),

                // Quick Simulate Buttons (so user can test UI & preset logic immediately)
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  alignment: WrapAlignment.center,
                  children: [
                    _simTestButton(
                      icon: Icons.skip_previous_rounded,
                      label: _isId ? 'Uji Mundur' : 'Test Prev',
                      color: const Color(0xFF3B82F6),
                      onTap: () => _ring.simulateSignal('KEYCODE_MEDIA_PREVIOUS'),
                    ),
                    _simTestButton(
                      icon: Icons.play_arrow_rounded,
                      label: _isId ? 'Uji Lanjut Ayat' : 'Test Next Ayah',
                      color: const Color(0xFF10B981),
                      onTap: () => _ring.simulateSignal('KEYCODE_MEDIA_NEXT'),
                    ),
                    _simTestButton(
                      icon: Icons.fast_forward_rounded,
                      label: _isId ? 'Uji Rakaat' : 'Test Rakaat',
                      color: const Color(0xFF8B5CF6),
                      onTap: () =>
                          _ring.simulateSignal('KEYCODE_MEDIA_PLAY_PAUSE'),
                    ),
                  ],
                ),
              ],
            ),
          ),

          // Recent Signal Log Chips
          if (recent.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              _isId ? 'Log Sinyal Terbaru:' : 'Recent Signal Log:',
              style: TextStyle(
                color: _inkSub,
                fontSize: 11,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 5),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final ev in recent.take(6))
                    Container(
                      margin: const EdgeInsets.only(right: 6),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 9, vertical: 4),
                      decoration: BoxDecoration(
                        color: (ev.wasDebounced
                                ? const Color(0xFFF59E0B)
                                : const Color(0xFF10B981))
                            .withValues(alpha: _dark ? 0.16 : 0.10),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: (ev.wasDebounced
                                  ? const Color(0xFFF59E0B)
                                  : const Color(0xFF10B981))
                              .withValues(alpha: 0.35),
                        ),
                      ),
                      child: Text(
                        '${ev.displayName} → ${ev.wasDebounced ? "Debounced" : ev.mappedAction.label(_isId)}',
                        style: TextStyle(
                          color: _ink,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _signalMetricBox({
    required String label,
    required String value,
    required String sub,
    required Color accent,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: _cardBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: accent.withValues(alpha: 0.28)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: _inkSub,
              fontSize: 10,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: accent,
              fontSize: 12,
              fontWeight: FontWeight.w900,
            ),
          ),
          Text(
            sub,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: _inkSub, fontSize: 9.5),
          ),
        ],
      ),
    );
  }

  Widget _simTestButton({
    required IconData icon,
    required String label,
    required Color color,
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(999),
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
        decoration: BoxDecoration(
          color: color.withValues(alpha: _dark ? 0.20 : 0.12),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: color.withValues(alpha: 0.45)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: color),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                color: _dark ? Colors.white : color,
                fontSize: 11,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ═══════════════════════════════════════════════════════════════
  // 2. INPUT MODE SELECTOR (VOICE / HYBRID / RING ONLY SIRR)
  // ═══════════════════════════════════════════════════════════════
  Widget _buildInputModeSection() {
    final current = _ring.inputModeNotifier.value;
    final modes = [
      (
        PrayerRingInputMode.voiceOnly,
        Icons.mic_rounded,
        const Color(0xFF3B82F6),
        const Color(0xFF2563EB),
      ),
      (
        PrayerRingInputMode.hybrid,
        Icons.hub_rounded,
        const Color(0xFF10B981),
        const Color(0xFF059669),
      ),
      (
        PrayerRingInputMode.ringOnlySirr,
        Icons.nights_stay_rounded,
        const Color(0xFFA855F7),
        const Color(0xFF7C3AED),
      ),
    ];

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: _cardBg,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: _cardBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            _isId ? 'Mode Kontrol Pindah Ayat Mi-Pray' : 'Mi-Pray Control Mode',
            style: TextStyle(
              color: _ink,
              fontSize: 13.5,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 10),
          for (final item in modes) ...[
            InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: () {
                HapticFeedback.selectionClick();
                unawaited(_ring.setInputMode(item.$1));
              },
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(11),
                decoration: BoxDecoration(
                  color: current == item.$1
                      ? item.$3.withValues(alpha: _dark ? 0.18 : 0.09)
                      : (_dark
                          ? Colors.white.withValues(alpha: 0.03)
                          : const Color(0xFFF8FAFC)),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: current == item.$1 ? item.$3 : _cardBorder,
                    width: current == item.$1 ? 1.6 : 1.0,
                  ),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [item.$3, item.$4],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(item.$2, color: Colors.white, size: 20),
                    ),
                    const SizedBox(width: 11),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.$1.label(_isId),
                            style: TextStyle(
                              color: _ink,
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            item.$1.description(_isId),
                            style: TextStyle(
                              color: _inkSub,
                              fontSize: 11,
                              height: 1.3,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Icon(
                      current == item.$1
                          ? Icons.check_circle_rounded
                          : Icons.radio_button_unchecked_rounded,
                      color: current == item.$1 ? item.$3 : _inkSub,
                      size: 22,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  // ═══════════════════════════════════════════════════════════════
  // 3. PRESET SELECTOR (R1 / TIKTOK / 1-BUTTON / CUSTOM)
  // ═══════════════════════════════════════════════════════════════
  Widget _buildPresetSection() {
    final active = _ring.presetNotifier.value;
    final presets = [
      (
        PrayerRingPreset.r1Ring,
        Icons.sports_esports_rounded,
        const Color(0xFF10B981),
      ),
      (
        PrayerRingPreset.tiktokRing,
        Icons.swipe_vertical_rounded,
        const Color(0xFF0EA5E9),
      ),
      (
        PrayerRingPreset.singleButton,
        Icons.touch_app_rounded,
        const Color(0xFFF59E0B),
      ),
      (
        PrayerRingPreset.custom,
        Icons.tune_rounded,
        const Color(0xFF8B5CF6),
      ),
    ];

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: _cardBg,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: _cardBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            _isId ? 'Preset Jenis Cincin Bluetooth' : 'Bluetooth Ring Preset',
            style: TextStyle(
              color: _ink,
              fontSize: 13.5,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final p in presets)
                InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () {
                    HapticFeedback.selectionClick();
                    unawaited(_ring.setPreset(p.$1));
                  },
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 11, vertical: 8),
                    decoration: BoxDecoration(
                      color: active == p.$1
                          ? p.$3
                          : (_dark
                              ? Colors.white.withValues(alpha: 0.05)
                              : const Color(0xFFF8FAFC)),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: active == p.$1 ? p.$3 : _cardBorder,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          p.$2,
                          size: 16,
                          color: active == p.$1 ? Colors.white : p.$3,
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            p.$1.label(_isId),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: active == p.$1 ? Colors.white : _ink,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: _dark
                  ? Colors.white.withValues(alpha: 0.04)
                  : const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: _cardBorder),
            ),
            child: Text(
              _presetMappingGuide(active),
              style: TextStyle(
                color: _inkSub,
                fontSize: 11.2,
                height: 1.45,
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _presetMappingGuide(PrayerRingPreset preset) {
    switch (preset) {
      case PrayerRingPreset.r1Ring:
        return _isId
            ? '• Joystick Bawah/Kanan atau Tombol A / Media Next / Vol+ → Ayat Berikutnya\n'
                '• Joystick Atas/Kiri atau Tombol B / Media Prev / Vol- → Ayat Sebelumnya\n'
                '• Tombol C / X / Play-Pause / OK → Lanjut Rakaat Berikutnya\n'
                '• Tombol Y → Toggle Mic Suara AI'
            : '• Joystick Down/Right or Button A / Media Next / Vol+ → Next Ayah\n'
                '• Joystick Up/Left or Button B / Media Prev / Vol- → Prev Ayah\n'
                '• Button C / X / Play-Pause / OK → Next Rakaat\n'
                '• Button Y → Toggle Voice AI Mic';
      case PrayerRingPreset.tiktokRing:
        return _isId
            ? '• Bawah / Kanan / Vol- / Page Down → Ayat Berikutnya\n'
                '• Atas / Kiri / Vol+ / Page Up → Ayat Sebelumnya\n'
                '• Tengah / OK / Play-Pause → Lanjut Rakaat Berikutnya'
            : '• Down / Right / Vol- / Page Down → Next Ayah\n'
                '• Up / Left / Vol+ / Page Up → Prev Ayah\n'
                '• Center / OK / Play-Pause → Next Rakaat';
      case PrayerRingPreset.singleButton:
        return _isId
            ? '• 1× Klik Halus → Ayat Berikutnya\n'
                '• 2× Klik Cepat → Ayat Sebelumnya\n'
                '• Tahan ≥ 0.7 detik → Lanjut Rakaat Berikutnya'
            : '• 1× Single Tap → Next Ayah\n'
                '• 2× Double Tap → Previous Ayah\n'
                '• Hold ≥ 0.7s → Next Rakaat';
      case PrayerRingPreset.custom:
        return _isId
            ? 'Menggunakan tombol hasil rekaman Auto-Learn di bawah (tombol yang belum direkam otomatis memakai standar R1).'
            : 'Uses your Auto-Learn button bindings below (unbound keys fall back to R1 defaults).';
    }
  }

  // ═══════════════════════════════════════════════════════════════
  // 4. AUTO-LEARN CALIBRATION SECTION
  // ═══════════════════════════════════════════════════════════════
  Widget _buildAutoLearnSection() {
    final learning = _ring.learningTargetNotifier.value;
    final customMap = _ring.customBindingsNotifier.value;
    final actions = const [
      (PrayerRingAction.nextAyah, Icons.arrow_forward_rounded, Color(0xFF10B981)),
      (PrayerRingAction.prevAyah, Icons.arrow_back_rounded, Color(0xFF3B82F6)),
      (PrayerRingAction.nextRakaat, Icons.fast_forward_rounded, Color(0xFF8B5CF6)),
      (PrayerRingAction.toggleMic, Icons.mic_rounded, Color(0xFFF59E0B)),
    ];

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: _cardBg,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: learning != null ? const Color(0xFFF59E0B) : _cardBorder,
          width: learning != null ? 1.6 : 1.0,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _isId
                          ? 'Kalibrasi Auto-Learn (Rekam Tombol)'
                          : 'Auto-Learn Calibration',
                      style: TextStyle(
                        color: _ink,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    Text(
                      _isId
                          ? 'Ketuk "Rekam", lalu tekan tombol/arah joystick di cincin Anda'
                          : 'Tap "Learn", then press any button or joystick on your ring',
                      style: TextStyle(color: _inkSub, fontSize: 11),
                    ),
                  ],
                ),
              ),
              if (customMap.isNotEmpty)
                TextButton(
                  onPressed: () => unawaited(_ring.clearCustomBindings()),
                  child: Text(
                    _isId ? 'Reset' : 'Reset',
                    style: const TextStyle(
                      color: Color(0xFFEF4444),
                      fontWeight: FontWeight.w800,
                      fontSize: 12,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          for (final item in actions) ...[
            Builder(builder: (_) {
              final isLearningThis = learning == item.$1;
              final boundKey = customMap[item.$1];
              return Container(
                margin: const EdgeInsets.only(bottom: 7),
                padding:
                    const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
                decoration: BoxDecoration(
                  color: isLearningThis
                      ? const Color(0xFFF59E0B)
                          .withValues(alpha: _dark ? 0.20 : 0.12)
                      : (_dark
                          ? Colors.white.withValues(alpha: 0.03)
                          : const Color(0xFFF8FAFC)),
                  borderRadius: BorderRadius.circular(13),
                  border: Border.all(
                    color: isLearningThis
                        ? const Color(0xFFF59E0B)
                        : _cardBorder,
                  ),
                ),
                child: Row(
                  children: [
                    Icon(item.$2, size: 18, color: item.$3),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.$1.label(_isId),
                            style: TextStyle(
                              color: _ink,
                              fontSize: 12.2,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          Text(
                            isLearningThis
                                ? (_isId
                                    ? 'Menunggu tombol cincin ditekan...'
                                    : 'Press ring button now...')
                                : (boundKey != null
                                    ? PrayerRingRemoteService.humanizeKeyId(
                                        boundKey)
                                    : (_isId ? 'Default Preset' : 'Preset Default')),
                            style: TextStyle(
                              color: isLearningThis
                                  ? const Color(0xFFD97706)
                                  : (boundKey != null ? item.$3 : _inkSub),
                              fontSize: 11,
                              fontWeight: (isLearningThis || boundKey != null)
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),
                    FilledButton.tonal(
                      style: FilledButton.styleFrom(
                        backgroundColor: isLearningThis
                            ? const Color(0xFFF59E0B)
                            : item.$3.withValues(alpha: 0.14),
                        foregroundColor:
                            isLearningThis ? Colors.white : item.$3,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 6),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      onPressed: () {
                        HapticFeedback.selectionClick();
                        if (isLearningThis) {
                          _ring.cancelLearning();
                        } else {
                          _ring.startLearning(item.$1);
                        }
                      },
                      child: Text(
                        isLearningThis
                            ? (_isId ? 'Batal' : 'Cancel')
                            : (_isId ? 'Rekam' : 'Learn'),
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
              );
            }),
          ],
        ],
      ),
    );
  }

  // ═══════════════════════════════════════════════════════════════
  // 5. PRAYER PROTECTION (ANTI-ACCIDENTAL PRESS & SYSTEM BLOCK)
  // ═══════════════════════════════════════════════════════════════
  Widget _buildPrayerProtectionSection() {
    final debounce = _ring.debounceMsNotifier.value;
    return Material(
      color: _cardBg,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: _cardBorder),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            _isId
                ? 'Proteksi Kekhusyukan Sholat'
                : 'Prayer Focus Protection',
            style: TextStyle(
              color: _ink,
              fontSize: 13.5,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  _isId
                      ? 'Anti-Kepencet (Jeda Minimum Klik)'
                      : 'Anti-Accidental Press (Debounce)',
                  style: TextStyle(
                    color: _ink,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                decoration: BoxDecoration(
                  color: const Color(0xFF10B981).withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '${debounce}ms',
                  style: const TextStyle(
                    color: Color(0xFF10B981),
                    fontSize: 11.5,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
            ],
          ),
          Slider(
            min: 200,
            max: 800,
            divisions: 12,
            activeColor: const Color(0xFF10B981),
            value: debounce.toDouble().clamp(200, 800),
            onChanged: (v) => unawaited(_ring.setDebounceMs(v.round())),
          ),
          SwitchListTile.adaptive(
            dense: true,
            contentPadding: EdgeInsets.zero,
            activeTrackColor: const Color(0xFF10B981),
            title: Text(
              _isId
                  ? 'Blokir Slider Volume Sistem'
                  : 'Block System Volume Popup',
              style: TextStyle(
                color: _ink,
                fontSize: 12.2,
                fontWeight: FontWeight.w700,
              ),
            ),
            subtitle: Text(
              _isId
                  ? 'Tombol Volume cincin dipakai pindah ayat tanpa muncul popup volume'
                  : 'Ring Volume keys step ayahs without showing OS volume slider',
              style: TextStyle(color: _inkSub, fontSize: 10.8),
            ),
            value: _ring.blockVolumeNotifier.value,
            onChanged: (v) => unawaited(_ring.setBlockVolume(v)),
          ),
          SwitchListTile.adaptive(
            dense: true,
            contentPadding: EdgeInsets.zero,
            activeTrackColor: const Color(0xFF10B981),
            title: Text(
              _isId
                  ? 'Blokir Tombol Back Cincin'
                  : 'Block Ring Back Button',
              style: TextStyle(
                color: _ink,
                fontSize: 12.2,
                fontWeight: FontWeight.w700,
              ),
            ),
            subtitle: Text(
              _isId
                  ? 'Cegah keluar dari layar Mi-Pray jika tombol Back R1 tersentuh'
                  : 'Prevent accidental exit from Mi-Pray if ring Back key is pressed',
              style: TextStyle(color: _inkSub, fontSize: 10.8),
            ),
            value: _ring.blockBackNotifier.value,
            onChanged: (v) => unawaited(_ring.setBlockBack(v)),
          ),
          SwitchListTile.adaptive(
            dense: true,
            contentPadding: EdgeInsets.zero,
            activeTrackColor: const Color(0xFF10B981),
            title: Text(
              _isId
                  ? 'Getar Halus (Haptic) Saat Pindah Ayat'
                  : 'Subtle Haptic on Verse Step',
              style: TextStyle(
                color: _ink,
                fontSize: 12.2,
                fontWeight: FontWeight.w700,
              ),
            ),
            value: _ring.hapticFeedbackNotifier.value,
            onChanged: (v) => unawaited(_ring.setHapticFeedback(v)),
          ),
        ],
      ),
      ),
    );
  }
}
