import 'package:flutter/material.dart';
import 'package:get/get.dart';

const String kHomeDashboardRoute = '/home-dashboard';

void goToHomeDashboard() {
  Get.offAllNamed(kHomeDashboardRoute);
}

void goBackOrHome(BuildContext context) {
  if (Navigator.of(context).canPop()) {
    Navigator.of(context).pop();
  } else {
    goToHomeDashboard();
  }
}
