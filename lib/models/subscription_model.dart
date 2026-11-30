import 'package:flutter/material.dart';

import '../core/theme/app_colors.dart';

/// One feature row from API (subscription_values item)
class SubscriptionValue {
  const SubscriptionValue({
    required this.subscriptionValue,
    required this.isChecked,
  });

  final String subscriptionValue;
  final bool isChecked;

  factory SubscriptionValue.fromJson(Map<String, dynamic> json) {
    final val = json['subscription_value']?.toString() ?? '';
    final checked = json['is_checked']?.toString() == '1';
    return SubscriptionValue(subscriptionValue: val, isChecked: checked);
  }
}

/// Plan from get-subscriptions API
class SubscriptionPlan {
  const SubscriptionPlan({
    required this.id,
    required this.subscriptionName,
    required this.price,
    required this.subscriptionType,
    this.subscriptionMethod,
    required this.subscriptionValues,
  });

  final String id;
  final String subscriptionName;
  final String price;
  final String subscriptionType;
  final String? subscriptionMethod;
  final List<SubscriptionValue> subscriptionValues;

  factory SubscriptionPlan.fromJson(Map<String, dynamic> json) {
    final id = (json['id'] ?? '').toString();
    final name = (json['subscription_name'] ?? '').toString();
    final price = (json['price'] ?? '').toString();
    final type = (json['subscription_type'] ?? 'month').toString();
    final method = (json['subscription_method'] ?? '').toString();
    final methodTrim = method.trim().isEmpty ? null : method;
    final valuesRaw = json['subscription_values'];
    final valuesList = valuesRaw is List ? valuesRaw : [];
    final values = valuesList
        .map((e) => e is Map<String, dynamic> ? SubscriptionValue.fromJson(e) : null)
        .whereType<SubscriptionValue>()
        .toList();
    return SubscriptionPlan(
      id: id,
      subscriptionName: name,
      price: price,
      subscriptionType: type,
      subscriptionMethod: methodTrim,
      subscriptionValues: values,
    );
  }

  /// Display price with ₹
  String get displayPrice => price.trim().isEmpty ? '₹0' : '₹$price';

  /// Period: /reel or /month
  String get period => subscriptionType.toLowerCase() == 'reel' ? '/reel' : '/month';

  /// Badge text (e.g. Flexible, Best Value)
  String get badge => subscriptionMethod?.trim() ?? '';

  /// Color for this plan (by id or name)
  Color get color {
    switch (id) {
      case '1':
        return const Color(0xFF10B981);
      case '2':
        return const Color(0xFFF59E0B);
      case '3':
        return AppColors.primary;
      case '4':
        return const Color(0xFF8B5CF6);
      default:
        return AppColors.primary;
    }
  }

  IconData get icon {
    switch (id) {
      case '1':
        return Icons.play_circle_rounded;
      case '2':
        return Icons.bolt_rounded;
      case '3':
        return Icons.workspace_premium_rounded;
      case '4':
        return Icons.auto_awesome_rounded;
      default:
        return Icons.workspace_premium_rounded;
    }
  }
}
