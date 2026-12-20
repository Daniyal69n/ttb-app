import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:opsdesk/app.dart';
import 'package:opsdesk/features/auth/models/auth_session.dart';
import 'package:opsdesk/features/auth/services/auth_service.dart';

class _NoSessionAuthService implements AuthService {
  const _NoSessionAuthService();

  @override
  Future<AuthSession?> getCurrentSession() async => null;

  @override
  Future<AuthSession> signIn({
    required String identifier,
    required String password,
    required bool rememberMe,
  }) => throw UnimplementedError();

  @override
  Future<void> sendPasswordResetEmail({required String email}) =>
      throw UnimplementedError();

  @override
  Future<void> signOut() => throw UnimplementedError();
}

void main() {
  testWidgets('renders the TTB OpsDesk splash branding', (tester) async {
    await tester.pumpWidget(
      const TtbOpsDeskApp(authService: _NoSessionAuthService()),
    );
    await tester.pump(const Duration(milliseconds: 600));

    expect(find.text('TTB OpsDesk'), findsNothing);
    expect(find.text('Employee & Operations Management'), findsOneWidget);
    expect(find.text('INTEGRITY  |  QUALITY  |  COMMITMENT'), findsOneWidget);
    expect(find.text('POWERED BY DK TECHNOLOGIES'), findsOneWidget);
    expect(find.text('VERSION 1.0.0'), findsOneWidget);
    expect(find.byType(Image), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
  });

  testWidgets('shows splash for at least four seconds before login', (
    tester,
  ) async {
    await tester.pumpWidget(
      const TtbOpsDeskApp(authService: _NoSessionAuthService()),
    );

    expect(find.text('Employee & Operations Management'), findsOneWidget);
    expect(find.text('Welcome Back!'), findsNothing);

    await tester.pump(const Duration(milliseconds: 3999));
    expect(find.text('Employee & Operations Management'), findsOneWidget);
    expect(find.text('Welcome Back!'), findsNothing);

    await tester.pump(const Duration(milliseconds: 1));
    await tester.pumpAndSettle();

    expect(find.text('Welcome Back!'), findsOneWidget);
    expect(find.text('Employee & Operations Management'), findsNothing);
  });

  testWidgets('fits the splash branding on a compact screen', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      const TtbOpsDeskApp(authService: _NoSessionAuthService()),
    );
    await tester.pump(const Duration(milliseconds: 600));

    expect(find.text('Employee & Operations Management'), findsOneWidget);
    expect(find.text('TTB OpsDesk'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('centers splash content and footer at different widths', (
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

      await tester.pumpWidget(
        const TtbOpsDeskApp(authService: _NoSessionAuthService()),
      );
      await tester.pump(const Duration(milliseconds: 600));

      for (final finder in [
        find.byType(Image),
        find.text('Employee & Operations Management'),
        find.text('INTEGRITY  |  QUALITY  |  COMMITMENT'),
        find.byType(CircularProgressIndicator),
        find.text('POWERED BY DK TECHNOLOGIES'),
        find.text('VERSION 1.0.0'),
      ]) {
        expect(
          tester.getCenter(finder).dx,
          closeTo(size.width / 2, 1),
          reason: 'Expected $finder centered at width ${size.width}',
        );
      }

      final sloganTop = tester
          .getRect(find.text('INTEGRITY  |  QUALITY  |  COMMITMENT'))
          .top;
      final poweredTop = tester
          .getRect(find.text('POWERED BY DK TECHNOLOGIES'))
          .top;
      final versionTop = tester.getRect(find.text('VERSION 1.0.0')).top;
      expect(sloganTop, lessThan(poweredTop));
      expect(poweredTop, lessThan(versionTop));

      final footerBottom = tester.getRect(find.text('VERSION 1.0.0')).bottom;
      expect(footerBottom, lessThan(size.height));
      expect(tester.takeException(), isNull);
    }

    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  });
}
