import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter/widgets.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:in_app_purchase_storekit/in_app_purchase_storekit.dart';
import 'package:in_app_purchase_storekit/store_kit_2_wrappers.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/api/api_client.dart';
import 'api_service.dart';

enum IapOutcome { success, cancelled, pending, failed }

class IapResult {
  const IapResult(this.outcome, this.message);

  final IapOutcome outcome;
  final String message;

  bool get success => outcome == IapOutcome.success;
}

/// What a Restore Purchases run found.
class IapRestoreResult {
  const IapRestoreResult({
    required this.found,
    required this.applied,
    this.notRetried = 0,
    this.unverified = false,
    this.failureMessage,
  });

  /// App Store purchases StoreKit reported for this Apple ID.
  final int found;

  /// How many of those the backend has confirmed on this account.
  final int applied;

  /// Purchases that were not applied and will NOT be retried on their own:
  /// they are already finished in StoreKit, so only another Restore resends
  /// them. Unfinished ones are retried automatically and are not counted.
  final int notRetried;

  /// StoreKit could not verify at least one purchase, so it was not sent.
  final bool unverified;

  /// The backend's reason when one was refused, if it gave one.
  final String? failureMessage;
}

/// Apple In-App Purchase (StoreKit 2) for the iOS build.
///
/// App Review rejected the iOS app under Guideline 3.1.1 because plans were
/// sold through Razorpay. On iOS every plan and boost is now bought through
/// StoreKit; Android keeps Razorpay, which Google Play permits.
///
/// The flow is server-authoritative:
///   1. StoreKit completes the payment and hands us a signed JWS transaction.
///   2. That JWS goes to our backend, which verifies Apple's signature and
///      activates the plan for the signed-in user.
///   3. Only once the backend confirms is the transaction finished.
///
/// Step 3's ordering is deliberate: the user has paid, so a transaction must
/// stay open until the backend has credited it. The cost is that the purchase
/// plugin refuses to start a new purchase of a product while a transaction
/// for it is unfinished (`storekit_duplicate_product_object`), so this service
/// actively drains unfinished transactions — on sign-in, on every return to
/// the foreground, and before each new purchase — rather than waiting for
/// StoreKit to redeliver them at the next cold launch.
///
/// Every purchase carries its own UUID (StoreKit's `appAccountToken`). The
/// plan and reel it was bought for are stored against that token, so two
/// purchases of the same product — or a boost bought for one reel and then
/// another — can never overwrite each other's context.
class IapService with WidgetsBindingObserver {
  IapService._();

  static final IapService instance = IapService._();

  /// Resolved lazily: touching `InAppPurchase.instance` registers the platform
  /// plugin, which on Android opens a Google Play Billing connection. Android
  /// sells through Razorpay, so it must never get that far.
  InAppPurchase get _iap => InAppPurchase.instance;

  StreamSubscription<List<PurchaseDetails>>? _subscription;
  final Map<String, ProductDetails> _products = {};

  /// In-flight `buy()` calls, keyed by the purchase's appAccountToken.
  final Map<String, Completer<IapResult>> _waiting = {};
  final Map<String, String> _waitingProduct = {};

  /// Transaction ids currently being activated, so the purchase stream and a
  /// drain never send the same transaction to the backend at once.
  final Set<String> _inFlight = {};

  /// Transactions finished in this session.
  final Set<String> _finished = {};

  /// Transactions the backend accepted in this session. Normally they are
  /// finished straight after; one stays here unfinished only when finishing
  /// failed, and is then only finished again, never re-sent or re-counted.
  final Set<String> _credited = {};

  /// Purchased or restored events currently being sent to the backend.
  int _activations = 0;

  /// When the last batch of purchase events arrived.
  DateTime _lastEventAt = DateTime.fromMillisecondsSinceEpoch(0);

  /// Set only while [restore] runs.
  Set<String>? _restoreSeen;
  Set<String>? _restoreApplied;
  String? _restoreFailure;

  bool _contextsPruned = false;

  static const String _contextPrefix = 'iap_ctx_';
  static const String _duplicateCode = 'storekit_duplicate_product_object';

  /// How long one activation request may take before the purchase is left
  /// to be retried in the background. The shared HTTP client allows 10 min.
  static const Duration _activationTimeout = Duration(seconds: 30);

  /// How long `buy()` waits, after Apple's sheet has closed, for the purchase
  /// to be confirmed. Covers the activation request plus queued events.
  static const Duration _confirmTimeout = Duration(seconds: 75);

  /// Saved purchase contexts older than this are dropped, unless StoreKit
  /// still holds an unfinished transaction for them.
  static const Duration _contextMaxAge = Duration(days: 14);

  bool get isSupported => !kIsWeb && Platform.isIOS;

  /// Begins listening for transactions, and credits any left unfinished.
  ///
  /// Called whenever a signed-in session is established, because every
  /// transaction has to be credited to an account.
  void start() {
    if (!isSupported) return;
    try {
      if (_subscription == null) {
        _subscription = _iap.purchaseStream.listen(
          _onPurchases,
          onError: (Object e) => debugPrint('[iap] purchase stream error: $e'),
        );
        WidgetsBinding.instance.addObserver(this);
      }
      if (ApiClient.authToken != null) {
        unawaited(_drainUnfinished());
      }
    } catch (e) {
      debugPrint('[iap] start failed: $e');
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && ApiClient.authToken != null) {
      unawaited(_drainUnfinished());
    }
  }

  ProductDetails? product(String productId) => _products[productId];

  /// Fetches App Store products for [ids]. Ids missing from App Store Connect
  /// are simply absent from the result, so the caller can hide those plans
  /// instead of offering something that cannot be bought.
  Future<Map<String, ProductDetails>> loadProducts(Set<String> ids) async {
    if (!isSupported || ids.isEmpty) return const {};
    try {
      if (!await _iap.isAvailable()) {
        debugPrint('[iap] App Store is not available on this device');
        return const {};
      }
      final response = await _iap.queryProductDetails(ids);
      for (final p in response.productDetails) {
        _products[p.id] = p;
      }
      if (response.notFoundIDs.isNotEmpty) {
        debugPrint(
          '[iap] not found in App Store Connect: ${response.notFoundIDs}',
        );
      }
      if (response.error != null) {
        debugPrint('[iap] product query error: ${response.error}');
      }
    } catch (e) {
      debugPrint('[iap] product query failed: $e');
    }
    return {
      for (final id in ids)
        if (_products[id] != null) id: _products[id]!,
    };
  }

  /// Runs one purchase and resolves when StoreKit reports its outcome and,
  /// for a successful payment, when the backend has activated the plan.
  Future<IapResult> buy({
    required String productId,
    required int planId,
    required bool consumable,
    int? reelId,
  }) async {
    if (!isSupported) {
      return const IapResult(
        IapOutcome.failed,
        'In-App Purchase is only available on iPhone.',
      );
    }
    start();

    final product =
        _products[productId] ?? (await loadProducts({productId}))[productId];
    if (product == null) {
      return const IapResult(
        IapOutcome.failed,
        'This plan is not available on the App Store right now. '
        'Please try again later.',
      );
    }
    if (_waitingProduct.containsValue(productId)) {
      return const IapResult(
        IapOutcome.failed,
        'A purchase for this item is already in progress.',
      );
    }

    // A product cannot be bought again while an earlier payment for it is
    // unfinished — that earlier payment has to be credited first.
    final recovered = await _recoverEarlier(productId, consumable: consumable);
    if (recovered != null) return recovered;

    final token = _newToken();
    await _saveContext(token, planId: planId, reelId: reelId);
    final completer = Completer<IapResult>();
    _waiting[token] = completer;
    _waitingProduct[token] = productId;

    try {
      final param = PurchaseParam(
        productDetails: product,
        applicationUserName: token,
      );
      // Returns once Apple's sheet has closed and its outcome is on the
      // purchase stream.
      final started = consumable
          ? await _iap.buyConsumable(purchaseParam: param)
          : await _iap.buyNonConsumable(purchaseParam: param);
      if (!started) {
        _forget(token);
        await _clearContext(token);
        return const IapResult(
          IapOutcome.failed,
          'Could not start the purchase. Please try again.',
        );
      }
    } on PlatformException catch (e) {
      _forget(token);
      // The context is kept for a StoreKit error: if Apple did take the
      // payment, the transaction arrives later and still needs its plan and
      // listing. An unused context is pruned after [_contextMaxAge].
      if (e.code == _duplicateCode) {
        await _clearContext(token);
        final again = await _recoverEarlier(productId, consumable: consumable);
        return again ??
            const IapResult(
              IapOutcome.pending,
              'Your earlier purchase of this item is still being applied. '
              'Please try again in a moment — you will not be charged again.',
            );
      }
      // Covers both a purchase that never started and a StoreKit error after
      // the sheet was shown. A completed payment always arrives as a
      // transaction, so nothing is lost by reporting this as a failure.
      debugPrint('[iap] purchase failed: ${e.code} ${e.message}');
      return const IapResult(
        IapOutcome.failed,
        'The purchase could not be completed. Please try again.',
      );
    } catch (e) {
      _forget(token);
      await _clearContext(token);
      debugPrint('[iap] purchase failed: $e');
      return const IapResult(
        IapOutcome.failed,
        'The purchase could not be completed. Please try again.',
      );
    }

    final IapResult result;
    try {
      result = await completer.future.timeout(_confirmTimeout);
    } on TimeoutException {
      // The payment may still be confirming. Its context stays saved and the
      // transaction stays open, so it is applied by the next drain.
      _forget(token);
      return const IapResult(
        IapOutcome.pending,
        'Your purchase is taking longer than usual to confirm. It will be '
        'applied to your account automatically — you will not be charged '
        'again.',
      );
    }
    // A cancelled purchase never reaches the backend; its context is unused.
    if (result.outcome == IapOutcome.cancelled) await _clearContext(token);
    return result;
  }

  /// Asks StoreKit to resend the user's previous purchases. Each one is sent
  /// to the backend, which re-applies it to the signed-in account (activation
  /// is idempotent). Waits until every one has been answered.
  Future<IapRestoreResult> restore() async {
    if (!isSupported) return const IapRestoreResult(found: 0, applied: 0);
    start();
    final seen = _restoreSeen = <String>{};
    final applied = _restoreApplied = <String>{};
    _restoreFailure = null;
    Object? storeError;
    try {
      try {
        await _iap.restorePurchases();
      } on PlatformException catch (e) {
        // Raised after the verified purchases were already sent, when some
        // could not be verified. The ones that were sent are still applied.
        debugPrint('[iap] restore: ${e.code} ${e.message}');
        storeError = e;
      }
      // The restored purchases reach the stream around the time the call
      // returns. Wait for them to arrive and for each activation to answer,
      // instead of guessing a fixed delay.
      _lastEventAt = DateTime.now();
      await _settle();
      await _drainUnfinished();
      await _settle();
      if (seen.isEmpty && storeError != null) throw storeError;

      // A purchase that was not applied is retried on its own only while
      // StoreKit still holds it unfinished. A finished one (most restored
      // purchases) comes back only with another Restore.
      final stillOpen = await _unfinishedIds();
      return IapRestoreResult(
        found: seen.length,
        applied: seen.intersection(applied).length,
        notRetried: seen
            .difference(applied)
            .where((id) => !stillOpen.contains(id))
            .length,
        unverified: storeError != null,
        failureMessage: _restoreFailure,
      );
    } finally {
      _restoreSeen = null;
      _restoreApplied = null;
      _restoreFailure = null;
    }
  }

  Future<Set<String>> _unfinishedIds() async {
    try {
      final txs = await SK2Transaction.unfinishedTransactions();
      return {for (final t in txs) t.id};
    } catch (_) {
      return const {};
    }
  }

  /// Waits until no purchase event has arrived for [quiet] and none is being
  /// sent to the backend, or until [limit] has passed.
  Future<void> _settle({
    Duration quiet = const Duration(milliseconds: 1500),
    Duration limit = const Duration(seconds: 45),
  }) async {
    final deadline = DateTime.now().add(limit);
    while (DateTime.now().isBefore(deadline)) {
      final idle = _activations == 0 &&
          DateTime.now().difference(_lastEventAt) >= quiet;
      if (idle) return;
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
  }

  /// Credits any unfinished transaction for [productId]. Returns a result for
  /// the caller when one was found, or null when there was nothing pending
  /// and a new purchase may go ahead.
  Future<IapResult?> _recoverEarlier(
    String productId, {
    required bool consumable,
  }) async {
    final found = await _drainUnfinished(onlyProductId: productId);
    if (found == 0) return null;
    if (await _hasUnfinished(productId)) {
      return const IapResult(
        IapOutcome.pending,
        'Your earlier purchase of this item is still being applied. '
        'Please try again in a moment — you will not be charged again.',
      );
    }
    // A boost belongs to the listing it was bought for, so the earlier one
    // has gone there — not to the listing on screen now.
    return consumable
        ? const IapResult(
            IapOutcome.pending,
            'Your earlier boost purchase has now been applied to the listing '
            'it was bought for. Tap Buy Boost again to boost this listing.',
          )
        : const IapResult(
            IapOutcome.success,
            'Your earlier purchase has now been applied to your account.',
          );
  }

  Future<bool> _hasUnfinished(String productId) async {
    try {
      final txs = await SK2Transaction.unfinishedTransactions();
      return txs.any((t) => t.productId == productId);
    } catch (_) {
      return false;
    }
  }

  /// Sends every unfinished transaction (or those for [onlyProductId]) through
  /// the normal activation path. Returns how many were found that the backend
  /// had not already accepted in this session.
  Future<int> _drainUnfinished({String? onlyProductId}) async {
    if (!isSupported || ApiClient.authToken == null) return 0;
    List<SK2Transaction> txs;
    try {
      txs = await SK2Transaction.unfinishedTransactions();
    } catch (e) {
      debugPrint('[iap] could not read unfinished transactions: $e');
      return 0;
    }
    if (!_contextsPruned) {
      _contextsPruned = true;
      unawaited(_pruneContexts({
        for (final t in txs)
          if ((t.appAccountToken ?? '').isNotEmpty)
            t.appAccountToken!.toLowerCase(),
      }));
    }
    var found = 0;
    for (final t in txs) {
      if (onlyProductId != null && t.productId != onlyProductId) continue;
      if (!_credited.contains(t.id)) found++;
      await _handle(
        SK2PurchaseDetails(
          productID: t.productId,
          purchaseID: t.id,
          transactionDate: t.purchaseDate,
          status: PurchaseStatus.purchased,
          appAccountToken: t.appAccountToken,
          verificationData: PurchaseVerificationData(
            localVerificationData: t.jsonRepresentation ?? '',
            serverVerificationData: t.receiptData ?? '',
            source: 'app_store',
          ),
        ),
      );
    }
    return found;
  }

  Future<void> _onPurchases(List<PurchaseDetails> purchases) async {
    _lastEventAt = DateTime.now();
    for (final p in purchases) {
      try {
        await _handle(p);
      } catch (e) {
        debugPrint('[iap] handling ${p.productID} failed: $e');
        _resolve(
          _tokenOf(p),
          p.productID,
          const IapResult(
            IapOutcome.failed,
            'Something went wrong while confirming your purchase.',
          ),
        );
      }
    }
  }

  Future<void> _handle(PurchaseDetails p) async {
    final token = _tokenOf(p);
    switch (p.status) {
      // Apple sends pending and cancelled without a transaction, so these
      // carry no token and are matched to the purchase by product instead.
      case PurchaseStatus.pending:
        // e.g. Ask to Buy. Not an error: once approved it arrives again.
        _resolve(
          token,
          p.productID,
          const IapResult(
            IapOutcome.pending,
            'Your purchase is waiting for approval. It will be applied '
            'automatically once it is approved.',
          ),
          matchByProduct: true,
        );
        return;

      case PurchaseStatus.canceled:
        if (token != null) await _clearContext(token);
        _resolve(
          token,
          p.productID,
          const IapResult(IapOutcome.cancelled, 'Purchase cancelled'),
          matchByProduct: true,
        );
        return;

      case PurchaseStatus.error:
        if (token != null) await _clearContext(token);
        _resolve(
          token,
          p.productID,
          IapResult(
            IapOutcome.failed,
            p.error?.message ?? 'The purchase could not be completed.',
          ),
          matchByProduct: true,
        );
        return;

      case PurchaseStatus.purchased:
      case PurchaseStatus.restored:
        final id = p.purchaseID;
        _restoreSeen?.add(id ?? '${p.productID}@${p.transactionDate}');
        // A restore is always checked with the backend: whoever is signed in
        // now may not be the account this session credited it to.
        final restoring = p.status == PurchaseStatus.restored;
        if (!restoring && id != null && _finished.contains(id)) return;
        if (!restoring && id != null && _credited.contains(id)) {
          // Already accepted by the backend; only finishing it failed.
          if (await _finish(p) && token != null) await _clearContext(token);
          _restoreApplied?.add(id);
          return;
        }
        if (ApiClient.authToken == null) {
          // No account to credit. Left unfinished; drained after sign-in.
          _resolve(
            token,
            p.productID,
            const IapResult(
              IapOutcome.pending,
              'Please sign in again. Your purchase will be applied to your '
              'account automatically.',
            ),
          );
          return;
        }
        if (id != null && !_inFlight.add(id)) return;
        _activations++;
        // True when a timed-out request is still running and now owns the
        // in-flight guard, so the transaction is not sent a second time.
        var handedOff = false;
        try {
          final ctx = token == null ? null : await _loadContext(token);
          // Never throws: activatePlanApple reports every error as a failure.
          final request = ApiService.activatePlanApple(
            signedTransaction: p.verificationData.serverVerificationData,
            productId: p.productID,
            transactionId: id,
            appAccountToken: token,
            planId: ctx?.planId,
            reelId: ctx?.reelId,
          );
          ({bool success, String message}) r;
          var fromBackend = true;
          try {
            r = await request.timeout(_activationTimeout);
          } on TimeoutException {
            // The request is not cancelled by the timeout. Let it finish in
            // the background and credit the purchase if it succeeds.
            if (id != null) {
              handedOff = true;
              unawaited(
                request
                    .then((late) async {
                      if (!late.success) return;
                      _credited.add(id);
                      if (await _finish(p) && token != null) {
                        await _clearContext(token);
                      }
                    })
                    .whenComplete(() => _inFlight.remove(id)),
              );
            }
            fromBackend = false;
            r = (
              success: false,
              message: 'Your payment was successful, but confirming it is '
                  'taking longer than usual. It will be applied to your '
                  'account automatically — you will not be charged twice.',
            );
          }
          if (r.success) {
            if (id != null) {
              _credited.add(id);
              _restoreApplied?.add(id);
            }
            // While StoreKit still holds the transaction it is drained again,
            // and must still carry its plan and reel then.
            if (await _finish(p) && token != null) await _clearContext(token);
            _resolve(token, p.productID, IapResult(IapOutcome.success, r.message));
          } else {
            if (_restoreSeen != null && fromBackend && r.message.isNotEmpty) {
              _restoreFailure = r.message;
            }
            // The user has paid: stay unfinished until the backend accepts it.
            _resolve(
              token,
              p.productID,
              IapResult(
                IapOutcome.failed,
                r.message.isNotEmpty
                    ? r.message
                    : 'Your payment was successful but your plan could not be '
                          'activated yet. Tap Buy again to retry — you will '
                          'not be charged twice.',
              ),
            );
          }
        } finally {
          _activations--;
          if (id != null && !handedOff) _inFlight.remove(id);
        }
        return;
    }
  }

  /// Finishes a credited transaction. Restored transactions need finishing
  /// too, or StoreKit keeps them open and blocks buying that product again.
  /// Returns whether StoreKit confirmed it.
  Future<bool> _finish(PurchaseDetails p) async {
    final id = int.tryParse(p.purchaseID ?? '');
    if (id == null) return false;
    try {
      // The native finish never completes for an id it cannot find, so bound
      // it rather than stall the purchase stream.
      await SK2Transaction.finish(id).timeout(const Duration(seconds: 10));
      _finished.add(p.purchaseID!);
      return true;
    } catch (e) {
      debugPrint('[iap] finish ${p.purchaseID} failed: $e');
      return false;
    }
  }

  String? _tokenOf(PurchaseDetails p) {
    final t = p is SK2PurchaseDetails ? p.appAccountToken : null;
    return (t == null || t.isEmpty) ? null : t.toLowerCase();
  }

  /// Resolves the `buy()` this event belongs to. Matched by token, so an
  /// unrelated transaction for the same product — an Ask to Buy approval, or
  /// a purchase made on another device — never answers the wrong purchase.
  ///
  /// Only an event that never has a token (pending, cancelled) may fall back
  /// to [matchByProduct], and then only when exactly one purchase of that
  /// product is in flight.
  void _resolve(
    String? token,
    String productId,
    IapResult result, {
    bool matchByProduct = false,
  }) {
    String? key = token;
    if (key == null && matchByProduct) {
      final matches = _waitingProduct.entries
          .where((e) => e.value == productId)
          .map((e) => e.key)
          .toList();
      if (matches.length == 1) key = matches.single;
    }
    if (key == null) return;
    final completer = _waiting.remove(key);
    _waitingProduct.remove(key);
    if (completer != null && !completer.isCompleted) {
      completer.complete(result);
    }
  }

  void _forget(String token) {
    _waiting.remove(token);
    _waitingProduct.remove(token);
  }

  /// A random version-4 UUID, as StoreKit's appAccountToken requires — any
  /// other string is silently dropped by the native side.
  String _newToken() {
    final r = Random.secure();
    final b = List<int>.generate(16, (_) => r.nextInt(256));
    b[6] = (b[6] & 0x0f) | 0x40;
    b[8] = (b[8] & 0x3f) | 0x80;
    final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
    return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-'
        '${h.substring(16, 20)}-${h.substring(20)}';
  }

  Future<void> _saveContext(String token, {required int planId, int? reelId}) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        '$_contextPrefix$token',
        jsonEncode({
          'planId': planId,
          'reelId': ?reelId,
          'at': DateTime.now().millisecondsSinceEpoch,
        }),
      );
    } catch (_) {}
  }

  Future<({int? planId, int? reelId})?> _loadContext(String token) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('$_contextPrefix$token');
      if (raw == null) return null;
      final map = jsonDecode(raw);
      if (map is! Map) return null;
      int? asInt(Object? v) => v == null ? null : int.tryParse(v.toString());
      return (planId: asInt(map['planId']), reelId: asInt(map['reelId']));
    } catch (_) {
      return null;
    }
  }

  Future<void> _clearContext(String token) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove('$_contextPrefix$token');
    } catch (_) {}
  }

  /// Drops saved contexts that no purchase will ever use, such as those left
  /// by purchases that never completed. A context is kept while StoreKit
  /// still holds an unfinished transaction for its token ([liveTokens]),
  /// however old it is.
  Future<void> _pruneContexts(Set<String> liveTokens) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final now = DateTime.now().millisecondsSinceEpoch;
      for (final key in prefs.getKeys()) {
        if (!key.startsWith(_contextPrefix)) continue;
        final token = key.substring(_contextPrefix.length);
        if (liveTokens.contains(token)) continue;
        int? at;
        try {
          final map = jsonDecode(prefs.getString(key) ?? '');
          if (map is Map) at = int.tryParse('${map['at']}');
        } catch (_) {}
        final old = at == null || now - at > _contextMaxAge.inMilliseconds;
        if (old) await prefs.remove(key);
      }
    } catch (_) {}
  }
}
