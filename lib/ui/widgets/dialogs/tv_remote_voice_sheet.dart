import 'dart:async';
import 'package:flutter/material.dart';
import 'package:record/record.dart';

import '../../../core/app_state.dart';
import '../../../core/platform_utils.dart';
import '../../../core/tv_voice_remote_service.dart';
import 'dialog_base.dart';

/// Modal configuration & live signal diagnostic panel for Smart TV Remote voice capture.
class TvRemoteVoiceSheet extends StatefulWidget {
  const TvRemoteVoiceSheet({super.key});

  static Future<void> show(BuildContext context) {
    return showAdaptiveModalSheet<void>(
      context: context,
      barrierColor: DialogTokens.barrierColor,
      builder: (_) => const TvRemoteVoiceSheet(),
    );
  }

  @override
  State<TvRemoteVoiceSheet> createState() => _TvRemoteVoiceSheetState();
}

class _TvRemoteVoiceSheetState extends State<TvRemoteVoiceSheet> {
  bool _isRefreshing = false;

  @override
  void initState() {
    super.initState();
    unawaited(_refreshDevices());
  }

  @override
  void dispose() {
    if (TvVoiceRemoteService.instance.isTestingSignalNotifier.value) {
      unawaited(TvVoiceRemoteService.instance.stopMicSignalTest());
    }
    super.dispose();
  }

  Future<void> _refreshDevices() async {
    if (mounted) setState(() => _isRefreshing = true);
    await TvVoiceRemoteService.instance.refreshInputDevices();
    if (mounted) setState(() => _isRefreshing = false);
  }

  IconData _deviceIcon(InputDeviceType type) {
    return switch (type) {
      InputDeviceType.bluetoothLe => Icons.settings_remote_rounded,
      InputDeviceType.bluetoothSco => Icons.bluetooth_audio_rounded,
      InputDeviceType.usb => Icons.usb_rounded,
      InputDeviceType.wiredHeadset => Icons.headset_mic_rounded,
      InputDeviceType.builtIn => Icons.tv_rounded,
      _ => Icons.mic_rounded,
    };
  }

  @override
  Widget build(BuildContext context) {
    final app = AppState.instance;
    final tv = TvVoiceRemoteService.instance;
    final bool isId = app.isIndonesian;

    return AppBottomSheet(
      maxHeightFactor: 0.88,
      extraListenable: Listenable.merge([
        tv.availableInputsNotifier,
        tv.activeSourceLabelNotifier,
        tv.signalLevelNotifier,
        tv.hasVoiceActivityNotifier,
        tv.isSilentWarningNotifier,
        tv.isTestingSignalNotifier,
        app.tvPreferredMicIdNotifier,
        app.tvPreferVoiceRecognitionSourceNotifier,
        app.tvRemoteMicActionNotifier,
      ]),
      headerBuilder: (context, c, isAr, isDark) => AppModalHeader(
        title: isId
            ? 'Penangkapan Suara Remote TV'
            : 'Smart TV Remote Voice Capture',
        subtitle: isId
            ? 'Hubungkan mikrofon remote BLE / USB / BT dan pantau sinyal suara'
            : 'Route BLE / USB / BT remote microphones and inspect voice signal',
        leading: Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: const Color(0xFF10B981)
                .withValues(alpha: isDark ? 0.22 : 0.12),
            borderRadius: BorderRadius.circular(12),
          ),
          child: const Icon(
            Icons.settings_voice_rounded,
            color: Color(0xFF10B981),
            size: 22,
          ),
        ),
        actions: [
          IconButton(
            tooltip: isId ? 'Muat ulang input' : 'Refresh inputs',
            onPressed: _isRefreshing ? null : _refreshDevices,
            icon: _isRefreshing
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Icon(Icons.refresh_rounded, color: c.textSecondary),
          ),
        ],
      ),
      builder: (context, c, isAr, isDark) {
        final inputs = tv.availableInputsNotifier.value;
        final String? preferredId = app.tvPreferredMicIdNotifier.value;
        final bool useVoiceRec =
            app.tvPreferVoiceRecognitionSourceNotifier.value;
        final TvRemoteMicAction keyAction = app.tvRemoteMicActionNotifier.value;
        final double signal = tv.signalLevelNotifier.value;
        final bool isTesting = tv.isTestingSignalNotifier.value;
        final bool isSpeaking = tv.hasVoiceActivityNotifier.value;
        final bool silentWarn = tv.isSilentWarningNotifier.value;
        final String activeLabel = tv.activeSourceLabelNotifier.value;
        final bool scoOffCall = tv.diagnostics.isBluetoothScoAvailableOffCall;

        const Color emerald = Color(0xFF10B981);
        const Color amber = Color(0xFFF59E0B);

        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 6, 18, 22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 1. Live Voice Signal Monitor & Test Controls
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: (isSpeaking ? emerald : c.primary)
                      .withValues(alpha: isDark ? 0.14 : 0.08),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: (isSpeaking
                            ? emerald
                            : (silentWarn ? amber : emerald))
                        .withValues(alpha: isDark ? 0.45 : 0.30),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 10,
                          height: 10,
                          decoration: BoxDecoration(
                            color: isTesting
                                ? (isSpeaking ? emerald : amber)
                                : c.textSecondary.withValues(alpha: 0.4),
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            isId
                                ? 'Sumber Aktif: $activeLabel'
                                : 'Active Source: $activeLabel',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: c.text,
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        AppFocusableAction(
                          borderRadius: 12,
                          autofocus: true,
                          onTap: () async {
                            if (isTesting) {
                              await tv.stopMicSignalTest();
                            } else {
                              final ok = await tv.startMicSignalTest();
                              if (!ok && mounted) {
                                AppState.instance.showBanner(
                                  AppBannerInfo(
                                    id: 'tv_mic_test_failed',
                                    messageAr: 'تعذر تشغيل اختبار ميكروفون التلفاز',
                                    messageEn:
                                        'Unable to start TV remote microphone test',
                                    messageId:
                                        'Izin mic dibutuhkan atau mikrofon remote belum aktif.',
                                    icon: Icons.mic_off_rounded,
                                    isWarning: true,
                                  ),
                                );
                              }
                            }
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 7,
                            ),
                            decoration: BoxDecoration(
                              color: isTesting
                                  ? const Color(0xFFE11D48)
                                  : emerald,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(
                              isTesting
                                  ? (isId ? 'Hentikan Uji' : 'Stop Test')
                                  : (isId ? 'Uji Sinyal Suara' : 'Test Signal'),
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: LinearProgressIndicator(
                        value: signal,
                        minHeight: 8,
                        backgroundColor: isDark
                            ? Colors.white.withValues(alpha: 0.10)
                            : Colors.black.withValues(alpha: 0.08),
                        valueColor: AlwaysStoppedAnimation<Color>(
                          isSpeaking
                              ? emerald
                              : (signal > 0.01 ? const Color(0xFF38BDF8) : amber),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      isTesting
                          ? (silentWarn
                              ? (isId
                                  ? 'Belum ada suara terdeteksi — tekan & tahan tombol Mic di remote TV lalu berbicara.'
                                  : 'No signal yet — hold the Mic button on your TV remote and speak.')
                              : isSpeaking
                                  ? (isId
                                      ? 'Sinyal suara dari remote/mikrofon tertangkap jernih!'
                                      : 'Voice signal detected clearly!')
                                  : (isId
                                      ? 'Silakan baca atau ucapkan beberapa kata ke arah remote TV...'
                                      : 'Speak toward your TV remote microphone...'))
                          : (isId
                              ? 'Tekan "Uji Sinyal Suara" atau langsung tekan tombol Voice/Search di remote TV.${scoOffCall ? " (BT SCO siap)" : ""}'
                              : 'Tap "Test Signal" or press Voice/Search on your TV remote.${scoOffCall ? " (BT SCO ready)" : ""}'),
                      style: TextStyle(
                        color: silentWarn ? amber : c.textSecondary,
                        fontSize: 11.5,
                        height: 1.3,
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 16),

              // 2. Detected Audio Input Sources
              Text(
                isId
                    ? 'Pilih Mikrofon / Remote Input'
                    : 'Select Microphone / Remote Input',
                style: TextStyle(
                  color: c.text,
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 8),
              _buildOptionTile(
                c: c,
                isDark: isDark,
                icon: Icons.auto_awesome_rounded,
                title: isId
                    ? 'Otomatis (Prioritas Remote TV)'
                    : 'Auto (Prioritize TV Remote)',
                subtitle: isId
                    ? 'Utamakan Remote BLE / Bluetooth / USB Dongle & pindah otomatis jika hening'
                    : 'Prefers BLE / Bluetooth / USB remotes with auto silence failover',
                selected: preferredId == null,
                onTap: () => app.setTvPreferredMicId(null),
              ),
              for (final dev in inputs)
                _buildOptionTile(
                  c: c,
                  isDark: isDark,
                  icon: _deviceIcon(dev.type),
                  title: dev.label.trim().isNotEmpty
                      ? dev.label.trim()
                      : TvVoiceRemoteService.describeInputDevice(dev, isId: isId),
                  subtitle:
                      '${TvVoiceRemoteService.describeInputDevice(dev, isId: isId)} • ID ${dev.id}',
                  selected: preferredId == dev.id,
                  onTap: () => app.setTvPreferredMicId(dev.id),
                ),

              const SizedBox(height: 16),

              // 3. Remote Mic Button Behavior
              Text(
                isId
                    ? 'Aksi Tombol Voice di Remote TV'
                    : 'TV Remote Voice Button Action',
                style: TextStyle(
                  color: c.text,
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                isId
                    ? 'Ketuk 1x untuk mode bebas genggam, atau tahan >= 0.7 dtk lalu lepas (Push-to-Talk). Tombol Search/Rec juga terhubung otomatis.'
                    : 'Tap once for hands-free toggle, or hold >= 0.7s and release (Push-to-Talk). Search/Rec buttons work directly too.',
                style: TextStyle(
                  color: c.textSecondary,
                  fontSize: 11.2,
                  height: 1.3,
                ),
              ),
              const SizedBox(height: 8),
              _buildOptionTile(
                c: c,
                isDark: isDark,
                icon: Icons.smart_button_rounded,
                title: isId
                    ? 'Otomatis Konteks Layar (Disarankan)'
                    : 'Context-Aware Auto (Recommended)',
                subtitle: isId
                    ? 'Di Beranda = Cari Ayat Suara • Di Mushaf/Sholat/Iqro = Mulai/Stop Ngaji'
                    : 'Home = Voice Search • Mushaf/Prayer/Iqro = Start/Stop Reciting',
                selected: keyAction == TvRemoteMicAction.auto,
                onTap: () => app.setTvRemoteMicAction(TvRemoteMicAction.auto),
              ),
              _buildOptionTile(
                c: c,
                isDark: isDark,
                icon: Icons.mic_rounded,
                title: isId
                    ? 'Selalu Mulai / Hentikan Ngaji'
                    : 'Always Toggle Recitation',
                subtitle: isId
                    ? 'Tekan tombol Voice di remote untuk langsung mulai/berhenti mengaji'
                    : 'Press remote Voice button to toggle AI recitation tracking',
                selected: keyAction == TvRemoteMicAction.recite,
                onTap: () => app.setTvRemoteMicAction(TvRemoteMicAction.recite),
              ),
              _buildOptionTile(
                c: c,
                isDark: isDark,
                icon: Icons.search_rounded,
                title: isId
                    ? 'Selalu Cari Ayat dengan Suara'
                    : 'Always Open Voice Search',
                subtitle: isId
                    ? 'Tekan tombol Voice di remote untuk mencari ayat ke surah/halaman'
                    : 'Press remote Voice button to jump by reciting an ayah',
                selected: keyAction == TvRemoteMicAction.search,
                onTap: () => app.setTvRemoteMicAction(TvRemoteMicAction.search),
              ),

              const SizedBox(height: 12),

              // 4. AudioSource.VOICE_RECOGNITION toggle
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: isDark
                      ? Colors.white.withValues(alpha: 0.04)
                      : Colors.black.withValues(alpha: 0.03),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: isDark
                        ? Colors.white.withValues(alpha: 0.10)
                        : Colors.black.withValues(alpha: 0.08),
                  ),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.graphic_eq_rounded,
                      color: emerald,
                      size: 20,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            isId
                                ? 'Mode VOICE_RECOGNITION Android TV'
                                : 'Android TV VOICE_RECOGNITION Mode',
                            style: TextStyle(
                              color: c.text,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            isId
                                ? 'Mengaktifkan jalur audio resmi untuk remote Bluetooth/BLE Android TV'
                                : 'Activates Android TV AudioRecord voice-recognition routing for BLE remotes',
                            style: TextStyle(
                              color: c.textSecondary,
                              fontSize: 11,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Switch.adaptive(
                      value: useVoiceRec,
                      activeThumbColor: emerald,
                      onChanged: (val) =>
                          app.setTvPreferVoiceRecognitionSource(val),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildOptionTile({
    required ThemeColors c,
    required bool isDark,
    required IconData icon,
    required String title,
    required String subtitle,
    required bool selected,
    required VoidCallback onTap,
  }) {
    const Color emerald = Color(0xFF10B981);
    return Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: AppFocusableAction(
        borderRadius: 14,
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: selected
                ? emerald.withValues(alpha: isDark ? 0.18 : 0.10)
                : (isDark
                    ? Colors.white.withValues(alpha: 0.04)
                    : Colors.black.withValues(alpha: 0.03)),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected
                  ? emerald.withValues(alpha: 0.65)
                  : (isDark
                      ? Colors.white.withValues(alpha: 0.08)
                      : Colors.black.withValues(alpha: 0.08)),
            ),
          ),
          child: Row(
            children: [
              Icon(
                icon,
                size: 20,
                color: selected ? emerald : c.textSecondary,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        color: c.text,
                        fontSize: 12.8,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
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
              if (selected)
                const Icon(
                  Icons.check_circle_rounded,
                  color: emerald,
                  size: 20,
                ),
            ],
          ),
        ),
      ),
    );
  }
}
