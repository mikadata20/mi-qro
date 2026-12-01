import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Subscription tier & billing manager.
/// - Android / iOS: uses Google Play Billing / Apple StoreKit via `in_app_purchase`.
/// - Web: falls back to web checkout flow.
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

  final ValueNotifier<bool> isPremiumNotifier = ValueNotifier<bool>(false);
  final ValueNotifier<bool> isBusyNotifier = ValueNotifier<bool>(false);

  bool get isPremium => isPremiumNotifier.value;
  String? _activePlanId;
  String? get activePlanId => _activePlanId;

  bool _storeAvailable = false;
  bool get storeAvailable => _storeAvailable;

  final Map<String, ProductDetails> _products = {};
  ProductDetails? productFor(String id) => _products[id];

  List<String> _notFoundIds = const [];
  List<String> get notFoundIds => _notFoundIds;

  String? _lastError;
  String? get lastError => _lastError;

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
      savedPremium = prefs.getBool('ngabar_is_premium') ?? false;
      _activePlanId = prefs.getString('ngabar_active_plan_id');
      isPremiumNotifier.value = savedPremium;
    } catch (_) {}

    if (kIsWeb) {
      _storeAvailable = false;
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
      if (savedPremium) {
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
    await prefs.setBool('ngabar_is_premium', true);
    await prefs.setString('ngabar_active_plan_id', planId);
    notifyListeners();
  }

  Future<void> _revokePremium() async {
    if (!isPremiumNotifier.value && _activePlanId == null) return;
    _activePlanId = null;
    isPremiumNotifier.value = false;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('ngabar_is_premium', false);
    await prefs.remove('ngabar_active_plan_id');
    notifyListeners();
  }

  /// Activates Premium after web checkout verification.
  Future<void> activateWithCode(String planId) async {
    await _grantPremium(planId);
  }

  Future<void> clearForTesting() async {
    await _revokePremium();
  }

  @override
  void dispose() {
    _purchaseSub?.cancel();
    super.dispose();
  }
}
