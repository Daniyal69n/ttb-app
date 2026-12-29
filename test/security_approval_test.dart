import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:opsdesk/core/theme/app_theme.dart';
import 'package:opsdesk/features/auth/models/auth_session.dart';
import 'package:opsdesk/features/auth/models/employee_registration_profile.dart';
import 'package:opsdesk/features/auth/models/security_approval.dart';
import 'package:opsdesk/features/auth/screens/register_screen.dart';
import 'package:opsdesk/features/auth/screens/security_access_status_screen.dart';
import 'package:opsdesk/features/auth/screens/security_approval_dashboard_screen.dart';
import 'package:opsdesk/features/auth/screens/security_approval_route_gate.dart';
import 'package:opsdesk/features/auth/services/preview_security_approval_service.dart';
import 'package:opsdesk/features/auth/services/preview_registration_service.dart';
import 'package:opsdesk/features/auth/services/security_approval_service.dart';

AuthUser _user(
  UserRole role,
  String id, {
  Set<String> authorities = const {},
}) => AuthUser(
  id: id,
  email: '$id@example.test',
  displayName: id,
  role: role,
  authorities: authorities,
);

AuthSession _session(
  UserRole role,
  String id, {
  Set<String> authorities = const {},
}) => AuthSession(user: _user(role, id, authorities: authorities));

EmployeeRegistrationProfile _profile({
  UserRole role = UserRole.employee,
  String name = 'New Preview User',
}) => EmployeeRegistrationProfile(
  fullName: name,
  email: '${name.toLowerCase().replaceAll(' ', '.')}@example.test',
  phoneNumber: '+923001234567',
  cnicDigits: '1234512345671',
  role: role,
);

void main() {
  test(
    'account approval hierarchy hides GM requests and finalizes once',
    () async {
      final service = PreviewSecurityApprovalService();
      final gm = _user(UserRole.gmAdministrator, 'preview-gm-104');
      final ceo = _user(UserRole.ceoSuperAdmin, 'preview-ceo-approver');
      final gmVisible = await service.accountRequestsFor(gm);
      final allRequests = await service.accountRequestsFor(ceo);

      expect(
        gmVisible.map((request) => request.role),
        isNot(contains(UserRole.gmAdministrator)),
      );
      expect(
        allRequests.any((request) => request.role == UserRole.gmAdministrator),
        isTrue,
      );
      for (final role in [
        UserRole.employee,
        UserRole.administrator,
        UserRole.storeKeeper,
      ]) {
        final request = gmVisible.firstWhere((item) => item.role == role);
        expect(
          await service.decideAccountRequest(
            requestId: request.id,
            actor: _user(UserRole.gmAdministrator, 'gm-approver'),
            approve: true,
          ),
          isTrue,
        );
      }

      final ownRequest = allRequests.singleWhere(
        (request) => request.userId == gm.id,
      );
      expect(
        await service.decideAccountRequest(
          requestId: ownRequest.id,
          actor: gm,
          approve: true,
        ),
        isFalse,
      );
      expect(
        await service.decideAccountRequest(
          requestId: ownRequest.id,
          actor: ceo,
          approve: true,
        ),
        isTrue,
      );
      expect(
        await service.decideAccountRequest(
          requestId: ownRequest.id,
          actor: gm,
          approve: false,
          reason: 'Conflicting decision',
        ),
        isFalse,
      );
    },
  );

  test('CEO cannot be publicly registered', () async {
    final service = PreviewSecurityApprovalService();
    await expectLater(
      service.submitAccountRegistration(_profile(role: UserRole.ceoSuperAdmin)),
      throwsA(isA<SecurityApprovalException>()),
    );
  });

  test(
    'replacement keeps old device active until approval, then revokes it',
    () async {
      final service = PreviewSecurityApprovalService();
      final ceo = _user(UserRole.ceoSuperAdmin, 'device-test-ceo');
      final gm = _user(UserRole.gmAdministrator, 'device-test-gm');
      final requests = await service.deviceRequestsFor(ceo);
      final request = requests.singleWhere(
        (item) => item.role == UserRole.employee && item.isReplacement,
      );
      final previous = request.previousDevice!;

      expect(
        (await service.verifyAccess(
          user: _user(request.role, request.userId),
          deviceRegistrationId: previous.registrationId,
        )).status,
        SecurityGateStatus.approved,
      );
      expect(
        (await service.verifyAccess(
          user: _user(request.role, request.userId),
          deviceRegistrationId: request.device.registrationId,
        )).status,
        SecurityGateStatus.devicePending,
      );

      expect(
        await service.decideDeviceRequest(
          requestId: request.id,
          actor: gm,
          approve: true,
        ),
        isTrue,
      );
      expect(previous.status, RegisteredDeviceStatus.revoked);
      expect(
        (await service.verifyAccess(
          user: _user(request.role, request.userId),
          deviceRegistrationId: previous.registrationId,
        )).status,
        SecurityGateStatus.deviceRevoked,
      );
      expect(
        (await service.verifyAccess(
          user: _user(request.role, request.userId),
          deviceRegistrationId: request.device.registrationId,
        )).status,
        SecurityGateStatus.approved,
      );
    },
  );

  test('GM cannot view or approve GM device binding requests', () async {
    final service = PreviewSecurityApprovalService();
    final gm = _user(UserRole.gmAdministrator, 'device-test-gm-approver');
    final ceo = _user(UserRole.ceoSuperAdmin, 'device-test-ceo-approver');
    final gmRequests = await service.deviceRequestsFor(gm);
    final allRequests = await service.deviceRequestsFor(ceo);

    expect(
      gmRequests.any((request) => request.role == UserRole.gmAdministrator),
      isFalse,
    );
    final request = allRequests.singleWhere(
      (item) => item.role == UserRole.gmAdministrator,
    );
    expect(
      await service.decideDeviceRequest(
        requestId: request.id,
        actor: gm,
        approve: true,
      ),
      isFalse,
    );
    expect(
      await service.decideDeviceRequest(
        requestId: request.id,
        actor: ceo,
        approve: true,
      ),
      isTrue,
    );
  });

  test('GM cannot approve their own device replacement', () async {
    final service = PreviewSecurityApprovalService();
    final gm = _user(UserRole.gmAdministrator, 'debug-demo-gm-admin');
    final request = await service.submitDeviceBinding(
      user: gm,
      device: const DeviceIdentity(
        registrationId: 'gm-self-replacement-device',
        model: 'Preview GM replacement handset',
        androidVersion: 'Android 16',
      ),
    );

    expect(
      await service.decideDeviceRequest(
        requestId: request.id,
        actor: gm,
        approve: true,
      ),
      isFalse,
    );
    expect(
      await service.decideDeviceRequest(
        requestId: request.id,
        actor: _user(UserRole.ceoSuperAdmin, 'ceo-device-reviewer'),
        approve: true,
      ),
      isTrue,
    );
  });

  test('CEO additional-device approval keeps existing CEO devices active', () async {
    final service = PreviewSecurityApprovalService();
    final ceo = _user(UserRole.ceoSuperAdmin, 'debug-demo-ceo');
    final originalDevices = await service.activeDevicesFor(ceo);
    final request = await service.submitDeviceBinding(
      user: ceo,
      device: const DeviceIdentity(
        registrationId: 'ceo-additional-device',
        model: 'CEO laptop browser',
        androidVersion: 'web',
      ),
    );

    expect(request.isAdditional, isTrue);
    expect(request.previousDevice, isNull);
    expect(
      await service.decideDeviceRequest(
        requestId: request.id,
        actor: ceo,
        approve: true,
      ),
      isTrue,
    );
    expect(
      originalDevices.single.status,
      RegisteredDeviceStatus.active,
    );
    expect((await service.activeDevicesFor(ceo)).length, 2);
  });

  testWidgets('CEO can see actions for their own pending device request', (
    tester,
  ) async {
    final service = PreviewSecurityApprovalService();
    final ceo = _user(UserRole.ceoSuperAdmin, 'debug-demo-ceo');
    final request = await service.submitDeviceBinding(
      user: ceo,
      device: const DeviceIdentity(
        registrationId: 'ceo-dashboard-browser',
        model: 'CEO laptop browser',
        androidVersion: 'web',
      ),
    );
    final visibleRequests = await service.deviceRequestsFor(ceo);
    expect(visibleRequests, contains(request));

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: SecurityApprovalDashboardScreen(
          session: _session(UserRole.ceoSuperAdmin, 'debug-demo-ceo'),
          securityService: service,
          initialTab: SecurityApprovalTab.devices,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(ListView), findsOneWidget);
    for (var attempt = 0;
        attempt < 8 &&
            find.textContaining('Additional Director device').evaluate().isEmpty;
        attempt++) {
      await tester.drag(find.byType(ListView), const Offset(0, -300));
      await tester.pumpAndSettle();
    }
    expect(find.textContaining('Additional Director device'), findsOneWidget);
    final ownRequestCard = find.ancestor(
      of: find.textContaining('Additional Director device'),
      matching: find.byType(Card),
    );
    expect(
      find.descendant(
        of: ownRequestCard,
        matching: find.text('Approve Device'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(of: ownRequestCard, matching: find.text('Reject')),
      findsOneWidget,
    );
    await tester.tap(
      find.descendant(
        of: ownRequestCard,
        matching: find.text('Approve Device'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Approve request?'), findsOneWidget);
    await tester.tap(find.text('Approve'));
    await tester.pumpAndSettle();
    expect((await service.activeDevicesFor(ceo)).length, 2);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('public registration is employee-only', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: RegisterScreen(
          registrationService: PreviewRegistrationService(
            PreviewSecurityApprovalService(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('registration-role')), findsNothing);
    expect(find.text('Account Role'), findsNothing);
    expect(find.text('CEO Super Admin'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('pending account is blocked from the protected dashboard', (
    tester,
  ) async {
    final service = PreviewSecurityApprovalService();
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: SecurityApprovalRouteGate(
          session: _session(UserRole.employee, 'preview-employee-101'),
          targetRoute: '/protected',
          securityService: service,
          deviceIdentityProvider: const PreviewDeviceIdentityProvider(),
          child: const Scaffold(body: Text('Protected Dashboard')),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Account Approval Pending'), findsWidgets);
    expect(find.text('Protected Dashboard'), findsNothing);
  });

  testWidgets('unregistered device gets pending screen after request', (
    tester,
  ) async {
    final service = PreviewSecurityApprovalService();
    final request = await service.submitAccountRegistration(_profile());
    final ceo = _user(UserRole.ceoSuperAdmin, 'device-request-ceo');
    final accountRequest = (await service.accountRequestsFor(
      ceo,
    )).singleWhere((item) => item.id == request.id);
    await service.decideAccountRequest(
      requestId: accountRequest.id,
      actor: ceo,
      approve: true,
    );
    final employee = AuthUser(
      id: accountRequest.userId,
      email: '${accountRequest.userId}@example.test',
      displayName: accountRequest.fullName,
      role: accountRequest.role,
    );
    const identityProvider = PreviewDeviceIdentityProvider(
      registrationId: 'fresh-preview-device',
      model: 'Preview test handset',
      androidVersion: 'Android 16',
    );
    final gate = await service.verifyAccess(
      user: employee,
      deviceRegistrationId: 'fresh-preview-device',
    );
    expect(gate.status, SecurityGateStatus.deviceUnregistered);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: SecurityAccessStatusScreen(
          session: AuthSession(user: employee),
          result: gate,
          securityService: service,
          deviceIdentityProvider: identityProvider,
          onAccessGranted: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Register This Device'));
    await tester.pumpAndSettle();

    expect(find.text('Device Binding Pending'), findsOneWidget);
    expect(find.text('Awaiting Approval'), findsWidgets);
    expect(find.text('New Preview User'), findsOneWidget);
    expect(find.text('Preview test handset'), findsOneWidget);
    expect(find.text('Device Binding Pending – Contact Admin'), findsOneWidget);
    expect(find.text('Protected'), findsNothing);
  });

  testWidgets('GM security dashboard excludes GM device requests', (
    tester,
  ) async {
    final service = PreviewSecurityApprovalService();
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: SecurityApprovalDashboardScreen(
          session: _session(
            UserRole.gmAdministrator,
            'test-gm-dashboard',
            authorities: const {'deviceBinding'},
          ),
          securityService: service,
          initialTab: SecurityApprovalTab.devices,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Preview Employee 201'), findsOneWidget);
    expect(find.text('Preview GM Admin 204'), findsNothing);
    expect(
      find.textContaining('Requests and decisions are verified'),
      findsOneWidget,
    );
  });

  testWidgets('live CEO device request allows CEO approval and hides preview tag', (
    tester,
  ) async {
    final liveCeoRequest = DeviceBindingRequest(
      id: 'req-ceo-1',
      userId: 'ceo-user-1',
      employeeId: 'ceo-user-1',
      fullName: 'Touqeer Irshad',
      role: UserRole.ceoSuperAdmin,
      device: const DeviceIdentity(
        registrationId: 'dev-mobile-1',
        model: 'TTB OpsDesk android',
        androidVersion: 'android',
        isPreview: false,
      ),
      requestedAt: DateTime(2026, 12, 7, 13, 45),
      requestType: 'Initial',
      isPreview: false,
    );
    final service = _FakeCeoLiveApprovalService(liveCeoRequest);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: SecurityApprovalDashboardScreen(
          session: _session(UserRole.ceoSuperAdmin, 'ceo-user-1'),
          securityService: service,
          initialTab: SecurityApprovalTab.devices,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Touqeer Irshad'), findsOneWidget);
    expect(find.text('PREVIEW DATA'), findsNothing);
    expect(find.text('Approve Device'), findsOneWidget);
    expect(find.text('Reject'), findsOneWidget);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: SecurityApprovalDashboardScreen(
          session: _session(
            UserRole.gmAdministrator,
            'gm-user-1',
            authorities: const {'deviceBinding'},
          ),
          securityService: service,
          initialTab: SecurityApprovalTab.devices,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Approve Device'), findsNothing);
    expect(
      find.textContaining('Only the Director, logged in on an active Director device'),
      findsOneWidget,
    );
  });
}

class _FakeCeoLiveApprovalService implements SecurityApprovalService {
  _FakeCeoLiveApprovalService(this.request);

  final DeviceBindingRequest request;

  @override
  Future<List<AccountApprovalRequest>> accountRequestsFor(AuthUser actor) async =>
      const [];

  @override
  Future<List<RegisteredDevice>> activeDevicesFor(AuthUser actor) async =>
      const [];

  @override
  Future<List<SecurityAuditEntry>> auditLogFor(AuthUser actor) async =>
      const [];

  @override
  Future<bool> decideAccountRequest({
    required String requestId,
    required AuthUser actor,
    required bool approve,
    String? reason,
  }) async => false;

  @override
  Future<bool> decideDeviceRequest({
    required String requestId,
    required AuthUser actor,
    required bool approve,
    String? reason,
  }) async => true;

  @override
  Future<List<DeviceBindingRequest>> deviceRequestsFor(AuthUser actor) async =>
      [request];

  @override
  Future<void> recordFailedLogin({
    required String identifier,
    required String reason,
  }) async {}

  @override
  Future<void> revokeDevice({
    required String deviceId,
    required AuthUser actor,
  }) async {}

  @override
  Future<AccountApprovalRequest> submitAccountRegistration(
    EmployeeRegistrationProfile profile,
  ) => throw UnimplementedError();

  @override
  Future<DeviceBindingRequest> submitDeviceBinding({
    required AuthUser user,
    required DeviceIdentity device,
  }) => throw UnimplementedError();

  @override
  Future<SecurityGateResult> verifyAccess({
    required AuthUser user,
    required String deviceRegistrationId,
  }) async => const SecurityGateResult(status: SecurityGateStatus.approved);
}
