import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:opsdesk/core/routes/app_routes.dart';
import 'package:opsdesk/core/theme/app_theme.dart';
import 'package:opsdesk/features/auth/models/auth_session.dart';
import 'package:opsdesk/features/dashboard/screens/ceo_super_admin_dashboard_screen.dart';
import 'package:opsdesk/features/dashboard/screens/gm_admin_dashboard_screen.dart';
import 'package:opsdesk/features/dashboard/screens/store_management_screen.dart';
import 'package:opsdesk/features/dashboard/services/store_preview_data.dart';

AuthSession _session(UserRole role) => AuthSession(
  user: AuthUser(
    id: 'store-test-user',
    email: 'store@test.invalid',
    displayName: 'Test Store User',
    role: role,
  ),
);

void main() {
  test(
    'stock issue and partial good/damaged returns keep balances correct',
    () {
      final data = StorePreviewData();
      final actor = _session(UserRole.storeKeeper).user;
      final item = data.items.firstWhere((item) => item.name == 'Hand Carts');

      data.issue(
        item: item,
        employee: data.employees.first,
        quantity: 2,
        expectedReturnDate: null,
        purpose: 'Site work',
        actor: actor,
        issueDate: DateTime(2026, 12, 5),
      );
      final issue = data.issues.first;
      expect(item.available, 3);
      expect(item.issued, 2);

      data.receiveReturn(
        issue: issue,
        quantity: 1,
        condition: StoreItemCondition.good,
        notes: '',
        actor: actor,
      );
      expect(issue.outstanding, 1);
      expect(item.available, 4);
      expect(item.issued, 1);

      data.receiveReturn(
        issue: issue,
        quantity: 1,
        condition: StoreItemCondition.damaged,
        notes: 'Broken handle',
        actor: actor,
      );
      expect(issue.outstanding, 0);
      expect(item.available, 4);
      expect(item.issued, 0);
      expect(item.writtenOff, 1);
      expect(data.activities.first.role, 'Store Keeper');
      expect(data.activities.first.employeeName, 'Ahmed Khan');
    },
  );

  testWidgets('Store Keeper session opens isolated store navigation', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: StoreManagementScreen(session: _session(UserRole.storeKeeper)),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Store'), findsOneWidget);
    expect(find.text('Attendance Review'), findsNothing);
    await tester.tap(find.byTooltip('Open navigation menu'));
    await tester.pumpAndSettle();
    expect(find.text('Pending Returns'), findsWidgets);
    expect(find.text('Employee-wise Items'), findsOneWidget);
    expect(find.text('Leave Approvals'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('recording a return closes the dialog without lifecycle errors', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: StoreManagementScreen(session: _session(UserRole.storeKeeper)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Returns').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Receive Return').first);
    await tester.pumpAndSettle();

    expect(find.text('Receive Item Return'), findsOneWidget);
    await tester.tap(find.text('Record Return'));
    await tester.pumpAndSettle();

    expect(find.text('Receive Item Return'), findsNothing);
    expect(find.textContaining('Return preview recorded'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('CEO can open the same Store Management interface', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: CeoSuperAdminDashboardScreen(
          session: _session(UserRole.ceoSuperAdmin),
        ),
        routes: {
          AppRoutes.storeManagement: (context) => StoreManagementScreen(
            session: ModalRoute.of(context)!.settings.arguments! as AuthSession,
          ),
        },
      ),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Store Management'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Store Management'));
    await tester.pumpAndSettle();

    expect(find.text('Store Management'), findsOneWidget);
    expect(find.text('Total Items'), findsOneWidget);
    expect(find.text('Quick Actions'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('CEO can open the same inventory from Office Inventory', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: CeoSuperAdminDashboardScreen(
          session: _session(UserRole.ceoSuperAdmin),
        ),
        routes: {
          AppRoutes.storeManagement: (context) => StoreManagementScreen(
            session: ModalRoute.of(context)!.settings.arguments! as AuthSession,
          ),
        },
      ),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Office Inventory'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Office Inventory'));
    await tester.pumpAndSettle();

    expect(find.text('Store Management'), findsOneWidget);
    expect(find.text('Total Items'), findsOneWidget);
    expect(find.text('Quick Actions'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('GM dashboard hides store duty until the CEO grants it', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: GmAdminDashboardScreen(
          session: _session(UserRole.gmAdministrator),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('No duties assigned'), findsOneWidget);
    expect(find.text('Store Management'), findsNothing);
    expect(find.text('Office Inventory'), findsNothing);
    expect(find.text('Account Approval Requests'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('GM sees Office Inventory after the Director grants it', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: GmAdminDashboardScreen(
          session: AuthSession(
            user: AuthUser(
              id: 'gm-office-inventory',
              email: 'gm@test.invalid',
              displayName: 'Test GM',
              role: UserRole.gmAdministrator,
              authorities: const {'officeInventory'},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Office Inventory'), findsNothing);
    await tester.tap(find.byTooltip('Show duties'));
    await tester.pumpAndSettle();

    expect(find.text('Office Inventory'), findsOneWidget);
    expect(find.text('Store Management'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
