import 'dart:async';
import 'package:flutter/material.dart';

import '../../../core/app_state.dart';
import '../../../core/platform_utils.dart';
import '../../../core/tv_cast_service.dart';
import '../../../core/wearable_control_service.dart';
import 'dialog_base.dart';

/// Modal bottom sheet / adaptive dialog for configuring Smartwatch & Bluetooth
/// AVRCP Remote Control (Aolon GT6 Pro, Huawei, Amazfit, Xiaomi, Apple Watch,
/// TWS, Car Bluetooth) across Murottal Player, Mushaf, and TV Screen Cast.
class WearableControlSheet extends StatefulWidget {
  const WearableControlSheet({super.key});

  static Future<void> show(BuildContext context) {
    return showAdaptiveModalSheet<void>(
      context: context,
      maxWidth: 520,
      builder: (_) => const WearableControlSheet(),
    );
  }

  @override
  State<WearableControlSheet> createState() => _WearableControlSheetState();
}

class _WearableControlSheetState extends State<WearableControlSheet> {
  final _service = WearableControlService.instance;
  bool _claiming = false;

  bool get _isId => AppState.instance.isIndonesian;

  @override
  void initState() {
    super.initState();
    _service.scheduleMetadataSync(immediate: true);
  }

  Future<void> _onClaimFocusTap() async {
    if (_claiming) return;
    setState(() => _claiming = true);
    final ok = await _service.claimStandbyFocus();
    if (!mounted) return;
    setState(() => _claiming = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 3),
        content: Text(
          ok
              ? (_isId
                  ? 'Fokus remote Bluetooth diklaim! Buka menu Musik di jam tangan (Aolon GT6 Pro) lalu tekan Next / Prev.'
                  : 'Bluetooth remote focus claimed! Open Music Control on your watch and press Next / Prev.')
              : (_isId
                  ? 'Aktifkan Kontrol Jam Tangan terlebih dahulu.'
                  : 'Please enable Smartwatch Control first.'),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = AppState.instance.colors;
    final isDark = AppState.instance.isDarkMode;
    const accent = Color(0xFF0EA5E9);
    const emerald = Color(0xFF10B981);

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.90,
      ),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: DialogTokens.modalBorderRadius(context),
        border: Border.fromBorderSide(DialogTokens.sheetBorderSide(c, isDark)),
        boxShadow: DialogTokens.sheetShadow(isDark),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Drag handle
          const SizedBox(height: 10),
          Container(
            width: DialogTokens.handleWidth,
            height: DialogTokens.handleHeight,
            decoration: BoxDecoration(
              color: c.border.withValues(alpha: 0.7),
              borderRadius: BorderRadius.circular(DialogTokens.handleRadius),
            ),
          ),

          // Header
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 14, 10),
            child: Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Color(0xFF0EA5E9), Color(0xFF2563EB)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(13),
                  ),
                  child: const Icon(
                    Icons.watch_rounded,
                    color: Colors.white,
                    size: 22,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              _isId
                                  ? 'Remote Smartwatch & Bluetooth'
                                  : 'Smartwatch & Bluetooth Remote',
                              style: TextStyle(
                                color: c.text,
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: accent.withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: accent.withValues(alpha: 0.35),
                              ),
                            ),
                            child: const Text(
                              'AVRCP',
                              style: TextStyle(
                                color: accent,
                                fontSize: 9.5,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.4,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _isId
                            ? 'Aolon GT6 Pro, Huawei, Amazfit, Apple Watch & TWS'
                            : 'Aolon GT6 Pro, Huawei, Amazfit, Apple Watch & TWS',
                        style: TextStyle(
                          color: c.textSecondary,
                          fontSize: 11.5,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: Icon(Icons.close_rounded, color: c.textSecondary),
                ),
              ],
            ),
          ),

          Divider(height: 1, color: c.border.withValues(alpha: 0.45)),

          // Scrollable content
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(18, 14, 18, 22),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // 1. Live Smartwatch Display Preview + Interactive Test Bar
                  _buildWatchPreviewCard(c, accent, emerald),
                  const SizedBox(height: 14),

                  // 2. Master Toggle
                  ValueListenableBuilder<bool>(
                    valueListenable: _service.enabledNotifier,
                    builder: (context, enabled, _) {
                      return Container(
                        decoration: BoxDecoration(
                          color: c.bg.withValues(alpha: isDark ? 0.45 : 0.7),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: enabled
                                ? accent.withValues(alpha: 0.45)
                                : c.border.withValues(alpha: 0.5),
                          ),
                        ),
                        child: SwitchListTile.adaptive(
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 4,
                          ),
                          activeTrackColor: accent,
                          title: Text(
                            _isId
                                ? 'Aktifkan Kontrol Jam Tangan'
                                : 'Enable Smartwatch Control',
                            style: TextStyle(
                              color: c.text,
                              fontSize: 13.8,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          subtitle: Text(
                            _isId
                                ? 'Kontrol Player Murottal, Mushaf & TV Cast via tombol musik smartwatch'
                                : 'Control Murottal Player, Mushaf & TV Cast via watch media buttons',
                            style: TextStyle(
                              color: c.textSecondary,
                              fontSize: 11.5,
                            ),
                          ),
                          value: enabled,
                          onChanged: (v) => unawaited(_service.setEnabled(v)),
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: 16),

                  // 3. Skip Mode Selector (Next / Previous button behavior)
                  Text(
                    _isId
                        ? 'Fungsi Tombol Next (⏭) / Previous (⏮)'
                        : 'Next (⏭) / Previous (⏮) Button Action',
                    style: TextStyle(
                      color: c.text,
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _isId
                        ? 'Berlaku serentak untuk Murottal Player, halaman Mushaf, dan layar TV Cast.'
                        : 'Applies simultaneously to Murottal Player, Mushaf reading, and TV Screen Cast.',
                    style: TextStyle(
                      color: c.textSecondary,
                      fontSize: 11.5,
                    ),
                  ),
                  const SizedBox(height: 10),
                  ValueListenableBuilder<WearableSkipMode>(
                    valueListenable: _service.skipModeNotifier,
                    builder: (context, selectedMode, _) {
                      return Column(
                        children: [
                          _buildModeOption(
                            c: c,
                            mode: WearableSkipMode.surah,
                            selected: selectedMode == WearableSkipMode.surah,
                            icon: Icons.menu_book_rounded,
                            title: _isId
                                ? 'Pindah Surat (1–114)'
                                : 'Switch Surah (1–114)',
                            subtitle: _isId
                                ? 'Rekomendasi: Next ke surat berikutnya, Prev ke surat sebelumnya'
                                : 'Recommended: Next jumps to next Surah, Prev to previous Surah',
                            badge: _isId ? 'REKOMENDASI' : 'DEFAULT',
                            accent: emerald,
                          ),
                          const SizedBox(height: 8),
                          _buildModeOption(
                            c: c,
                            mode: WearableSkipMode.page,
                            selected: selectedMode == WearableSkipMode.page,
                            icon: Icons.auto_stories_rounded,
                            title: _isId
                                ? 'Pindah Halaman Mushaf (1–604)'
                                : 'Turn Mushaf Page (1–604)',
                            subtitle: _isId
                                ? 'Cocok saat membaca Mushaf / TV Cast Halaman Penuh tanpa sentuh HP'
                                : 'Ideal for hands-free Mushaf & Full-Page TV Cast reading',
                            accent: accent,
                          ),
                          const SizedBox(height: 8),
                          _buildModeOption(
                            c: c,
                            mode: WearableSkipMode.ayah,
                            selected: selectedMode == WearableSkipMode.ayah,
                            icon: Icons.format_list_numbered_rtl_rounded,
                            title: _isId
                                ? 'Pindah Ayat (Per Ayat)'
                                : 'Switch Ayah (Verse by Verse)',
                            subtitle: _isId
                                ? 'Cocok untuk murajaah atau mengulang ayat tertentu'
                                : 'Great for memorization review & verse-by-verse listening',
                            accent: const Color(0xFF8B5CF6),
                          ),
                        ],
                      );
                    },
                  ),
                  const SizedBox(height: 16),

                  // 4. Standby Mushaf & TV Remote + Auto-play options
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: c.bg.withValues(alpha: isDark ? 0.42 : 0.65),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: c.border.withValues(alpha: 0.45),
                      ),
                    ),
                    child: Column(
                      children: [
                        ValueListenableBuilder<bool>(
                          valueListenable: _service.standbyMushafRemoteNotifier,
                          builder: (context, standbyOn, _) {
                            return SwitchListTile.adaptive(
                              contentPadding: EdgeInsets.zero,
                              dense: true,
                              activeTrackColor: emerald,
                              title: Text(
                                _isId
                                    ? 'Mode Siaga Remote Mushaf & TV'
                                    : 'Standby Mushaf & TV Remote Mode',
                                style: TextStyle(
                                  color: c.text,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              subtitle: Text(
                                _isId
                                    ? 'Jam tangan tetap bisa ganti surat/halaman Mushaf & TV walau murottal sedang diam (tidak diputar)'
                                    : 'Watch still flips Surahs/Pages on Mushaf & TV even while Murottal audio is stopped',
                                style: TextStyle(
                                  color: c.textSecondary,
                                  fontSize: 11.2,
                                ),
                              ),
                              value: standbyOn,
                              onChanged: (v) =>
                                  unawaited(_service.setStandbyMushafRemote(v)),
                            );
                          },
                        ),
                        Divider(
                          height: 12,
                          color: c.border.withValues(alpha: 0.35),
                        ),
                        ValueListenableBuilder<bool>(
                          valueListenable: _service.autoPlayOnSurahSkipNotifier,
                          builder: (context, autoPlay, _) {
                            return SwitchListTile.adaptive(
                              contentPadding: EdgeInsets.zero,
                              dense: true,
                              activeTrackColor: accent,
                              title: Text(
                                _isId
                                    ? 'Otomatis Putar Audio saat Ganti Surat'
                                    : 'Auto-Play Audio on Surah/Page Skip',
                                style: TextStyle(
                                  color: c.text,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              subtitle: Text(
                                _isId
                                    ? 'Jika murottal sedang aktif, langsung putar surat baru. Jika sedang diam di Mushaf, tetap hening.'
                                    : 'Continues playing automatically if audio was active; stays silent in Mushaf reading mode.',
                                style: TextStyle(
                                  color: c.textSecondary,
                                  fontSize: 11.2,
                                ),
                              ),
                              value: autoPlay,
                              onChanged: (v) => unawaited(
                                _service.setAutoPlayOnSurahSkip(v),
                              ),
                            );
                          },
                        ),
                        if (PlatformCapabilities.isAndroid) ...[
                          const SizedBox(height: 8),
                          SizedBox(
                            width: double.infinity,
                            child: OutlinedButton.icon(
                              onPressed: _claiming ? null : _onClaimFocusTap,
                              style: OutlinedButton.styleFrom(
                                foregroundColor: accent,
                                side: BorderSide(
                                  color: accent.withValues(alpha: 0.55),
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                padding: const EdgeInsets.symmetric(
                                  vertical: 10,
                                  horizontal: 14,
                                ),
                              ),
                              icon: _claiming
                                  ? const SizedBox(
                                      width: 15,
                                      height: 15,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : const Icon(
                                      Icons.bluetooth_connected_rounded,
                                      size: 18,
                                    ),
                              label: Text(
                                _isId
                                    ? 'Klaim Fokus Remote Jam Sekarang'
                                    : 'Claim Watch Remote Focus Now',
                                style: const TextStyle(
                                  fontSize: 12.3,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 4),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),

                  // 5. Setup Guide for Aolon GT6 Pro & Bluetooth Smartwatches
                  _buildAolonGuideCard(c, isDark, accent),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildWatchPreviewCard(
    ThemeColors c,
    Color accent,
    Color emerald,
  ) {
    return ValueListenableBuilder<WearableNowPlayingMeta>(
      valueListenable: _service.nowPlayingMetaNotifier,
      builder: (context, meta, _) {
        return ValueListenableBuilder<bool>(
          valueListenable: TvCastService.instance.isConnectedNotifier,
          builder: (context, tvConnected, _) {
            return Container(
              width: double.infinity,
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFF0F172A), Color(0xFF1E293B)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: (tvConnected ? emerald : accent).withValues(alpha: 0.45),
                  width: 1.2,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.watch_rounded,
                        color: accent,
                        size: 16,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        _isId
                            ? 'TAMPILAN LAYAR JAM (LIVE)'
                            : 'WATCH SCREEN PREVIEW (LIVE)',
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.72),
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.6,
                        ),
                      ),
                      const Spacer(),
                      if (tvConnected)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: emerald.withValues(alpha: 0.22),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                              color: emerald.withValues(alpha: 0.5),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.cast_connected_rounded,
                                color: Color(0xFF34D399),
                                size: 12,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                _isId ? 'TV Cast Aktif' : 'TV Cast Live',
                                style: const TextStyle(
                                  color: Color(0xFF34D399),
                                  fontSize: 10,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(
                    meta.title,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 3),
                  Text(
                    '${meta.artist}  •  ${meta.album}',
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.74),
                      fontSize: 11.8,
                      fontWeight: FontWeight.w600,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 14),

                  // Interactive Watch Control Simulation Bar
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      _WatchControlButton(
                        icon: Icons.skip_previous_rounded,
                        tooltip: _isId ? 'Uji Tombol Previous' : 'Test Previous',
                        onTap: () => unawaited(
                          _service.handleRemoteCommand(
                            'previous',
                            source: 'test',
                          ),
                        ),
                      ),
                      const SizedBox(width: 18),
                      _WatchControlButton(
                        icon: meta.isPlaying
                            ? Icons.pause_rounded
                            : Icons.play_arrow_rounded,
                        isPrimary: true,
                        accent: emerald,
                        tooltip: _isId ? 'Uji Play / Pause' : 'Test Play / Pause',
                        onTap: () => unawaited(
                          _service.handleRemoteCommand(
                            'playPause',
                            source: 'test',
                          ),
                        ),
                      ),
                      const SizedBox(width: 18),
                      _WatchControlButton(
                        icon: Icons.skip_next_rounded,
                        tooltip: _isId ? 'Uji Tombol Next' : 'Test Next',
                        onTap: () => unawaited(
                          _service.handleRemoteCommand(
                            'next',
                            source: 'test',
                          ),
                        ),
                      ),
                    ],
                  ),

                  // Last received watch event feedback
                  ValueListenableBuilder<String?>(
                    valueListenable: _service.lastWatchEventNotifier,
                    builder: (context, lastEvent, _) {
                      if (lastEvent == null || lastEvent.isEmpty) {
                        return const SizedBox.shrink();
                      }
                      return Container(
                        width: double.infinity,
                        margin: const EdgeInsets.only(top: 12),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          _isId
                              ? 'Perintah terakhir: $lastEvent'
                              : 'Last command: $lastEvent',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Color(0xFF7DD3FC),
                            fontSize: 11.2,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      );
                    },
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildModeOption({
    required ThemeColors c,
    required WearableSkipMode mode,
    required bool selected,
    required IconData icon,
    required String title,
    required String subtitle,
    required Color accent,
    String? badge,
  }) {
    final isDark = AppState.instance.isDarkMode;
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: () => unawaited(_service.setSkipMode(mode)),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
        decoration: BoxDecoration(
          color: selected
              ? accent.withValues(alpha: isDark ? 0.16 : 0.10)
              : c.bg.withValues(alpha: isDark ? 0.35 : 0.55),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected
                ? accent.withValues(alpha: 0.72)
                : c.border.withValues(alpha: 0.45),
            width: selected ? 1.4 : 1.0,
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: accent.withValues(alpha: selected ? 0.22 : 0.12),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, color: accent, size: 19),
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          title,
                          style: TextStyle(
                            color: c.text,
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      if (badge != null) ...[
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 1.5,
                          ),
                          decoration: BoxDecoration(
                            color: accent.withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            badge,
                            style: TextStyle(
                              color: accent,
                              fontSize: 9,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: TextStyle(
                      color: c.textSecondary,
                      fontSize: 11.2,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Icon(
              selected
                  ? Icons.radio_button_checked_rounded
                  : Icons.radio_button_off_rounded,
              color: selected ? accent : c.textSecondary,
              size: 20,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAolonGuideCard(ThemeColors c, bool isDark, Color accent) {
    final steps = _isId
        ? const [
            '1. Hubungkan Aolon GT6 Pro (atau smartwatch Bluetooth lain) ke HP lewat aplikasi pendamping & pastikan Bluetooth Audio/Media aktif.',
            '2. Di jam tangan, buka menu "Kontrol Musik / Music Control". Judul surat & halaman Mi-Qro otomatis muncul di layar jam.',
            '3. Tekan tombol Next (⏭) / Prev (⏮) / Play (⏯) di jam untuk ganti surat atau halaman secara serentak di Murottal Player, Mushaf, dan Smart TV Cast!',
          ]
        : const [
            '1. Pair your Aolon GT6 Pro (or any Bluetooth smartwatch) with your phone and ensure Bluetooth Media/Audio control is connected.',
            '2. Open "Music Control" on the watch — Mi-Qro automatically pushes the active Surah, Ayah & Page title to the watch face.',
            '3. Press Next (⏭) / Prev (⏮) / Play (⏯) on your wrist to control Murottal Player, Mushaf reading, and TV Screen Cast simultaneously!',
          ];

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: isDark ? 0.10 : 0.06),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: accent.withValues(alpha: isDark ? 0.30 : 0.22),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.tips_and_updates_rounded, color: accent, size: 17),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  _isId
                      ? 'Cara Pakai di Aolon GT6 Pro & Jam Bluetooth'
                      : 'How to Use with Aolon GT6 Pro & Bluetooth Watches',
                  style: TextStyle(
                    color: c.text,
                    fontSize: 12.6,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          for (final s in steps) ...[
            Padding(
              padding: const EdgeInsets.only(bottom: 5),
              child: Text(
                s,
                style: TextStyle(
                  color: c.textSecondary,
                  fontSize: 11.4,
                  height: 1.38,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _WatchControlButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;
  final String tooltip;
  final bool isPrimary;
  final Color accent;

  const _WatchControlButton({
    required this.icon,
    required this.onTap,
    required this.tooltip,
    this.isPrimary = false,
    this.accent = const Color(0xFF10B981),
  });

  @override
  Widget build(BuildContext context) {
    final double size = isPrimary ? 50 : 42;
    return Tooltip(
      message: tooltip,
      child: Material(
        color: isPrimary
            ? accent
            : Colors.white.withValues(alpha: 0.12),
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(
            width: size,
            height: size,
            child: Icon(
              icon,
              color: Colors.white,
              size: isPrimary ? 28 : 22,
            ),
          ),
        ),
      ),
    );
  }
}
