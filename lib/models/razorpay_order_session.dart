class RazorpayOrderSession {
  const RazorpayOrderSession({
    this.orderId,
    this.keyId,
    this.amountPaise,
    this.message = '',
  });

  final String? orderId;
  final String? keyId;
  final int? amountPaise;
  final String message;

  bool get hasValidOrderId =>
      (orderId ?? '').trim().startsWith('order_');

  bool get hasValidKeyId {
    final k = (keyId ?? '').trim();
    return k.startsWith('rzp_test_') || k.startsWith('rzp_live_');
  }
}
