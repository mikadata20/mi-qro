import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../../../audio/pitch_maqam_analyzer.dart';
import '../../../core/app_state.dart';
import '../../../core/dev_admin_service.dart';
import '../../../core/subscription_service.dart';
import 'dialog_base.dart';

/// User-facing Play Store & App Store safe Factory Hard Reset confirmation dialog.
class HardResetConfirmDialog {
  HardResetConfirmDialog._();

  static Future<bool> show(BuildContext context) async {
    final app = AppState.instance;
    final c = app.colors;
    final isId = app.isIndonesian;

    bool clearDownloadedMedia = false;
    bool resetEntitlements = true;
    bool busy = false;

    final bool? didReset = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dlgCtx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          backgroundColor: c.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          title: Row(
            children: [
              const Icon(Icons.delete_forever_rounded,
                  color: Color(0xFFEF4444), size: 22),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  isId ? 'Hard Reset Data Aplikasi' : 'Hard Reset App Data',
                  style: TextStyle(
                    fontFamily: 'cairo',
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: c.text,
                  ),
                ),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                isId
                    ? 'Tindakan ini akan menghapus pengaturan, progres bacaan & Khatam, bookmark, riwayat latihan Maqam, dan cache sementara ke kondisi awal pabrik.'
                    : 'This wipes settings, reading & Khatam progress, bookmarks, Maqam takes, and temporary caches back to factory state.',
                style: TextStyle(
                  fontFamily: 'cairo',
                  fontSize: 12,
                  color: c.textSecondary,
                ),
              ),
              const SizedBox(height: 10),
              CheckboxListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                activeColor: const Color(0xFFEF4444),
                value: clearDownloadedMedia,
                onChanged: busy
                    ? null
                    : (v) => setDlg(() => clearDownloadedMedia = v ?? false),
                title: Text(
                  isId
                      ? 'Hapus juga unduhan audio & rekaman lokal'
                      : 'Also delete downloaded audio & local recordings',
                  style: TextStyle(
                    fontFamily: 'cairo',
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: c.text,
                  ),
                ),
              ),
              CheckboxListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                activeColor: const Color(0xFFEF4444),
                value: resetEntitlements,
                onChanged: busy
                    ? null
                    : (v) => setDlg(() => resetEntitlements = v ?? true),
                title: Text(
                  isId
                      ? 'Reset status Pro lokal (bisa Restore kapan saja)'
                      : 'Reset local Pro state (restorable via Store anytime)',
                  style: TextStyle(
                    fontFamily: 'cairo',
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: c.text,
                  ),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: busy ? null : () => Navigator.of(dlgCtx).pop(false),
              child: Text(isId ? 'Batal' : 'Cancel'),
            ),
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFEF4444),
                foregroundColor: Colors.white,
              ),
              onPressed: busy
                  ? null
                  : () async {
                      setDlg(() => busy = true);
                      await AppHardResetService.instance.performHardReset(
                        clearDownloadedMedia: clearDownloadedMedia,
                        resetEntitlements: resetEntitlements,
                      );
                      if (dlgCtx.mounted) {
                        Navigator.of(dlgCtx).pop(true);
                      }
                    },
              icon: busy
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.restart_alt_rounded, size: 17),
              label: Text(
                isId ? 'Hard Reset Total' : 'Hard Reset Now',
                style: const TextStyle(
                  fontFamily: 'cairo',
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        ),
      ),
    );
    return didReset == true;
  }
}

/// Compile-time guarded Developer & Admin Console Sheet.
/// Completely omitted from Google Play / Apple App Store / public release binaries
/// unless built explicitly with `--dart-define=ENABLE_DEV_ADMIN=true`.
class DevAdminSheet extends StatefulWidget {
  const DevAdminSheet._();

  static Future<void> showPromptAndOpen(BuildContext context) async {
    if (!kEnableDevAdmin) return;

    final bool? authenticated = await showDialog<bool>(
      context: context,
      builder: (_) => const DevAdminPasswordDialog(),
    );

    if (authenticated != true || !context.mounted) return;
    await showAdaptiveModalSheet<void>(
      context: context,
      clipRadius: 24,
      builder: (_) => const DevAdminSheet._(),
    );
  }

  @override
  State<DevAdminSheet> createState() => _DevAdminSheetState();
}

/// Password prompt dialog that owns its [TextEditingController] lifecycle
/// so route exit animations never access a prematurely disposed controller.
@visibleForTesting
class DevAdminPasswordDialog extends StatefulWidget {
  final String? expectedHashOverride;

  const DevAdminPasswordDialog({
    super.key,
    this.expectedHashOverride,
  });

  @override
  State<DevAdminPasswordDialog> createState() => _DevAdminPasswordDialogState();
}

class _DevAdminPasswordDialogState extends State<DevAdminPasswordDialog> {
  late final TextEditingController _passCtrl;
  bool _obscure = true;
  String? _errorMsg;

  @override
  void initState() {
    super.initState();
    _passCtrl = TextEditingController();
  }

  @override
  void dispose() {
    _passCtrl.dispose();
    super.dispose();
  }

  void _submit(String val) {
    if (DevAdminService.verifyMasterPassword(
      val,
      expectedHashOverride: widget.expectedHashOverride,
    )) {
      if (Navigator.of(context).canPop()) {
        Navigator.of(context).pop(true);
      }
    } else {
      setState(() => _errorMsg = 'Master Password salah.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = AppState.instance.colors;
    final bool configured = DevAdminService.isPasswordConfigured ||
        (widget.expectedHashOverride?.trim().length == 64);

    return AlertDialog(
      backgroundColor: c.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
      ),
      title: Row(
        children: [
          const Icon(Icons.admin_panel_settings_rounded,
              color: Color(0xFFF59E0B), size: 22),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Admin & Developer Login',
              style: TextStyle(
                fontFamily: 'cairo',
                fontSize: 15.5,
                fontWeight: FontWeight.w800,
                color: c.text,
              ),
            ),
          ),
        ],
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!configured)
            const Text(
              'DEV_PASS_HASH belum dikonfigurasi saat kompilasi (--dart-define=DEV_PASS_HASH=<sha256>).',
              style: TextStyle(
                fontFamily: 'cairo',
                fontSize: 12,
                color: Color(0xFFEF4444),
                fontWeight: FontWeight.w700,
              ),
            )
          else ...[
            Text(
              'Masukkan Master Password untuk membuka kontrol admin developer:',
              style: TextStyle(
                fontFamily: 'cairo',
                fontSize: 12,
                color: c.textSecondary,
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _passCtrl,
              obscureText: _obscure,
              autofocus: true,
              decoration: InputDecoration(
                labelText: 'Master Password',
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                errorText: _errorMsg,
                suffixIcon: IconButton(
                  onPressed: () => setState(() => _obscure = !_obscure),
                  icon: Icon(
                    _obscure
                        ? Icons.visibility_rounded
                        : Icons.visibility_off_rounded,
                  ),
                ),
              ),
              onSubmitted: _submit,
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () {
            if (Navigator.of(context).canPop()) {
              Navigator.of(context).pop(false);
            }
          },
          child: const Text('Tutup'),
        ),
        if (configured)
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFF59E0B),
              foregroundColor: Colors.white,
            ),
            onPressed: () => _submit(_passCtrl.text),
            child: const Text(
              'Masuk',
              style: TextStyle(
                fontFamily: 'cairo',
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
      ],
    );
  }
}

class _DevAdminSheetState extends State<DevAdminSheet> {
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    if (!kEnableDevAdmin) return const SizedBox.shrink();
    final app = AppState.instance;
    final c = app.colors;
    final isDark = app.isDarkMode;
    final sub = SubscriptionService.instance;
    final analyzer = PitchMaqamAnalyzer.instance;

    return Material(
      color: Colors.transparent,
      child: Container(
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 22),
        decoration: BoxDecoration(
          color: c.surface,
          borderRadius: DialogTokens.modalBorderRadius(context, 24),
          border: Border.all(color: c.border.withValues(alpha: 0.5)),
        ),
        child: SafeArea(
          top: false,
          child: ListenableBuilder(
            listenable: Listenable.merge([
              sub.isPremiumNotifier,
              analyzer.historyNotifier,
              app.lastPositionNotifier,
            ]),
            builder: (context, _) {
              final bool isPro = sub.isPremium;
              final String planSource = sub.activePlanId ??
                  (SubscriptionService.kTempUnlockProForQa
                      ? 'QA Unlock'
                      : 'admin');
              return SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: Container(
                        width: 38,
                        height: 4,
                        decoration: BoxDecoration(
                          color: c.textSecondary.withValues(alpha: 0.3),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF59E0B)
                                .withValues(alpha: isDark ? 0.25 : 0.14),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Icon(
                            Icons.admin_panel_settings_rounded,
                            color: Color(0xFFF59E0B),
                            size: 22,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Developer & Admin Console',
                                style: TextStyle(
                                  fontFamily: 'cairo',
                                  fontSize: 15.5,
                                  fontWeight: FontWeight.w800,
                                  color: c.text,
                                ),
                              ),
                              Text(
                                'Internal Build Only • ${kReleaseMode ? "Release" : "Debug/Profile"} • Store: ${sub.storeAvailable ? "Ready" : "Unavailable"}',
                                style: TextStyle(
                                  fontFamily: 'cairo',
                                  fontSize: 10.5,
                                  color: c.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: 'Tutup',
                          onPressed: () {
                            if (Navigator.of(context).canPop()) {
                              Navigator.of(context).pop();
                            }
                          },
                          icon: Icon(
                            Icons.close_rounded,
                            color: c.textSecondary,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),

                    // 1. Pro Feature Unlock / Revoke Card
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: c.bg,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: isPro
                              ? const Color(0xFF10B981)
                              : c.border.withValues(alpha: 0.5),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Icon(
                                isPro
                                    ? Icons.workspace_premium_rounded
                                    : Icons.lock_outline_rounded,
                                color: isPro
                                    ? const Color(0xFF10B981)
                                    : const Color(0xFFF59E0B),
                                size: 18,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  isPro
                                      ? 'Status Entitlement: UNLOCKED PRO ($planSource)'
                                      : 'Status Entitlement: FREE TIER',
                                  style: TextStyle(
                                    fontFamily: 'cairo',
                                    fontSize: 12,
                                    fontWeight: FontWeight.w800,
                                    color: c.text,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Expanded(
                                child: ElevatedButton.icon(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: const Color(0xFF10B981),
                                    foregroundColor: Colors.white,
                                  ),
                                  onPressed: _busy || isPro
                                      ? null
                                      : () async {
                                          setState(() => _busy = true);
                                          await DevAdminService
                                              .unlockAllProFeatures();
                                          if (mounted) {
                                            setState(() => _busy = false);
                                          }
                                        },
                                  icon: const Icon(Icons.lock_open_rounded,
                                      size: 16),
                                  label: const Text(
                                    'Unlock Semua Pro',
                                    style: TextStyle(
                                      fontFamily: 'cairo',
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: OutlinedButton.icon(
                                  onPressed: _busy || !isPro
                                      ? null
                                      : () async {
                                          setState(() => _busy = true);
                                          await DevAdminService
                                              .revokeProToFreeTier();
                                          if (mounted) {
                                            setState(() => _busy = false);
                                          }
                                        },
                                  icon:
                                      const Icon(Icons.lock_rounded, size: 16),
                                  label: const Text(
                                    'Kembali Free',
                                    style: TextStyle(
                                      fontFamily: 'cairo',
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),

                    // 2. Runtime Diagnostics
                    Container(
                      padding: const EdgeInsets.all(11),
                      decoration: BoxDecoration(
                        color: c.bg,
                        borderRadius: BorderRadius.circular(14),
                        border:
                            Border.all(color: c.border.withValues(alpha: 0.45)),
                      ),
                      child: Text(
                        'Posisi: QS ${app.lastSurah}:${app.lastAyah} (Hal ${app.currentMushafPage.value}) • '
                        'Nagham Takes: ${analyzer.practiceHistory.length} • '
                        'Qarar: ${analyzer.userTonicHz.round()} Hz',
                        style: TextStyle(
                          fontFamily: 'cairo',
                          fontSize: 11,
                          color: c.textSecondary,
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),

                    // 3. Hard Reset Data Aplikasi
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFFEF4444),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 11),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(13),
                        ),
                      ),
                      onPressed: _busy
                          ? null
                          : () async {
                              final resetOk =
                                  await HardResetConfirmDialog.show(context);
                              if (resetOk && context.mounted) {
                                if (Navigator.of(context).canPop()) {
                                  Navigator.of(context).pop();
                                }
                                app.showSettingsResetBanner();
                              }
                            },
                      icon: const Icon(Icons.delete_forever_rounded, size: 18),
                      label: const Text(
                        'Hard Reset Total Data Aplikasi',
                        style: TextStyle(
                          fontFamily: 'cairo',
                          fontSize: 12.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
