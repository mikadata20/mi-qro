import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/app_state.dart';
import '../../core/hafiz_program_service.dart';
import '../../core/hafiz_reminder_service.dart';
import '../../core/prayer_schedule_service.dart';

/// Bottom sheet to configure **Smart Hafiz Daily Reminders**:
/// - Prayer-time anchored slots (+5 / +10 / +15 / +20 min after adzan)
/// - Custom clock alarms
/// - Automatic nightly Streak Rescue nudge
/// - 1-tap Test Notification & recurring `.ics` Calendar export
class HafizReminderSheet extends StatefulWidget {
  const HafizReminderSheet({super.key});

  static Future<void> show(BuildContext context) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const HafizReminderSheet(),
    );
  }

  @override
  State<HafizReminderSheet> createState() => _HafizReminderSheetState();
}

class _HafizReminderSheetState extends State<HafizReminderSheet> {
  final HafizReminderService _rem = HafizReminderService.instance;
  final HafizProgramService _prog = HafizProgramService.instance;
  final PrayerScheduleService _prayer = PrayerScheduleService.instance;

  bool get _isId => AppState.instance.isIndonesian;

  @override
  void initState() {
    super.initState();
    unawaited(_rem.ensureLoaded());
    unawaited(_prog.ensureLoaded());
    unawaited(_prayer.ensureLoaded());
  }

  void _showSnack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg, style: const TextStyle(fontWeight: FontWeight.w700)),
        backgroundColor: const Color(0xFF065F46),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 3),
      ),
    );
  }

  Future<void> _pickCustomTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: const TimeOfDay(hour: 6, minute: 0),
    );
    if (picked == null) return;
    await _rem.addCustomTime(picked.hour, picked.minute);
    if (!_rem.enabled) {
      await _rem.updateSettings(enabled: true);
    }
  }

  Future<void> _pickStreakRescueTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(
        hour: _rem.streakRescueHour,
        minute: _rem.streakRescueMinute,
      ),
    );
    if (picked == null) return;
    final h = picked.hour.clamp(18, 23);
    await _rem.updateSettings(
      streakRescueHour: h,
      streakRescueMinute: picked.minute,
    );
  }

  Future<void> _toggleGoldenSlot(String key) async {
    HapticFeedback.selectionClick();
    final current = List<String>.from(_prog.goldenSlots);
    if (current.contains(key)) {
      if (current.length > 1) current.remove(key);
    } else {
      current.add(key);
    }
    await _prog.saveProgram(
      persona: _prog.persona,
      goalTrack: _prog.goalTrack,
      ayahsPerDay: _prog.ayahsPerDay,
      goldenSlots: current,
    );
    await _rem.rescheduleAll();
  }

  @override
  Widget build(BuildContext context) {
    final safeBottom = MediaQuery.paddingOf(context).bottom;
    const emerald = Color(0xFF10B981);
    const gold = Color(0xFFF59E0B);

    return ListenableBuilder(
      listenable: Listenable.merge([
        _rem,
        _prog,
        _prayer.cityNotifier,
      ]),
      builder: (context, _) {
        final slots = _rem.computeTodaySlots();
        final snap = _prayer.computeSchedule();
        String fmt(DateTime dt) =>
            '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';

        final prayerCatalog = <String, (String label, String time)>{
          'subuh': (
            _isId ? 'Ba\'da Subuh' : 'After Fajr',
            fmt(snap.fajr.add(Duration(minutes: _rem.prayerOffsetMinutes))),
          ),
          'dhuha': (
            _isId ? 'Pagi / Dhuha' : 'Dhuha',
            fmt(snap.sunrise.add(const Duration(minutes: 25))),
          ),
          'siang': (
            _isId ? 'Siang / Dzuhur' : 'Midday / Dhuhr',
            fmt(snap.dhuhr.add(Duration(minutes: _rem.prayerOffsetMinutes))),
          ),
          'ashar': (
            _isId ? 'Ba\'da Ashar' : 'After Asr',
            fmt(snap.asr.add(Duration(minutes: _rem.prayerOffsetMinutes))),
          ),
          'maghrib': (
            _isId ? 'Ba\'da Maghrib' : 'After Maghrib',
            fmt(snap.maghrib.add(Duration(minutes: _rem.prayerOffsetMinutes))),
          ),
          'malam': (
            _isId ? 'Malam / Isya' : 'Night / Isha',
            fmt(snap.isha.add(Duration(minutes: _rem.prayerOffsetMinutes + 15))),
          ),
        };

        return Container(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.88,
          ),
          decoration: const BoxDecoration(
            color: Color(0xFF07130F),
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
            border: Border(
              top: BorderSide(color: Color(0xFF10B981), width: 1.4),
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 10),
              Container(
                width: 42,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.white24,
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 12, 12, 8),
                child: Row(
                  children: [
                    Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [Color(0xFF10B981), Color(0xFF047857)],
                        ),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(
                        Icons.notifications_active_rounded,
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
                            _isId
                                ? 'Pengingat Hafalan Pintar'
                                : 'Smart Hifz Reminders',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 16,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                          Text(
                            _rem.enabled
                                ? _rem.nextReminderSummary(isId: _isId)
                                : (_isId
                                    ? 'Sinkron waktu sholat (${snap.city.name}) + Streak Rescue'
                                    : 'Synced to prayer times (${snap.city.name}) + Streak Rescue'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: _rem.enabled
                                  ? const Color(0xFF34D399)
                                  : const Color(0xFF94A3B8),
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close_rounded,
                          color: Colors.white60),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1, color: Colors.white12),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  padding: EdgeInsets.fromLTRB(16, 12, 16, safeBottom + 18),
                  children: [
                    // 1. Master Enable Toggle
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: _rem.enabled
                            ? emerald.withValues(alpha: 0.14)
                            : const Color(0xFF0E1F19),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: _rem.enabled
                              ? emerald.withValues(alpha: 0.55)
                              : Colors.white12,
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            _rem.enabled
                                ? Icons.alarm_on_rounded
                                : Icons.alarm_off_rounded,
                            color: _rem.enabled ? emerald : Colors.white54,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  _isId
                                      ? 'Aktifkan Pengingat Harian'
                                      : 'Enable Daily Reminders',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                Text(
                                  _isId
                                      ? 'Notifikasi membawa target ayat persis hari ini'
                                      : 'Alerts include your exact daily ayah target',
                                  style: const TextStyle(
                                    color: Color(0xFF94A3B8),
                                    fontSize: 11,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Switch.adaptive(
                            value: _rem.enabled,
                            activeThumbColor: emerald,
                            onChanged: (v) async {
                              HapticFeedback.selectionClick();
                              await _rem.updateSettings(enabled: v);
                              if (v) {
                                _showSnack(_isId
                                    ? '🔔 Pengingat Hafiz aktif! Berikutnya: ${_rem.nextReminderSummary(isId: true)}'
                                    : '🔔 Hifz reminders active! Next: ${_rem.nextReminderSummary(isId: false)}');
                              }
                            },
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),

                    // 2. Prayer-Anchored Slots Section
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: const Color(0xFF0E1F19),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: Colors.white12),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Icon(Icons.mosque_rounded,
                                  color: emerald, size: 18),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  _isId
                                      ? 'Ikuti Jadwal Sholat (${snap.city.name})'
                                      : 'Anchor to Prayer Times (${snap.city.name})',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                              Switch.adaptive(
                                value: _rem.anchorToPrayerTimes,
                                activeThumbColor: emerald,
                                onChanged: (v) => _rem.updateSettings(
                                  anchorToPrayerTimes: v,
                                ),
                              ),
                            ],
                          ),
                          if (_rem.anchorToPrayerTimes) ...[
                            const SizedBox(height: 6),
                            Text(
                              _isId
                                  ? 'Jeda setelah waktu sholat:'
                                  : 'Delay after prayer time:',
                              style: const TextStyle(
                                color: Color(0xFF94A3B8),
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Wrap(
                              spacing: 6,
                              children: [5, 10, 15, 20].map((min) {
                                final sel = _rem.prayerOffsetMinutes == min;
                                return ChoiceChip(
                                  label: Text(
                                    '+$min ${_isId ? "mnt" : "min"}',
                                    style: TextStyle(
                                      color: sel
                                          ? const Color(0xFF022C22)
                                          : Colors.white,
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  selected: sel,
                                  selectedColor: emerald,
                                  backgroundColor: const Color(0xFF132A22),
                                  onSelected: (_) => _rem.updateSettings(
                                    prayerOffsetMinutes: min,
                                  ),
                                );
                              }).toList(),
                            ),
                            const SizedBox(height: 10),
                            Text(
                              _isId
                                  ? 'Pilih slot pengingat aktif:'
                                  : 'Select active prayer slots:',
                              style: const TextStyle(
                                color: Color(0xFF94A3B8),
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: prayerCatalog.entries.map((e) {
                                final active =
                                    _prog.goldenSlots.contains(e.key);
                                return FilterChip(
                                  selected: active,
                                  selectedColor:
                                      emerald.withValues(alpha: 0.28),
                                  checkmarkColor: emerald,
                                  backgroundColor: const Color(0xFF132A22),
                                  side: BorderSide(
                                    color: active ? emerald : Colors.white12,
                                  ),
                                  label: Text(
                                    '${e.value.$1} (${e.value.$2})',
                                    style: TextStyle(
                                      color:
                                          active ? Colors.white : Colors.white70,
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  onSelected: (_) =>
                                      unawaited(_toggleGoldenSlot(e.key)),
                                );
                              }).toList(),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),

                    // 3. Custom Clock Alarms
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: const Color(0xFF0E1F19),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: Colors.white12),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Icon(Icons.access_time_filled_rounded,
                                  color: Color(0xFF38BDF8), size: 18),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  _isId
                                      ? 'Jam Tambahan Kustom'
                                      : 'Custom Clock Alarms',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                              TextButton.icon(
                                onPressed: _pickCustomTime,
                                icon: const Icon(Icons.add_rounded, size: 16),
                                label: Text(
                                  _isId ? 'Tambah Jam' : 'Add Time',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          if (_rem.customTimes.isEmpty)
                            Text(
                              _isId
                                  ? 'Opsional — tambahkan jam khusus (mis. 06:30 sebelum berangkat kerja).'
                                  : 'Optional — add fixed clock times (e.g. 06:30 before commute).',
                              style: const TextStyle(
                                color: Color(0xFF94A3B8),
                                fontSize: 11.2,
                              ),
                            )
                          else
                            Wrap(
                              spacing: 8,
                              runSpacing: 6,
                              children: _rem.customTimes.map((t) {
                                return Chip(
                                  backgroundColor: const Color(0xFF132A22),
                                  side: const BorderSide(
                                      color: Color(0xFF38BDF8)),
                                  label: Text(
                                    '⏰ $t',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  deleteIconColor: Colors.white70,
                                  onDeleted: () =>
                                      unawaited(_rem.removeCustomTime(t)),
                                );
                              }).toList(),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),

                    // 4. Nightly Streak Rescue Nudge
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: gold.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: gold.withValues(alpha: 0.35),
                        ),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.local_fire_department_rounded,
                              color: gold, size: 22),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  _isId
                                      ? 'Streak Rescue Malam (${_rem.streakRescueHhmm})'
                                      : 'Nightly Streak Rescue (${_rem.streakRescueHhmm})',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                Text(
                                  _isId
                                      ? 'Berbunyi HANYA jika misi hari ini belum selesai.'
                                      : 'Only triggers if today\'s mission is still unfinished.',
                                  style: const TextStyle(
                                    color: Color(0xFFD6C5A3),
                                    fontSize: 11,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (_rem.streakRescueEnabled)
                            TextButton(
                              onPressed: _pickStreakRescueTime,
                              child: Text(
                                _rem.streakRescueHhmm,
                                style: const TextStyle(
                                  color: gold,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                            ),
                          Switch.adaptive(
                            value: _rem.streakRescueEnabled,
                            activeThumbColor: gold,
                            onChanged: (v) =>
                                _rem.updateSettings(streakRescueEnabled: v),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),

                    // 5. Today's Schedule Preview
                    if (slots.isNotEmpty) ...[
                      Text(
                        _isId
                            ? 'Jadwal Pengingat Hari Ini (${slots.length} slot)'
                            : 'Today\'s Reminder Schedule (${slots.length} slots)',
                        style: const TextStyle(
                          color: Color(0xFF94A3B8),
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: const Color(0xFF0A1713),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: Colors.white10),
                        ),
                        child: Column(
                          children: slots.map((s) {
                            return Padding(
                              padding: const EdgeInsets.symmetric(vertical: 4),
                              child: Row(
                                children: [
                                  Container(
                                    width: 52,
                                    padding: const EdgeInsets.symmetric(
                                        vertical: 3),
                                    decoration: BoxDecoration(
                                      color: (s.isStreakRescue ? gold : emerald)
                                          .withValues(alpha: 0.16),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    alignment: Alignment.center,
                                    child: Text(
                                      s.hhmm,
                                      style: TextStyle(
                                        color:
                                            s.isStreakRescue ? gold : emerald,
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w900,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      s.label,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 12.2,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                  Icon(
                                    s.isStreakRescue
                                        ? Icons.local_fire_department_rounded
                                        : (s.isPrayerAnchored
                                            ? Icons.mosque_rounded
                                            : Icons.alarm_rounded),
                                    size: 15,
                                    color: s.isStreakRescue
                                        ? gold
                                        : Colors.white54,
                                  ),
                                ],
                              ),
                            );
                          }).toList(),
                        ),
                      ),
                      const SizedBox(height: 14),
                    ],

                    // 6. Action Buttons: Test Notification + Export .ics Calendar
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              foregroundColor: emerald,
                              side: const BorderSide(color: emerald),
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            onPressed: () async {
                              HapticFeedback.selectionClick();
                              final osOk = await _rem.sendTestReminder(
                                isId: _isId,
                              );
                              _showSnack(osOk
                                  ? (_isId
                                      ? '✅ Notifikasi tes terkirim ke sistem!'
                                      : '✅ Test notification sent!')
                                  : (_isId
                                      ? '🔔 Banner tes tampil! Aktifkan izin notifikasi browser/HP untuk alarm latar belakang.'
                                      : '🔔 In-app test shown! Allow OS/browser notifications for background alerts.'));
                            },
                            icon: const Icon(Icons.notifications_rounded,
                                size: 17),
                            label: Text(
                              _isId ? 'Tes Notifikasi' : 'Test Alert',
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: FilledButton.icon(
                            style: FilledButton.styleFrom(
                              backgroundColor: emerald,
                              foregroundColor: const Color(0xFF022C22),
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            onPressed: () async {
                              HapticFeedback.selectionClick();
                              final ok =
                                  await _rem.exportCalendarIcs(isId: _isId);
                              _showSnack(ok
                                  ? (_isId
                                      ? '📅 File jadwal (.ics) siap! Impor ke Google/Apple Calendar agar selalu berbunyi.'
                                      : '📅 Calendar file (.ics) exported! Import to Google/Apple Calendar.')
                                  : (_isId
                                      ? 'Gagal mengekspor jadwal kalender.'
                                      : 'Could not export calendar file.'));
                            },
                            icon: const Icon(Icons.calendar_month_rounded,
                                size: 17),
                            label: Text(
                              _isId ? 'Kalender (.ics)' : 'Calendar (.ics)',
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ),
                        ),
                      ],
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
}
