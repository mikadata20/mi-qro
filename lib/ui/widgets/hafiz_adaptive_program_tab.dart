import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../../audio/murojaah_audio_mode_sheet.dart';
import '../../audio/quran_audio_service.dart';
import '../../core/app_state.dart';
import '../../core/hafiz_program_service.dart';
import '../../core/hafiz_reminder_service.dart';
import '../../core/hafiz_srs_service.dart';
import '../../core/highlighting_controller.dart';
import '../../core/prayer_schedule_service.dart';
import 'hafiz_reminder_sheet.dart';

/// Tab 0 of [HafizStudioScreen]: **Program Hafiz Adaptif**
///
/// Adapts Quran memorization to the user's real lifestyle:
/// - 4 Personas: Santri, Siswa/Mahasiswa, Pekerja, Petani/Lapangan/IRT
/// - Live Realistic Completion Calculator (days, months/years, target date)
/// - 3-Step Daily Guided Flow (Talqin -> Tikrar / Ear-Hifz -> Tasmi' AI) + Sholat Lock-In
/// - 4-Tier Anti-Dropout Rescue Protocol (Qadha Ringan, Rem Sabaq, Auto-Downshift, Mode Sibuk 3 Menit)
/// - 1-Tap Weekly Report for Ustadz / Parents
class HafizAdaptiveProgramTab extends StatefulWidget {
  final HighlightingController controller;
  final void Function(int surah, int startAyah, int endAyah) onStartTikrarBlock;
  final Future<void> Function(int surah, int ayah)? onOpenBlurAtAyah;
  final VoidCallback onJumpToSrsTab;

  const HafizAdaptiveProgramTab({
    super.key,
    required this.controller,
    required this.onStartTikrarBlock,
    required this.onOpenBlurAtAyah,
    required this.onJumpToSrsTab,
  });

  @override
  State<HafizAdaptiveProgramTab> createState() =>
      _HafizAdaptiveProgramTabState();
}

class _HafizAdaptiveProgramTabState extends State<HafizAdaptiveProgramTab> {
  final HafizProgramService _prog = HafizProgramService.instance;
  final HafizSrsService _srs = HafizSrsService.instance;
  final HafizReminderService _rem = HafizReminderService.instance;
  final PrayerScheduleService _prayer = PrayerScheduleService.instance;

  bool _editingPlan = false;
  late HafizPersona _draftPersona;
  late HafizGoalTrack _draftGoal;
  late int _draftAyahsPerDay;
  late Set<String> _draftSlots;

  bool get _isId => AppState.instance.isIndonesian;
  bool get _isDark => AppState.instance.isDarkMode;

  Color get _cardBg => _isDark ? const Color(0xFF102029) : Colors.white;
  Color get _primaryText => _isDark ? Colors.white : const Color(0xFF0F172A);
  Color get _secondaryText =>
      _isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);
  Color get _cardBorder => _isDark
      ? Colors.white.withValues(alpha: 0.10)
      : const Color(0xFFE2E8F0);
  List<BoxShadow> get _cardShadow => _isDark
      ? const []
      : [
          BoxShadow(
            color: const Color(0xFF0F172A).withValues(alpha: 0.05),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ];

  @override
  void initState() {
    super.initState();
    _syncDraftFromService();
    unawaited(_prog.ensureLoaded().then((_) {
      if (mounted) {
        setState(() {
          _syncDraftFromService();
          _editingPlan = !_prog.isEnrolled;
        });
      }
    }));
    unawaited(_prayer.ensureLoaded());
    unawaited(_rem.ensureLoaded());
  }

  void _syncDraftFromService() {
    _draftPersona = _prog.persona;
    _draftGoal = _prog.goalTrack;
    _draftAyahsPerDay = _prog.ayahsPerDay;
    _draftSlots = Set<String>.from(_prog.goldenSlots);
  }

  void _showSnack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg, style: const TextStyle(fontWeight: FontWeight.w700)),
        backgroundColor: const Color(0xFF059669),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 3),
      ),
    );
  }

  String _surahLatin(int surah) {
    final meta = widget.controller.repository.surahMetadata;
    if (surah >= 1 && surah <= meta.length) {
      return meta[surah - 1].surahNameEn;
    }
    return QuranMetadata.getSurahNameEnglish(surah);
  }

  IconData _personaIcon(HafizPersona p) => switch (p) {
        HafizPersona.santri => Icons.auto_stories_rounded,
        HafizPersona.siswa => Icons.school_rounded,
        HafizPersona.pekerja => Icons.work_rounded,
        HafizPersona.petani => Icons.agriculture_rounded,
      };

  Map<String, (String label, String time)> _goldenSlotCatalog() {
    final snap = _prayer.computeSchedule();
    String fmt(DateTime dt) =>
        '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
    final dhuha = snap.sunrise.add(const Duration(minutes: 25));
    final malam = snap.isha.add(const Duration(minutes: 45));
    return {
      'subuh': (_isId ? 'Ba\'da Subuh' : 'After Fajr', fmt(snap.fajr)),
      'dhuha': (_isId ? 'Pagi / Dhuha' : 'Morning / Dhuha', fmt(dhuha)),
      'siang': (_isId ? 'Istirahat / Jalan' : 'Midday / Commute', fmt(snap.dhuhr)),
      'ashar': (_isId ? 'Ba\'da Ashar' : 'After Asr', fmt(snap.asr)),
      'maghrib': (_isId ? 'Ba\'da Maghrib' : 'After Maghrib', fmt(snap.maghrib)),
      'malam': (_isId ? 'Sebelum Tidur' : 'Before Sleep', fmt(malam)),
    };
  }

  Future<void> _shareWeeklyReport() async {
    HapticFeedback.selectionClick();
    final text = _prog.buildWeeklyReportText(isId: _isId);
    try {
      await SharePlus.instance.share(
        ShareParams(
          text: text,
          subject: _isId ? 'Rapor Tahfidz Mi-Qro' : 'Mi-Qro Hifz Report',
          title: _isId ? 'Rapor Tahfidz Mi-Qro' : 'Mi-Qro Hifz Report',
        ),
      );
    } catch (_) {
      await Clipboard.setData(ClipboardData(text: text));
      _showSnack(_isId
          ? '📋 Rapor Mingguan disalin! Siap ditempel ke WhatsApp Ustadz/Keluarga.'
          : '📋 Weekly Report copied to clipboard!');
    }
  }

  Future<void> _openHandsFreeEarHifz(TodayHafizMission mission) async {
    HapticFeedback.selectionClick();
    // Point AppState to today's block so MurojaahAudioModeSheet starts right here
    AppState.instance.lastSurah = mission.surah;
    AppState.instance.lastAyah = mission.startAyah;
    await _prog.setStepDone(tikrar: true);
    if (!mounted) return;
    await MurojaahAudioModeSheet.show(context);
  }

  Future<void> _showTasmiScoreSheet(TodayHafizMission mission) async {
    final surahName = _surahLatin(mission.surah);
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: _isDark ? const Color(0xFF102029) : Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return Padding(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                _isId
                    ? 'Validasi Setoran: $surahName ${mission.startAyah}–${mission.endAyah}'
                    : 'Verify Recitation: $surahName ${mission.startAyah}–${mission.endAyah}',
                style: TextStyle(
                  color: _primaryText,
                  fontSize: 15.5,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                _isId
                    ? 'Sudah setor dengan Mode Blur AI? Pilih hasil kelancaran bacaan Anda:'
                    : 'Recited in AI Blur Mode? Record your accuracy tier:',
                style: TextStyle(
                  color: _secondaryText,
                  fontSize: 12,
                ),
              ),
              const SizedBox(height: 14),
              if (widget.onOpenBlurAtAyah != null) ...[
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF0EA5E9),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(13),
                    ),
                  ),
                  onPressed: () {
                    Navigator.pop(ctx);
                    Navigator.pop(context);
                    unawaited(widget.onOpenBlurAtAyah!(
                        mission.surah, mission.startAyah));
                  },
                  icon: const Icon(Icons.mic_rounded, size: 19),
                  label: Text(
                    _isId
                        ? 'Buka Setor Suara AI (Mode Blur) Dulu'
                        : 'Open AI Voice Check (Blur Mode) First',
                    style: const TextStyle(fontWeight: FontWeight.w900),
                  ),
                ),
                const SizedBox(height: 12),
              ],
              _scoreOptionTile(
                ctx: ctx,
                icon: Icons.verified_rounded,
                color: const Color(0xFF10B981),
                title: _isId
                    ? 'Sah Lulus — Lancar (≥ 90%)'
                    : 'Passed — Fluent (≥ 90%)',
                subtitle: _isId
                    ? 'Masuk jadwal SRS 3-Track & lanjut ayat besok'
                    : 'Logs into 3-Track SRS & advances to next block',
                score: 95,
              ),
              const SizedBox(height: 8),
              _scoreOptionTile(
                ctx: ctx,
                icon: Icons.warning_amber_rounded,
                color: const Color(0xFFF59E0B),
                title: _isId
                    ? 'Masih Ragu / 1–2 Salah (75%)'
                    : 'Hesitant / 1–2 Slips (75%)',
                subtitle: _isId
                    ? 'Masuk pengulangan besok tanpa menumpuk beban'
                    : 'Queued for tomorrow\'s review gently',
                score: 75,
              ),
              const SizedBox(height: 8),
              _scoreOptionTile(
                ctx: ctx,
                icon: Icons.replay_circle_filled_rounded,
                color: const Color(0xFFA855F7),
                title: _isId
                    ? 'Belum Lancar / Terasa Berat (< 70%)'
                    : 'Needs More Practice (< 70%)',
                subtitle: _isId
                    ? 'Aktifkan Klinik Kata Sulit & Auto-Downshift jika 2× berat'
                    : 'Queues weak-spot drill & auto-downshifts if needed',
                score: 55,
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _scoreOptionTile({
    required BuildContext ctx,
    required IconData icon,
    required Color color,
    required String title,
    required String subtitle,
    required int score,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: () async {
        Navigator.pop(ctx);
        HapticFeedback.mediumImpact();
        final feedback =
            await _prog.recordTodayTasmiResult(score, isId: _isId);
        _showSnack(feedback);
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
        decoration: BoxDecoration(
          color: color.withValues(alpha: _isDark ? 0.14 : 0.10),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: color.withValues(alpha: 0.42)),
        ),
        child: Row(
          children: [
            Icon(icon, color: color, size: 22),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      color: _primaryText,
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  Text(
                    subtitle,
                    style: TextStyle(
                      color: _secondaryText,
                      fontSize: 11,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([_prog, _srs, _rem, _prayer.cityNotifier]),
      builder: (context, _) {
        if (!_prog.isEnrolled || _editingPlan) {
          return _buildSetupWizard();
        }
        return _buildActiveDashboard();
      },
    );
  }

  // =========================================================================
  // A. ONBOARDING / PROGRAM PLANNER WIZARD (4 PERSONAS + LIVE ETA CALCULATOR)
  // =========================================================================
  Widget _buildSetupWizard() {
    final est = HafizProgramService.computeEstimate(
      track: _draftGoal,
      completedAyahs: _draftGoal == _prog.goalTrack
          ? _prog.completedAyahsInTrack
          : 0,
      ayahsPerDay: _draftAyahsPerDay,
    );
    final slotsCatalog = _goldenSlotCatalog();
    const emerald = Color(0xFF10B981);
    const sky = Color(0xFF0EA5E9);

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 36),
      children: [
        // Colorful Hero Banner
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: _isDark
                  ? const [Color(0xFF1E3A5F), Color(0xFF0F2942)]
                  : const [Color(0xFF4F46E5), Color(0xFF0EA5E9)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(22),
            boxShadow: _isDark
                ? const []
                : [
                    BoxShadow(
                      color: const Color(0xFF4F46E5).withValues(alpha: 0.24),
                      blurRadius: 16,
                      offset: const Offset(0, 6),
                    ),
                  ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.22),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(Icons.explore_rounded,
                        color: Colors.white, size: 20),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      _isId
                          ? 'Program Menghafal Adaptif'
                          : 'Adaptive Hifz Program',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 16.5,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                  if (_prog.isEnrolled)
                    TextButton(
                      style: TextButton.styleFrom(
                        foregroundColor: Colors.white,
                        backgroundColor: Colors.white.withValues(alpha: 0.18),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 6),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(99),
                        ),
                      ),
                      onPressed: () => setState(() => _editingPlan = false),
                      child: Text(
                        _isId ? 'Tutup' : 'Close',
                        style: const TextStyle(
                            fontSize: 12, fontWeight: FontWeight.w800),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                _isId
                    ? 'Sesuaikan jadwal hafalan dengan kesibukan harian Anda — lengkap dengan estimasi khatam realistis, Mode Telinga (Ear-Hifz), dan penyelamatan otomatis.'
                    : 'Tailor daily memorization to your real schedule — with realistic completion ETA, Ear-Hifz mode, and automatic anti-burnout rescue.',
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.92),
                  fontSize: 12.2,
                  height: 1.45,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),

        // 1. Persona Picker (4 lifestyles)
        _sectionTitle(_isId
            ? '1. Pilih Profil Kesibukan Anda'
            : '1. Choose Your Daily Lifestyle'),
        const SizedBox(height: 8),
        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 10,
          crossAxisSpacing: 10,
          childAspectRatio: 1.32,
          children: HafizPersona.values.map((p) {
            final selected = _draftPersona == p;
            final accent = Color(p.accentHex);
            return InkWell(
              borderRadius: BorderRadius.circular(18),
              onTap: () {
                HapticFeedback.selectionClick();
                setState(() {
                  _draftPersona = p;
                  _draftAyahsPerDay = p.defaultAyahsPerDay;
                  _draftSlots = Set<String>.from(p.defaultSlots);
                });
              },
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: selected
                      ? (_isDark
                          ? accent.withValues(alpha: 0.22)
                          : accent.withValues(alpha: 0.11))
                      : _cardBg,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(
                    color: selected ? accent : _cardBorder,
                    width: selected ? 2 : 1,
                  ),
                  boxShadow: _cardShadow,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(6),
                          decoration: BoxDecoration(
                            color: accent.withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Icon(_personaIcon(p), color: accent, size: 18),
                        ),
                        const Spacer(),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: selected
                                ? accent
                                : accent.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(99),
                          ),
                          child: Text(
                            '~${p.minutesPerDay}m',
                            style: TextStyle(
                              color: selected ? Colors.white : accent,
                              fontSize: 10.5,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      _isId ? p.labelId : p.labelEn,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: _primaryText,
                        fontSize: 13,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Expanded(
                      child: Text(
                        _isId ? p.taglineId : p.taglineEn,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: _secondaryText,
                          fontSize: 10.5,
                          height: 1.3,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          }).toList(),
        ),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
          decoration: BoxDecoration(
            color: Color(_draftPersona.accentHex)
                .withValues(alpha: _isDark ? 0.14 : 0.10),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: Color(_draftPersona.accentHex)
                  .withValues(alpha: _isDark ? 0.35 : 0.30),
            ),
          ),
          child: Row(
            children: [
              Icon(
                _draftPersona.audioFirst
                    ? Icons.headphones_rounded
                    : Icons.menu_book_rounded,
                color: Color(_draftPersona.accentHex),
                size: 19,
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  _isId
                      ? 'Gaya latihan: ${_draftPersona.methodNoteId}'
                      : 'Method: ${_draftPersona.methodNoteEn}',
                  style: TextStyle(
                    color: _primaryText,
                    fontSize: 11.8,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),

        // 2. Stepped Goal Track Selector
        _sectionTitle(_isId
            ? '2. Pilih Tangga Target Hafalan'
            : '2. Choose Memorization Goal'),
        const SizedBox(height: 8),
        ...HafizGoalTrack.values.map((g) {
          final sel = _draftGoal == g;
          return Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: () {
                HapticFeedback.selectionClick();
                setState(() => _draftGoal = g);
              },
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 13, vertical: 12),
                decoration: BoxDecoration(
                  color: sel
                      ? (_isDark
                          ? emerald.withValues(alpha: 0.18)
                          : const Color(0xFFECFDF5))
                      : _cardBg,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: sel ? emerald : _cardBorder,
                    width: sel ? 1.8 : 1,
                  ),
                  boxShadow: _cardShadow,
                ),
                child: Row(
                  children: [
                    Icon(
                      sel
                          ? Icons.check_circle_rounded
                          : Icons.radio_button_off_rounded,
                      color: sel ? emerald : _secondaryText,
                      size: 21,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _isId ? g.labelId : g.labelEn,
                            style: TextStyle(
                              color: _primaryText,
                              fontSize: 13.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          Text(
                            _isId ? g.subtitleId : g.subtitleEn,
                            style: TextStyle(
                              color: _secondaryText,
                              fontSize: 11,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 9, vertical: 4),
                      decoration: BoxDecoration(
                        color: sel
                            ? emerald
                            : (_isDark
                                ? Colors.white.withValues(alpha: 0.08)
                                : const Color(0xFFF1F5F9)),
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: Text(
                        '${g.totalAyahs} ${_isId ? "ayat" : "ayahs"}',
                        style: TextStyle(
                          color: sel ? Colors.white : _secondaryText,
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        }),
        const SizedBox(height: 12),

        // 3. Daily Pace Slider + Live Realistic Completion Calculator
        _sectionTitle(_isId
            ? '3. Porsi Harian & Kalkulator Khatam'
            : '3. Daily Pace & Completion Calculator'),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.all(15),
          decoration: BoxDecoration(
            color: _cardBg,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: _cardBorder),
            boxShadow: _cardShadow,
          ),
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    _isId ? 'Target ayat per hari' : 'Ayahs per day',
                    style: TextStyle(
                      color: _primaryText,
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 11, vertical: 4),
                    decoration: BoxDecoration(
                      color: sky.withValues(alpha: _isDark ? 0.22 : 0.14),
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Text(
                      '$_draftAyahsPerDay ${_isId ? "ayat / hari" : "ayahs / day"}',
                      style: TextStyle(
                        color: _isDark
                            ? const Color(0xFF38BDF8)
                            : const Color(0xFF0284C7),
                        fontSize: 13,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                ],
              ),
              Slider(
                value: _draftAyahsPerDay.toDouble().clamp(1, 35),
                min: 1,
                max: 35,
                divisions: 34,
                activeColor: sky,
                inactiveColor: _isDark ? Colors.white12 : const Color(0xFFE2E8F0),
                onChanged: (v) =>
                    setState(() => _draftAyahsPerDay = v.round().clamp(1, 35)),
              ),
              Divider(
                color: _isDark ? Colors.white12 : const Color(0xFFE2E8F0),
                height: 18,
              ),
              Row(
                children: [
                  Expanded(
                    child: _calcStat(
                      _isId ? 'Estimasi Lama' : 'Est. Duration',
                      est.durationLabel(isId: _isId),
                      _isDark
                          ? const Color(0xFF34D399)
                          : const Color(0xFF059669),
                    ),
                  ),
                  Expanded(
                    child: _calcStat(
                      _isId ? 'Target Selesai' : 'Target Date',
                      est.formattedDate(isId: _isId),
                      _isDark
                          ? const Color(0xFFFBBF24)
                          : const Color(0xFFD97706),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // 4. Golden Time Slots anchored to real PrayerScheduleService
        _sectionTitle(_isId
            ? '4. Waktu Emas Harian (Jadwal ${_prayer.cityNotifier.value.name})'
            : '4. Daily Golden Windows (${_prayer.cityNotifier.value.name})'),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: slotsCatalog.entries.map((entry) {
            final sel = _draftSlots.contains(entry.key);
            return FilterChip(
              selected: sel,
              selectedColor: _isDark
                  ? sky.withValues(alpha: 0.28)
                  : const Color(0xFFE0F2FE),
              backgroundColor: _cardBg,
              checkmarkColor:
                  _isDark ? const Color(0xFF38BDF8) : const Color(0xFF0284C7),
              side: BorderSide(
                color: sel ? sky : _cardBorder,
              ),
              label: Text(
                '${entry.value.$1} (${entry.value.$2})',
                style: TextStyle(
                  color: sel
                      ? (_isDark ? Colors.white : const Color(0xFF0369A1))
                      : _secondaryText,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              onSelected: (v) {
                setState(() {
                  if (v) {
                    _draftSlots.add(entry.key);
                  } else if (_draftSlots.length > 1) {
                    _draftSlots.remove(entry.key);
                  }
                });
              },
            );
          }).toList(),
        ),
        const SizedBox(height: 22),

        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: emerald,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 15),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              elevation: _isDark ? 0 : 3,
            ),
            onPressed: () async {
              HapticFeedback.mediumImpact();
              await _prog.saveProgram(
                persona: _draftPersona,
                goalTrack: _draftGoal,
                ayahsPerDay: _draftAyahsPerDay,
                goldenSlots: _draftSlots.toList(),
              );
              if (mounted) {
                setState(() => _editingPlan = false);
                _showSnack(_isId
                    ? '🚀 Bismillah! Program ${_draftPersona.labelId} (${_draftGoal.labelId}) dimulai.'
                    : '🚀 Bismillah! Your ${_draftPersona.labelEn} program is now active.');
              }
            },
            icon: const Icon(Icons.rocket_launch_rounded),
            label: Text(
              _prog.isEnrolled
                  ? (_isId ? 'Simpan Perubahan Program' : 'Save Program Changes')
                  : (_isId
                      ? 'Mulai Program Hafiz Sekarang'
                      : 'Start Adaptive Hifz Program'),
              style:
                  const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w900),
            ),
          ),
        ),
      ],
    );
  }

  // =========================================================================
  // B. ACTIVE ADAPTIVE PROGRAM DASHBOARD + 4-TIER RESCUE PROTOCOL
  // =========================================================================
  Widget _buildActiveDashboard() {
    final est = _prog.currentEstimate;
    final mission = _prog.todayMission;
    final rescue = mission.rescueMode;
    final surahName = _surahLatin(mission.surah);
    final slotsCatalog = _goldenSlotCatalog();
    const emerald = Color(0xFF10B981);

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 36),
      children: [
        // 1. Dynamic 4-Tier Anti-Dropout Rescue Banner (when triggered)
        if (rescue != HafizRescueMode.onTrack) ...[
          _buildRescueBanner(rescue),
          const SizedBox(height: 12),
        ],

        // 2. Program Progress & Khatam ETA Hero Card
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: _isDark
                  ? const [Color(0xFF0A3224), Color(0xFF0F2942)]
                  : const [Color(0xFF0EA5E9), Color(0xFF059669)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(22),
            boxShadow: _isDark
                ? const []
                : [
                    BoxShadow(
                      color: const Color(0xFF0EA5E9).withValues(alpha: 0.25),
                      blurRadius: 16,
                      offset: const Offset(0, 6),
                    ),
                  ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.22),
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(_personaIcon(_prog.persona),
                            color: Colors.white, size: 15),
                        const SizedBox(width: 6),
                        Text(
                          _isId
                              ? _prog.persona.labelId
                              : _prog.persona.labelEn,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Spacer(),
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      foregroundColor: Colors.white,
                      backgroundColor: Colors.white.withValues(alpha: 0.18),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 5),
                      minimumSize: Size.zero,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(99),
                      ),
                    ),
                    onPressed: () {
                      _syncDraftFromService();
                      setState(() => _editingPlan = true);
                    },
                    icon: const Icon(Icons.tune_rounded, size: 14),
                    label: Text(
                      _isId ? 'Ubah' : 'Edit',
                      style: const TextStyle(
                          fontSize: 12, fontWeight: FontWeight.w800),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                _isId ? _prog.goalTrack.labelId : _prog.goalTrack.labelEn,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 17.5,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(99),
                child: LinearProgressIndicator(
                  value: est.progressRatio,
                  minHeight: 8,
                  backgroundColor: Colors.white.withValues(alpha: 0.24),
                  valueColor:
                      const AlwaysStoppedAnimation<Color>(Color(0xFFFEF08A)),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: _miniMetric(
                      _isId ? 'Progres' : 'Progress',
                      '${est.completedAyahs}/${est.totalAyahs}',
                      Colors.white,
                      onGradient: true,
                    ),
                  ),
                  Expanded(
                    child: _miniMetric(
                      _isId ? 'Estimasi' : 'ETA',
                      est.durationLabel(isId: _isId),
                      const Color(0xFFA7F3D0),
                      onGradient: true,
                    ),
                  ),
                  Expanded(
                    child: _miniMetric(
                      'Mutqin',
                      '${_srs.overallMutqinPercent}%',
                      const Color(0xFFFEF08A),
                      onGradient: true,
                    ),
                  ),
                  Expanded(
                    child: _miniMetric(
                      _isId ? 'Aktif' : 'Days',
                      '${_prog.totalCompletedDays}h',
                      const Color(0xFFBAE6FD),
                      onGradient: true,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // 2b. Smart Daily Reminder Bar (Prayer-Anchored + Streak Rescue + .ics)
        InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: () {
            HapticFeedback.selectionClick();
            unawaited(HafizReminderSheet.show(context));
          },
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 12),
            decoration: BoxDecoration(
              color: _cardBg,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: _rem.enabled
                    ? emerald.withValues(alpha: 0.45)
                    : const Color(0xFFF59E0B).withValues(alpha: 0.45),
              ),
              boxShadow: _cardShadow,
            ),
            child: Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: (_rem.enabled ? emerald : const Color(0xFFF59E0B))
                        .withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    _rem.enabled
                        ? Icons.notifications_active_rounded
                        : Icons.notification_add_rounded,
                    color: _rem.enabled
                        ? emerald
                        : (_isDark
                            ? const Color(0xFFFBBF24)
                            : const Color(0xFFD97706)),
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
                            ? 'Pengingat Harian & Streak Rescue'
                            : 'Daily Reminders & Streak Rescue',
                        style: TextStyle(
                          color: _primaryText,
                          fontSize: 12.8,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _rem.enabled
                            ? _rem.nextReminderSummary(isId: _isId)
                            : (_isId
                                ? 'Belum aktif — ketuk untuk atur alarm ba\'da sholat'
                                : 'Off — tap to enable prayer-anchored reminders'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: _rem.enabled
                              ? (_isDark
                                  ? const Color(0xFF34D399)
                                  : const Color(0xFF059669))
                              : (_isDark
                                  ? const Color(0xFFFDE68A)
                                  : const Color(0xFFB45309)),
                          fontSize: 11.2,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: _rem.enabled ? emerald : const Color(0xFFF59E0B),
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Text(
                    _rem.enabled
                        ? (_isId ? 'Atur' : 'Edit')
                        : (_isId ? 'Aktifkan' : 'Enable'),
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 11,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),

        // 3. Misi Hari Ini (3-Step Guided Flow + Sholat Lock-In)
        Container(
          padding: const EdgeInsets.all(15),
          decoration: BoxDecoration(
            color: _cardBg,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: mission.isFullyDone
                  ? emerald.withValues(alpha: 0.65)
                  : _cardBorder,
            ),
            boxShadow: _cardShadow,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(7),
                    decoration: BoxDecoration(
                      color: (mission.isFullyDone
                              ? emerald
                              : (mission.isMurojaahOnly
                                  ? const Color(0xFFF59E0B)
                                  : const Color(0xFF0EA5E9)))
                          .withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(
                      mission.isFullyDone
                          ? Icons.check_circle_rounded
                          : (mission.isMurojaahOnly
                              ? Icons.shield_rounded
                              : Icons.today_rounded),
                      color: mission.isFullyDone
                          ? emerald
                          : (mission.isMurojaahOnly
                              ? const Color(0xFFF59E0B)
                              : const Color(0xFF0EA5E9)),
                      size: 19,
                    ),
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(
                      mission.isMurojaahOnly
                          ? (_isId
                              ? 'Misi Penyelamatan Hari Ini (Muroja\'ah)'
                              : 'Today\'s Rescue Muroja\'ah')
                          : (_isId
                              ? 'Misi Hafalan Hari Ini (${mission.ayahCount} ayat)'
                              : 'Today\'s Memorization (${mission.ayahCount} ayahs)'),
                      style: TextStyle(
                        color: _primaryText,
                        fontSize: 13.8,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                  if (mission.isFullyDone)
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 9, vertical: 3),
                      decoration: BoxDecoration(
                        color: emerald,
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: Text(
                        _isId ? 'Sah Lulus ✅' : 'Done ✅',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
                decoration: BoxDecoration(
                  color: _isDark
                      ? Colors.black.withValues(alpha: 0.25)
                      : const Color(0xFFF0F9FF),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: _isDark
                        ? Colors.white.withValues(alpha: 0.08)
                        : const Color(0xFFBAE6FD),
                  ),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '$surahName • ${_isId ? "Ayat" : "Ayah"} ${mission.startAyah}–${mission.endAyah}',
                            style: TextStyle(
                              color: _primaryText,
                              fontSize: 15,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                          Text(
                            QuranMetadata.getSurahNameArabic(mission.surah),
                            style: TextStyle(
                              fontFamily: 'AmiriQuran',
                              color: _isDark
                                  ? const Color(0xFF34D399)
                                  : const Color(0xFF059669),
                              fontSize: 18,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (_prog.persona.audioFirst)
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFF8B5CF6),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 11, vertical: 8),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(11),
                          ),
                        ),
                        onPressed: () => _openHandsFreeEarHifz(mission),
                        icon: const Icon(Icons.headphones_rounded, size: 17),
                        label: Text(
                          _isId ? 'Mode Telinga' : 'Ear-Hifz',
                          style: const TextStyle(
                              fontSize: 11.5, fontWeight: FontWeight.w900),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 12),

              // Step 1: Talqin (Listen Qori)
              _stepRow(
                stepNum: '1',
                done: mission.talqinDone,
                title: _isId
                    ? 'Talqin — Dengar Qori (Tajwid Benar)'
                    : 'Talqin — Listen to Qori',
                subtitle: _isId
                    ? 'Dengar bacaan Syekh Al-Husary sebelum menghafal'
                    : 'Listen to Al-Husary before memorizing',
                actionLabel: _isId ? 'Putar' : 'Play',
                actionIcon: Icons.play_arrow_rounded,
                accentColor: const Color(0xFFF59E0B),
                onAction: () async {
                  HapticFeedback.selectionClick();
                  await _prog.setStepDone(talqin: true);
                  unawaited(QuranAudioService.instance.play(
                    surah: mission.surah,
                    ayah: mission.startAyah,
                    continuous: false,
                  ));
                  _showSnack(_isId
                      ? '🎧 Memutar Talqin $surahName ayat ${mission.startAyah}...'
                      : '🎧 Playing Talqin $surahName:${mission.startAyah}...');
                },
              ),
              const SizedBox(height: 8),

              // Step 2: Tikrar & Rabt (or Hands-Free Ear-Hifz)
              _stepRow(
                stepNum: '2',
                done: mission.tikrarDone,
                title: _prog.persona.audioFirst
                    ? (_isId
                        ? 'Tikrar / Mode Tani & Jalan (Hands-Free)'
                        : 'Tikrar / Pocket Ear-Hifz')
                    : (_isId
                        ? 'Tikrar & Rabt (Ulang & Sambung)'
                        : 'Tikrar & Rabt (Repeat & Link)'),
                subtitle: _prog.persona.audioFirst
                    ? (_isId
                        ? 'Putar audio berulang di saku sambil bekerja / di jalan'
                        : 'Hands-free audio loop while working or commuting')
                    : (_isId
                        ? 'Buka mesin pengulangan otomatis untuk blok ayat hari ini'
                        : 'Launch automated repetition for today\'s block'),
                actionLabel: _isId ? 'Latih' : 'Drill',
                actionIcon: _prog.persona.audioFirst
                    ? Icons.headphones_rounded
                    : Icons.repeat_rounded,
                accentColor: const Color(0xFF8B5CF6),
                onAction: () async {
                  HapticFeedback.selectionClick();
                  await _prog.setStepDone(tikrar: true);
                  if (_prog.persona.audioFirst) {
                    await _openHandsFreeEarHifz(mission);
                  } else {
                    widget.onStartTikrarBlock(
                      mission.surah,
                      mission.startAyah,
                      mission.endAyah,
                    );
                  }
                },
              ),
              const SizedBox(height: 8),

              // Step 3: Tasmi' AI Verification (>=90%)
              _stepRow(
                stepNum: '3',
                done: mission.tasmiDone,
                title: _isId
                    ? 'Tasmi\' AI — Setor & Validasi (≥ 90%)'
                    : 'AI Tasmi\' — Verify Fluency (≥ 90%)',
                subtitle: mission.tasmiScore != null
                    ? (_isId
                        ? 'Skor terakhir: ${mission.tasmiScore}%'
                        : 'Last score: ${mission.tasmiScore}%')
                    : (_isId
                        ? 'Wajib lulus setor suara untuk sahkan target hari ini'
                        : 'Pass voice verification to seal today\'s target'),
                actionLabel: _isId ? 'Setor' : 'Verify',
                actionIcon: Icons.verified_rounded,
                accentColor: const Color(0xFF0EA5E9),
                highlight: !mission.tasmiDone,
                onAction: () => _showTasmiScoreSheet(mission),
              ),
              const SizedBox(height: 10),

              // Bonus Sunnah: Lock-in during Prayer (Sholat) -> Auto-loads Rakaat 1-2 in Prayer Mode!
              InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () async {
                  HapticFeedback.mediumImpact();
                  await _prog.launchTodayMissionInPrayerMode();
                  if (mounted && Navigator.of(context).canPop()) {
                    Navigator.of(context).pop();
                  }
                },
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    color: _isDark
                        ? const Color(0xFFF59E0B).withValues(alpha: 0.14)
                        : const Color(0xFFFFFBEB),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: const Color(0xFFF59E0B)
                          .withValues(alpha: _isDark ? 0.36 : 0.45),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        mission.sholatAppliedDone
                            ? Icons.check_circle_rounded
                            : Icons.mosque_rounded,
                        color: _isDark
                            ? const Color(0xFFFBBF24)
                            : const Color(0xFFD97706),
                        size: 19,
                      ),
                      const SizedBox(width: 9),
                      Expanded(
                        child: Text(
                          _isId
                              ? 'Sunnah Pengunci (3× Lebih Kuat): Pasang otomatis di Raka\'at 1–2 Mode Sholat!'
                              : '3× Memory Lock: Auto-load into Rakaat 1–2 Prayer Mode!',
                          style: TextStyle(
                            color: _isDark
                                ? const Color(0xFFFEF3C7)
                                : const Color(0xFF92400E),
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      Icon(
                        Icons.chevron_right_rounded,
                        color: _isDark
                            ? const Color(0xFFFBBF24)
                            : const Color(0xFFD97706),
                        size: 18,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // 3b. 28-Day Consistency Heatmap & Weekly Discipline Stats (Tahap 3)
        _buildDisciplineHeatmapCard(),
        const SizedBox(height: 14),

        // 4. Kontrol Disiplin, Mode Sibuk & Rapor Ustadz/Keluarga
        Container(
          padding: const EdgeInsets.all(15),
          decoration: BoxDecoration(
            color: _cardBg,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: _cardBorder),
            boxShadow: _cardShadow,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _isId
                    ? 'Kontrol Harian & Pengaman Anti-Putus'
                    : 'Discipline Control & Anti-Dropout Guard',
                style: TextStyle(
                  color: _primaryText,
                  fontSize: 13.8,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: _prog.goldenSlots.map((slotKey) {
                  final info = slotsCatalog[slotKey];
                  if (info == null) return const SizedBox.shrink();
                  return Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: emerald.withValues(alpha: _isDark ? 0.16 : 0.10),
                      borderRadius: BorderRadius.circular(99),
                      border:
                          Border.all(color: emerald.withValues(alpha: 0.35)),
                    ),
                    child: Text(
                      '⏰ ${info.$1} • ${info.$2}',
                      style: TextStyle(
                        color: _isDark
                            ? const Color(0xFF34D399)
                            : const Color(0xFF047857),
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  );
                }).toList(),
              ),
              const SizedBox(height: 10),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                dense: true,
                activeTrackColor: const Color(0xFFF59E0B),
                title: Text(
                  _isId
                      ? 'Mode Musim Sibuk (Bertahan 3 Menit)'
                      : 'Busy Season Survival Mode (3 min/day)',
                  style: TextStyle(
                    color: _primaryText,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                subtitle: Text(
                  _isId
                      ? 'Aktifkan saat panen / lembur / ujian: cukup 3 mnt audio agar streak tetap hidup'
                      : 'For harvest / exams / overtime: 3 min audio keeps your streak alive',
                  style: TextStyle(
                    color: _secondaryText,
                    fontSize: 11,
                  ),
                ),
                value: _prog.busySurvivalMode,
                onChanged: (v) async {
                  await _prog.setBusySurvivalMode(v);
                  _showSnack(v
                      ? (_isId
                          ? '💛 Mode Musim Sibuk aktif: cukup muroja\'ah audio 3 menit/hari.'
                          : '💛 Busy Survival Mode on: 3-min audio check-in daily.')
                      : (_isId
                          ? '🟢 Kembali ke kecepatan normal! Semangat melanjutkan hafalan.'
                          : '🟢 Back to normal pace!'));
                },
              ),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                dense: true,
                activeTrackColor: const Color(0xFFA855F7),
                title: Text(
                  _isId
                      ? 'Ringankan Porsi Sementara (-35%)'
                      : 'Lighten Daily Pace Temporarily (-35%)',
                  style: TextStyle(
                    color: _primaryText,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                subtitle: Text(
                  _isId
                      ? 'Jika ayat pekan ini terasa panjang/sulit, turunkan porsi sementara'
                      : 'Reduce daily count temporarily when verses feel dense',
                  style: TextStyle(
                    color: _secondaryText,
                    fontSize: 11,
                  ),
                ),
                value: _prog.downshiftActive,
                onChanged: (v) => _prog.setDownshiftActive(v),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: emerald,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 11),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      onPressed: _shareWeeklyReport,
                      icon: const Icon(Icons.share_rounded, size: 17),
                      label: Text(
                        _isId
                            ? 'Kirim Rapor Ustadz / WA'
                            : 'Share Weekly Report',
                        style: const TextStyle(
                            fontSize: 12, fontWeight: FontWeight.w900),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: _primaryText,
                      side: BorderSide(color: _cardBorder),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 11),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    onPressed: widget.onJumpToSrsTab,
                    child: Text(
                      _isId ? '3-Track SRS' : '3-Track',
                      style: const TextStyle(
                          fontSize: 12, fontWeight: FontWeight.w800),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildRescueBanner(HafizRescueMode mode) {
    final (Color color, IconData icon, String title, String body) =
        switch (mode) {
      HafizRescueMode.qadhaRingan => (
          const Color(0xFF0EA5E9),
          Icons.healing_rounded,
          _isId
              ? 'Terlewat 1 Hari — Mode Qadha Ringan'
              : 'Missed 1 Day — Gentle Catch-Up',
          _isId
              ? 'Tenang, tidak ada utang menumpuk! Pilih geser estimasi 1 hari atau cicil +1 ayat selama 3 hari.'
              : 'No guilt! Calmly shift your ETA by 1 day or add +1 ayah for 3 days.',
        ),
      HafizRescueMode.freezeSabaq => (
          const Color(0xFFF97316),
          Icons.shield_rounded,
          _isId
              ? 'Rem Sabaq Aktif (Bolong ${_prog.missedDaysCount} Hari)'
              : 'Sabaq Freeze Active (${_prog.missedDaysCount} Days Missed)',
          _isId
              ? 'Kaidah tahfidz: stop tambah ayat baru hari ini. Fokus 100% muroja\'ah penyelamatan agar hafalan lama tidak rontok.'
              : 'Pause new verses today and run 100% rescue muroja\'ah to protect memory.',
        ),
      HafizRescueMode.downshiftClinic => (
          const Color(0xFF8B5CF6),
          Icons.speed_rounded,
          _isId
              ? 'Auto-Downshift & Klinik Pemantapan'
              : 'Auto-Downshift & Mastery Clinic',
          _isId
              ? 'Porsi hari ini otomatis diringankan (-35%) agar hafalan kembali mutqin. Begitu lulus ≥90%, kecepatan pulih otomatis.'
              : 'Daily load temporarily reduced (-35%). Normal speed resumes once you score ≥90%.',
        ),
      HafizRescueMode.survivalMode => (
          const Color(0xFFF59E0B),
          Icons.local_fire_department_rounded,
          _isId
              ? 'Mode Bertahan 3 Menit (Anti-Putus)'
              : '3-Minute Survival Mode',
          _isId
              ? 'Cukup dengarkan muroja\'ah audio 3 menit hari ini agar ikatan dengan Al-Qur\'an tetap menyala!'
              : 'Just 3 minutes of audio review today keeps your habit & streak alive!',
        ),
      HafizRescueMode.onTrack => (
          const Color(0xFF10B981),
          Icons.check_circle_rounded,
          '',
          '',
        ),
    };

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: color.withValues(alpha: _isDark ? 0.16 : 0.10),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: color.withValues(alpha: _isDark ? 0.55 : 0.45),
          width: 1.4,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: color, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    color: _primaryText,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            body,
            style: TextStyle(
              color: _isDark
                  ? const Color(0xFFE2E8F0)
                  : const Color(0xFF334155),
              fontSize: 11.8,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 10),
          if (mode == HafizRescueMode.qadhaRingan)
            Row(
              children: [
                Expanded(
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: color,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 9),
                    ),
                    onPressed: () async {
                      await _prog.acceptGentleReschedule();
                      _showSnack(_isId
                          ? '✨ Estimasi digeser dengan tenang. Lanjutkan hafalan hari ini!'
                          : '✨ ETA shifted calmly. Ready for today!');
                    },
                    child: Text(
                      _isId ? 'Geser Tenang' : 'Shift ETA',
                      style: const TextStyle(
                          fontSize: 12, fontWeight: FontWeight.w900),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: _primaryText,
                      side: BorderSide(color: color),
                      padding: const EdgeInsets.symmetric(vertical: 9),
                    ),
                    onPressed: () async {
                      await _prog.activateQadhaCicil();
                      _showSnack(_isId
                          ? '💪 Qadha cicil +1 ayat/hari (3 hari) aktif!'
                          : '💪 Gentle +1 ayah/day catch-up active!');
                    },
                    child: Text(
                      _isId ? 'Cicil +1 Ayat' : '+1 Ayah (3d)',
                      style: const TextStyle(
                          fontSize: 12, fontWeight: FontWeight.w900),
                    ),
                  ),
                ),
              ],
            )
          else if (mode == HafizRescueMode.survivalMode)
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: color,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 10),
                    ),
                    onPressed: () async {
                      await _prog.completeSurvivalCheckIn();
                      if (!mounted) return;
                      _showSnack(_isId
                          ? '🔥 Check-in 3 Menit tercatat! Membuka audio muroja\'ah...'
                          : '🔥 3-Min Check-in logged! Opening audio...');
                      await MurojaahAudioModeSheet.show(context);
                    },
                    icon: const Icon(Icons.headphones_rounded, size: 17),
                    label: Text(
                      _isId
                          ? 'Check-In Audio 3 Menit'
                          : '3-Min Audio Check-In',
                      style: const TextStyle(
                          fontSize: 12, fontWeight: FontWeight.w900),
                    ),
                  ),
                ),
                if (_prog.busySurvivalMode) ...[
                  const SizedBox(width: 8),
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: _primaryText,
                      side: BorderSide(color: color),
                    ),
                    onPressed: () => _prog.setBusySurvivalMode(false),
                    child: Text(_isId ? 'Normal' : 'Normal'),
                  ),
                ],
              ],
            ),
        ],
      ),
    );
  }

  Widget _stepRow({
    required String stepNum,
    required bool done,
    required String title,
    required String subtitle,
    required String actionLabel,
    required IconData actionIcon,
    required VoidCallback onAction,
    Color accentColor = const Color(0xFF0EA5E9),
    bool highlight = false,
  }) {
    const emerald = Color(0xFF10B981);
    final activeAccent = done ? emerald : accentColor;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 10),
      decoration: BoxDecoration(
        color: done
            ? emerald.withValues(alpha: _isDark ? 0.14 : 0.08)
            : (highlight
                ? accentColor.withValues(alpha: _isDark ? 0.12 : 0.07)
                : (_isDark
                    ? Colors.white.withValues(alpha: 0.04)
                    : const Color(0xFFF8FAFC))),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: done
              ? emerald.withValues(alpha: 0.45)
              : (highlight
                  ? accentColor.withValues(alpha: 0.45)
                  : _cardBorder),
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 28,
            height: 28,
            decoration: BoxDecoration(
              color: done
                  ? emerald
                  : activeAccent.withValues(alpha: _isDark ? 0.25 : 0.14),
              shape: BoxShape.circle,
            ),
            alignment: Alignment.center,
            child: done
                ? const Icon(Icons.check_rounded,
                    color: Colors.white, size: 16)
                : Text(
                    stepNum,
                    style: TextStyle(
                      color: done ? Colors.white : activeAccent,
                      fontSize: 12,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    color: _primaryText,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Text(
                  subtitle,
                  style: TextStyle(
                    color: _secondaryText,
                    fontSize: 10.8,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: done ? emerald : activeAccent,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              minimumSize: Size.zero,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            onPressed: onAction,
            icon: Icon(actionIcon, size: 15),
            label: Text(
              actionLabel,
              style:
                  const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w900),
            ),
          ),
        ],
      ),
    );
  }

  Widget _sectionTitle(String text) {
    return Text(
      text,
      style: TextStyle(
        color: _isDark ? const Color(0xFF94A3B8) : const Color(0xFF475569),
        fontSize: 12.5,
        fontWeight: FontWeight.w900,
        letterSpacing: 0.2,
      ),
    );
  }

  Widget _calcStat(String label, String val, Color color) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            color: _secondaryText,
            fontSize: 11,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          val,
          style: TextStyle(
            color: color,
            fontSize: 15,
            fontWeight: FontWeight.w900,
          ),
        ),
      ],
    );
  }

  Widget _miniMetric(
    String label,
    String value,
    Color color, {
    bool onGradient = false,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            color: onGradient
                ? Colors.white.withValues(alpha: 0.80)
                : _secondaryText,
            fontSize: 10.5,
            fontWeight: FontWeight.w700,
          ),
        ),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: color,
            fontSize: 13.5,
            fontWeight: FontWeight.w900,
          ),
        ),
      ],
    );
  }

  Widget _buildDisciplineHeatmapCard() {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    // 28 days ending today (4 rows x 7 cols)
    final days = List<DateTime>.generate(
      28,
      (i) => today.subtract(Duration(days: 27 - i)),
    );

    return Container(
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: _cardBg,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: _cardBorder),
        boxShadow: _cardShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: const Color(0xFF10B981).withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(9),
                ),
                child: const Icon(
                  Icons.calendar_month_rounded,
                  color: Color(0xFF10B981),
                  size: 18,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _isId
                      ? 'Kalender Konsistensi 28 Hari'
                      : '28-Day Discipline Heatmap',
                  style: TextStyle(
                    color: _primaryText,
                    fontSize: 13.8,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                decoration: BoxDecoration(
                  color: const Color(0xFF10B981)
                      .withValues(alpha: _isDark ? 0.22 : 0.12),
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  '${_prog.disciplinePercent28}%',
                  style: TextStyle(
                    color: _isDark
                        ? const Color(0xFF34D399)
                        : const Color(0xFF059669),
                    fontSize: 12.5,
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
                child: _miniMetric(
                  _isId ? '7 Hari Terakhir' : 'Last 7 Days',
                  '${_prog.completedDaysLast7}/7 ${_isId ? "hr" : "d"}',
                  _isDark ? const Color(0xFF34D399) : const Color(0xFF059669),
                ),
              ),
              Expanded(
                child: _miniMetric(
                  _isId ? 'Rata-rata AI' : 'Avg AI Score',
                  _prog.weeklyAvgScore > 0 ? '${_prog.weeklyAvgScore}%' : '—',
                  _isDark ? const Color(0xFFFBBF24) : const Color(0xFFD97706),
                ),
              ),
              Expanded(
                child: _miniMetric(
                  _isId ? 'Ujian Lulus' : 'Juz Passed',
                  '${_prog.passedJuzCount}/30 Juz',
                  _isDark ? const Color(0xFF38BDF8) : const Color(0xFF0284C7),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: 28,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 7,
              mainAxisSpacing: 6,
              crossAxisSpacing: 6,
              childAspectRatio: 1.35,
            ),
            itemBuilder: (_, idx) {
              final d = days[idx];
              final isToday = idx == 27;
              final score = _prog.scoreForDay(d);
              Color bg;
              if (score != null && score >= 90) {
                bg = const Color(0xFF10B981);
              } else if (score != null && score > 0) {
                bg = const Color(0xFFF59E0B);
              } else {
                bg = _isDark
                    ? Colors.white.withValues(alpha: 0.08)
                    : const Color(0xFFF1F5F9);
              }
              return Tooltip(
                message:
                    '${d.day}/${d.month}: ${score != null ? "$score%" : (_isId ? "Belum setor" : "No record")}',
                child: Container(
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: bg,
                    borderRadius: BorderRadius.circular(8),
                    border: isToday
                        ? Border.all(
                            color: _isDark
                                ? Colors.white
                                : const Color(0xFF4F46E5),
                            width: 1.8,
                          )
                        : null,
                  ),
                  child: Text(
                    '${d.day}',
                    style: TextStyle(
                      color: score != null
                          ? Colors.white
                          : (_isDark
                              ? const Color(0xFF94A3B8)
                              : const Color(0xFF64748B)),
                      fontSize: 10.5,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}
