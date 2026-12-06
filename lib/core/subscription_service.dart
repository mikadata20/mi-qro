import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Represents an active Xendit checkout session returned by Vercel backend.
@immutable
class XenditCheckoutSession {
  final String invoiceId;
  final String externalId;
  final String invoiceUrl;
  final int amount;
  final String currency;
  final String planId;
  final String status;
  final DateTime? expiryDate;

  const XenditCheckoutSession({
    required this.invoiceId,
    required this.externalId,
    required this.invoiceUrl,
    required this.amount,
    required this.currency,
    required this.planId,
    required this.status,
    this.expiryDate,
  });

  factory XenditCheckoutSession.fromJson(Map<String, dynamic> json) {
    final expiryStr = json['expiryDate'] as String?;
    return XenditCheckoutSession(
      invoiceId: (json['invoiceId'] ?? '').toString(),
      externalId: (json['externalId'] ?? '').toString(),
      invoiceUrl: (json['invoiceUrl'] ?? '').toString(),
      amount: (json['amount'] as num?)?.toInt() ?? 0,
      currency: (json['currency'] ?? 'IDR').toString(),
      planId: (json['planId'] ?? '').toString(),
      status: (json['status'] ?? 'PENDING').toString(),
      expiryDate: expiryStr != null ? DateTime.tryParse(expiryStr) : null,
    );
  }
}

/// Verified Xendit payment entitlement response from `/api/xendit-status`.
@immutable
class XenditVerifyResult {
  final bool active;
  final bool paid;
  final bool expired;
  final bool notConfigured;
  final String status;
  final String planId;
  final String invoiceId;
  final String externalId;
  final String payerEmail;
  final int expiresAtMs;
  final String? errorMessage;

  const XenditVerifyResult({
    this.active = false,
    this.paid = false,
    this.expired = false,
    this.notConfigured = false,
    this.status = 'UNKNOWN',
    this.planId = '',
    this.invoiceId = '',
    this.externalId = '',
    this.payerEmail = '',
    this.expiresAtMs = 0,
    this.errorMessage,
  });

  factory XenditVerifyResult.fromJson(Map<String, dynamic> json) {
    return XenditVerifyResult(
      active: json['active'] == true,
      paid: json['paid'] == true,
      expired: json['expired'] == true,
      notConfigured: json['code'] == 'XENDIT_NOT_CONFIGURED',
      status: (json['status'] ?? 'UNKNOWN').toString().toUpperCase(),
      planId: (json['planId'] ?? '').toString(),
      invoiceId: (json['invoiceId'] ?? '').toString(),
      externalId: (json['externalId'] ?? '').toString(),
      payerEmail: (json['payerEmail'] ?? '').toString(),
      expiresAtMs: (json['expiresAtMs'] as num?)?.toInt() ?? 0,
      errorMessage: json['error']?.toString(),
    );
  }
}

/// Subscription tier & billing manager.
/// - Android / iOS: uses Google Play Billing / Apple StoreKit via `in_app_purchase`.
/// - Web: uses Xendit Invoice API (QRIS, Virtual Account, E-Wallet, Card) via Vercel backend.
/// Zero impact on Sherpa-ONNX AI performance (exposes an O(1) boolean notifier).
class SubscriptionService extends ChangeNotifier {
  SubscriptionService._();
  static final SubscriptionService instance = SubscriptionService._();

  // Configure these exact Subscription IDs in Google Play Console / App Store Connect
  static const String yearlyProductId = 'ngabar_premium_yearly';
  static const String monthlyProductId = 'ngabar_premium_monthly';
  static const Set<String> _productIds = {
    yearlyProductId,
    monthlyProductId,
  };

  /// Temporary QA switch: unlocks all Pro menus/features for bug testing.
  /// Set back to `false` before public Store release to re-enable paywalls.
  static const bool kTempUnlockProForQa = true;
  bool _qaBypassSuppressedForTest = false;
  bool get _qaBypassActive => kTempUnlockProForQa && !_qaBypassSuppressedForTest;

  static const String _prefKeyIsPremium = 'ngabar_is_premium';
  static const String _prefKeyActivePlan = 'ngabar_active_plan_id';
  static const String _prefKeyWebInvoiceId = 'ngabar_web_xendit_invoice_id';
  static const String _prefKeyWebExternalId = 'ngabar_web_xendit_external_id';
  static const String _prefKeyWebExpiresAtMs = 'ngabar_web_xendit_expires_at_ms';
  static const String _prefKeyWebEmail = 'ngabar_web_xendit_email';
  static const String _prefKeyWebPendingExt = 'ngabar_web_xendit_pending_ext';
  static const String _prefKeyWebPendingInv = 'ngabar_web_xendit_pending_inv';

  final ValueNotifier<bool> isPremiumNotifier =
      ValueNotifier<bool>(kTempUnlockProForQa);
  final ValueNotifier<bool> isBusyNotifier = ValueNotifier<bool>(false);
  final ValueNotifier<XenditVerifyResult?> webRedirectEventNotifier =
      ValueNotifier<XenditVerifyResult?>(null);

  bool get isPremium => _qaBypassActive || isPremiumNotifier.value;
  String? _activePlanId;
  String? get activePlanId => _activePlanId;

  String _webInvoiceId = '';
  String get webInvoiceId => _webInvoiceId;
  String _webExternalId = '';
  String get webExternalId => _webExternalId;
  int _webExpiresAtMs = 0;
  int get webExpiresAtMs => _webExpiresAtMs;
  String _webEmail = '';
  String get webEmail => _webEmail;
  String _pendingExternalId = '';
  String get pendingExternalId => _pendingExternalId;
  String _pendingInvoiceId = '';
  String get pendingInvoiceId => _pendingInvoiceId;

  http.Client? _httpClientOverride;
  Uri? _baseUriOverride;

  @visibleForTesting
  void configureWebTestOverrides({http.Client? client, Uri? baseUri}) {
    _httpClientOverride = client;
    _baseUriOverride = baseUri;
  }

  Uri resolveWebApiUri(String path, [Map<String, String>? queryParameters]) {
    final base = _baseUriOverride ?? Uri.base;
    return base.replace(
      path: path,
      queryParameters: (queryParameters == null || queryParameters.isEmpty)
          ? null
          : queryParameters,
    );
  }

  bool _storeAvailable = false;
  bool get storeAvailable => _storeAvailable;

  final Map<String, ProductDetails> _products = {};
  ProductDetails? productFor(String id) => _products[id];

  List<String> _notFoundIds = const [];
  List<String> get notFoundIds => _notFoundIds;

  String? _lastError;
  String? get lastError => _lastError;
  void clearError({bool notify = true}) {
    if (_lastError != null) {
      _lastError = null;
      if (notify) notifyListeners();
    }
  }

  StreamSubscription<List<PurchaseDetails>>? _purchaseSub;
  Completer<bool>? _restoreCompleter;
  bool _isRestoring = false;
  bool _initialized = false;

  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;

    bool savedPremium = false;
    try {
      final prefs = await SharedPreferences.getInstance();
      savedPremium = prefs.getBool(_prefKeyIsPremium) ?? false;
      _activePlanId = prefs.getString(_prefKeyActivePlan);
      _webInvoiceId = prefs.getString(_prefKeyWebInvoiceId) ?? '';
      _webExternalId = prefs.getString(_prefKeyWebExternalId) ?? '';
      _webExpiresAtMs = prefs.getInt(_prefKeyWebExpiresAtMs) ?? 0;
      _webEmail = prefs.getString(_prefKeyWebEmail) ?? '';
      _pendingExternalId = prefs.getString(_prefKeyWebPendingExt) ?? '';
      _pendingInvoiceId = prefs.getString(_prefKeyWebPendingInv) ?? '';

      if (savedPremium &&
          _webExpiresAtMs > 0 &&
          DateTime.now().millisecondsSinceEpoch >= _webExpiresAtMs) {
        savedPremium = false;
        await prefs.setBool(_prefKeyIsPremium, false);
        await prefs.remove(_prefKeyActivePlan);
        _activePlanId = null;
      }

      isPremiumNotifier.value = _qaBypassActive || savedPremium;
    } catch (_) {}

    if (kIsWeb) {
      _storeAvailable = false;
      unawaited(_syncWebEntitlementOnStartup());
      return;
    }

    try {
      final iap = InAppPurchase.instance;
      _storeAvailable = await iap.isAvailable();
      if (!_storeAvailable) return;

      _purchaseSub?.cancel();
      _purchaseSub = iap.purchaseStream.listen(
        _onPurchaseUpdated,
        onError: (Object error) {
          _lastError = error.toString();
          isBusyNotifier.value = false;
          _completeRestoreIfPending(isPremiumNotifier.value);
          notifyListeners();
        },
      );

      await _queryProducts(iap);

      // Silently verify active Play Store / App Store entitlement on startup
      // when previously cached as premium so expired/canceled subs sync accurately.
      if (savedPremium && !_qaBypassActive) {
        unawaited(restorePurchases(silent: true));
      }
    } catch (e) {
      _storeAvailable = false;
      debugPrint('[SubscriptionService] init warning: $e');
    }
  }

  Future<void> _queryProducts(InAppPurchase iap) async {
    final response = await iap.queryProductDetails(_productIds);
    _products.clear();
    for (final p in response.productDetails) {
      _products[p.id] = p;
    }
    _notFoundIds = response.notFoundIDs;
    if (response.error != null) {
      _lastError = response.error!.message;
    }
    notifyListeners();
  }

  /// Re-queries Google Play / App Store product details if initial load failed.
  Future<void> reloadProducts() async {
    if (kIsWeb) return;
    isBusyNotifier.value = true;
    _lastError = null;
    notifyListeners();
    try {
      final iap = InAppPurchase.instance;
      _storeAvailable = await iap.isAvailable();
      if (_storeAvailable) {
        await _queryProducts(iap);
      }
    } catch (e) {
      _lastError = e.toString();
    } finally {
      isBusyNotifier.value = false;
      notifyListeners();
    }
  }

  /// Starts Play Store / App Store subscription purchase for [productId].
  /// Returns `true` if the native store billing sheet was launched.
  Future<bool> purchaseStorePlan(String productId) async {
    if (kIsWeb) return false;

    if (!_storeAvailable || _products[productId] == null) {
      await reloadProducts();
    }

    final product = _products[productId];
    if (!_storeAvailable || product == null) return false;

    _lastError = null;
    isBusyNotifier.value = true;
    notifyListeners();

    try {
      final param = PurchaseParam(productDetails: product);
      final launched =
          await InAppPurchase.instance.buyNonConsumable(purchaseParam: param);
      if (!launched) {
        isBusyNotifier.value = false;
        notifyListeners();
      }
      return launched;
    } catch (e) {
      _lastError = e.toString();
      isBusyNotifier.value = false;
      notifyListeners();
      return false;
    }
  }

  /// Restores active Play Store / App Store subscriptions.
  /// Returns `true` if an active subscription is present.
  Future<bool> restorePurchases({bool silent = false}) async {
    if (kIsWeb) return false;
    if (!_storeAvailable) {
      await reloadProducts();
      if (!_storeAvailable) return false;
    }

    if (!silent) {
      _lastError = null;
      isBusyNotifier.value = true;
      notifyListeners();
    }

    _isRestoring = true;
    final completer = Completer<bool>();
    _restoreCompleter = completer;

    try {
      await InAppPurchase.instance.restorePurchases();
      final result = await completer.future.timeout(
        const Duration(seconds: 6),
        onTimeout: () => isPremiumNotifier.value,
      );
      return result;
    } catch (e) {
      if (!silent) {
        _lastError = e.toString();
      }
      _completeRestoreIfPending(isPremiumNotifier.value);
      return isPremiumNotifier.value;
    } finally {
      _isRestoring = false;
      if (!silent) {
        isBusyNotifier.value = false;
        notifyListeners();
      }
    }
  }

  void _completeRestoreIfPending(bool restored) {
    final c = _restoreCompleter;
    if (c != null && !c.isCompleted) {
      c.complete(restored);
    }
    _restoreCompleter = null;
  }

  Future<void> _onPurchaseUpdated(List<PurchaseDetails> purchases) async {
    bool foundActiveEntitlement = false;

    for (final purchase in purchases) {
      switch (purchase.status) {
        case PurchaseStatus.pending:
          isBusyNotifier.value = true;
          break;
        case PurchaseStatus.purchased:
        case PurchaseStatus.restored:
          if (_productIds.contains(purchase.productID)) {
            foundActiveEntitlement = true;
            await _grantPremium(purchase.productID);
          }
          isBusyNotifier.value = false;
          break;
        case PurchaseStatus.error:
          _lastError = purchase.error?.message ?? 'Pembelian gagal';
          isBusyNotifier.value = false;
          break;
        case PurchaseStatus.canceled:
          isBusyNotifier.value = false;
          break;
      }

      if (purchase.pendingCompletePurchase) {
        try {
          await InAppPurchase.instance.completePurchase(purchase);
        } catch (_) {}
      }
    }

    if (_isRestoring) {
      if (!foundActiveEntitlement) {
        await _revokePremium();
      }
      _isRestoring = false;
      _completeRestoreIfPending(foundActiveEntitlement);
    }

    notifyListeners();
  }

  Future<void> _grantPremium(String planId) async {
    _activePlanId = planId;
    isPremiumNotifier.value = true;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_prefKeyIsPremium, true);
    await prefs.setString(_prefKeyActivePlan, planId);
    notifyListeners();
  }

  Future<void> _grantWebXenditPremium(XenditVerifyResult result) async {
    final planId =
        _productIds.contains(result.planId) ? result.planId : monthlyProductId;
    _webInvoiceId = result.invoiceId;
    _webExternalId = result.externalId;
    _webExpiresAtMs = result.expiresAtMs;
    if (result.payerEmail.isNotEmpty) {
      _webEmail = result.payerEmail;
    }
    _pendingExternalId = '';
    _pendingInvoiceId = '';

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefKeyWebInvoiceId, _webInvoiceId);
    await prefs.setString(_prefKeyWebExternalId, _webExternalId);
    await prefs.setInt(_prefKeyWebExpiresAtMs, _webExpiresAtMs);
    if (_webEmail.isNotEmpty) {
      await prefs.setString(_prefKeyWebEmail, _webEmail);
    }
    await prefs.remove(_prefKeyWebPendingExt);
    await prefs.remove(_prefKeyWebPendingInv);

    await _grantPremium(planId);
  }

  Future<void> _revokePremium() async {
    if (_qaBypassActive) {
      isPremiumNotifier.value = true;
      return;
    }
    if (!isPremiumNotifier.value && _activePlanId == null) return;
    _activePlanId = null;
    isPremiumNotifier.value = false;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_prefKeyIsPremium, false);
    await prefs.remove(_prefKeyActivePlan);
    notifyListeners();
  }

  Future<void> _syncWebEntitlementOnStartup() async {
    try {
      final qp = Uri.base.queryParameters;
      final returnExt = (qp['xendit_ext'] ?? '').trim();
      final returnInv = (qp['xendit_invoice'] ?? '').trim();

      if (returnExt.isNotEmpty || returnInv.isNotEmpty) {
        final res = await verifyWebXenditStatus(
          externalId: returnExt,
          invoiceId: returnInv,
          silent: true,
        );
        webRedirectEventNotifier.value = res;
        return;
      }

      if (_pendingExternalId.isNotEmpty || _pendingInvoiceId.isNotEmpty) {
        await verifyWebXenditStatus(
          externalId: _pendingExternalId,
          invoiceId: _pendingInvoiceId,
          silent: true,
        );
        return;
      }

      if (isPremiumNotifier.value &&
          (_webExternalId.isNotEmpty || _webInvoiceId.isNotEmpty)) {
        await verifyWebXenditStatus(
          externalId: _webExternalId,
          invoiceId: _webInvoiceId,
          silent: true,
        );
      }
    } catch (_) {}
  }

  /// Creates a Xendit Invoice session via `/api/xendit-create-invoice` on Web.
  Future<XenditCheckoutSession?> createWebXenditInvoice({
    required String planId,
    String? email,
  }) async {
    _lastError = null;
    isBusyNotifier.value = true;
    notifyListeners();

    final client = _httpClientOverride ?? http.Client();
    final bool shouldClose = _httpClientOverride == null;
    try {
      final uri = resolveWebApiUri('/api/xendit-create-invoice');
      final cleanEmail = email?.trim() ?? '';
      final origin = (_baseUriOverride ?? Uri.base).hasAuthority
          ? '${(_baseUriOverride ?? Uri.base).scheme}://${(_baseUriOverride ?? Uri.base).authority}'
          : 'https://mi-qro.vercel.app';

      final res = await client
          .post(
            uri,
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({
              'planId': planId,
              if (cleanEmail.isNotEmpty) 'email': cleanEmail,
              'origin': origin,
            }),
          )
          .timeout(const Duration(seconds: 20));

      final Map<String, dynamic> data = jsonDecode(res.body) is Map
          ? Map<String, dynamic>.from(jsonDecode(res.body) as Map)
          : <String, dynamic>{};

      if (res.statusCode < 200 || res.statusCode >= 300) {
        if (data['code'] == 'XENDIT_NOT_CONFIGURED') {
          _lastError =
              'Gateway Xendit belum dikonfigurasi (tambahkan XENDIT_SECRET_KEY di Vercel Environment Variables).';
        } else {
          _lastError =
              (data['error'] ?? 'Gagal membuat tagihan Xendit (${res.statusCode}).')
                  .toString();
        }
        return null;
      }

      final session = XenditCheckoutSession.fromJson(data);
      if (session.invoiceUrl.isEmpty) {
        _lastError = 'URL pembayaran Xendit kosong.';
        return null;
      }

      _pendingExternalId = session.externalId;
      _pendingInvoiceId = session.invoiceId;
      if (cleanEmail.isNotEmpty) {
        _webEmail = cleanEmail;
      }
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefKeyWebPendingExt, _pendingExternalId);
      await prefs.setString(_prefKeyWebPendingInv, _pendingInvoiceId);
      if (cleanEmail.isNotEmpty) {
        await prefs.setString(_prefKeyWebEmail, cleanEmail);
      }
      return session;
    } catch (e) {
      _lastError = 'Tidak dapat terhubung ke server pembayaran: $e';
      return null;
    } finally {
      if (shouldClose) client.close();
      isBusyNotifier.value = false;
      notifyListeners();
    }
  }

  /// Queries `/api/xendit-status` to verify payment state cleanly from Xendit API.
  Future<XenditVerifyResult> verifyWebXenditStatus({
    String? invoiceId,
    String? externalId,
    String? email,
    bool silent = false,
  }) async {
    if (!silent) {
      _lastError = null;
      isBusyNotifier.value = true;
      notifyListeners();
    }

    final client = _httpClientOverride ?? http.Client();
    final bool shouldClose = _httpClientOverride == null;
    try {
      final params = <String, String>{};
      if (invoiceId != null && invoiceId.trim().isNotEmpty) {
        params['invoice_id'] = invoiceId.trim();
      } else if (externalId != null && externalId.trim().isNotEmpty) {
        params['external_id'] = externalId.trim();
      } else if (email != null && email.trim().isNotEmpty) {
        params['email'] = email.trim();
      } else {
        return const XenditVerifyResult(
          errorMessage: 'Referensi pembayaran tidak ditemukan.',
        );
      }

      final uri = resolveWebApiUri('/api/xendit-status', params);
      final res = await client.get(uri).timeout(const Duration(seconds: 20));
      final Map<String, dynamic> data = jsonDecode(res.body) is Map
          ? Map<String, dynamic>.from(jsonDecode(res.body) as Map)
          : <String, dynamic>{};

      final parsed = XenditVerifyResult.fromJson(data);
      if (parsed.active) {
        await _grantWebXenditPremium(parsed);
      } else if (parsed.expired &&
          isPremiumNotifier.value &&
          (parsed.invoiceId == _webInvoiceId ||
              parsed.externalId == _webExternalId)) {
        await _revokePremium();
      } else if (!silent && res.statusCode >= 400 && !parsed.paid) {
        _lastError = parsed.notConfigured
            ? 'XENDIT_SECRET_KEY belum diatur di Vercel.'
            : (parsed.errorMessage ??
                'Pembayaran belum ditemukan atau masih menunggu.');
      }
      return parsed;
    } catch (e) {
      if (!silent) {
        _lastError = 'Gagal mengecek status pembayaran: $e';
      }
      return XenditVerifyResult(errorMessage: '$e');
    } finally {
      if (shouldClose) client.close();
      if (!silent) {
        isBusyNotifier.value = false;
        notifyListeners();
      }
    }
  }

  /// Activates Premium after web checkout verification or developer bypass.
  Future<void> activateWithCode(String planId) async {
    await _grantPremium(planId);
  }

  Future<void> clearForTesting() async {
    _qaBypassSuppressedForTest = true;
    _webInvoiceId = '';
    _webExternalId = '';
    _webExpiresAtMs = 0;
    _pendingExternalId = '';
    _pendingInvoiceId = '';
    await _revokePremium();
  }

  @visibleForTesting
  void restoreQaBypassForTesting() {
    _qaBypassSuppressedForTest = false;
    isPremiumNotifier.value = kTempUnlockProForQa;
    notifyListeners();
  }

  @override
  void dispose() {
    _purchaseSub?.cancel();
    webRedirectEventNotifier.dispose();
    super.dispose();
  }
}
