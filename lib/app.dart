import 'package:flutter/material.dart';

import 'core/routes/app_routes.dart';
import 'core/theme/app_theme.dart';
import 'core/navigation/app_navigator.dart';
import 'features/auth/services/auth_service.dart';
import 'features/splash/screens/splash_screen.dart';

class TtbOpsDeskApp extends StatelessWidget {
  const TtbOpsDeskApp({super.key, this.authService});

  final AuthService? authService;

  @override
  Widget build(BuildContext context) {
    final routes = Map<String, WidgetBuilder>.of(AppRoutes.routes);
    if (authService != null) {
      routes[AppRoutes.splash] = (_) => SplashScreen(authService: authService!);
    }
    return MaterialApp(
      navigatorKey: appNavigatorKey,
      title: 'TTB OpsDesk',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.dark,
      initialRoute: AppRoutes.splash,
      routes: routes,
    );
  }
}
