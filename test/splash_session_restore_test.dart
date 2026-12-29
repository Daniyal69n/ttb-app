import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opsdesk/core/routes/app_routes.dart';
import 'package:opsdesk/features/auth/models/auth_session.dart';
import 'package:opsdesk/features/auth/services/auth_service.dart';
import 'package:opsdesk/features/splash/screens/splash_screen.dart';

class _RestoringAuthService implements AuthService {
  const _RestoringAuthService(this.session);

  final AuthSession? session;

  @override
  Future<AuthSession?> getCurrentSession() async => session;

  @override
  Future<AuthSession> signIn({
    required String identifier,
    required String password,
    required bool rememberMe,
  }) => throw UnimplementedError();

  @override
  Future<void> sendPasswordResetEmail({required String email}) async {}

  @override
  Future<void> signOut() async {}
}

void main() {
  testWidgets('splash restores a saved session to the role dashboard', (
    tester,
  ) async {
    const session = AuthSession(
      user: AuthUser(
        id: 'employee-1',
        email: 'employee@example.test',
        role: UserRole.storeKeeper,
        profile: EmployeeProfile(photoUrl: 'test-photo'),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: const SplashScreen(authService: _RestoringAuthService(session)),
        routes: {
          AppRoutes.employeeDashboard: (_) =>
              const Scaffold(body: Text('Employee dashboard')),
        },
      ),
    );
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();

    expect(find.text('Employee dashboard'), findsOneWidget);
  });

  testWidgets('splash opens login when there is no saved session', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: const SplashScreen(authService: _RestoringAuthService(null)),
        routes: {
          AppRoutes.login: (_) => const Scaffold(body: Text('Login screen')),
        },
      ),
    );
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();

    expect(find.text('Login screen'), findsOneWidget);
  });
}
