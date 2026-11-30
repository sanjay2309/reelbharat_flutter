import 'dart:async';

import 'package:razorpay_flutter/razorpay_flutter.dart';

import '../core/constants/razorpay_constants.dart';

class RazorpayPaymentResult {
  const RazorpayPaymentResult({
    required this.success,
    this.paymentId,
    this.orderId,
    this.signature,
    this.message = '',
    this.cancelled = false,
  });

  final bool success;
  final String? paymentId;
  final String? orderId;
  final String? signature;
  final String message;
  final bool cancelled;
}

/// Opens Razorpay checkout and resolves when payment completes, fails, or is cancelled.
class RazorpayPaymentService {
  RazorpayPaymentService._();

  static final RazorpayPaymentService instance = RazorpayPaymentService._();

  static const Duration _checkoutTimeout = Duration(minutes: 10);

  Razorpay? _razorpay;
  Completer<RazorpayPaymentResult>? _pending;
  Timer? _timeoutTimer;

  void _ensureInit() {
    if (_razorpay != null) return;
    _razorpay = Razorpay()
      ..on(Razorpay.EVENT_PAYMENT_SUCCESS, _onSuccess)
      ..on(Razorpay.EVENT_PAYMENT_ERROR, _onError)
      ..on(Razorpay.EVENT_EXTERNAL_WALLET, _onExternalWallet);
  }

  void dispose() {
    _timeoutTimer?.cancel();
    _timeoutTimer = null;
    _razorpay?.clear();
    _razorpay = null;
    _pending = null;
  }

  Future<RazorpayPaymentResult> checkout({
    required String keyId,
    required int amountInPaise,
    required String description,
    String? orderId,
    String? contact,
    String? email,
    String? customerName,
  }) async {
    final key = RazorpayConstants.resolveKeyId(keyId);
    if (!RazorpayConstants.isValidKeyId(key)) {
      return const RazorpayPaymentResult(
        success: false,
        message:
            'Invalid Razorpay Key ID. Use rzp_test_... or rzp_live_... from Razorpay dashboard (not secret key).',
      );
    }

    if (amountInPaise <= 0) {
      return const RazorpayPaymentResult(
        success: false,
        message: 'Invalid payment amount',
      );
    }

    _ensureInit();
    if (_pending != null && !_pending!.isCompleted) {
      return const RazorpayPaymentResult(
        success: false,
        message: 'Payment already in progress',
      );
    }

    _pending = Completer<RazorpayPaymentResult>();
    _timeoutTimer?.cancel();
    _timeoutTimer = Timer(_checkoutTimeout, () {
      _complete(
        const RazorpayPaymentResult(
          success: false,
          message: 'Payment timed out. Please try again.',
        ),
      );
    });

    final options = <String, dynamic>{
      'key': key,
      'amount': amountInPaise,
      'currency': RazorpayConstants.currency,
      'name': RazorpayConstants.merchantName,
      'description': description,

      'retry': {'enabled': true, 'max_count': 3},
    };

    final oid = orderId?.trim();
    if (oid != null && oid.startsWith('order_')) {
      options['order_id'] = oid;
    }

    final prefill = <String, String>{};
    final c = contact?.trim();
    if (c != null && c.isNotEmpty) prefill['contact'] = c;
    final e = email?.trim();
    if (e != null && e.isNotEmpty) prefill['email'] = e;
    final n = customerName?.trim();
    if (n != null && n.isNotEmpty) prefill['name'] = n;
    if (prefill.isNotEmpty) options['prefill'] = prefill;

    try {
      _razorpay!.open(options);
    } catch (e) {
      _timeoutTimer?.cancel();
      _pending = null;
      return RazorpayPaymentResult(
        success: false,
        message: 'Could not open payment: $e',
      );
    }

    return _pending!.future;
  }

  void _complete(RazorpayPaymentResult result) {
    _timeoutTimer?.cancel();
    _timeoutTimer = null;
    final c = _pending;
    if (c == null || c.isCompleted) return;
    c.complete(result);
    _pending = null;
  }

  void _onSuccess(PaymentSuccessResponse response) {
    _complete(
      RazorpayPaymentResult(
        success: true,
        paymentId: response.paymentId,
        orderId: response.orderId,
        signature: response.signature,
      ),
    );
  }

  void _onError(PaymentFailureResponse response) {
    final code = response.code;
    final msg = (response.message ?? '').trim();
    final cancelled = code == Razorpay.PAYMENT_CANCELLED;
    _complete(
      RazorpayPaymentResult(
        success: false,
        cancelled: cancelled,
        message: cancelled
            ? 'Payment cancelled'
            : (msg.isNotEmpty ? msg : 'Payment failed'),
      ),
    );
  }

  void _onExternalWallet(ExternalWalletResponse response) {
    _complete(
      RazorpayPaymentResult(
        success: false,
        message: 'External wallet selected: ${response.walletName ?? ''}',
      ),
    );
  }
}
