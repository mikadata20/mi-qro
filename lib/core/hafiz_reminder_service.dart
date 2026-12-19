import 'dart:async';
import 'dart:convert';
import 'dart:io' show File, Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_state.dart';
import 'hafiz_program_service.dart';
import 'hafiz_reminder_stub.dart'
    if (dart.library.js_interop) 'hafiz_reminder_web.dart' as web_notif;
import 'hafiz_srs_service.dart';
import 'highlighting_controller.dart';
import 'prayer_schedule_service.dart';

/// A single resolved daily reminder slot with live mission context.
@immutable
class HafizReminderSlot {
  final int id;
  final String slotKey;
  final String label;
  final DateTime scheduledTime;
  final bool isPrayerAnchored;
  final bool isStreakRescue;
  final String title;
  final String body;

  const HafizReminderSlot({
    required this.id,
    required this.slotKey,
    required this.label,
    required this.scheduledTime,
    required this.isPrayerAnchored,
    required this.isStreakRescue,
    required this.title,
    required this.body,
  });

  String get hhmm =>
      '${scheduledTime.hour.toString().padLeft(2, '0')}:'
      '${scheduledTime.minute.toString().padLeft(2, '0')}';

  Map<String, dynamic> toNativeMap() => {
        'id': id,
        'triggerAtMs': scheduledTime.millisecondsSinceEpoch,
        'title': title,
        'body': body,
        'isStreakRescue': isStreakRescue,
      };
}

/// Cross-platform **Smart Hafiz Reminder Engine**:
/// - Anchors reminders to daily 5-Waktu Prayer Schedule (+5/+10/+15/+20 min)
///   and/or custom clock alarms.
/// - Includes a smart nightly **Streak Rescue** nudge that only triggers if
///   today's memorization mission is still unfinished.
/// - Delivers via Android native `AlarmManager` + `NotificationCompat`, Web/PWA
///   Notification API + live in-app watcher, and 1-tap `.ics` Calendar export.
class HafizReminderService extends ChangeNotifier {
  HafizReminderService._();
  static final HafizReminderService instance = HafizReminderService._();

  static const String _prefKey = 'miqro_hafiz_reminder_v1';
  static const MethodChannel _androidChannel =
      MethodChannel('com.ngabar.app/hafiz_reminder');

  bool _loaded = false;
  bool _enabled = false;
  bool _anchorToPrayerTimes = true;
  int _prayerOffsetMinutes = 10;
  List<String> _customTimes = [];
  bool _streakRescueEnabled = true;
  int _streakRescueHour = 21;
  int _streakRescueMinute = 0;
  int _snoozedUntilMs = 0;
  String _lastFiredKey = '';
  bool _permissionGranted = false;

  bool _listenersAttached = false;
  Timer? _watcherTimer;
  Timer? _rescheduleDebounce;
  final ValueNotifier<HafizReminderSlot?> dueSlotNotifier =
      ValueNotifier<HafizReminderSlot?>(null);

  bool get isLoaded => _loaded;
  bool get enabled => _enabled;
  bool get anchorToPrayerTimes => _anchorToPrayerTimes;
  int get prayerOffsetMinutes => _prayerOffsetMinutes;
  List<String> get customTimes => List.unmodifiable(_customTimes);
  bool get streakRescueEnabled => _streakRescueEnabled;
  int get streakRescueHour => _streakRescueHour;
  int get streakRescueMinute => _streakRescueMinute;
  bool get permissionGranted => _permissionGranted;

  String get streakRescueHhmm =>
      '${_streakRescueHour.toString().padLeft(2, '0')}:'
      '${_streakRescueMinute.toString().padLeft(2, '0')}';

  bool get isSnoozed =>
      DateTime.now().millisecondsSinceEpoch < _snoozedUntilMs;

  bool get _isAndroidNative => !kIsWeb && Platform.isAndroid;

  /// Loads preferences, subscribes to program & prayer updates, and starts
  /// the lightweight foreground reminder watcher.
  Future<void> init() async {
    await ensureLoaded();
    await HafizProgramService.instance.ensureLoaded();
    await PrayerScheduleService.instance.ensureLoaded();
    if (!_listenersAttached) {
      _listenersAttached = true;
      HafizProgramService.instance.addListener(_onUpstreamChanged);
      PrayerScheduleService.instance.cityNotifier.addListener(_onUpstreamChanged);
    }
    _startWatcher();
    if (_enabled) {
      unawaited(rescheduleAll());
    }
  }

  void _onUpstreamChanged() {
    if (HafizProgramService.instance.todayMission.isFullyDone &&
        dueSlotNotifier.value != null) {
      dueSlotNotifier.value = null;
    }
    notifyListeners();
    if (!_enabled) return;
    _rescheduleDebounce?.cancel();
    _rescheduleDebounce = Timer(const Duration(milliseconds: 600), () {
      unawaited(rescheduleAll());
    });
  }

  Future<void> ensureLoaded() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefKey);
      if (raw != null && raw.isNotEmpty) {
        final m = jsonDecode(raw) as Map<String, dynamic>;
        _enabled = (m['enabled'] as bool?) ?? false;
        _anchorToPrayerTimes = (m['anchorToPrayerTimes'] as bool?) ?? true;
        _prayerOffsetMinutes =
            ((m['prayerOffsetMinutes'] as num?)?.toInt() ?? 10).clamp(0, 45);
        _customTimes = ((m['customTimes'] as List<dynamic>?) ?? const [])
            .map((e) => e.toString())
            .where((t) => RegExp(r'^\d{2}:\d{2}$').hasMatch(t))
            .toList();
        _streakRescueEnabled = (m['streakRescueEnabled'] as bool?) ?? true;
        _streakRescueHour =
            ((m['streakRescueHour'] as num?)?.toInt() ?? 21).clamp(18, 23);
        _streakRescueMinute =
            ((m['streakRescueMinute'] as num?)?.toInt() ?? 0).clamp(0, 59);
        _snoozedUntilMs = (m['snoozedUntilMs'] as num?)?.toInt() ?? 0;
        _lastFiredKey = (m['lastFiredKey'] as String?) ?? '';
      }
      await _refreshPermissionStatus();
    } catch (_) {}
    notifyListeners();
  }

  Future<void> _persist() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _prefKey,
        jsonEncode({
          'enabled': _enabled,
          'anchorToPrayerTimes': _anchorToPrayerTimes,
          'prayerOffsetMinutes': _prayerOffsetMinutes,
          'customTimes': _customTimes,
          'streakRescueEnabled': _streakRescueEnabled,
          'streakRescueHour': _streakRescueHour,
          'streakRescueMinute': _streakRescueMinute,
          'snoozedUntilMs': _snoozedUntilMs,
          'lastFiredKey': _lastFiredKey,
        }),
      );
    } catch (_) {}
  }

  Future<void> _refreshPermissionStatus() async {
    if (kIsWeb) {
      _permissionGranted = web_notif.isWebNotificationGranted;
      return;
    }
    if (_isAndroidNative) {
      try {
        final status = await Permission.notification.status;
        _permissionGranted = status.isGranted;
      } catch (_) {
        _permissionGranted = true;
      }
      return;
    }
    _permissionGranted = true;
  }

  /// Requests OS/browser notification permission if needed.
  Future<bool> requestPermission() async {
    if (kIsWeb) {
      _permissionGranted = await web_notif.requestWebNotificationPermission();
      notifyListeners();
      return _permissionGranted;
    }
    if (_isAndroidNative) {
      try {
        final status = await Permission.notification.request();
        _permissionGranted = status.isGranted;
      } catch (_) {
        _permissionGranted = true;
      }
      notifyListeners();
      return _permissionGranted;
    }
    _permissionGranted = true;
    notifyListeners();
    return true;
  }

  /// Updates reminder preferences and reschedules native/web alarms immediately.
  Future<void> updateSettings({
    bool? enabled,
    bool? anchorToPrayerTimes,
    int? prayerOffsetMinutes,
    List<String>? customTimes,
    bool? streakRescueEnabled,
    int? streakRescueHour,
    int? streakRescueMinute,
  }) async {
    await ensureLoaded();
    if (enabled != null) _enabled = enabled;
    if (anchorToPrayerTimes != null) {
      _anchorToPrayerTimes = anchorToPrayerTimes;
    }
    if (prayerOffsetMinutes != null) {
      _prayerOffsetMinutes = prayerOffsetMinutes.clamp(0, 45);
    }
    if (customTimes != null) {
      _customTimes = customTimes
          .where((t) => RegExp(r'^\d{2}:\d{2}$').hasMatch(t))
          .toSet()
          .toList()
        ..sort();
    }
    if (streakRescueEnabled != null) {
      _streakRescueEnabled = streakRescueEnabled;
    }
    if (streakRescueHour != null) {
      _streakRescueHour = streakRescueHour.clamp(18, 23);
    }
    if (streakRescueMinute != null) {
      _streakRescueMinute = streakRescueMinute.clamp(0, 59);
    }
    if (_enabled) {
      await requestPermission();
    } else {
      dueSlotNotifier.value = null;
    }
    await _persist();
    await rescheduleAll();
    notifyListeners();
  }

  /// Adds a custom HH:mm reminder time.
  Future<void> addCustomTime(int hour, int minute) async {
    final hhmm =
        '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}';
    final next = List<String>.from(_customTimes);
    if (!next.contains(hhmm)) {
      next.add(hhmm);
      next.sort();
      await updateSettings(customTimes: next);
    }
  }

  /// Removes a custom HH:mm reminder time.
  Future<void> removeCustomTime(String hhmm) async {
    final next = List<String>.from(_customTimes)..remove(hhmm);
    await updateSettings(customTimes: next);
  }

  /// Postpones the current reminder nudge for [minutes] (default 30 min).
  Future<void> snoozeMinutes(int minutes) async {
    await ensureLoaded();
    _snoozedUntilMs = DateTime.now()
        .add(Duration(minutes: minutes.clamp(5, 180)))
        .millisecondsSinceEpoch;
    dueSlotNotifier.value = null;
    await _persist();
    notifyListeners();
  }

  void dismissDueBanner() {
    if (dueSlotNotifier.value != null) {
      dueSlotNotifier.value = null;
      notifyListeners();
    }
  }

  /// Computes today's complete list of resolved reminder slots (sorted by time).
  List<HafizReminderSlot> computeTodaySlots({DateTime? reference}) {
    final now = reference ?? DateTime.now();
    final prog = HafizProgramService.instance;
    final srs = HafizSrsService.instance;
    final isId = AppState.instance.isIndonesian;
    final mission = prog.todayMission;
    final surahName = QuranMetadata.getSurahNameEnglish(mission.surah);
    final int dueSrs = srs.dueTodayCount;
    final int streak = srs.streakDays;

    final String missionSummary = mission.isMurojaahOnly
        ? (isId
            ? 'Muroja\'ah penyelamatan $surahName ${mission.startAyah}–${mission.endAyah}'
            : 'Rescue review: $surahName ${mission.startAyah}–${mission.endAyah}')
        : (isId
            ? 'Target hari ini: $surahName ${mission.startAyah}–${mission.endAyah} (${mission.ayahCount} ayat${dueSrs > 0 ? " + $dueSrs muroja'ah" : ""})'
            : 'Today: $surahName ${mission.startAyah}–${mission.endAyah} (${mission.ayahCount} ayahs)');

    final List<HafizReminderSlot> slots = [];
    int nextId = 8100;

    if (_anchorToPrayerTimes) {
      final snap = PrayerScheduleService.instance.computeSchedule(now: now);
      final Map<String, (String label, DateTime time)> prayerMap = {
        'subuh': (
          isId ? 'Ba\'da Subuh' : 'After Fajr',
          snap.fajr.add(Duration(minutes: _prayerOffsetMinutes)),
        ),
        'dhuha': (
          isId ? 'Pagi / Dhuha' : 'Morning / Dhuha',
          snap.sunrise.add(const Duration(minutes: 25)),
        ),
        'siang': (
          isId ? 'Ba\'da Dzuhur / Siang' : 'Midday / Dhuhr',
          snap.dhuhr.add(Duration(minutes: _prayerOffsetMinutes)),
        ),
        'ashar': (
          isId ? 'Ba\'da Ashar' : 'After Asr',
          snap.asr.add(Duration(minutes: _prayerOffsetMinutes)),
        ),
        'maghrib': (
          isId ? 'Ba\'da Maghrib' : 'After Maghrib',
          snap.maghrib.add(Duration(minutes: _prayerOffsetMinutes)),
        ),
        'malam': (
          isId ? 'Ba\'da Isya / Malam' : 'Night / Isha',
          snap.isha.add(Duration(minutes: _prayerOffsetMinutes + 15)),
        ),
      };

      final activeKeys = prog.goldenSlots.isNotEmpty
          ? prog.goldenSlots
          : prog.persona.defaultSlots;
      for (final key in activeKeys) {
        final entry = prayerMap[key];
        if (entry == null) continue;
        slots.add(
          HafizReminderSlot(
            id: nextId++,
            slotKey: 'prayer_$key',
            label: entry.$1,
            scheduledTime: entry.$2,
            isPrayerAnchored: true,
            isStreakRescue: false,
            title: isId
                ? '📖 Waktunya Hafalan (${entry.$1})'
                : '📖 Hifz Time (${entry.$1})',
            body: missionSummary,
          ),
        );
      }
    }

    for (final hhmm in _customTimes) {
      final parts = hhmm.split(':');
      if (parts.length != 2) continue;
      final h = int.tryParse(parts[0]) ?? 6;
      final m = int.tryParse(parts[1]) ?? 0;
      final dt = DateTime(now.year, now.month, now.day, h, m);
      slots.add(
        HafizReminderSlot(
          id: nextId++,
          slotKey: 'custom_$hhmm',
          label: isId ? 'Jam Kustom' : 'Custom Alarm',
          scheduledTime: dt,
          isPrayerAnchored: false,
          isStreakRescue: false,
          title: isId ? '⏰ Pengingat Hafalan Mi-Qro' : '⏰ Mi-Qro Hifz Reminder',
          body: missionSummary,
        ),
      );
    }

    if (_streakRescueEnabled) {
      final rescueTime = DateTime(
        now.year,
        now.month,
        now.day,
        _streakRescueHour,
        _streakRescueMinute,
      );
      slots.add(
        HafizReminderSlot(
          id: 8199,
          slotKey: 'streak_rescue',
          label: isId ? 'Streak Rescue Malam' : 'Nightly Streak Rescue',
          scheduledTime: rescueTime,
          isPrayerAnchored: false,
          isStreakRescue: true,
          title: isId
              ? '🔥 Jaga Streak ${streak > 0 ? "$streak Hari" : "Hafalan"}mu!'
              : '🔥 Protect Your ${streak > 0 ? "$streak-Day " : ""}Hifz Streak!',
          body: isId
              ? 'Misi $surahName ${mission.startAyah}–${mission.endAyah} belum selesai. Luangkan 3 menit sebelum tidur!'
              : 'Your $surahName ${mission.startAyah}–${mission.endAyah} mission is still open. Take 3 mins before sleep!',
        ),
      );
    }

    slots.sort((a, b) => a.scheduledTime.compareTo(b.scheduledTime));
    return slots;
  }

  /// Returns the next upcoming reminder slot (today or tomorrow).
  HafizReminderSlot? get nextUpcomingSlot {
    if (!_enabled) return null;
    final now = DateTime.now();
    final todaySlots = computeTodaySlots(reference: now);
    final missionDone = HafizProgramService.instance.todayMission.isFullyDone;
    for (final s in todaySlots) {
      if (missionDone && s.isStreakRescue) continue;
      if (s.scheduledTime.isAfter(now)) return s;
    }
    final tomorrow = now.add(const Duration(days: 1));
    final tomorrowSlots = computeTodaySlots(reference: tomorrow);
    return tomorrowSlots.isNotEmpty ? tomorrowSlots.first : null;
  }

  /// Concise human-readable countdown for the Home card & Program tab.
  String nextReminderSummary({required bool isId}) {
    if (!_enabled) {
      return isId ? 'Belum aktif' : 'Off';
    }
    final next = nextUpcomingSlot;
    if (next == null) return isId ? 'Belum ada jadwal' : 'No slots';
    final diff = next.scheduledTime.difference(DateTime.now());
    final totalMin = diff.inMinutes.clamp(0, 2880);
    final h = totalMin ~/ 60;
    final m = totalMin % 60;
    final countdown = h > 0
        ? (isId ? '${h}j ${m}m lagi' : 'in ${h}h ${m}m')
        : (isId ? '$m mnt lagi' : 'in ${m}m');
    return '${next.label} • ${next.hhmm} ($countdown)';
  }

  /// Reschedules Android AlarmManager alarms (next 24–48h) whenever settings,
  /// prayer city, or daily mission completion status changes.
  Future<void> rescheduleAll() async {
    if (!_isAndroidNative) return;
    try {
      await _androidChannel.invokeMethod<void>('cancelAll');
      if (!_enabled) return;

      final now = DateTime.now();
      final missionDone = HafizProgramService.instance.todayMission.isFullyDone;
      final List<Map<String, dynamic>> payload = [];

      // Today's remaining slots (skip today's slots if mission already completed)
      if (!missionDone) {
        for (final s in computeTodaySlots(reference: now)) {
          if (s.scheduledTime.isAfter(now.add(const Duration(seconds: 20)))) {
            payload.add(s.toNativeMap());
          }
        }
      }
      // Always schedule tomorrow's full set so the next morning fires even offline
      final tomorrow = now.add(const Duration(days: 1));
      int tomorrowIdOffset = 100;
      for (final s in computeTodaySlots(reference: tomorrow)) {
        final m = s.toNativeMap();
        m['id'] = s.id + tomorrowIdOffset;
        payload.add(m);
      }

      if (payload.isNotEmpty) {
        await _androidChannel.invokeMethod<void>(
          'scheduleReminders',
          {'reminders': payload},
        );
      }
    } catch (_) {}
  }

  /// Fires an immediate test notification on Android / Web + in-app banner.
  Future<bool> sendTestReminder({required bool isId}) async {
    final prog = HafizProgramService.instance;
    final mission = prog.todayMission;
    final surahName = QuranMetadata.getSurahNameEnglish(mission.surah);
    final title = isId
        ? '📖 Tes Pengingat Hafiz Mi-Qro'
        : '📖 Mi-Qro Hafiz Reminder Test';
    final body = isId
        ? 'Alhamdulillah aktif! Target hari ini: $surahName ${mission.startAyah}–${mission.endAyah} (${mission.ayahCount} ayat).'
        : 'Reminders are active! Today: $surahName ${mission.startAyah}–${mission.endAyah} (${mission.ayahCount} ayahs).';

    bool deliveredOs = false;
    if (kIsWeb) {
      if (!web_notif.isWebNotificationGranted) {
        await requestPermission();
      }
      deliveredOs = web_notif.showWebNotification(title: title, body: body);
    } else if (_isAndroidNative) {
      await requestPermission();
      try {
        final ok = await _androidChannel.invokeMethod<bool>(
          'testNotification',
          {'title': title, 'body': body},
        );
        deliveredOs = ok ?? false;
      } catch (_) {}
    }

    AppState.instance.showBanner(
      AppBannerInfo(
        id: 'hafiz_reminder_test_${DateTime.now().millisecondsSinceEpoch}',
        messageAr: 'تذكير الحفظ مفعّل بنجاح',
        messageEn: body,
        messageId: body,
        icon: Icons.notifications_active_rounded,
        customDuration: const Duration(seconds: 4),
      ),
    );
    return deliveredOs;
  }

  void _startWatcher() {
    _watcherTimer?.cancel();
    _watcherTimer = Timer.periodic(
      const Duration(seconds: 30),
      (_) => _checkDueSlots(),
    );
    // Run an immediate check on startup
    Future<void>.delayed(const Duration(seconds: 2), _checkDueSlots);
  }

  void _checkDueSlots() {
    if (!_enabled) return;
    final prog = HafizProgramService.instance;
    if (!prog.isEnrolled || prog.todayMission.isFullyDone) {
      if (dueSlotNotifier.value != null) {
        dueSlotNotifier.value = null;
      }
      return;
    }
    if (isSnoozed) return;

    final now = DateTime.now();
    final dayPrefix =
        '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';

    for (final slot in computeTodaySlots(reference: now)) {
      final diffMin = now.difference(slot.scheduledTime).inMinutes;
      // Trigger within 0..15 minutes after the scheduled time
      if (diffMin >= 0 && diffMin <= 15) {
        final fireKey = '${dayPrefix}_${slot.slotKey}';
        if (_lastFiredKey == fireKey) continue;
        _lastFiredKey = fireKey;
        unawaited(_persist());

        dueSlotNotifier.value = slot;
        notifyListeners();

        if (kIsWeb) {
          web_notif.showWebNotification(title: slot.title, body: slot.body);
        }
        AppState.instance.showBanner(
          AppBannerInfo(
            id: 'hafiz_due_$fireKey',
            messageAr: slot.title,
            messageEn: '${slot.title} — ${slot.body}',
            messageId: '${slot.title} — ${slot.body}',
            icon: slot.isStreakRescue
                ? Icons.local_fire_department_rounded
                : Icons.notifications_active_rounded,
            isWarning: slot.isStreakRescue,
            customDuration: const Duration(seconds: 6),
          ),
        );
        break;
      }
    }
  }

  /// Generates an RFC-5545 recurring daily `.ics` calendar file for Google
  /// Calendar / Apple Calendar so reminders ring reliably even when closed.
  String buildCalendarIcs({required bool isId}) {
    final now = DateTime.now();
    final slots = computeTodaySlots(reference: now);
    final prog = HafizProgramService.instance;
    final buf = StringBuffer()
      ..writeln('BEGIN:VCALENDAR')
      ..writeln('VERSION:2.0')
      ..writeln('PRODID:-//Mi-Qro//Program Hafiz Adaptif//ID')
      ..writeln('CALSCALE:GREGORIAN')
      ..writeln('METHOD:PUBLISH');

    String fmtLocal(DateTime dt) =>
        '${dt.year.toString().padLeft(4, '0')}'
        '${dt.month.toString().padLeft(2, '0')}'
        '${dt.day.toString().padLeft(2, '0')}T'
        '${dt.hour.toString().padLeft(2, '0')}'
        '${dt.minute.toString().padLeft(2, '0')}00';

    String esc(String s) => s
        .replaceAll('\\', '\\\\')
        .replaceAll(',', '\\,')
        .replaceAll(';', '\\;')
        .replaceAll('\n', '\\n');

    final stamp = fmtLocal(now.toUtc());
    for (final s in slots) {
      final start = s.scheduledTime;
      final end = start.add(
        Duration(minutes: s.isStreakRescue ? 5 : 15),
      );
      buf
        ..writeln('BEGIN:VEVENT')
        ..writeln('UID:miqro-hafiz-${s.slotKey}@mi-qro.vercel.app')
        ..writeln('DTSTAMP:${stamp}Z')
        ..writeln('DTSTART:${fmtLocal(start)}')
        ..writeln('DTEND:${fmtLocal(end)}')
        ..writeln('RRULE:FREQ=DAILY')
        ..writeln('SUMMARY:${esc(s.title)}')
        ..writeln(
          'DESCRIPTION:${esc("${s.body} (${isId ? prog.persona.labelId : prog.persona.labelEn}) • https://mi-qro.vercel.app")}',
        )
        ..writeln('BEGIN:VALARM')
        ..writeln('TRIGGER:PT0M')
        ..writeln('ACTION:DISPLAY')
        ..writeln('DESCRIPTION:${esc(s.title)}')
        ..writeln('END:VALARM')
        ..writeln('END:VEVENT');
    }
    buf.writeln('END:VCALENDAR');
    return buf.toString();
  }

  /// Exports the recurring `.ics` schedule (direct download on Web, share sheet
  /// to Calendar app on Android/iOS).
  Future<bool> exportCalendarIcs({required bool isId}) async {
    final ics = buildCalendarIcs(isId: isId);
    const filename = 'jadwal-hafiz-miqro.ics';
    if (kIsWeb) {
      return web_notif.downloadIcsOnWeb(
        filename: filename,
        icsContent: ics,
      );
    }
    try {
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/$filename');
      await file.writeAsString(ics, flush: true);
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(file.path, mimeType: 'text/calendar')],
          subject: isId
              ? 'Jadwal Pengingat Hafiz Mi-Qro'
              : 'Mi-Qro Hafiz Reminder Schedule',
          text: isId
              ? 'Buka file ini dengan Google Calendar / Kalender HP untuk alarm harian otomatis.'
              : 'Open this file in your Calendar app for automatic daily Hifz alarms.',
        ),
      );
      return true;
    } catch (_) {
      return false;
    }
  }
}
