import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:opsdesk/core/routes/app_routes.dart';
import 'package:opsdesk/core/theme/app_theme.dart';
import 'package:opsdesk/features/auth/models/auth_session.dart';
import 'package:opsdesk/features/dashboard/screens/ceo_super_admin_dashboard_screen.dart';

void main() {
  testWidgets('dashboard reports the configured API endpoint type', (
    tester,
  ) async {
    final session = AuthSession(
      user: const AuthUser(
        id: 'ceo-id',
        email: 'ceo@example.test',
        role: UserRole.ceoSuperAdmin,
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: CeoSuperAdminDashboardScreen(session: session),
      ),
    );

    final apiUrl = Uri.parse(
      const String.fromEnvironment(
        'API_BASE_URL',
        defaultValue: 'http://10.0.2.2:5000',
      ),
    );
    expect(
      find.text(
        apiUrl.scheme == 'https'
            ? 'HTTPS API endpoint configured'
            : 'Development API endpoint',
      ),
      findsOneWidget,
    );
  });

  testWidgets('Director picture shows a pencil edit button', (tester) async {
    final session = AuthSession(
      user: const AuthUser(
        id: 'ceo-id',
        email: 'ceo@example.test',
        role: UserRole.ceoSuperAdmin,
        displayName: 'Touqeer Irshad',
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: CeoSuperAdminDashboardScreen(session: session),
      ),
    );

    expect(find.byKey(const ValueKey('director-edit-profile')), findsOneWidget);
    expect(find.byIcon(Icons.edit_rounded), findsOneWidget);
  });

  testWidgets('CEO dashboard exposes salary and payroll management', (
    tester,
  ) async {
    final session = AuthSession(
      user: const AuthUser(
        id: 'ceo-id',
        email: 'ceo@example.test',
        role: UserRole.ceoSuperAdmin,
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: CeoSuperAdminDashboardScreen(session: session),
      ),
    );

    await tester.scrollUntilVisible(
      find.text('Salary & Payroll'),
      500,
      scrollable: find.byType(Scrollable).first,
    );

    expect(find.text('Salary & Payroll'), findsOneWidget);
  });

  testWidgets('Employee Registrations opens account approval requests', (
    tester,
  ) async {
    final session = AuthSession(
      user: const AuthUser(
        id: 'ceo-id',
        email: 'ceo@example.test',
        role: UserRole.ceoSuperAdmin,
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        routes: {
          AppRoutes.securityApprovals: (_) => const Scaffold(
            body: Center(child: Text('Account approvals opened')),
          ),
        },
        home: CeoSuperAdminDashboardScreen(session: session),
      ),
    );

    await tester.tap(find.text('Employee Registrations'));
    await tester.pumpAndSettle();

    expect(find.text('Account approvals opened'), findsOneWidget);
  });

  testWidgets('company controls open the existing audit log route', (
    tester,
  ) async {
    final session = AuthSession(
      user: const AuthUser(
        id: 'ceo-id',
        email: 'ceo@example.test',
        role: UserRole.ceoSuperAdmin,
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        routes: {
          AppRoutes.securityApprovals: (_) => const Scaffold(
            body: Center(child: Text('Company audit log opened')),
          ),
        },
        home: CeoSuperAdminDashboardScreen(session: session),
      ),
    );

    await tester.scrollUntilVisible(
      find.text('Audit Log & Company Settings'),
      500,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Audit Log & Company Settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open Audit Log'));
    await tester.pumpAndSettle();

    expect(find.text('Company audit log opened'), findsOneWidget);
  });
}
