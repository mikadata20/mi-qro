import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../core/app_state.dart';
import '../../../core/subscription_service.dart';
import '../../../iqro/iqro_picker_sheet.dart';
import 'dialog_base.dart';
import 'maglis_entry_dialog.dart';
import 'screen_recordings_sheet.dart';

/// Tarteel-inspired Premium Paywall compliant with Google Play Billing
/// and Apple App Store (StoreKit) guidelines on mobile, plus verified
/// Xendit checkout (QRIS, Virtual Account, E-Wallet, Card) on Web.
class SubscriptionPaywallSheet extends StatefulWidget {
  const SubscriptionPaywallSheet({super.key});

  static Future<void> show(BuildContext context) {
    return showAdaptiveModalSheet<void>(
      context: context,
      clipRadius: 26,
      builder: (_) => const SubscriptionPaywallSheet(),
    );
  }

  @override
  State<SubscriptionPaywallSheet> createState() =>
      _SubscriptionPaywallSheetState();
}

class _SubscriptionPaywallSheetState extends State<SubscriptionPaywallSheet> {
  bool _isYearly = true;
  XenditCheckoutSession? _activeSession;
  Timer? _pollTimer;
  bool _isCheckingStatus = false;
  late final TextEditingController _emailCtrl;

  @override
  void initState() {
    super.initState();
    final sub = SubscriptionService.instance;
    sub.clearError(notify: false);
    _emailCtrl = TextEditingController(text: sub.webEmail);
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _emailCtrl.dispose();
    super.dispose();
  }

  void _startPollingXendit() {
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(const Duration(seconds: 3), (_) {
      if (!mounted || _activeSession == null || _isCheckingStatus) return;
      unawaited(_checkXenditStatus(manual: false));
    });
  }

  Future<void> _launchCheckoutUrl(String url) async {
    final uri = Uri.parse(url);
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  Future<void> _checkXenditStatus({required bool manual}) async {
    final session = _activeSession;
    final sub = SubscriptionService.instance;
    final extId = session?.externalId ?? sub.pendingExternalId;
    final invId = session?.invoiceId ?? sub.pendingInvoiceId;
    if (extId.isEmpty && invId.isEmpty) return;

    if (manual && mounted) {
      setState(() => _isCheckingStatus = true);
    } else {
      _isCheckingStatus = true;
    }

    final result = await sub.verifyWebXenditStatus(
      externalId: extId,
      invoiceId: invId,
      silent: !manual,
    );

    if (!mounted) return;
    setState(() => _isCheckingStatus = false);

    if (result.active) {
      _pollTimer?.cancel();
      final isId = AppState.instance.isIndonesian;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: const Color(0xFF059669),
          content: Text(
            isId
                ? 'Alhamdulillah! Pembayaran Xendit berhasil & Ngabar Premium aktif.'
                : 'Payment verified via Xendit! Ngabar Premium is now active.',
          ),
        ),
      );
      if (Navigator.of(context).canPop()) {
        Navigator.of(context).pop();
      }
    } else if (manual && !result.paid) {
      final isId = AppState.instance.isIndonesian;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            result.expired
                ? (isId
                    ? 'Invoice sudah kedaluwarsa. Silakan buat tagihan baru.'
                    : 'Invoice expired. Please create a new payment.')
                : (isId
                    ? 'Status Xendit: ${result.status}. Selesaikan pembayaran lalu cek lagi.'
                    : 'Xendit status: ${result.status}. Complete payment and check again.'),
          ),
        ),
      );
    }
  }

  Future<void> _showWebRestoreDialog() async {
    final isId = AppState.instance.isIndonesian;
    final sub = SubscriptionService.instance;
    final initialText = sub.webEmail.isNotEmpty
        ? sub.webEmail
        : sub.pendingExternalId;

    final String? query = await showDialog<String>(
      context: context,
      builder: (_) => _WebRestoreDialog(initialText: initialText),
    );

    if (query == null || query.isEmpty || !mounted) return;
    final XenditVerifyResult result;
    if (query.contains('@')) {
      result = await sub.verifyWebXenditStatus(email: query);
    } else if (query.startsWith('ngabar_')) {
      result = await sub.verifyWebXenditStatus(externalId: query);
    } else {
      result = await sub.verifyWebXenditStatus(invoiceId: query);
    }

    if (!mounted) return;
    if (result.active) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: const Color(0xFF059669),
          content: Text(
            isId
                ? 'Langganan Premium Web berhasil dipulihkan!'
                : 'Web Premium subscription restored!',
          ),
        ),
      );
      if (Navigator.of(context).canPop()) {
        Navigator.of(context).pop();
      }
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            sub.lastError ??
                (isId
                    ? 'Pembayaran aktif tidak ditemukan (${result.status}).'
                    : 'No active paid invoice found (${result.status}).'),
          ),
        ),
      );
    }
  }

  Future<void> _onSubscribeTap() async {
    HapticFeedback.mediumImpact();
    final sub = SubscriptionService.instance;
    final productId = _isYearly
        ? SubscriptionService.yearlyProductId
        : SubscriptionService.monthlyProductId;

    if (kIsWeb) {
      final session = await sub.createWebXenditInvoice(
        planId: productId,
        email: _emailCtrl.text.trim(),
      );
      if (!mounted) return;
      if (session != null) {
        setState(() => _activeSession = session);
        _startPollingXendit();
        unawaited(_launchCheckoutUrl(session.invoiceUrl));
      }
      return;
    }

    final launchedStore = await sub.purchaseStorePlan(productId);
    if (!launchedStore && mounted) {
      // On Android / iOS, never bypass IAP with external payment links.
      final app = AppState.instance;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            !sub.storeAvailable
                ? (app.isIndonesian
                    ? 'Google Play Billing belum tersedia. Pastikan aplikasi diinstal dari Play Store & akun Google aktif.'
                    : (app.isArabic
                        ? 'خدمة الفوترة غير متوفرة حالياً.'
                        : 'Store billing is unavailable. Please install from Google Play with an active account.'))
                : (app.isIndonesian
                    ? 'Produk langganan ($productId) belum aktif di Play Console.'
                    : (app.isArabic
                        ? 'منتج الاشتراك غير متاح حالياً في المتجر.'
                        : 'Subscription product ($productId) is not yet available in Store.')),
          ),
        ),
      );
    }
  }

  Future<void> _onRestoreTap() async {
    HapticFeedback.selectionClick();
    final sub = SubscriptionService.instance;
    final app = AppState.instance;
    final restored = await sub.restorePurchases();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          restored
              ? (app.isIndonesian
                  ? 'Langganan Premium berhasil dipulihkan!'
                  : (app.isArabic
                      ? 'تمت استعادة الاشتراك بنجاح!'
                      : 'Premium subscription restored!'))
              : (app.isIndonesian
                  ? 'Tidak ditemukan langganan aktif pada akun ini.'
                  : (app.isArabic
                      ? 'لا يوجد اشتراك نشط في هذا الحساب.'
                      : 'No active subscription found for this account.')),
        ),
      ),
    );
    if (restored && Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    }
  }

  Future<void> _openPolicyUrl(String url) async {
    final uri = Uri.parse(url);
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  @override
  Widget build(BuildContext context) {
    final sub = SubscriptionService.instance;
    final app = AppState.instance;
    final isDark = app.isDarkMode;
    final isId = app.isIndonesian;
    final isAr = app.isArabic;
    final isIos = !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

    return ListenableBuilder(
      listenable: Listenable.merge([
        sub,
        sub.isPremiumNotifier,
        sub.isBusyNotifier,
      ]),
      builder: (context, _) {
        if (sub.isPremium) {
          return _buildActivePremiumHub(
            context: context,
            sub: sub,
            app: app,
            isDark: isDark,
            isId: isId,
            isAr: isAr,
          );
        }
        final yearlyProd = sub.productFor(SubscriptionService.yearlyProductId);
        final monthlyProd =
            sub.productFor(SubscriptionService.monthlyProductId);

        final defaultYearly = isId ? 'Rp 199.000' : r'$19.99';
        final defaultMonthly = isId ? 'Rp 29.000' : r'$2.99';
        final defaultStrike = isId ? 'Rp 348.000' : r'$35.88';
        final defaultMonthlyEq = isId ? 'Rp 16.583' : r'$1.67';

        final yearlyPrice = yearlyProd?.price ?? defaultYearly;
        final monthlyPrice = monthlyProd?.price ?? defaultMonthly;
        final isBusy = sub.isBusyNotifier.value;

        final storeName = isIos ? 'App Store' : 'Google Play';

        final titleText = isAr
            ? 'الترقية إلى\nبريميوم'
            : (isId ? 'UPGRADE KE\nPREMIUM' : 'UPGRADE TO\nPREMIUM');
        final subtitleText = isAr
            ? 'احفظ واتلُ\nبشكل أسرع'
            : (isId
                ? 'HAFALKAN & NGAJI\nLEBIH BANYAK'
                : 'MEMORIZE & RECITE\nMORE QURAN');
        final descText = isAr
            ? 'يساعدك اشتراك نجابار بريميوم على حفظ القرآن ومراجعته وتعلم اقرأ بدقة وسرعة أكبر!'
            : (isId
                ? "Ngabar Premium membantu Anda menghafal, murojaah Al-Qur'an, dan belajar Iqro' lebih cepat dan akurat!"
                : 'Ngabar Premium helps you memorize, review the Quran, and master Iqro faster with real-time AI!');

        final modalRadius = DialogTokens.modalBorderRadius(context, 26);
        return Material(
          color: Colors.transparent,
          child: Container(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(context).size.height * 0.92,
            ),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF0B1118) : const Color(0xFFF8FAFC),
              borderRadius: modalRadius,
            ),
            child: ClipRRect(
              borderRadius: modalRadius,
              child: SingleChildScrollView(
                child: Directionality(
                  textDirection: isAr ? TextDirection.rtl : TextDirection.ltr,
                  child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Top Tarteel-style emerald/teal gradient hero banner
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.fromLTRB(22, 16, 22, 22),
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            Color(0xFF0E7490),
                            Color(0xFF10B981),
                          ],
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Center(
                            child: Container(
                              width: 40,
                              height: 4,
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.4),
                                borderRadius: BorderRadius.circular(2),
                              ),
                            ),
                          ),
                          const SizedBox(height: 14),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Text(
                                          titleText,
                                          style: const TextStyle(
                                            fontFamily: 'cairo',
                                            fontSize: 22,
                                            height: 1.15,
                                            fontWeight: FontWeight.w900,
                                            color: Colors.white,
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        const Icon(
                                          Icons.star_rounded,
                                          color: Color(0xFFFACC15),
                                          size: 28,
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      subtitleText,
                                      style: TextStyle(
                                        fontFamily: 'cairo',
                                        fontSize: 13.5,
                                        height: 1.2,
                                        fontWeight: FontWeight.w700,
                                        color: Colors.white
                                            .withValues(alpha: 0.92),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.all(14),
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: 0.16),
                                  shape: BoxShape.circle,
                                ),
                                child: const Icon(
                                  Icons.bolt_rounded,
                                  size: 44,
                                  color: Color(0xFFA7F3D0),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),

                    Padding(
                      padding: const EdgeInsets.fromLTRB(18, 16, 18, 20),
                      child: (kIsWeb && _activeSession != null)
                          ? _buildXenditAwaitingView(
                              isDark: isDark,
                              isId: isId,
                              price: _isYearly ? yearlyPrice : monthlyPrice,
                              planLabel: _isYearly
                                  ? (isId ? 'Tahunan (1 Tahun)' : 'Annual')
                                  : (isId ? 'Bulanan (30 Hari)' : 'Monthly'),
                              session: _activeSession!,
                            )
                          : Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Text(
                                  descText,
                                  style: TextStyle(
                                    fontFamily: 'cairo',
                                    fontSize: 13,
                                    height: 1.4,
                                    color: isDark
                                        ? const Color(0xFFCBD5E1)
                                        : const Color(0xFF475569),
                                  ),
                                ),
                                const SizedBox(height: 14),

                                // Annual Plan Card
                                _PlanCard(
                                  headerText: isAr
                                      ? 'وفر ٤٣٪ - يدفع سنوياً'
                                      : (isId
                                          ? 'Hemat 43% - Ditagih Tahunan'
                                          : 'Save 43% - Billed Annually'),
                                  headerActiveColor: const Color(0xFF34D399),
                                  isSelected: _isYearly,
                                  isDark: isDark,
                                  badgeText: isAr
                                      ? 'الأوفر'
                                      : (isId ? 'Paling Hemat' : 'Best Value'),
                                  strikePrice:
                                      yearlyProd == null ? defaultStrike : null,
                                  mainPrice: isAr
                                      ? '$yearlyPrice / سنة'
                                      : (isId
                                          ? '$yearlyPrice Per Tahun'
                                          : '$yearlyPrice / Year'),
                                  subPrice: yearlyProd == null
                                      ? (isId
                                          ? '$defaultMonthlyEq Per Bulan'
                                          : '$defaultMonthlyEq / Month')
                                      : null,
                                  onTap: () => setState(() => _isYearly = true),
                                ),
                                const SizedBox(height: 12),

                                // Monthly Plan Card
                                _PlanCard(
                                  headerText: isAr
                                      ? 'يدفع شهرياً'
                                      : (isId
                                          ? 'Ditagih Bulanan'
                                          : 'Billed Monthly'),
                                  headerActiveColor: const Color(0xFF34D399),
                                  isSelected: !_isYearly,
                                  isDark: isDark,
                                  mainPrice: isAr
                                      ? '$monthlyPrice / شهر'
                                      : (isId
                                          ? '$monthlyPrice Per Bulan'
                                          : '$monthlyPrice / Month'),
                                  onTap: () =>
                                      setState(() => _isYearly = false),
                                ),

                                const SizedBox(height: 14),

                                // Premium Benefits summary
                                Container(
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                    color: isDark
                                        ? const Color(0xFF131C26)
                                        : Colors.white,
                                    borderRadius: BorderRadius.circular(14),
                                    border: Border.all(
                                      color: isDark
                                          ? Colors.white.withValues(alpha: 0.08)
                                          : Colors.black
                                              .withValues(alpha: 0.06),
                                    ),
                                  ),
                                  child: Column(
                                    children: [
                                      _BenefitRow(
                                        text: isAr
                                            ? 'تتبع التجويد بالذكاء الاصطناعي وتقييم التلاوة'
                                            : (isId
                                                ? 'Deteksi Tajwid AI Real-Time & Evaluasi Suara'
                                                : 'Real-Time AI Tajweed Tracking & Audio Review'),
                                        isDark: isDark,
                                      ),
                                      const SizedBox(height: 6),
                                      _BenefitRow(
                                        text: isAr
                                            ? 'تسجيل الشاشة والبث المباشر عبر يوتيوب'
                                            : (isId
                                                ? 'Rekam Layar & YouTube Live Connect'
                                                : 'Screen Recording & YouTube Live Connect'),
                                        isDark: isDark,
                                      ),
                                      const SizedBox(height: 6),
                                      _BenefitRow(
                                        text: isAr
                                            ? 'اقرأ ٣-٦ بالذكاء الاصطناعي وإنشاء غرف المجلس'
                                            : (isId
                                                ? "Iqro' 3–6 AI, Mode Ujian & Buat Room Majlis"
                                                : "Iqro' 3–6 AI, Exam Mode & Host Majlis Circles"),
                                        isDark: isDark,
                                      ),
                                    ],
                                  ),
                                ),

                                if (sub.lastError != null) ...[
                                  const SizedBox(height: 10),
                                  Text(
                                    sub.lastError!,
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                      fontFamily: 'cairo',
                                      fontSize: 12,
                                      color: Color(0xFFEF4444),
                                    ),
                                  ),
                                ],

                                if (kIsWeb) ...[
                                  const SizedBox(height: 12),
                                  TextField(
                                    controller: _emailCtrl,
                                    keyboardType: TextInputType.emailAddress,
                                    style: TextStyle(
                                      fontFamily: 'cairo',
                                      fontSize: 13,
                                      color: isDark
                                          ? Colors.white
                                          : const Color(0xFF0F172A),
                                    ),
                                    decoration: InputDecoration(
                                      isDense: true,
                                      prefixIcon: Icon(
                                        Icons.email_outlined,
                                        size: 18,
                                        color: isDark
                                            ? const Color(0xFF94A3B8)
                                            : const Color(0xFF64748B),
                                      ),
                                      labelText: isId
                                          ? 'Email Bukti Bayar & Pulihkan (Opsional)'
                                          : 'Receipt & Restore Email (Optional)',
                                      hintText: 'nama@email.com',
                                      labelStyle: TextStyle(
                                        fontFamily: 'cairo',
                                        fontSize: 11.5,
                                        color: isDark
                                            ? const Color(0xFF94A3B8)
                                            : const Color(0xFF64748B),
                                      ),
                                      filled: true,
                                      fillColor: isDark
                                          ? const Color(0xFF131C26)
                                          : Colors.white,
                                      border: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(12),
                                        borderSide: BorderSide(
                                          color: isDark
                                              ? Colors.white12
                                              : Colors.black12,
                                        ),
                                      ),
                                      enabledBorder: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(12),
                                        borderSide: BorderSide(
                                          color: isDark
                                              ? Colors.white12
                                              : Colors.black12,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],

                                const SizedBox(height: 12),
                                Center(
                                  child: Text(
                                    kIsWeb
                                        ? (isId
                                            ? 'Checkout aman via Xendit (QRIS, VA Bank, OVO/DANA/ShopeePay, Kartu)'
                                            : 'Secure Xendit Checkout (QRIS, Bank VA, E-Wallet, Card)')
                                        : (isAr
                                            ? 'يمكنك الإلغاء في أي وقت عبر $storeName'
                                            : (isId
                                                ? 'Batalkan kapan saja melalui $storeName'
                                                : 'Cancel anytime via $storeName')),
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontFamily: 'cairo',
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: isDark
                                          ? const Color(0xFFE2E8F0)
                                          : const Color(0xFF334155),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 10),

                                // Primary Gradient SUBSCRIBE CTA
                                GestureDetector(
                                  onTap: isBusy ? null : _onSubscribeTap,
                                  child: Container(
                                    height: 50,
                                    alignment: Alignment.center,
                                    decoration: BoxDecoration(
                                      gradient: const LinearGradient(
                                        colors: [
                                          Color(0xFF38BDF8),
                                          Color(0xFF34D399),
                                        ],
                                      ),
                                      borderRadius: BorderRadius.circular(25),
                                      boxShadow: [
                                        BoxShadow(
                                          color: const Color(0xFF10B981)
                                              .withValues(alpha: 0.35),
                                          blurRadius: 12,
                                          offset: const Offset(0, 4),
                                        ),
                                      ],
                                    ),
                                    child: isBusy
                                        ? const SizedBox(
                                            width: 22,
                                            height: 22,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2.5,
                                              color: Colors.black87,
                                            ),
                                          )
                                        : Text(
                                            kIsWeb
                                                ? (isId
                                                    ? 'BAYAR VIA XENDIT'
                                                    : 'PAY WITH XENDIT')
                                                : (isAr
                                                    ? 'اشترك الآن'
                                                    : (isId
                                                        ? 'LANGGANAN'
                                                        : 'SUBSCRIBE')),
                                            style: const TextStyle(
                                              fontFamily: 'cairo',
                                              fontSize: 15.5,
                                              fontWeight: FontWeight.w900,
                                              color: Color(0xFF0F172A),
                                              letterSpacing: 0.8,
                                            ),
                                          ),
                                  ),
                                ),

                                const SizedBox(height: 6),
                                Wrap(
                                  alignment: WrapAlignment.center,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    if (!kIsWeb)
                                      TextButton(
                                        onPressed:
                                            isBusy ? null : _onRestoreTap,
                                        child: Text(
                                          isAr
                                              ? 'استعادة المشتريات'
                                              : (isId
                                                  ? 'Pulihkan Pembelian'
                                                  : 'Restore Purchases'),
                                          style: TextStyle(
                                            fontFamily: 'cairo',
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.w700,
                                            color: isDark
                                                ? const Color(0xFF94A3B8)
                                                : const Color(0xFF64748B),
                                          ),
                                        ),
                                      )
                                    else ...[
                                      TextButton(
                                        onPressed: isBusy
                                            ? null
                                            : _showWebRestoreDialog,
                                        child: Text(
                                          isId
                                              ? 'Pulihkan Pembayaran Web'
                                              : 'Restore Web Payment',
                                          style: TextStyle(
                                            fontFamily: 'cairo',
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.w700,
                                            color: isDark
                                                ? const Color(0xFF34D399)
                                                : const Color(0xFF059669),
                                          ),
                                        ),
                                      ),
                                      if (sub.pendingExternalId.isNotEmpty)
                                        TextButton(
                                          onPressed: isBusy
                                              ? null
                                              : () => unawaited(
                                                    _checkXenditStatus(
                                                        manual: true),
                                                  ),
                                          child: Text(
                                            isId
                                                ? 'Cek Tagihan Terakhir'
                                                : 'Check Pending Invoice',
                                            style: const TextStyle(
                                              fontFamily: 'cairo',
                                              fontSize: 12.5,
                                              fontWeight: FontWeight.w700,
                                              color: Color(0xFF38BDF8),
                                            ),
                                          ),
                                        ),
                                    ],
                                    TextButton(
                                      onPressed: () =>
                                          Navigator.of(context).pop(),
                                      child: Text(
                                        isAr
                                            ? 'لاحقاً'
                                            : (isId
                                                ? 'LAIN KALI'
                                                : 'NOT NOW'),
                                        style: TextStyle(
                                          fontFamily: 'cairo',
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.w800,
                                          color: isDark
                                              ? Colors.white
                                              : const Color(0xFF1E293B),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),

                                // Apple & Google mandatory auto-renewal + policy links
                                Text(
                                  isAr
                                      ? 'سيتم خصم المبلغ من حساب $storeName عند تأكيد الشراء. يتجدد الاشتراك تلقائياً ما لم يتم إلغاؤه قبل ٢٤ ساعة من نهاية الفترة الحالية.'
                                      : (isId
                                          ? 'Pembayaran akan ditagih ke akun $storeName Anda saat konfirmasi pembelian. Langganan diperpanjang otomatis kecuali dibatalkan minimal 24 jam sebelum akhir periode berjalan.'
                                          : 'Payment will be charged to your $storeName account at confirmation of purchase. Subscription automatically renews unless canceled at least 24 hours before the end of the current period.'),
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontFamily: 'cairo',
                                    fontSize: 10.5,
                                    height: 1.35,
                                    color: isDark
                                        ? const Color(0xFF64748B)
                                        : const Color(0xFF94A3B8),
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    GestureDetector(
                                      onTap: () => _openPolicyUrl(
                                        'https://mi-qro.vercel.app/terms',
                                      ),
                                      child: Text(
                                        isId ? 'Ketentuan Layanan' : 'Terms of Use',
                                        style: TextStyle(
                                          fontFamily: 'cairo',
                                          fontSize: 11,
                                          decoration: TextDecoration.underline,
                                          color: isDark
                                              ? const Color(0xFF94A3B8)
                                              : const Color(0xFF64748B),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 14),
                                    GestureDetector(
                                      onTap: () => _openPolicyUrl(
                                        'https://mi-qro.vercel.app/privacy',
                                      ),
                                      child: Text(
                                        isId ? 'Kebijakan Privasi' : 'Privacy Policy',
                                        style: TextStyle(
                                          fontFamily: 'cairo',
                                          fontSize: 11,
                                          decoration: TextDecoration.underline,
                                          color: isDark
                                              ? const Color(0xFF94A3B8)
                                              : const Color(0xFF64748B),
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
              ),
            ),
          ),
        ),
        );
      },
    );
  }

  Future<void> _launchProMode(
    BuildContext context, {
    required Future<void> Function(AppState app, BuildContext rootCtx) action,
  }) async {
    final app = AppState.instance;
    final rootCtx = Navigator.of(context, rootNavigator: true).context;
    Navigator.of(context).popUntil((route) => route.isFirst);
    await action(app, rootCtx);
  }

  Widget _buildActivePremiumHub({
    required BuildContext context,
    required SubscriptionService sub,
    required AppState app,
    required bool isDark,
    required bool isId,
    required bool isAr,
  }) {
    final modalRadius = DialogTokens.modalBorderRadius(context, 26);
    final bool isQaUnlock =
        SubscriptionService.kTempUnlockProForQa && sub.activePlanId == null;
    final String statusBadge = isQaUnlock
        ? (isId ? 'QA Unlock Aktif' : 'QA Unlock Active')
        : (sub.activePlanId == SubscriptionService.yearlyProductId
            ? (isId ? 'Paket Tahunan' : 'Annual Plan')
            : (sub.activePlanId == SubscriptionService.monthlyProductId
                ? (isId ? 'Paket Bulanan' : 'Monthly Plan')
                : (isId ? 'Akses Penuh Aktif' : 'Full Access Active')));

    final String headerTitle = isAr
        ? 'العضوية المميزة مفعّلة'
        : (isId ? 'Mi-Qro Premium Aktif' : 'Mi-Qro Premium Active');
    final String headerSub = isAr
        ? 'جميع ميزات الذكاء الاصطناعي والاحتراف متاحة الآن'
        : (isId
            ? 'Semua fitur PRO & AI terbuka. Pilih fitur untuk langsung membuka:'
            : 'All PRO & AI features are unlocked. Tap a feature to launch:');

    return Material(
      color: Colors.transparent,
      child: Container(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.90,
        ),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF0B1118) : const Color(0xFFF8FAFC),
          borderRadius: modalRadius,
        ),
        child: ClipRRect(
          borderRadius: modalRadius,
          child: SingleChildScrollView(
            child: Directionality(
              textDirection: isAr ? TextDirection.rtl : TextDirection.ltr,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.fromLTRB(20, 14, 14, 18),
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [Color(0xFF047857), Color(0xFF10B981)],
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Center(
                          child: Container(
                            width: 40,
                            height: 4,
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.4),
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.18),
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: const Icon(
                                Icons.verified_rounded,
                                color: Color(0xFFFACC15),
                                size: 28,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    headerTitle,
                                    style: const TextStyle(
                                      fontFamily: 'cairo',
                                      fontSize: 19,
                                      fontWeight: FontWeight.w900,
                                      color: Colors.white,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 9,
                                      vertical: 3,
                                    ),
                                    decoration: BoxDecoration(
                                      color:
                                          Colors.white.withValues(alpha: 0.2),
                                      borderRadius: BorderRadius.circular(20),
                                    ),
                                    child: Text(
                                      statusBadge,
                                      style: const TextStyle(
                                        fontFamily: 'cairo',
                                        fontSize: 11,
                                        fontWeight: FontWeight.w800,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              tooltip: isId ? 'Tutup' : 'Close',
                              onPressed: () {
                                if (Navigator.of(context).canPop()) {
                                  Navigator.of(context).pop();
                                }
                              },
                              icon: const Icon(
                                Icons.close_rounded,
                                color: Colors.white,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Text(
                          headerSub,
                          style: TextStyle(
                            fontFamily: 'cairo',
                            fontSize: 12.5,
                            color: Colors.white.withValues(alpha: 0.92),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _ProHubActionCard(
                          icon: Icons.auto_awesome_rounded,
                          accent: const Color(0xFF10B981),
                          title: isId ? 'Mode Tajwid AI' : 'AI Tajweed Mode',
                          subtitle: isId
                              ? 'Analisis harakat, mad, ghunnah & makhraj real-time'
                              : 'Real-time harakat, madd, ghunnah & makhraj check',
                          isDark: isDark,
                          onTap: () => unawaited(
                            _launchProMode(
                              context,
                              action: (a, _) async {
                                a.setMode(AppMode.tajweed);
                                if (a.isIqroMode) await a.setIqroMode(false);
                                if (a.isPrayerMode) {
                                  await a.setPrayerMode(false);
                                }
                                a.setHomeMode(false);
                                a.showTajweedBanner();
                              },
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        _ProHubActionCard(
                          icon: Icons.record_voice_over_rounded,
                          accent: const Color(0xFF0EA5E9),
                          title: 'Auto-Talqin',
                          subtitle: isId
                              ? 'Bantu bacakan ayat otomatis saat Anda berhenti'
                              : 'Auto-prompt next words when pausing recitation',
                          isDark: isDark,
                          onTap: () => unawaited(
                            _launchProMode(
                              context,
                              action: (a, _) async {
                                await a.setAutoTalqinEnabled(true);
                                if (a.isIqroMode) await a.setIqroMode(false);
                                if (a.isPrayerMode) {
                                  await a.setPrayerMode(false);
                                }
                                a.setHomeMode(false);
                              },
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        _ProHubActionCard(
                          icon: Icons.link_rounded,
                          accent: const Color(0xFF6366F1),
                          title: isId ? 'Sambung Ayat AI' : 'Continue Ayah AI',
                          subtitle: isId
                              ? 'Latihan sambung ayat interaktif bersama AI'
                              : 'Interactive verse-relay practice with AI',
                          isDark: isDark,
                          onTap: () => unawaited(
                            _launchProMode(
                              context,
                              action: (a, _) async {
                                await a.setSambungAyatEnabled(true);
                                if (a.isIqroMode) await a.setIqroMode(false);
                                if (a.isPrayerMode) {
                                  await a.setPrayerMode(false);
                                }
                                a.setHomeMode(false);
                              },
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        _ProHubActionCard(
                          icon: Icons.auto_stories_rounded,
                          accent: const Color(0xFFF59E0B),
                          title: isId
                              ? "Iqro' Jilid 1–6 & Mode Ujian"
                              : "Iqro' Vol. 1–6 & Exam Mode",
                          subtitle: isId
                              ? 'Akses penuh seluruh jilid & ujian huruf AI'
                              : 'Full access to all Iqro volumes & AI exams',
                          isDark: isDark,
                          onTap: () => unawaited(
                            _launchProMode(
                              context,
                              action: (_, rootCtx) async {
                                WidgetsBinding.instance
                                    .addPostFrameCallback((_) {
                                  if (rootCtx.mounted) {
                                    IqroPickerSheet.show(rootCtx);
                                  }
                                });
                              },
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        _ProHubActionCard(
                          icon: Icons.groups_rounded,
                          accent: const Color(0xFF14B8A6),
                          title:
                              isId ? 'Buat Room Majlis' : 'Host Majlis Room',
                          subtitle: isId
                              ? 'Buat ruang ngaji bersama real-time hingga 4 peserta'
                              : 'Host a live group recitation room up to 4 peers',
                          isDark: isDark,
                          onTap: () => unawaited(
                            _launchProMode(
                              context,
                              action: (_, rootCtx) async {
                                WidgetsBinding.instance
                                    .addPostFrameCallback((_) {
                                  if (rootCtx.mounted) {
                                    MaglisEntryDialog.show(rootCtx);
                                  }
                                });
                              },
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        _ProHubActionCard(
                          icon: Icons.videocam_rounded,
                          accent: const Color(0xFFF43F5E),
                          title: isId
                              ? 'Rekam Layar & Live Streaming'
                              : 'Screen Record & Live Stream',
                          subtitle: isId
                              ? 'Rekam video tilawah & siaran langsung RTMP'
                              : 'Record recitation video & RTMP live broadcast',
                          isDark: isDark,
                          onTap: () => unawaited(
                            _launchProMode(
                              context,
                              action: (_, rootCtx) async {
                                WidgetsBinding.instance
                                    .addPostFrameCallback((_) {
                                  if (rootCtx.mounted) {
                                    ScreenRecordingsSheet.show(rootCtx);
                                  }
                                });
                              },
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),
                        FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFF10B981),
                            minimumSize: const Size.fromHeight(46),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          onPressed: () {
                            if (Navigator.of(context).canPop()) {
                              Navigator.of(context).pop();
                            }
                          },
                          child: Text(
                            isAr ? 'إغلاق' : (isId ? 'Tutup' : 'Close'),
                            style: const TextStyle(
                              fontFamily: 'cairo',
                              fontWeight: FontWeight.w800,
                              fontSize: 14,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildXenditAwaitingView({
    required bool isDark,
    required bool isId,
    required String price,
    required String planLabel,
    required XenditCheckoutSession session,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF131C26) : Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: const Color(0xFF10B981).withValues(alpha: 0.45),
            ),
          ),
          child: Column(
            children: [
              const Icon(
                Icons.payments_rounded,
                size: 40,
                color: Color(0xFF10B981),
              ),
              const SizedBox(height: 8),
              Text(
                isId
                    ? 'Menunggu Pembayaran Xendit'
                    : 'Awaiting Xendit Payment',
                style: TextStyle(
                  fontFamily: 'cairo',
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: isDark ? Colors.white : const Color(0xFF0F172A),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '$planLabel • $price',
                style: const TextStyle(
                  fontFamily: 'cairo',
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF10B981),
                ),
              ),
              const SizedBox(height: 8),
              SelectableText(
                'Ref: ${session.externalId}',
                style: TextStyle(
                  fontFamily: 'cairo',
                  fontSize: 11.5,
                  color: isDark
                      ? const Color(0xFF94A3B8)
                      : const Color(0xFF64748B),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                isId
                    ? 'Selesaikan pembayaran lewat QRIS, Virtual Account, atau E-Wallet di halaman Xendit. Status Premium aktif otomatis setelah pembayaran terkonfirmasi.'
                    : 'Complete payment via QRIS, Virtual Account, or E-Wallet on Xendit. Premium activates automatically once confirmed.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: 'cairo',
                  fontSize: 12,
                  height: 1.35,
                  color: isDark
                      ? const Color(0xFFCBD5E1)
                      : const Color(0xFF475569),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        ElevatedButton.icon(
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFF0EA5E9),
            foregroundColor: Colors.white,
            minimumSize: const Size.fromHeight(46),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
          ),
          onPressed: () => unawaited(_launchCheckoutUrl(session.invoiceUrl)),
          icon: const Icon(Icons.open_in_new_rounded, size: 18),
          label: Text(
            isId ? 'Buka Halaman Bayar Xendit' : 'Open Xendit Checkout Page',
            style: const TextStyle(
              fontFamily: 'cairo',
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: () {
                  _pollTimer?.cancel();
                  setState(() => _activeSession = null);
                },
                child: Text(
                  isId ? 'Ganti Paket' : 'Change Plan',
                  style: const TextStyle(fontFamily: 'cairo'),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF10B981),
                  foregroundColor: Colors.white,
                ),
                onPressed: _isCheckingStatus
                    ? null
                    : () => unawaited(_checkXenditStatus(manual: true)),
                child: _isCheckingStatus
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : Text(
                        isId ? 'Cek Status' : 'Verify Status',
                        style: const TextStyle(
                          fontFamily: 'cairo',
                          fontWeight: FontWeight.w700,
                        ),
                      ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _PlanCard extends StatelessWidget {
  final String headerText;
  final Color headerActiveColor;
  final bool isSelected;
  final bool isDark;
  final String? badgeText;
  final String? strikePrice;
  final String mainPrice;
  final String? subPrice;
  final VoidCallback onTap;

  const _PlanCard({
    required this.headerText,
    required this.headerActiveColor,
    required this.isSelected,
    required this.isDark,
    this.badgeText,
    this.strikePrice,
    required this.mainPrice,
    this.subPrice,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final borderColor = isSelected
        ? headerActiveColor
        : (isDark
            ? Colors.white.withValues(alpha: 0.14)
            : Colors.black.withValues(alpha: 0.12));

    return GestureDetector(
      onTap: onTap,
      child: Container(
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF131C26) : Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: borderColor, width: isSelected ? 1.8 : 1.0),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              decoration: BoxDecoration(
                color: isSelected
                    ? headerActiveColor
                    : (isDark
                        ? const Color(0xFF475569)
                        : const Color(0xFFCBD5E1)),
                borderRadius:
                    const BorderRadius.vertical(top: Radius.circular(12)),
              ),
              child: Text(
                headerText,
                style: TextStyle(
                  fontFamily: 'cairo',
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: isSelected
                      ? const Color(0xFF0F172A)
                      : (isDark ? Colors.white : const Color(0xFF1E293B)),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(
                children: [
                  Icon(
                    isSelected
                        ? Icons.radio_button_checked_rounded
                        : Icons.radio_button_off_rounded,
                    color: isSelected
                        ? headerActiveColor
                        : (isDark
                            ? const Color(0xFF64748B)
                            : const Color(0xFF94A3B8)),
                    size: 22,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (strikePrice != null)
                          Text(
                            strikePrice!,
                            style: TextStyle(
                              fontFamily: 'cairo',
                              fontSize: 12.5,
                              decoration: TextDecoration.lineThrough,
                              color: isDark
                                  ? const Color(0xFF94A3B8)
                                  : const Color(0xFF64748B),
                            ),
                          ),
                        Text(
                          mainPrice,
                          style: TextStyle(
                            fontFamily: 'cairo',
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            color: isDark
                                ? Colors.white
                                : const Color(0xFF0F172A),
                          ),
                        ),
                        if (subPrice != null)
                          Text(
                            subPrice!,
                            style: TextStyle(
                              fontFamily: 'cairo',
                              fontSize: 12.5,
                              color: isDark
                                  ? const Color(0xFFCBD5E1)
                                  : const Color(0xFF475569),
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (badgeText != null)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFACC15),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        badgeText!,
                        style: const TextStyle(
                          fontFamily: 'cairo',
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF0F172A),
                        ),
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
}

class _BenefitRow extends StatelessWidget {
  final String text;
  final bool isDark;

  const _BenefitRow({required this.text, required this.isDark});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        const Icon(
          Icons.check_circle_rounded,
          size: 16,
          color: Color(0xFF10B981),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            style: TextStyle(
              fontFamily: 'cairo',
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color:
                  isDark ? const Color(0xFFE2E8F0) : const Color(0xFF334155),
            ),
          ),
        ),
      ],
    );
  }
}

class _WebRestoreDialog extends StatefulWidget {
  final String initialText;

  const _WebRestoreDialog({required this.initialText});

  @override
  State<_WebRestoreDialog> createState() => _WebRestoreDialogState();
}

class _WebRestoreDialogState extends State<_WebRestoreDialog> {
  late final TextEditingController _inputCtrl;

  @override
  void initState() {
    super.initState();
    _inputCtrl = TextEditingController(text: widget.initialText);
  }

  @override
  void dispose() {
    _inputCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isId = AppState.instance.isIndonesian;
    return AlertDialog(
      title: Text(
        isId ? 'Pulihkan Pembayaran Web' : 'Restore Web Payment',
        style:
            const TextStyle(fontFamily: 'cairo', fontWeight: FontWeight.w800),
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            isId
                ? 'Masukkan Email atau Kode Tagihan Xendit (`ngabar_...` / Invoice ID) yang dipakai saat pembayaran:'
                : 'Enter the Email or Xendit Invoice reference used during checkout:',
            style: const TextStyle(fontFamily: 'cairo', fontSize: 12.5),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _inputCtrl,
            autofocus: true,
            decoration: InputDecoration(
              hintText: isId
                  ? 'email@contoh.com atau ngabar_yearly_...'
                  : 'email@example.com or ngabar_yearly_...',
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () {
            if (Navigator.of(context).canPop()) {
              Navigator.of(context).pop();
            }
          },
          child: Text(isId ? 'Batal' : 'Cancel'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: const Color(0xFF10B981),
          ),
          onPressed: () {
            if (Navigator.of(context).canPop()) {
              Navigator.of(context).pop(_inputCtrl.text.trim());
            }
          },
          child: Text(isId ? 'Verifikasi' : 'Verify'),
        ),
      ],
    );
  }
}

class _ProHubActionCard extends StatelessWidget {
  final IconData icon;
  final Color accent;
  final String title;
  final String subtitle;
  final bool isDark;
  final VoidCallback onTap;

  const _ProHubActionCard({
    required this.icon,
    required this.accent,
    required this.title,
    required this.subtitle,
    required this.isDark,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: isDark ? const Color(0xFF131C26) : Colors.white,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: isDark
                  ? Colors.white.withValues(alpha: 0.08)
                  : Colors.black.withValues(alpha: 0.06),
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: isDark ? 0.2 : 0.12),
                  borderRadius: BorderRadius.circular(11),
                ),
                alignment: Alignment.center,
                child: Icon(icon, color: accent, size: 20),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontFamily: 'cairo',
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                        color: isDark ? Colors.white : const Color(0xFF0F172A),
                      ),
                    ),
                    Text(
                      subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: 'cairo',
                        fontSize: 11.5,
                        color: isDark
                            ? const Color(0xFF94A3B8)
                            : const Color(0xFF64748B),
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.chevron_right_rounded,
                color:
                    isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
