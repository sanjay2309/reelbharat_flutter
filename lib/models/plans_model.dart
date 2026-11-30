class PlanItem {
  const PlanItem({
    required this.id,
    required this.planCategory,
    required this.reelDuration,
    required this.planType,
    required this.price,
    required this.noOfReels,
    required this.validityMonths,
    required this.pricePerUnit,
    required this.isRecommended,
    required this.status,
    required this.createdDate,
    required this.modifiedDate,
    required this.isDeleted,
    this.appleProductId = '',
  });

  final int id;
  final String planCategory;
  final int reelDuration;
  final String planType;
  final int price;
  final int noOfReels;
  final int validityMonths;
  final int pricePerUnit;
  final int isRecommended;
  final String status;
  final String createdDate;
  final String modifiedDate;
  final int isDeleted;

  /// App Store product id, when the backend supplies `apple_product_id`.
  final String appleProductId;

  bool get isBoost => planCategory.trim().toLowerCase() == 'boost';

  /// The App Store Connect product this plan is sold as on iOS.
  ///
  /// Uses the backend's `apple_product_id` when present. Otherwise it falls
  /// back to a fixed convention so the app works before the backend adds the
  /// field: `com.reelbharat.app.plan.<id>` for listing plans and
  /// `com.reelbharat.app.boost.<id>` for boosts. Products must be created in
  /// App Store Connect with exactly these ids. App Store product ids can never
  /// be reused once deleted, so prefer the backend field for any plan that
  /// might be recreated.
  String get storeProductId => appleProductId.isNotEmpty
      ? appleProductId
      : 'com.reelbharat.app.${isBoost ? 'boost' : 'plan'}.$id';

  factory PlanItem.fromJson(Map<String, dynamic> json) {
    int asInt(Object? v) => int.tryParse((v ?? '').toString()) ?? 0;
    return PlanItem(
      id: asInt(json['id']),
      planCategory: (json['plan_category'] ?? '').toString(),
      reelDuration: asInt(json['reel_duration']),
      planType: (json['plan_type'] ?? '').toString(),
      price: asInt(json['price']),
      noOfReels: asInt(json['no_of_reels']),
      validityMonths: asInt(json['validity_months']),
      pricePerUnit: asInt(json['price_per_unit']),
      isRecommended: asInt(json['is_recommended']),
      status: (json['status'] ?? '').toString(),
      createdDate: (json['created_date'] ?? '').toString(),
      modifiedDate: (json['modified_date'] ?? '').toString(),
      isDeleted: asInt(json['is_deleted']),
      appleProductId: (json['apple_product_id'] ?? '').toString().trim(),
    );
  }
}

class PlansByDuration {
  const PlansByDuration({
    required this.durationLabel,
    required this.plans,
  });

  final String durationLabel;
  final List<PlanItem> plans;

  factory PlansByDuration.fromJson(Map<String, dynamic> json) {
    final raw = json['plans'];
    final list = raw is List ? raw : const [];
    return PlansByDuration(
      durationLabel: (json['duration'] ?? '').toString(),
      plans: list
          .map((e) => e is Map<String, dynamic> ? PlanItem.fromJson(e) : null)
          .whereType<PlanItem>()
          .toList(growable: false),
    );
  }
}

class GetPlansResponse {
  const GetPlansResponse({
    required this.durations,
    required this.groups,
  });

  /// Labels like: "60 Seconds Reel"
  final List<String> durations;
  final List<PlansByDuration> groups;

  factory GetPlansResponse.fromJson(Map<String, dynamic> json) {
    final data = json['data'];
    final map = data is Map<String, dynamic> ? data : const <String, dynamic>{};
    final dRaw = map['durations'];
    final durations = (dRaw is List ? dRaw : const [])
        .map((e) => e?.toString() ?? '')
        .where((s) => s.trim().isNotEmpty)
        .toList(growable: false);
    final pRaw = map['plans'];
    final groupsList = pRaw is List ? pRaw : const [];
    final groups = groupsList
        .map((e) => e is Map<String, dynamic> ? PlansByDuration.fromJson(e) : null)
        .whereType<PlansByDuration>()
        .toList(growable: false);
    return GetPlansResponse(durations: durations, groups: groups);
  }
}

class MySubscription {
  const MySubscription({
    required this.id,
    required this.userId,
    required this.planId,
    required this.orderId,
    required this.startDate,
    required this.endDate,
    required this.reelsTotal,
    required this.reelsUsed,
    required this.status,
    required this.createdDate,
    required this.modifiedDate,
    required this.plan,
  });

  final int id;
  final int userId;
  final int planId;
  final String orderId;
  final String startDate;
  final String endDate;
  final int reelsTotal;
  final int reelsUsed;
  final String status;
  final String createdDate;
  final String modifiedDate;
  final PlanItem? plan;

  /// Same rule the create-reel gate uses: active status, reels left, and
  /// not past its end date.
  bool get isActive {
    final st = status.trim().toLowerCase();
    if (st.isNotEmpty && st != 'active') return false;
    if (reelsTotal > 0 && reelsUsed >= reelsTotal) return false;
    final end = DateTime.tryParse(endDate.trim());
    if (end != null && DateTime.now().isAfter(end.toLocal())) return false;
    return true;
  }

  factory MySubscription.fromJson(Map<String, dynamic> json) {
    int asInt(Object? v) => int.tryParse((v ?? '').toString()) ?? 0;
    final planMap = json['plan'];
    return MySubscription(
      id: asInt(json['id']),
      userId: asInt(json['user_id']),
      planId: asInt(json['plan_id']),
      orderId: (json['order_id'] ?? '').toString(),
      startDate: (json['start_date'] ?? '').toString(),
      endDate: (json['end_date'] ?? '').toString(),
      reelsTotal: asInt(json['reels_total']),
      reelsUsed: asInt(json['reels_used']),
      status: (json['status'] ?? '').toString(),
      createdDate: (json['created_date'] ?? '').toString(),
      modifiedDate: (json['modified_date'] ?? '').toString(),
      plan: planMap is Map<String, dynamic> ? PlanItem.fromJson(planMap) : null,
    );
  }
}

class SubscriptionOrder {
  const SubscriptionOrder({
    required this.id,
    required this.userId,
    required this.planId,
    required this.razorpayOrderId,
    required this.razorpayPaymentId,
    required this.razorpaySignature,
    required this.amount,
    required this.currency,
    required this.paymentStatus,
    required this.createdDate,
    required this.modifiedDate,
    required this.plan,
  });

  final int id;
  final int userId;
  final int planId;
  final String razorpayOrderId;
  final String razorpayPaymentId;
  final String razorpaySignature;
  final int amount;
  final String currency;
  final String paymentStatus;
  final String createdDate;
  final String modifiedDate;
  final PlanItem? plan;

  factory SubscriptionOrder.fromJson(Map<String, dynamic> json) {
    int asInt(Object? v) => int.tryParse((v ?? '').toString()) ?? 0;
    final planMap = json['plan'];
    return SubscriptionOrder(
      id: asInt(json['id']),
      userId: asInt(json['user_id']),
      planId: asInt(json['plan_id']),
      razorpayOrderId: (json['razorpay_order_id'] ?? '').toString(),
      razorpayPaymentId: (json['razorpay_payment_id'] ?? '').toString(),
      razorpaySignature: (json['razorpay_signature'] ?? '').toString(),
      amount: asInt(json['amount']),
      currency: (json['currency'] ?? '').toString(),
      paymentStatus: (json['payment_status'] ?? '').toString(),
      createdDate: (json['created_date'] ?? '').toString(),
      modifiedDate: (json['modified_date'] ?? '').toString(),
      plan: planMap is Map<String, dynamic> ? PlanItem.fromJson(planMap) : null,
    );
  }
}

