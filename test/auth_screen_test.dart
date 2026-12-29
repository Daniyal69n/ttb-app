import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:opsdesk/core/routes/app_routes.dart';
import 'package:opsdesk/core/theme/app_theme.dart';
import 'package:opsdesk/features/auth/models/auth_session.dart';
import 'package:opsdesk/features/auth/screens/forgot_password_screen.dart';
import 'package:opsdesk/features/auth/screens/login_screen.dart';
import 'package:opsdesk/features/auth/screens/register_screen.dart';

AuthSession _session(UserRole role) => AuthSession(
  user: AuthUser(
    id: 'auth-route-test',
    email: 'route-test@example.test',
    displayName: 'Route Test',
    role: role,
    profile: const EmployeeProfile(photoUrl: 'test-photo'),
  ),
);

Future<void> _openRoute(
  WidgetTester tester,
  String route,
  UserRole role,
) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.dark,
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: ElevatedButton(
              key: const ValueKey('open-protected-route'),
              onPressed: () => Navigator.of(
                context,
              ).pushNamed(route, arguments: _session(role)),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
      routes: Map<String, WidgetBuilder>.of(AppRoutes.routes)
        ..remove(AppRoutes.splash),
    ),
  );
  await tester.tap(find.byKey(const ValueKey('open-protected-route')));
  await tester.pumpAndSettle();
}

Future<void> _pumpLogin(WidgetTester tester) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.dark,
      home: const LoginScreen(),
      routes: {
        AppRoutes.forgotPassword: (_) => const ForgotPasswordScreen(),
        AppRoutes.register: (_) => const RegisterScreen(),
      },
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('validates required login fields', (tester) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await _pumpLogin(tester);
    await tester.tap(find.text('Sign In'));
    await tester.pumpAndSettle();

    expect(find.text('Enter your employee ID or email.'), findsOneWidget);
    expect(find.text('Enter your password.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('does not ask for a CEO device setup code', (tester) async {
    await _pumpLogin(tester);

    expect(find.text('First-time CEO device setup?'), findsNothing);
    expect(find.text('One-time setup code'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'allows legacy passwords and reports unavailable authentication',
    (tester) async {
      tester.view.physicalSize = const Size(393, 852);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await _pumpLogin(tester);
      await tester.enterText(find.byType(TextFormField).first, 'TTB-EMP-1024');
      await tester.enterText(find.byType(TextFormField).last, 'oldpw');
      await tester.tap(find.text('Sign In'));
      await tester.pumpAndSettle();

      expect(
        find.text('Authentication is not configured yet.'),
        findsOneWidget,
      );
      expect(find.text('Employee ID or Email Address'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('employee session reaches its dashboard route', (tester) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await _openRoute(tester, AppRoutes.employeeDashboard, UserRole.employee);

    expect(find.text('GM Admin Dashboard'), findsNothing);
    expect(find.text('DIRECTOR CONTROL CENTER'), findsNothing);
    expect(find.textContaining('ocation'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('GM session opens only the GM dashboard', (tester) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await _openRoute(
      tester,
      AppRoutes.gmAdminDashboard,
      UserRole.gmAdministrator,
    );

    expect(find.text('Duties'), findsOneWidget);
    expect(find.text('Tentative Sheet Management'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('CEO session opens only the protected CEO dashboard', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await _openRoute(tester, AppRoutes.ceoDashboard, UserRole.ceoSuperAdmin);
    expect(find.text('Director'), findsWidgets);
    expect(find.text('DIRECTOR CONTROL CENTER'), findsOneWidget);
    expect(find.text('AUTHORITY LEVELS'), findsNothing);
    await tester.scrollUntilVisible(
      find.text('Salary & Payroll'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('AUTHORITY LEVELS'), findsNothing);
    expect(find.text('GM Admin Dashboard'), findsNothing);
    expect(find.text('Tentative Sheet Management'), findsNothing);
    expect(find.text('Salary & Payroll'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('CEO route rejects sessions without CEO role', (tester) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        initialRoute: AppRoutes.ceoDashboard,
        routes: AppRoutes.routes,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('DIRECTOR CONTROL CENTER'), findsNothing);
    expect(find.text('Employee ID or Email Address'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('validates malformed email addresses', (tester) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await _pumpLogin(tester);
    await tester.enterText(find.byType(TextFormField).first, 'bad@email');
    await tester.tap(find.text('Sign In'));
    await tester.pumpAndSettle();

    expect(find.text('Enter a valid email address.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('toggles password visibility and remember-me selection', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await _pumpLogin(tester);
    expect(
      tester.widget<EditableText>(find.byType(EditableText).last).obscureText,
      isTrue,
    );

    await tester.tap(find.byTooltip('Show password'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<EditableText>(find.byType(EditableText).last).obscureText,
      isFalse,
    );

    await tester.tap(find.byType(Checkbox));
    await tester.pumpAndSettle();
    expect(tester.widget<Checkbox>(find.byType(Checkbox)).value, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('opens password recovery without claiming a reset succeeded', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await _pumpLogin(tester);
    await tester.tap(find.text('Forgot Password?'));
    await tester.pumpAndSettle();
    expect(find.text('Reset your password'), findsOneWidget);

    await tester.enterText(
      find.byType(TextFormField).first,
      'employee@example.com',
    );
    await tester.tap(find.text('Send Reset Link'));
    await tester.pumpAndSettle();

    expect(
      find.text('Password recovery is not configured yet.'),
      findsOneWidget,
    );
    expect(
      find.text(
        'If an account exists for this email, reset instructions will be sent.',
      ),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('keeps login usable at responsive widths with keyboard open', (
    tester,
  ) async {
    for (final size in [
      const Size(320, 568),
      const Size(360, 640),
      const Size(393, 852),
      const Size(600, 960),
    ]) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      await _pumpLogin(tester);

      expect(
        tester.getCenter(find.byType(Image)).dx,
        closeTo(size.width / 2, 1),
      );
      expect(tester.takeException(), isNull);
    }

    tester.view.physicalSize = const Size(360, 640);
    await _pumpLogin(tester);
    final identifierField = find.byType(TextFormField).first;
    await tester.ensureVisible(identifierField);
    await tester.tap(identifierField);
    await tester.enterText(identifierField, 'employee@example.com');
    tester.view.viewInsets = const FakeViewPadding(bottom: 280);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byType(TextFormField).last);

    expect(tester.takeException(), isNull);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetViewInsets);
  });
}
