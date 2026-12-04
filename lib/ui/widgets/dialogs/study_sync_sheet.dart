import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';
import '../../../core/app_state.dart';
import '../../../core/platform_utils.dart';
import '../../../core/quran_study_service.dart';
import 'dialog_base.dart';

/// Cross-device study sync modal (HP <-> Tablet <-> Smart TV <-> Web)
/// using compressed QR Code / copyable NGABAR1 sync tokens.
class StudySyncSheet extends StatefulWidget {
  const StudySyncSheet({super.key});

  static Future<void> show(BuildContext context) {
    return showAdaptiveModalSheet<void>(
      context: context,
      barrierColor: Colors.black54,
      builder: (_) => const StudySyncSheet(),
    );
  }

  @override
  State<StudySyncSheet> createState() => _StudySyncSheetState();
}

class _StudySyncSheetState extends State<StudySyncSheet> {
  String _exportCode = '';
  bool _loadingExport = true;
  bool _mergeImport = true;
  final TextEditingController _importCtrl = TextEditingController();
  String? _statusMessage;
  bool _statusIsError = false;

  @override
  void initState() {
    super.initState();
    unawaited(_generateExport());
  }

  @override
  void dispose() {
    _importCtrl.dispose();
    super.dispose();
  }

  Future<void> _generateExport() async {
    final app = AppState.instance;
    final code = await QuranStudyService.instance.exportSyncCode(
      currentLastSurah: app.lastSurah,
      currentLastAyah: app.lastAyah,
      currentLastPage: app.currentMushafPage.value,
    );
    if (mounted) {
      setState(() {
        _exportCode = code;
        _loadingExport = false;
      });
    }
  }

  Future<void> _runImport(String raw) async {
    final isId = AppState.instance.isIndonesian;
    try {
      final res = await QuranStudyService.instance.importSyncCode(
        raw,
        merge: _mergeImport,
      );
      if (res.lastSurah != null && res.lastAyah != null) {
        await AppState.instance.saveLastPosition(res.lastSurah!, res.lastAyah!);
      }
      if (res.lastPage != null) {
        await AppState.instance.saveMushafPage(res.lastPage!);
      }
      await _generateExport();
      if (mounted) {
        setState(() {
          _statusIsError = false;
          _statusMessage = isId
              ? 'Berhasil sinkronisasi: ${res.bookmarksImported} penanda, ${res.pagesImported} hal. khatam, ${res.mistakesImported} catatan evaluasi.'
              : 'Synced: ${res.bookmarksImported} bookmarks, ${res.pagesImported} pages, ${res.mistakesImported} history items.';
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _statusIsError = true;
          _statusMessage = isId
              ? 'Kode sinkronisasi tidak valid. Pastikan kode dimulai dengan NGABAR1:.'
              : 'Invalid sync token. Make sure it starts with NGABAR1:.';
        });
      }
    }
  }

  Future<void> _scanQrCode() async {
    final scanned = await showDialog<String>(
      context: context,
      builder: (ctx) => Dialog(
        insetPadding: const EdgeInsets.all(20),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: SizedBox(
          width: 340,
          height: 380,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    const Icon(Icons.qr_code_scanner_rounded),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        AppState.instance.isIndonesian
                            ? 'Scan QR Sinkronisasi'
                            : 'Scan Sync QR',
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close_rounded),
                      onPressed: () => Navigator.of(ctx).pop(),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: ClipRRect(
                  borderRadius: const BorderRadius.vertical(
                    bottom: Radius.circular(20),
                  ),
                  child: MobileScanner(
                    onDetect: (capture) {
                      for (final b in capture.barcodes) {
                        final v = b.rawValue;
                        if (v != null && v.isNotEmpty) {
                          Navigator.of(ctx).pop(v);
                          break;
                        }
                      }
                    },
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (scanned != null && scanned.isNotEmpty && mounted) {
      _importCtrl.text = scanned;
      await _runImport(scanned);
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = AppState.instance;
    final study = QuranStudyService.instance;
    final isId = app.isIndonesian;
    final canCameraScan = !kIsWeb && !PlatformCapabilities.isDesktop && !app.isTvLayoutActive;

    return AppBottomSheet(
      maxHeightFactor: 0.88,
      headerBuilder: (context, c, isAr, isDark) => AppModalHeader(
        title: isId
            ? 'Sinkronisasi Penanda Lintas Perangkat'
            : 'Cross-Device Study Sync',
        subtitle: isId
            ? 'Pindahkan batas baca, bookmark & progress khatam antara HP, Smart TV & Web'
            : 'Transfer pins, bookmarks & Khatam progress across Phone, TV & Web',
        leading: Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: c.primary.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(11),
          ),
          child: Icon(Icons.sync_rounded, color: c.primary, size: 20),
        ),
        onClose: () => Navigator.of(context).pop(),
      ),
      builder: (context, c, isAr, isDark) => ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: isDark
                  ? Colors.white.withValues(alpha: 0.04)
                  : Colors.black.withValues(alpha: 0.03),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: c.border),
            ),
            child: Column(
              children: [
                Text(
                  isId
                      ? 'Ekspor Data (${study.bookmarks.length} Penanda • ${study.readPagesCount}/604 Hal.)'
                      : 'Export Data (${study.bookmarks.length} Bookmarks • ${study.readPagesCount}/604 Pages)',
                  style: TextStyle(
                    color: c.text,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 12),
                if (_loadingExport)
                  const CircularProgressIndicator()
                else ...[
                  if (_exportCode.length <= 2200)
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: QrImageView(
                        data: _exportCode,
                        size: 168,
                        backgroundColor: Colors.white,
                      ),
                    ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () {
                            Clipboard.setData(ClipboardData(text: _exportCode));
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  isId
                                      ? 'Kode sinkronisasi disalin'
                                      : 'Sync token copied',
                                ),
                              ),
                            );
                          },
                          icon: const Icon(Icons.copy_rounded, size: 18),
                          label: Text(isId ? 'Salin Kode' : 'Copy Code'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: () {
                            unawaited(
                              SharePlus.instance.share(
                                ShareParams(
                                  text: _exportCode,
                                  subject: 'Backup Penanda ngabar',
                                ),
                              ),
                            );
                          },
                          icon: const Icon(Icons.share_rounded, size: 18),
                          label: Text(isId ? 'Kirim / Share' : 'Share Token'),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),

          const SizedBox(height: 16),

          Text(
            isId
                ? 'Impor dari Perangkat Lain'
                : 'Import from Another Device',
            style: TextStyle(
              color: c.text,
              fontSize: 14,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 6),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: Text(
              isId
                  ? 'Gabungkan dengan data saat ini (Merge)'
                  : 'Merge with current data',
              style: TextStyle(color: c.text, fontSize: 13),
            ),
            subtitle: Text(
              isId
                  ? 'Nonaktif = timpa seluruh penanda lokal dengan data impor'
                  : 'Off = replace local bookmarks & khatam progress',
              style: TextStyle(color: c.textSecondary, fontSize: 11.5),
            ),
            value: _mergeImport,
            onChanged: (v) => setState(() => _mergeImport = v),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _importCtrl,
            maxLines: 2,
            style: TextStyle(color: c.text, fontSize: 12),
            decoration: InputDecoration(
              hintText: isId
                  ? 'Tempel kode NGABAR1:... dari perangkat lain'
                  : 'Paste NGABAR1:... token here',
              hintStyle: TextStyle(color: c.textSecondary),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              if (canCameraScan) ...[
                OutlinedButton.icon(
                  onPressed: () => unawaited(_scanQrCode()),
                  icon: const Icon(Icons.qr_code_scanner_rounded, size: 18),
                  label: Text(isId ? 'Scan QR' : 'Scan QR'),
                ),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: FilledButton.icon(
                  onPressed: () => unawaited(_runImport(_importCtrl.text)),
                  icon: const Icon(Icons.download_done_rounded, size: 18),
                  label: Text(isId ? 'Terapkan Sinkronisasi' : 'Import Now'),
                ),
              ),
            ],
          ),
          if (_statusMessage != null) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: (_statusIsError ? c.error : c.primary)
                    .withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                _statusMessage!,
                style: TextStyle(
                  color: _statusIsError ? c.error : c.primary,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
