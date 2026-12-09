import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:opsdesk/core/routes/app_routes.dart';
import 'package:opsdesk/core/theme/app_theme.dart';
import 'package:opsdesk/features/auth/screens/login_screen.dart';
import 'package:opsdesk/features/auth/screens/register_screen.dart';
import 'package:opsdesk/features/auth/services/api_registration_service.dart';
import 'package:opsdesk/features/auth/services/registration_service.dart';
import 'package:opsdesk/features/auth/utils/password_policy.dart';

Finder _field(String key) => find.descendant(
  of: find.byKey(ValueKey(key)),
  matching: find.byType(TextFormField),
);

Future<void> _pumpRegistration(WidgetTester tester) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.dark,
      home: const RegisterScreen(),
      routes: {AppRoutes.login: (_) => const LoginScreen()},
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _enter(WidgetTester tester, Finder field, String value) async {
  await tester.ensureVisible(field);
  await tester.enterText(field, value);
}

Future<void> _fillValidForm(
  WidgetTester tester, {
  String phone = '0312 3456789',
  String confirmPassword = 'TtbOps!2026',
}) async {
  await _enter(tester, _field('registration-full-name'), 'Test Employee');
  await _enter(tester, _field('registration-email'), 'employee@example.com');
  await _enter(tester, _field('registration-phone'), phone);
  await _enter(tester, _field('registration-cnic'), '1234567890123');
  await _enter(tester, _field('registration-password'), 'TtbOps!2026');
  await _enter(
    tester,
    _field('registration-confirm-password'),
    confirmPassword,
  );
}

void main() {
  test('password policy evaluates every rule independently', () {
    expect(PasswordPolicy.evaluate('Aa1!xxx').minimumLength, isFalse);
    expect(PasswordPolicy.evaluate('password1!').uppercase, isFalse);
    expect(PasswordPolicy.evaluate('PASSWORD1!').lowercase, isFalse);
    expect(PasswordPolicy.evaluate('Password!!').numeric, isFalse);
    expect(PasswordPolicy.evaluate('Password12').specialCharacter, isFalse);
    expect(PasswordPolicy.evaluate('Password1?').specialCharacter, isFalse);
    expect(PasswordPolicy.evaluate('Password1!').allSatisfied, isTrue);
    expect(
      PasswordPolicy.evaluate(
        'Password1!${List.filled(20, 'x').join()}',
      ).allSatisfied,
      isTrue,
    );
    expect(
      PasswordPolicy.evaluate(
        'Password1!${List.filled(21, 'x').join()}',
      ).maximumLength,
      isFalse,
    );
    expect(
      PasswordPolicy.validateRegistration(
        'Password1!${List.filled(21, 'x').join()}',
      ),
      'Password must be 8–30 characters and meet all requirements below.',
    );
  });

  testWidgets('login opens registration and Sign In returns to login', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: const LoginScreen(),
        routes: {AppRoutes.register: (_) => const RegisterScreen()},
      ),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Create Account'));
    await tester.tap(find.text('Create Account'));
    await tester.pumpAndSettle();
    expect(find.text('Create Your Account'), findsOneWidget);

    final signInButton = find.widgetWithText(TextButton, 'Sign In');
    await tester.ensureVisible(signInButton);
    await tester.tap(signInButton);
    await tester.pumpAndSettle();
    expect(find.text('Welcome Back!'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('validates required registration fields', (tester) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await _pumpRegistration(tester);
    await tester.ensureVisible(find.text('Create Account'));
    await tester.tap(find.text('Create Account'));
    await tester.pumpAndSettle();

    expect(find.text('Enter your full name.'), findsOneWidget);
    expect(find.text('Enter your email address.'), findsOneWidget);
    expect(find.text('Enter your phone number.'), findsOneWidget);
    expect(find.text('Enter your CNIC number.'), findsOneWidget);
    expect(find.text('Create a password.'), findsOneWidget);
    expect(find.text('Confirm your password.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('formats CNIC into five-seven-one digit groups', (tester) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await _pumpRegistration(tester);
    final cnicField = _field('registration-cnic');
    await _enter(tester, cnicField, '12345678901234');

    expect(
      tester.widget<TextFormField>(cnicField).controller!.text,
      '12345-6789012-3',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('rejects invalid Pakistani phone numbers', (tester) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await _pumpRegistration(tester);
    await _fillValidForm(tester, phone: '12345');
    await tester.ensureVisible(find.text('Create Account'));
    await tester.tap(find.text('Create Account'));
    await tester.pumpAndSettle();

    expect(find.text('Enter a valid Pakistani mobile number.'), findsOneWidget);
    expect(
      find.text('Employee registration is not configured yet.'),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('validates email format and password requirements', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await _pumpRegistration(tester);
    await _fillValidForm(tester);
    await _enter(tester, _field('registration-email'), 'invalid-email');
    await tester.ensureVisible(find.text('Create Account'));
    await tester.tap(find.text('Create Account'));
    await tester.pumpAndSettle();
    expect(find.text('Enter a valid email address.'), findsOneWidget);

    await _enter(tester, _field('registration-email'), 'employee@example.com');
    await _enter(tester, _field('registration-password'), 'weakpass');
    await _enter(tester, _field('registration-confirm-password'), 'weakpass');
    await tester.ensureVisible(find.text('Create Account'));
    await tester.tap(find.text('Create Account'));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Password must be 8–30 characters and meet all requirements below.',
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('updates password checklist as the password changes', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await _pumpRegistration(tester);
    final passwordField = _field('registration-password');
    expect(find.byKey(const ValueKey('password-rules-visible')), findsNothing);

    await _enter(tester, passwordField, 'a');
    await tester.pumpAndSettle();
    expect(find.text('8–30 characters'), findsOneWidget);
    expect(
      tester.widget<Text>(find.text('One uppercase letter (A–Z)')).maxLines,
      1,
    );

    expect(
      tester
          .widget<Icon>(
            find.byKey(const ValueKey('password-requirement-lowercase')),
          )
          .color,
      const Color(0xFF8FE3A0),
    );
    expect(
      tester
          .widget<Icon>(
            find.byKey(const ValueKey('password-requirement-uppercase')),
          )
          .color,
      isNot(const Color(0xFF8FE3A0)),
    );

    await _enter(tester, passwordField, 'Password1!');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('password-rules-visible')), findsNothing);

    await _enter(tester, passwordField, 'Password1');
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('password-rules-visible')),
      findsOneWidget,
    );

    await _enter(tester, passwordField, '');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('password-rules-visible')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('checks password confirmation and reports unconfigured service', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await _pumpRegistration(tester);
    await _fillValidForm(tester, confirmPassword: 'Different!123');
    await tester.ensureVisible(find.text('Create Account'));
    await tester.tap(find.text('Create Account'));
    await tester.pumpAndSettle();
    expect(find.text('Passwords do not match.'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await _enter(
      tester,
      _field('registration-confirm-password'),
      'TtbOps!2026',
    );
    await tester.ensureVisible(find.text('Create Account'));
    await tester.tap(find.text('Create Account'));
    await tester.pumpAndSettle();
    expect(
      find.text('Employee registration is not configured yet.'),
      findsOneWidget,
    );

    await _enter(tester, _field('registration-password'), 'TtbOps!2027');
    await tester.pump();
    expect(find.text('Passwords do not match.'), findsOneWidget);

    await _enter(
      tester,
      _field('registration-confirm-password'),
      'TtbOps!2027',
    );
    await tester.pump();
    expect(find.text('Passwords do not match.'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('toggles both password fields and handles small screens', (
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
      await _pumpRegistration(tester);
      expect(tester.takeException(), isNull);
      await tester.ensureVisible(_field('registration-confirm-password'));
      expect(tester.takeException(), isNull);
    }

    tester.view.physicalSize = const Size(360, 640);
    await _pumpRegistration(tester);
    final passwordField = _field('registration-password');
    await tester.ensureVisible(passwordField);
    await tester.enterText(passwordField, 'TtbOps!2026');
    await tester.tap(find.byTooltip('Show password'));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<EditableText>(
            find.descendant(
              of: passwordField,
              matching: find.byType(EditableText),
            ),
          )
          .obscureText,
      isFalse,
    );

    final confirmField = _field('registration-confirm-password');
    await tester.ensureVisible(confirmField);
    await tester.tap(find.byTooltip('Show confirm password'));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<EditableText>(
            find.descendant(
              of: confirmField,
              matching: find.byType(EditableText),
            ),
          )
          .obscureText,
      isFalse,
    );
    expect(tester.takeException(), isNull);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetViewInsets);
  });

  testWidgets('registration fields remain scrollable with the keyboard open', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetViewInsets);

    await _pumpRegistration(tester);
    final fullName = _field('registration-full-name');
    await tester.ensureVisible(fullName);
    await tester.tap(fullName);
    await tester.enterText(fullName, 'Test Employee');
    tester.view.viewInsets = const FakeViewPadding(bottom: 280);
    await tester.pumpAndSettle();
    await tester.ensureVisible(_field('registration-confirm-password'));

    expect(tester.takeException(), isNull);
  });

  test('maps registration API conflict codes without blaming email for phone or CNIC', () {
    expect(
      ApiRegistrationService.errorCodeForApiError(
        code: 'EMAIL_CONFLICT',
        message: 'An account with this email address already exists',
      ),
      RegistrationErrorCode.emailAlreadyRegistered,
    );
    expect(
      ApiRegistrationService.errorCodeForApiError(
        code: 'PHONE_CONFLICT',
        message: 'An account with this phone number already exists',
      ),
      RegistrationErrorCode.phoneAlreadyRegistered,
    );
    expect(
      ApiRegistrationService.errorCodeForApiError(
        code: 'CNIC_CONFLICT',
        message: 'An account with this CNIC already exists',
      ),
      RegistrationErrorCode.cnicAlreadyRegistered,
    );
    expect(
      ApiRegistrationService.errorCodeForApiError(
        code: 'CONFLICT',
        message: 'Email, phone or CNIC already exists',
      ),
      RegistrationErrorCode.unknown,
    );
  });
}
