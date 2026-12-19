import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/app_state.dart';
import '../../core/prayer_flow_models.dart';
import '../../core/prayer_schedule_service.dart';
import '../../core/quran_widget_service.dart';

/// Interactive frosted-glass preview & 1-tap Android installer sheet for Mi-Qro's
/// 4 Home Screen and Lock Screen (Standby) widgets.
class QuranWidgetSetupSheet extends StatefulWidget {
  const QuranWidgetSetupSheet({super.key});

  static Future<void> show(BuildContext context) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const QuranWidgetSetupSheet(),
    );
  }

  @override
  State<QuranWidgetSetupSheet> createState() => _QuranWidgetSetupSheetState();
}

class _QuranWidgetSetupSheetState extends State<QuranWidgetSetupSheet> {
  Timer? _tickTimer;
  DateTime _now = DateTime.now();
  bool _canPin = false;
  QuranWidgetType? _pinningType;

  @override
  void initState() {
    super.initState();
    unawaited(_bootstrap());
    _tickTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) {
        setState(() => _now = DateTime.now());
      }
    });
  }

  Future<void> _bootstrap() async {
    await PrayerScheduleService.instance.ensureLoaded();
    await QuranWidgetService.instance.syncNow();
    final pinSupported = await QuranWidgetService.instance.canPinWidgets();
    if (mounted) {
      setState(() => _canPin = pinSupported);
    }
  }

  @override
  void dispose() {
    _tickTimer?.cancel();
    super.dispose();
  }

  Future<void> _handlePin(QuranWidgetType type, String label) async {
    final isId = AppState.instance.isIndonesian;
    if (!QuranWidgetService.instance.isSupportedPlatform) {
      _showToast(
        isId
            ? 'Widget layar utama tersedia di aplikasi Android Mi-Qro.'
            : 'Home Screen widgets are available in the Android Mi-Qro app.',
      );
      return;
    }

    setState(() => _pinningType = type);
    final ok = await QuranWidgetService.instance.pinWidget(type);
    if (!mounted) return;
    setState(() => _pinningType = null);

    if (ok) {
      _showToast(
        isId
            ? 'Konfirmasi pemasangan "$label" di layar utama HP Anda.'
            : 'Confirm adding "$label" on your Home Screen.',
      );
    } else {
      _showToast(
        isId
            ? 'Launcher HP Anda membutuhkan pemasangan manual: tekan lama layar utama → Widget → Mi-Qro.'
            : 'Long-press your Home Screen → Widgets → Mi-Qro to add this widget.',
      );
    }
  }

  void _showToast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(msg),
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 3),
        ),
      );
  }

  Future<void> _pickCity() async {
    final isId = AppState.instance.isIndonesian;
    final c = AppState.instance.colors;
    final current = PrayerScheduleService.instance.cityNotifier.value;

    final picked = await showModalBottomSheet<PrayerCityPreset>(
      context: context,
      backgroundColor: c.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 10),
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: c.border,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 10),
                child: Row(
                  children: [
                    const Icon(Icons.location_on_rounded,
                        color: Color(0xFF10B981), size: 20),
                    const SizedBox(width: 8),
                    Text(
                      isId ? 'Pilih Kota Jadwal Widget' : 'Select Widget City',
                      style: TextStyle(
                        color: c.text,
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: PrayerCityPreset.presets.length,
                  separatorBuilder: (_, __) => Divider(
                    height: 1,
                    color: c.border.withValues(alpha: 0.4),
                  ),
                  itemBuilder: (_, idx) {
                    final preset = PrayerCityPreset.presets[idx];
                    final selected = preset.id == current.id;
                    return ListTile(
                      dense: true,
                      title: Text(
                        preset.name,
                        style: TextStyle(
                          color: c.text,
                          fontWeight:
                              selected ? FontWeight.w800 : FontWeight.w600,
                        ),
                      ),
                      subtitle: Text(
                        preset.countryLabel,
                        style: TextStyle(color: c.textSecondary, fontSize: 12),
                      ),
                      trailing: selected
                          ? const Icon(Icons.check_circle_rounded,
                              color: Color(0xFF10B981), size: 20)
                          : null,
                      onTap: () => Navigator.of(ctx).pop(preset),
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );

    if (picked != null) {
      await PrayerScheduleService.instance.setCity(picked);
      await QuranWidgetService.instance.syncNow();
      if (mounted) {
        setState(() {});
        _showToast(
          isId
              ? 'Widget disinkronkan ke kota ${picked.name}.'
              : 'Widgets synced to ${picked.name}.',
        );
      }
    }
  }

  String _formatCountdown(Duration d) {
    final total = d.isNegative ? 0 : d.inSeconds;
    final h = total ~/ 3600;
    final m = (total % 3600) ~/ 60;
    final s = total % 60;
    final mm = m.toString().padLeft(2, '0');
    final ss = s.toString().padLeft(2, '0');
    return '$h:$mm:$ss';
  }

  String _formatHHMM(DateTime dt) {
    final h = dt.hour.toString().padLeft(2, '0');
    final m = dt.minute.toString().padLeft(2, '0');
    return '$h:$m';
  }

  String _slotLabel(PrayerSlotKind slot, bool isId, {bool compact = false}) {
    switch (slot) {
      case PrayerSlotKind.subuh:
        return isId ? 'Subuh' : 'Fajr';
      case PrayerSlotKind.dzuhur:
        return isId ? 'Dzuhur' : 'Dhuhr';
      case PrayerSlotKind.ashar:
        return isId ? 'Ashar' : 'Asr';
      case PrayerSlotKind.maghrib:
        return compact ? 'MGB' : 'Maghrib';
      case PrayerSlotKind.isya:
        return isId ? 'Isya' : 'Isha';
      default:
        return isId ? 'Sholat' : 'Prayer';
    }
  }

  int _slotIndex(PrayerSlotKind slot) {
    switch (slot) {
      case PrayerSlotKind.subuh:
        return 0;
      case PrayerSlotKind.dzuhur:
        return 1;
      case PrayerSlotKind.ashar:
        return 2;
      case PrayerSlotKind.maghrib:
        return 3;
      case PrayerSlotKind.isya:
        return 4;
      default:
        return 0;
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = AppState.instance.colors;
    final isDark = AppState.instance.isDarkMode;
    final isId = AppState.instance.isIndonesian;

    return ValueListenableBuilder<PrayerCityPreset>(
      valueListenable: PrayerScheduleService.instance.cityNotifier,
      builder: (context, city, _) {
        final snapshot = PrayerScheduleService.instance.computeSchedule(
          now: _now,
          city: city,
        );
        final remaining = snapshot.nextSlotTime.difference(_now);
        final countdownStr = _formatCountdown(remaining);
        final nextIdx = _slotIndex(snapshot.nextSlot);
        final slotTimes = [
          snapshot.fajr,
          snapshot.dhuhr,
          snapshot.asr,
          snapshot.maghrib,
          snapshot.isha,
        ];
        final slotKinds = const [
          PrayerSlotKind.subuh,
          PrayerSlotKind.dzuhur,
          PrayerSlotKind.ashar,
          PrayerSlotKind.maghrib,
          PrayerSlotKind.isya,
        ];

        final double arcProgress = _computeArcProgress(_now, slotTimes);

        return DraggableScrollableSheet(
          initialChildSize: 0.88,
          minChildSize: 0.55,
          maxChildSize: 0.95,
          expand: false,
          builder: (_, scrollController) {
            return Container(
              decoration: BoxDecoration(
                color: c.bg,
                borderRadius:
                    const BorderRadius.vertical(top: Radius.circular(26)),
                border: Border.all(color: c.border.withValues(alpha: 0.6)),
              ),
              child: Column(
                children: [
                  const SizedBox(height: 10),
                  Container(
                    width: 42,
                    height: 4,
                    decoration: BoxDecoration(
                      color: c.border,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  // Header
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 14, 14, 10),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                isId
                                    ? 'Widget untuk Setiap Layar'
                                    : 'Widgets for Every Screen',
                                style: TextStyle(
                                  color: c.text,
                                  fontSize: 19,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                isId
                                    ? 'Layar Utama & Layar Kunci / Standby HP Anda'
                                    : 'Home Screen & Lock Screen / Standby Display',
                                style: TextStyle(
                                  color: c.textSecondary,
                                  fontSize: 12.5,
                                ),
                              ),
                            ],
                          ),
                        ),
                        // City Pill
                        InkWell(
                          onTap: _pickCity,
                          borderRadius: BorderRadius.circular(20),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 11, vertical: 6),
                            decoration: BoxDecoration(
                              color: const Color(0xFF10B981)
                                  .withValues(alpha: isDark ? 0.16 : 0.10),
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(
                                color: const Color(0xFF10B981)
                                    .withValues(alpha: 0.35),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.location_on_rounded,
                                    size: 14, color: Color(0xFF10B981)),
                                const SizedBox(width: 4),
                                Text(
                                  city.name,
                                  style: const TextStyle(
                                    color: Color(0xFF10B981),
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        IconButton(
                          icon: Icon(Icons.close_rounded, color: c.textSecondary),
                          onPressed: () => Navigator.of(context).pop(),
                        ),
                      ],
                    ),
                  ),

                  // Scrollable Gallery of the 4 Live Frosted-Glass Widgets
                  Expanded(
                    child: ListView(
                      controller: scrollController,
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
                      children: [
                        // 1. Sun-Path Arc Widget (4x2)
                        _buildWidgetShowcaseCard(
                          c: c,
                          isDark: isDark,
                          isId: isId,
                          type: QuranWidgetType.arc,
                          title: isId
                              ? 'Kurva Waktu Sholat (4×2)'
                              : 'Sun-Path Prayer Arc (4×2)',
                          subtitle: isId
                              ? 'Lintasan matahari 5 waktu + hitung mundur langsung'
                              : '5-prayer solar arc with live ticking countdown',
                          preview: _buildSunArcPreview(
                            cityName: city.name,
                            slotTimes: slotTimes,
                            nextIdx: nextIdx,
                            nextLabel: _slotLabel(snapshot.nextSlot, isId),
                            countdown: countdownStr,
                            progress: arcProgress,
                            isId: isId,
                          ),
                        ),
                        const SizedBox(height: 14),

                        // 2. Full Split Schedule Widget (4x2)
                        _buildWidgetShowcaseCard(
                          c: c,
                          isDark: isDark,
                          isId: isId,
                          type: QuranWidgetType.schedule,
                          title: isId
                              ? 'Jadwal Sholat Lengkap (4×2)'
                              : 'Full Prayer Schedule (4×2)',
                          subtitle: isId
                              ? 'Hitung mundur besar di kiri & daftar 5 waktu di kanan'
                              : 'Large live countdown left & 5-prayer table right',
                          preview: _buildSchedulePreview(
                            cityName: city.name,
                            slotKinds: slotKinds,
                            slotTimes: slotTimes,
                            nextIdx: nextIdx,
                            nextLabel: _slotLabel(snapshot.nextSlot, isId),
                            nextTime: _formatHHMM(snapshot.nextSlotTime),
                            countdown: countdownStr,
                            isId: isId,
                          ),
                        ),
                        const SizedBox(height: 14),

                        // 3. Daily Quran Ayah Widget (2x1)
                        _buildWidgetShowcaseCard(
                          c: c,
                          isDark: isDark,
                          isId: isId,
                          type: QuranWidgetType.ayah,
                          title: isId
                              ? 'Ayat Al-Qur\'an Harian (2×1)'
                              : 'Daily Quran Ayah (2×1)',
                          subtitle: isId
                              ? 'Ayat inspiratif harian + tombol ganti ayat 1-ketuk'
                              : 'Daily inspiring verse with 1-tap verse refresh',
                          preview: _buildAyahPreview(isId),
                        ),
                        const SizedBox(height: 14),

                        // 4. Compact Lock Screen / Standby Bar (4x1)
                        _buildWidgetShowcaseCard(
                          c: c,
                          isDark: isDark,
                          isId: isId,
                          type: QuranWidgetType.compactBar,
                          title: isId
                              ? 'Bar Sholat Standby / Layar Kunci (4×1)'
                              : 'Standby / Lock Screen Bar (4×1)',
                          subtitle: isId
                              ? 'Bar ringkas 5 waktu sholat untuk layar standby & lock screen'
                              : 'Compact 5-prayer strip for standby & lock screens',
                          preview: _buildCompactBarPreview(
                            cityName: city.name,
                            slotKinds: slotKinds,
                            slotTimes: slotTimes,
                            nextIdx: nextIdx,
                            nextLabel: _slotLabel(snapshot.nextSlot, isId),
                            countdown: countdownStr,
                            isId: isId,
                          ),
                        ),
                        const SizedBox(height: 16),

                        // Standby / Lock Screen Tip Card
                        Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: c.surface,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: c.border.withValues(alpha: 0.6),
                            ),
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Icon(
                                Icons.screen_lock_portrait_rounded,
                                color: Color(0xFF10B981),
                                size: 22,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      isId
                                          ? 'Tips Layar Kunci & Standby (HP / Tablet)'
                                          : 'Lock Screen & Standby Tips',
                                      style: TextStyle(
                                        color: c.text,
                                        fontSize: 13,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      isId
                                          ? 'Semua 4 widget Mi-Qro sudah mendukung kategori Home Screen & Keyguard (Layar Kunci / Standby). Pada Android 15+, Samsung One UI, atau mode Standby Tablet, Anda juga bisa menambahkannya langsung dari Pengaturan Layar Kunci → Widget → Mi-Qro.'
                                          : 'All 4 Mi-Qro widgets support both Home Screen and Keyguard (Lock Screen / Standby). On Android 15+, Samsung One UI, or Tablet Hub Mode, add them via Lock Screen Settings → Widgets → Mi-Qro.',
                                      style: TextStyle(
                                        color: c.textSecondary,
                                        fontSize: 11.8,
                                        height: 1.4,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildWidgetShowcaseCard({
    required ThemeColors c,
    required bool isDark,
    required bool isId,
    required QuranWidgetType type,
    required String title,
    required String subtitle,
    required Widget preview,
  }) {
    final isBusy = _pinningType == type;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: c.border.withValues(alpha: 0.65)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Frosted-glass preview frame over a rich dark Kaaba-night gradient
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color(0xFF0E1826),
                  Color(0xFF1F2D3D),
                  Color(0xFF312A1E),
                ],
              ),
            ),
            child: preview,
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        color: c.text,
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: TextStyle(
                        color: c.textSecondary,
                        fontSize: 11.5,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              FilledButton.icon(
                onPressed: isBusy ? null : () => _handlePin(type, title),
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF10B981),
                  foregroundColor: Colors.white,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                icon: isBusy
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : Icon(
                        _canPin
                            ? Icons.add_to_home_screen_rounded
                            : Icons.widgets_rounded,
                        size: 16,
                      ),
                label: Text(
                  isId ? 'Pasang' : 'Add',
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  BoxDecoration _frostedGlassDecoration() {
    return BoxDecoration(
      borderRadius: BorderRadius.circular(20),
      gradient: const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          Color(0xCC243042),
          Color(0xD6182232),
          Color(0xE0111926),
        ],
      ),
      border: Border.all(
        color: Colors.white.withValues(alpha: 0.22),
        width: 1,
      ),
    );
  }

  Widget _buildSunArcPreview({
    required String cityName,
    required List<DateTime> slotTimes,
    required int nextIdx,
    required String nextLabel,
    required String countdown,
    required double progress,
    required bool isId,
  }) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      decoration: _frostedGlassDecoration(),
      child: Column(
        children: [
          Row(
            children: [
              const Icon(Icons.nightlight_round, color: Colors.white, size: 14),
              const SizedBox(width: 6),
              const Text(
                'Mi-Qro',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const Spacer(),
              Text(
                cityName,
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.85),
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          SizedBox(
            height: 82,
            width: double.infinity,
            child: CustomPaint(
              painter: _PreviewSunArcPainter(
                times: slotTimes.map(_formatHHMM).toList(),
                nextIdx: nextIdx,
                progress: progress,
              ),
            ),
          ),
          const SizedBox(height: 4),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                isId ? '$nextLabel dalam  ' : '$nextLabel in  ',
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.85),
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(
                countdown,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 21,
                  fontWeight: FontWeight.w900,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSchedulePreview({
    required String cityName,
    required List<PrayerSlotKind> slotKinds,
    required List<DateTime> slotTimes,
    required int nextIdx,
    required String nextLabel,
    required String nextTime,
    required String countdown,
    required bool isId,
  }) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
      decoration: _frostedGlassDecoration(),
      child: Row(
        children: [
          Expanded(
            flex: 11,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.wb_sunny_rounded,
                        color: Colors.white, size: 15),
                    const SizedBox(width: 6),
                    Text(
                      nextLabel,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 14.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  countdown,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 23,
                    fontWeight: FontWeight.w900,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  nextTime,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.85),
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  cityName,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.65),
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            flex: 10,
            child: Column(
              children: List.generate(5, (i) {
                final active = i == nextIdx;
                return Container(
                  margin: const EdgeInsets.symmetric(vertical: 1.5),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: active
                      ? BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.18),
                          borderRadius: BorderRadius.circular(8),
                        )
                      : null,
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          _slotLabel(slotKinds[i], isId),
                          style: TextStyle(
                            color: active
                                ? Colors.white
                                : Colors.white.withValues(alpha: 0.72),
                            fontSize: 11.5,
                            fontWeight:
                                active ? FontWeight.w800 : FontWeight.w500,
                          ),
                        ),
                      ),
                      Text(
                        _formatHHMM(slotTimes[i]),
                        style: TextStyle(
                          color: active
                              ? Colors.white
                              : Colors.white.withValues(alpha: 0.82),
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                );
              }),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAyahPreview(bool isId) {
    return Container(
      padding: const EdgeInsets.fromLTRB(13, 10, 11, 11),
      decoration: _frostedGlassDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.menu_book_rounded,
                  color: Colors.white, size: 14),
              const SizedBox(width: 6),
              const Expanded(
                child: Text(
                  'Al-Baqarah 2:152',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              Icon(Icons.refresh_rounded,
                  color: Colors.white.withValues(alpha: 0.75), size: 15),
            ],
          ),
          const SizedBox(height: 5),
          const Align(
            alignment: Alignment.centerRight,
            child: Text(
              'فَٱذْكُرُونِىٓ أَذْكُرْكُمْ',
              style: TextStyle(
                color: Color(0xFFFDE68A),
                fontSize: 15,
                fontFamily: 'Amiri',
              ),
            ),
          ),
          const SizedBox(height: 3),
          Text(
            isId
                ? 'Ingatlah kepada-Ku, niscaya Aku ingat kepadamu.'
                : 'Remember Me; I will remember you.',
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.90),
              fontSize: 12,
              height: 1.25,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCompactBarPreview({
    required String cityName,
    required List<PrayerSlotKind> slotKinds,
    required List<DateTime> slotTimes,
    required int nextIdx,
    required String nextLabel,
    required String countdown,
    required bool isId,
  }) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      decoration: _frostedGlassDecoration(),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '▸ $cityName',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.85),
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Text(
                '$nextLabel  ',
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.65),
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(
                countdown,
                style: const TextStyle(
                  color: Color(0xFFFDE68A),
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: List.generate(5, (i) {
              final active = i == nextIdx;
              return Expanded(
                child: Column(
                  children: [
                    Text(
                      _slotLabel(slotKinds[i], isId, compact: true),
                      style: TextStyle(
                        color: active
                            ? Colors.white
                            : Colors.white.withValues(alpha: 0.65),
                        fontSize: 10,
                        fontWeight: active ? FontWeight.w800 : FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _formatHHMM(slotTimes[i]),
                      style: TextStyle(
                        color: active
                            ? Colors.white
                            : Colors.white.withValues(alpha: 0.82),
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              );
            }),
          ),
        ],
      ),
    );
  }

  double _computeArcProgress(DateTime now, List<DateTime> slots) {
    if (now.isBefore(slots[0])) return 0.0;
    for (int i = 0; i < 4; i++) {
      if (now.isBefore(slots[i + 1])) {
        final span =
            math.max(1, slots[i + 1].difference(slots[i]).inSeconds).toDouble();
        final elapsed =
            now.difference(slots[i]).inSeconds.clamp(0, span).toDouble();
        return (i * 0.25) + (elapsed / span) * 0.25;
      }
    }
    return 1.0;
  }
}

class _PreviewSunArcPainter extends CustomPainter {
  final List<String> times;
  final int nextIdx;
  final double progress;

  _PreviewSunArcPainter({
    required this.times,
    required this.nextIdx,
    required this.progress,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final startX = size.width * 0.08;
    final endX = size.width * 0.92;
    final baseY = size.height * 0.56;
    final archLift = size.height * 0.36;

    Offset pointAt(double t) {
      final ct = t.clamp(0.0, 1.0);
      final x = startX + (endX - startX) * ct;
      final y = baseY - 4.0 * archLift * ct * (1.0 - ct);
      return Offset(x, y);
    }

    final bgPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.28)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0
      ..strokeCap = StrokeCap.round;

    final bgPath = Path();
    for (int s = 0; s <= 60; s++) {
      final p = pointAt(s / 60.0);
      if (s == 0) {
        bgPath.moveTo(p.dx, p.dy);
      } else {
        bgPath.lineTo(p.dx, p.dy);
      }
    }
    canvas.drawPath(bgPath, bgPaint);

    final activePaint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.6
      ..strokeCap = StrokeCap.round;
    final activePath = Path();
    final pMax = progress.clamp(0.0, 1.0);
    if (pMax > 0.01) {
      for (int s = 0; s <= 40; s++) {
        final t = (s / 40.0) * pMax;
        final p = pointAt(t);
        if (s == 0) {
          activePath.moveTo(p.dx, p.dy);
        } else {
          activePath.lineTo(p.dx, p.dy);
        }
      }
      canvas.drawPath(activePath, activePaint);
    }

    const nodeTs = [0.0, 0.25, 0.50, 0.75, 1.0];
    for (int i = 0; i < 5; i++) {
      final pos = pointAt(nodeTs[i]);
      final isNext = i == nextIdx;
      final r = isNext ? 11.5 : 8.5;

      if (isNext) {
        canvas.drawCircle(
          pos,
          r + 4,
          Paint()..color = Colors.white.withValues(alpha: 0.24),
        );
        canvas.drawCircle(pos, r, Paint()..color = Colors.white);
      } else {
        canvas.drawCircle(
          pos,
          r,
          Paint()..color = Colors.white.withValues(alpha: 0.25),
        );
      }

      // Draw tiny dot/sun inside
      canvas.drawCircle(
        pos,
        isNext ? 4.2 : 2.8,
        Paint()
          ..color = isNext
              ? const Color(0xFF162336)
              : Colors.white.withValues(alpha: 0.9),
      );

      final tp = TextPainter(
        text: TextSpan(
          text: times[i],
          style: TextStyle(
            color: isNext ? Colors.white : Colors.white.withValues(alpha: 0.78),
            fontSize: isNext ? 11.5 : 10,
            fontWeight: isNext ? FontWeight.w800 : FontWeight.w600,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(pos.dx - tp.width / 2, pos.dy + r + 5));
    }
  }

  @override
  bool shouldRepaint(covariant _PreviewSunArcPainter oldDelegate) {
    return oldDelegate.nextIdx != nextIdx ||
        (oldDelegate.progress - progress).abs() > 0.005;
  }
}
