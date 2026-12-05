import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import '../../core/app_state.dart';
import '../../core/maglis_link_service.dart';
import '../../maglis/maglis_controller.dart';

/// Floating Picture-in-Picture (PiP) Video overlay + 1-Tap WhatsApp invite pill
/// displayed during an active Majlis session without cluttering the Mushaf view.
///
/// Automatically spotlights the active reciter (or room host / streaming peer),
/// renders optional self-preview thumbnail in the corner, and supports drag
/// repositioning plus minimize-to-pill collapse.
class MaglisVideoPipOverlay extends StatefulWidget {
  final double bottomSafeMargin;
  final double topSafeMargin;

  const MaglisVideoPipOverlay({
    super.key,
    this.bottomSafeMargin = 88,
    this.topSafeMargin = 58,
  });

  @override
  State<MaglisVideoPipOverlay> createState() => _MaglisVideoPipOverlayState();
}

class _MaglisVideoPipOverlayState extends State<MaglisVideoPipOverlay> {
  bool _minimized = false;
  bool _togglingCamera = false;
  Offset? _customOffset;

  Future<void> _handleToggleCamera(MaglisController maglis) async {
    if (_togglingCamera) return;
    setState(() => _togglingCamera = true);
    try {
      final wasEnabled = maglis.isVideoEnabled;
      final nowEnabled = await maglis.toggleVideo();
      if (!mounted) return;
      if (!wasEnabled && !nowEnabled) {
        AppState.instance.showBanner(AppBannerInfo(
          id: 'maglis_camera_unavailable',
          messageAr: 'تعذر تشغيل الكاميرا، يرجى التحقق من الأذونات',
          messageEn: 'Could not start camera. Check camera permission.',
          messageId: 'Kamera gagal aktif. Pastikan izin kamera diizinkan.',
          icon: Icons.videocam_off_rounded,
          isWarning: true,
          customDuration: const Duration(seconds: 3),
        ));
      } else if (nowEnabled) {
        setState(() => _minimized = false);
      }
    } finally {
      if (mounted) {
        setState(() => _togglingCamera = false);
      }
    }
  }

  Future<void> _handleWhatsAppInvite(MaglisController maglis) async {
    final code = maglis.roomCode;
    if (code.isEmpty) return;
    final app = AppState.instance;
    await MaglisLinkService.launchWhatsAppInvite(
      code,
      isArabic: app.isArabic,
      isIndonesian: app.isIndonesian,
    );
  }

  @override
  Widget build(BuildContext context) {
    final maglis = MaglisController.instance;
    return ListenableBuilder(
      listenable: Listenable.merge([
        maglis.sessionListenable,
        maglis.localVideoEnabledNotifier,
        maglis.frontCameraNotifier,
        maglis.remoteVideoRenderersNotifier,
        maglis.spotlightPeerIdNotifier,
        AppState.instance,
      ]),
      builder: (context, _) {
        if (!maglis.inSession) {
          _customOffset = null;
          return const SizedBox.shrink();
        }

        final localEnabled = maglis.localVideoEnabledNotifier.value;
        final frontCamera = maglis.frontCameraNotifier.value;
        final remoteMap = maglis.remoteVideoRenderersNotifier.value;
        final spotlightId = maglis.spotlightPeerIdNotifier.value;
        final hasVideoActive = localEnabled || remoteMap.isNotEmpty;

        return LayoutBuilder(
          builder: (context, constraints) {
            final mediaPad = MediaQuery.paddingOf(context);
            final maxWidth = constraints.maxWidth;
            final maxHeight = constraints.maxHeight;

            if (!hasVideoActive || _minimized) {
              return Positioned(
                right: 12 + mediaPad.right,
                bottom: widget.bottomSafeMargin,
                child: _buildCompactCapsule(
                  context: context,
                  maglis: maglis,
                  localEnabled: localEnabled,
                  remoteCount: remoteMap.length,
                  spotlightId: spotlightId,
                  hasVideoActive: hasVideoActive,
                ),
              );
            }

            const double cardW = 142;
            const double cardH = 198;
            final double minX = 8 + mediaPad.left;
            final double maxX = (maxWidth - cardW - 8 - mediaPad.right)
                .clamp(minX, double.infinity);
            final double minY = widget.topSafeMargin + mediaPad.top;
            final double maxY = (maxHeight - cardH - widget.bottomSafeMargin)
                .clamp(minY, double.infinity);

            final Offset currentOffset = _customOffset ?? Offset(maxX, minY);
            final double left = currentOffset.dx.clamp(minX, maxX);
            final double top = currentOffset.dy.clamp(minY, maxY);

            final RTCVideoRenderer? mainRenderer = spotlightId != null
                ? remoteMap[spotlightId]
                : maglis.localVideoRenderer;
            final bool isShowingLocalAsMain =
                spotlightId == null && localEnabled;
            final bool showCornerSelfPreview =
                spotlightId != null &&
                localEnabled &&
                maglis.localVideoRenderer != null;

            final String badgeName = spotlightId != null
                ? maglis.peerDisplayName(spotlightId)
                : maglis.peerDisplayName(maglis.localPeerId);
            final bool spotlightIsReciting = spotlightId != null
                ? maglis.activeReciterId == spotlightId
                : maglis.isLocalReciting;

            return Positioned(
              left: left,
              top: top,
              child: GestureDetector(
                onPanUpdate: (details) {
                  setState(() {
                    final base = _customOffset ?? Offset(left, top);
                    _customOffset = Offset(
                      (base.dx + details.delta.dx).clamp(minX, maxX),
                      (base.dy + details.delta.dy).clamp(minY, maxY),
                    );
                  });
                },
                child: _buildVideoPipCard(
                  context: context,
                  maglis: maglis,
                  cardW: cardW,
                  cardH: cardH,
                  mainRenderer: mainRenderer,
                  isShowingLocalAsMain: isShowingLocalAsMain,
                  showCornerSelfPreview: showCornerSelfPreview,
                  frontCamera: frontCamera,
                  localEnabled: localEnabled,
                  badgeName: badgeName,
                  spotlightIsReciting: spotlightIsReciting,
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildCompactCapsule({
    required BuildContext context,
    required MaglisController maglis,
    required bool localEnabled,
    required int remoteCount,
    required String? spotlightId,
    required bool hasVideoActive,
  }) {
    final isDark = AppState.instance.isDarkMode;
    final isId = AppState.instance.isIndonesian;
    final bg = isDark ? const Color(0xE60B1D17) : const Color(0xF5FFFFFF);
    final borderColor = hasVideoActive
        ? const Color(0xFF10B981).withValues(alpha: 0.7)
        : (isDark
            ? Colors.white.withValues(alpha: 0.14)
            : const Color(0xFFCBD5E1));

    return Material(
      color: Colors.transparent,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: borderColor, width: 1.0),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.45 : 0.12),
              blurRadius: 10,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Expand PiP or Toggle Camera
              InkWell(
                borderRadius: BorderRadius.circular(16),
                onTap: () {
                  if (hasVideoActive) {
                    setState(() => _minimized = false);
                  } else {
                    unawaited(_handleToggleCamera(maglis));
                  }
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _togglingCamera
                          ? const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Color(0xFF10B981),
                              ),
                            )
                          : Icon(
                              localEnabled || remoteCount > 0
                                  ? Icons.videocam_rounded
                                  : Icons.videocam_outlined,
                              size: 16,
                              color: hasVideoActive
                                  ? const Color(0xFF10B981)
                                  : (isDark
                                      ? const Color(0xFFCBD5E1)
                                      : const Color(0xFF334155)),
                            ),
                      const SizedBox(width: 5),
                      Text(
                        hasVideoActive
                            ? (spotlightId != null
                                ? maglis.peerDisplayName(spotlightId)
                                : (isId ? 'Video Live' : 'Live Cam'))
                            : (isId ? 'Kamera' : 'Video'),
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: isDark
                              ? const Color(0xFFE2E8F0)
                              : const Color(0xFF0F172A),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Container(
                width: 1,
                height: 14,
                margin: const EdgeInsets.symmetric(horizontal: 2),
                color: isDark
                    ? Colors.white.withValues(alpha: 0.14)
                    : const Color(0xFFCBD5E1),
              ),
              // 1-Tap WhatsApp Video Invite shortcut
              Tooltip(
                message: isId
                    ? 'Undang Video Call via WhatsApp'
                    : 'Invite via WhatsApp',
                child: InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: () => unawaited(_handleWhatsAppInvite(maglis)),
                  child: Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.chat_rounded,
                          size: 14.5,
                          color: Color(0xFF25D366),
                        ),
                        const SizedBox(width: 4),
                        Text(
                          'WA',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                            color: isDark
                                ? const Color(0xFF4ADE80)
                                : const Color(0xFF15803D),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildVideoPipCard({
    required BuildContext context,
    required MaglisController maglis,
    required double cardW,
    required double cardH,
    required RTCVideoRenderer? mainRenderer,
    required bool isShowingLocalAsMain,
    required bool showCornerSelfPreview,
    required bool frontCamera,
    required bool localEnabled,
    required String badgeName,
    required bool spotlightIsReciting,
  }) {
    final isId = AppState.instance.isIndonesian;
    final bool hasInitializedRenderer =
        mainRenderer != null && mainRenderer.textureId != null;

    return Container(
      width: cardW,
      height: cardH,
      decoration: BoxDecoration(
        color: const Color(0xFF091512),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: spotlightIsReciting
              ? const Color(0xFF10B981)
              : Colors.white.withValues(alpha: 0.22),
          width: spotlightIsReciting ? 2.0 : 1.2,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.45),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16.5),
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (hasInitializedRenderer)
              RTCVideoView(
                mainRenderer,
                mirror: isShowingLocalAsMain && frontCamera,
                objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
              )
            else
              Container(
                color: const Color(0xFF0D231C),
                alignment: Alignment.center,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CircleAvatar(
                      radius: 22,
                      backgroundColor:
                          const Color(0xFF10B981).withValues(alpha: 0.22),
                      child: const Icon(
                        Icons.person_rounded,
                        color: Color(0xFF34D399),
                        size: 26,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      isId ? 'Menghubungkan...' : 'Connecting...',
                      style: const TextStyle(
                        fontSize: 10.5,
                        color: Color(0xFFCBD5E1),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),

            // Top gradient header with peer spotlight badge & minimize button
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: Container(
                padding: const EdgeInsets.fromLTRB(7, 6, 4, 12),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.black.withValues(alpha: 0.72),
                      Colors.transparent,
                    ],
                  ),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: spotlightIsReciting
                            ? const Color(0xFF10B981)
                            : const Color(0xFF38BDF8),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        badgeName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                          shadows: [
                            Shadow(color: Colors.black87, blurRadius: 4),
                          ],
                        ),
                      ),
                    ),
                    InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () => setState(() => _minimized = true),
                      child: const Padding(
                        padding: EdgeInsets.all(2),
                        child: Icon(
                          Icons.keyboard_arrow_down_rounded,
                          size: 16,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),

            // Optional mini local self-preview when remote spotlight is main
            if (showCornerSelfPreview &&
                maglis.localVideoRenderer!.textureId != null)
              Positioned(
                right: 6,
                bottom: 42,
                child: Container(
                  width: 42,
                  height: 56,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.65),
                      width: 1.0,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.4),
                        blurRadius: 6,
                      ),
                    ],
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(7),
                    child: RTCVideoView(
                      maglis.localVideoRenderer!,
                      mirror: frontCamera,
                      objectFit:
                          RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
                    ),
                  ),
                ),
              ),

            // Bottom quick action strip: Cam toggle, Flip Cam, WA Invite
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: Container(
                padding: const EdgeInsets.fromLTRB(6, 12, 6, 6),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.bottomCenter,
                    end: Alignment.topCenter,
                    colors: [
                      Colors.black.withValues(alpha: 0.78),
                      Colors.transparent,
                    ],
                  ),
                ),
                child: Directionality(
                  textDirection: TextDirection.ltr,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      _pipIconButton(
                        icon: localEnabled
                            ? Icons.videocam_rounded
                            : Icons.videocam_off_rounded,
                        color: localEnabled
                            ? Colors.white
                            : const Color(0xFFFCA5A5),
                        bgColor: localEnabled
                            ? Colors.white.withValues(alpha: 0.18)
                            : const Color(0xCCEF4444),
                        tooltip: localEnabled
                            ? (isId ? 'Matikan Kamera' : 'Turn Camera Off')
                            : (isId ? 'Nyalakan Kamera' : 'Turn Camera On'),
                        onTap: () => unawaited(_handleToggleCamera(maglis)),
                      ),
                      if (localEnabled)
                        _pipIconButton(
                          icon: Icons.cameraswitch_rounded,
                          color: Colors.white,
                          bgColor: Colors.white.withValues(alpha: 0.18),
                          tooltip: isId ? 'Ganti Kamera' : 'Flip Camera',
                          onTap: () => unawaited(maglis.switchCamera()),
                        ),
                      _pipIconButton(
                        icon: Icons.chat_rounded,
                        color: const Color(0xFF25D366),
                        bgColor: const Color(0x2825D366),
                        tooltip: isId
                            ? 'Undang ke WhatsApp'
                            : 'Invite on WhatsApp',
                        onTap: () => unawaited(_handleWhatsAppInvite(maglis)),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _pipIconButton({
    required IconData icon,
    required Color color,
    required Color bgColor,
    required String tooltip,
    required VoidCallback onTap,
  }) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: bgColor,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(6),
            child: Icon(icon, size: 15, color: color),
          ),
        ),
      ),
    );
  }
}
