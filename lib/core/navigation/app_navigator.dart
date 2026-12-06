import 'package:flutter/material.dart';

final appNavigatorKey = GlobalKey<NavigatorState>();

void returnToLogin() {
  appNavigatorKey.currentState?.pushNamedAndRemoveUntil('/login', (_) => false);
}
