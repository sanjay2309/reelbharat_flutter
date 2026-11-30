import 'package:flutter/foundation.dart';
import 'package:in_app_purchase/in_app_purchase.dart' show ProductDetails;

import '../models/plans_model.dart';
import '../services/api_service.dart';
import '../services/iap_service.dart';
import '../services/razorpay_payment_service.dart';
import '../core/constants/razorpay_constants.dart';

/// Subscription/Boost plans from `/plans/get-plans` + current subscription + history.
class SubscriptionsProvider extends ChangeNotifier {
  GetPlansResponse? _plansRes;
  /// Filled when API returns [GetPlansResponse.durations]. Filtered calls
  /// (`reel_duration` set) often omit `durations` — we keep chips visible using this cache.
  List<String> _durationLabelsCache = const [];
  String _planCategory = 'subscription'; // subscription | boost
  int? _reelDuration; // seconds
  List<SubscriptionOrder> _orders = const [];
  MySubscription? _current;
  bool _loading = false;
  String? _loadError;

  /// App Store products for the loaded plans, keyed by product id (iOS only).
  final Map<String, ProductDetails> _storeProducts = {};

  /// Reel durations (seconds) that have at least one buyable App Store
  /// product. On iOS the duration chips are limited to these, so a reviewer
  /// can never land on a duration with nothing to buy and no way back.
  Set<int> _coveredDurations = {};

  /// Bumped on every [loadPlans] call; a response from an older call is
  /// discarded instead of overwriting newer state.
  int _plansGen = 0;

  /// iOS sells through Apple In-App Purchase; every other platform keeps
  /// Razorpay. App Review rejected the iOS build for selling plans outside IAP
  /// (Guideline 3.1.1), so this split is required, not optional.
  bool get usesAppStore => IapService.instance.isSupported;

  ProductDetails? storeProductFor(PlanItem plan) =>
      _storeProducts[plan.storeProductId];

  /// The price to show for [plan]. On iOS this must be the App Store's own
  /// localized price — showing our backend's rupee figure instead would
  /// misstate what Apple actually charges.
  String displayPrice(PlanItem plan) {
    if (usesAppStore) {
      return storeProductFor(plan)?.price ?? '—';
    }
    return '₹${plan.price}';
  }

  String get planCategory => _planCategory;
  int? get reelDuration => _reelDuration;
  GetPlansResponse? get plansRes => _plansRes;
  /// Full duration chip row. Filtered `get-plans` often returns only the
  /// selected duration in `data.durations` — keep showing the full list from cache.
  List<String> get durationLabels {
    final all = _durationLabelsRaw;
    if (!usesAppStore || _coveredDurations.isEmpty) return all;
    return all.where((label) {
      final sec = parseDurationSeconds(label);
      return sec != null && _coveredDurations.contains(sec);
    }).toList(growable: false);
  }

  List<String> get _durationLabelsRaw {
    final fromApi = _plansRes?.durations ?? const [];
    if (fromApi.isEmpty) return _durationLabelsCache;
    if (_durationLabelsCache.isEmpty) return fromApi;
    if (fromApi.length >= _durationLabelsCache.length) return fromApi;
    return _durationLabelsCache;
  }
  List<PlansByDuration> get groups => _plansRes?.groups ?? const [];
  /// Plans for the selected duration. On iOS, a plan that has no matching
  /// App Store product is left out: it cannot be bought there, and offering it
  /// would only fail at the purchase sheet.
  List<PlanItem> get activePlans {
    final raw = _activePlansRaw;
    if (!usesAppStore) return raw;
    return raw
        .where((p) => _storeProducts.containsKey(p.storeProductId))
        .toList(growable: false);
  }

  List<PlanItem> get _activePlansRaw {
    if (_plansRes == null) return const [];
    if (_reelDuration == null || _reelDuration! <= 0) {
      // Fallback: first group
      return _plansRes!.groups.isNotEmpty ? _plansRes!.groups.first.plans : const [];
    }
    for (final g in _plansRes!.groups) {
      if (g.plans.any((p) => p.reelDuration == _reelDuration)) return g.plans;
    }
    return _plansRes!.groups.isNotEmpty ? _plansRes!.groups.first.plans : const [];
  }
  MySubscription? get current => _current;
  List<SubscriptionOrder> get orders => List.unmodifiable(_orders);
  bool get loading => _loading;
  String? get loadError => _loadError;

  static int? parseDurationSeconds(String label) {
    final m = RegExp(r'(\d+)').firstMatch(label);
    final n = m != null ? int.tryParse(m.group(1)!) : null;
    return (n != null && n > 0) ? n : null;
  }

  Future<void> loadPlans({
    String planCategory = 'subscription',
    int? reelDuration,
  }) async {
    // A newer call always runs; an older response arriving late is discarded.
    // (The former `if (_loading) return;` silently dropped a category switch.)
    final gen = ++_plansGen;
    if (planCategory != _planCategory) {
      // This provider is app-wide. Without this reset, opening the plans
      // screen after the Boost screen briefly showed boost products under
      // "Buy Plan" — and could sell one — and vice versa.
      _plansRes = null;
      _storeProducts.clear();
      _coveredDurations = {};
      _durationLabelsCache = const [];
    }
    _loading = true;
    _loadError = null;
    _planCategory = planCategory;
    _reelDuration = reelDuration;
    notifyListeners();
    try {
      final res = await ApiService.getPlans(
        planCategory: planCategory,
        reelDuration: reelDuration,
      );
      if (gen != _plansGen) return;
      var products = const <String, ProductDetails>{};
      if (usesAppStore && res != null) {
        products = await IapService.instance.loadProducts({
          for (final g in res.groups)
            for (final p in g.plans) p.storeProductId,
        });
        if (gen != _plansGen) return;
      }
      _plansRes = res;
      if (usesAppStore && res != null) {
        if (reelDuration == null) {
          _storeProducts.clear();
          _coveredDurations = {};
        }
        _storeProducts.addAll(products);
        for (final g in res.groups) {
          for (final p in g.plans) {
            if (products.containsKey(p.storeProductId)) {
              _coveredDurations.add(p.reelDuration);
            }
          }
        }
      }
      if (_plansRes != null) {
        if (_plansRes!.durations.isNotEmpty) {
          final next = List<String>.from(_plansRes!.durations);
          if (_durationLabelsCache.isEmpty ||
              next.length >= _durationLabelsCache.length) {
            _durationLabelsCache = next;
          }
        } else if (_durationLabelsCache.isEmpty) {
          final fromGroups = _plansRes!.groups
              .map((g) => g.durationLabel.trim())
              .where((s) => s.isNotEmpty)
              .toList(growable: false);
          if (fromGroups.isNotEmpty) {
            _durationLabelsCache = fromGroups;
          }
        }
      }
      if (_plansRes == null ||
          (_plansRes!.durations.isEmpty && _plansRes!.groups.isEmpty)) {
        _loadError = 'No plans available';
      }
      if (usesAppStore && _plansRes != null && _storeProducts.isEmpty) {
        _loadError = 'Plans are not available right now. Please try again later.';
      }
      // Default duration: the first one that can actually be bought (on iOS
      // durationLabels already excludes durations without a product).
      if (_reelDuration == null && _plansRes != null) {
        final labels = durationLabels;
        if (labels.isNotEmpty) {
          _reelDuration = parseDurationSeconds(labels.first);
        }
      }
    } catch (_) {
      if (gen == _plansGen) {
        _plansRes = null;
        _loadError = 'Failed to load plans';
      }
    } finally {
      if (gen == _plansGen) {
        _loading = false;
        notifyListeners();
      }
    }
  }

  void setDurationLabel(String label) {
    final sec = parseDurationSeconds(label);
    _reelDuration = sec;
    notifyListeners();
  }

  Future<void> loadMySubscription() async {
    if (_loading) return;
    _loading = true;
    _loadError = null;
    notifyListeners();
    try {
      _current = await ApiService.mySubscription();
    } catch (_) {
      _current = null;
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  /// Re-reads the current plan without touching [loading].
  /// [loadMySubscription] shares that flag with [loadPlans] and silently
  /// skips while plans are loading, which leaves a stale plan on screen.
  Future<void> refreshMySubscription() async {
    try {
      _current = await ApiService.mySubscription();
      notifyListeners();
    } catch (_) {}
  }

  Future<void> loadMyOrders() async {
    if (_loading) return;
    _loading = true;
    _loadError = null;
    notifyListeners();
    try {
      _orders = await ApiService.myOrders();
    } catch (_) {
      _orders = const [];
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  Future<({bool success, String message})> activatePlanAfterPayment({
    required int planId,
    required String? razorpayPaymentId,
    required String? razorpayOrderId,
    required int amount,
    int? reelId,
    String? razorpaySignature,
  }) async {
    return ApiService.activateSubscription(
      planId: planId,
      razorpayPaymentId: razorpayPaymentId,
      razorpayOrderId: razorpayOrderId,
      amount: amount,
      reelId: reelId,
      razorpaySignature: razorpaySignature,
    );
  }

  /// Razorpay checkout → activate plan on backend (subscription or boost).
  Future<({bool success, String message})> purchasePlanWithRazorpay({
    required PlanItem plan,
    String? contact,
    String? email,
    String? customerName,
    int? reelId,
  }) async {
    final orderSession = await ApiService.createRazorpayOrder(
      planId: plan.id,
      amount: plan.price,
      reelId: reelId,
    );

    if (!orderSession.hasValidOrderId) {
      return (
        success: false,
        message: orderSession.message.isNotEmpty
            ? orderSession.message
            : 'Could not start the payment. Please try again.',
      );
    }

    final resolvedKey = RazorpayConstants.resolveKeyId(orderSession.keyId);
    if (!RazorpayConstants.isValidKeyId(resolvedKey)) {
      return (
        success: false,
        message: orderSession.message.isNotEmpty
            ? orderSession.message
            : 'Razorpay Key ID missing or invalid. Backend must return key_id '
                  '(rzp_test_/rzp_live_) from the create-order API.',
      );
    }

    final amountPaise = orderSession.amountPaise ?? (plan.price * 100);
    final payment = await RazorpayPaymentService.instance.checkout(
      keyId: resolvedKey,
      amountInPaise: amountPaise,
      description: plan.planType,
      orderId: orderSession.orderId,
      contact: contact,
      email: email,
      customerName: customerName,
    );

    if (payment.cancelled) {
      return (success: false, message: 'Payment cancelled');
    }
    if (!payment.success) {
      return (
        success: false,
        message: payment.message.isNotEmpty ? payment.message : 'Payment failed',
      );
    }

    final paymentId = (payment.paymentId ?? '').trim();
    final signature = (payment.signature ?? '').trim();
    // Razorpay returns order_id/signature only for order-backed checkouts,
    // which is what create-order gives us; fall back to the order we created.
    final orderId = (payment.orderId ?? '').trim().isNotEmpty
        ? payment.orderId!.trim()
        : (orderSession.orderId ?? '').trim();

    if (paymentId.isEmpty || signature.isEmpty) {
      return (
        success: false,
        message:
            'Payment could not be verified. If money was deducted it will be '
            'refunded automatically.',
      );
    }

    return activatePlanAfterPayment(
      planId: plan.id,
      razorpayPaymentId: paymentId,
      razorpayOrderId: orderId,
      amount: plan.price,
      reelId: reelId,
      razorpaySignature: signature,
    );
  }

  /// Buys [plan] the right way for the platform: Apple In-App Purchase on
  /// iOS, Razorpay everywhere else.
  Future<({bool success, String message})> purchasePlan({
    required PlanItem plan,
    String? contact,
    String? email,
    String? customerName,
    int? reelId,
  }) {
    if (usesAppStore) {
      return purchasePlanWithAppStore(plan: plan, reelId: reelId);
    }
    return purchasePlanWithRazorpay(
      plan: plan,
      contact: contact,
      email: email,
      customerName: customerName,
      reelId: reelId,
    );
  }

  /// Apple In-App Purchase. Boosts are consumables (bought again each time);
  /// listing plans are non-renewing subscriptions, matching today's model of
  /// a one-time payment for a fixed validity period.
  Future<({bool success, String message})> purchasePlanWithAppStore({
    required PlanItem plan,
    int? reelId,
  }) async {
    // Same checks Razorpay's create-order makes before taking payment.
    if (plan.isBoost && reelId != null && reelId > 0) {
      final check = await ApiService.checkBoost(planId: plan.id, reelId: reelId);
      if (!check.success) {
        return (
          success: false,
          message: check.message.isNotEmpty
              ? check.message
              : 'This listing cannot be boosted right now.',
        );
      }
    }
    final r = await IapService.instance.buy(
      productId: plan.storeProductId,
      planId: plan.id,
      consumable: plan.isBoost,
      reelId: reelId,
    );
    return (success: r.success, message: r.message);
  }

  /// Re-applies previous App Store purchases to the signed-in account.
  /// Apple requires this control for subscriptions (Guideline 3.1.1).
  Future<({bool success, String message})> restorePurchases() async {
    if (!usesAppStore) {
      return (success: false, message: 'Restore is only available on iPhone.');
    }
    try {
      final r = await IapService.instance.restore();
      await refreshMySubscription();
      if (r.found == 0) {
        return (
          success: !r.unverified,
          message: r.unverified
              ? 'The App Store could not verify your purchases. Please try '
                    'again later.'
              : 'No previous App Store purchases were found for this Apple ID.',
        );
      }
      if (r.applied < r.found) {
        final reason = r.failureMessage ?? '';
        if (reason.isNotEmpty) return (success: false, message: reason);
        return (
          success: false,
          // Finished purchases are only resent by another Restore, so only
          // promise automatic retry when every missing one is still open.
          message: r.notRetried > 0
              ? 'Some of your purchases could not be applied right now. '
                    'Please check your connection and tap Restore Purchases '
                    'again.'
              : 'Some of your purchases are still being applied. They will be '
                    'added to your account automatically — you will not be '
                    'charged again.',
        );
      }
      if (r.unverified) {
        return (
          success: false,
          message: 'Some purchases were applied, but the App Store could not '
              'verify the rest. Please try Restore Purchases again later.',
        );
      }
      return (
        success: true,
        message: r.found == 1
            ? 'Your previous purchase has been applied to your account.'
            : 'Your ${r.found} previous purchases have been applied to your account.',
      );
    } catch (_) {
      return (
        success: false,
        message: 'Could not reach the App Store. Please try again.',
      );
    }
  }

  void clear() {
    _plansGen++;
    _storeProducts.clear();
    _coveredDurations = {};
    _plansRes = null;
    _durationLabelsCache = const [];
    _orders = const [];
    _current = null;
    _loadError = null;
    notifyListeners();
  }
}
