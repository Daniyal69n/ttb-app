import 'package:flutter/material.dart';

import '../../features/auth/models/auth_session.dart';
import '../../features/auth/screens/forgot_password_screen.dart';
import '../../features/auth/screens/login_screen.dart';
import '../../features/auth/screens/register_screen.dart';
import '../../features/auth/screens/security_approval_dashboard_screen.dart';
import '../../features/auth/services/auth_service.dart';
import '../../features/auth/services/api_auth_service.dart';
import '../../features/auth/services/api_registration_service.dart';
import '../../features/auth/services/api_security_approval_service.dart';
import '../../features/auth/services/security_approval_service.dart';
import '../../features/dashboard/screens/employee_dashboard_screen.dart';
import '../../features/dashboard/screens/admin_tentative_sheet_screen.dart';
import '../../features/dashboard/screens/staff_attendance_screen.dart';
import '../../features/dashboard/screens/ceo_super_admin_dashboard_screen.dart';
import '../../features/dashboard/screens/gm_admin_dashboard_screen.dart';
import '../../features/dashboard/screens/leave_management_screen.dart';
import '../../features/dashboard/screens/store_management_screen.dart';
import '../../features/dashboard/services/leave_management_service.dart';
import '../../features/dashboard/services/tentative_sheet_service.dart';
import '../../features/splash/screens/splash_screen.dart';

abstract final class AppRoutes {
  static const splash = '/';
  static const login = '/login';
  static const forgotPassword = '/forgot-password';
  static const register = '/register';
  static const employeeDashboard = '/employee-dashboard';
  static const adminDashboard = '/admin-dashboard';
  static const gmAdminDashboard = '/gm-admin-dashboard';
  static const ceoDashboard = '/ceo-dashboard';
  static const leaveManagement = '/leave-management';
  static const storeManagement = '/store-management';
  static const staffAttendance = '/staff-attendance';
  static const securityApprovals = '/security-approvals';

  static const AuthService _authService = ApiAuthService();
  static final SecurityApprovalService _securityApprovalService =
      const ApiSecurityApprovalService();
  static const _registrationService = ApiRegistrationService();
  static const TentativeSheetService _tentativeSheetService =
      UnconfiguredTentativeSheetService();

  static Widget _securityGate(
    AuthSession session,
    String route,
    Widget child,
  ) => child;

  static final routes = <String, WidgetBuilder>{
    splash: (_) => const SplashScreen(),
    login: (_) => LoginScreen(authService: _authService),
    forgotPassword: (_) => ForgotPasswordScreen(authService: _authService),
    register: (_) => RegisterScreen(registrationService: _registrationService),
    employeeDashboard: (context) {
      final session = ModalRoute.of(context)?.settings.arguments;
      if (session is! AuthSession ||
          (session.user.role != UserRole.employee &&
              session.user.role != UserRole.manager)) {
        return LoginScreen(authService: _authService);
      }
      return _securityGate(
        session,
        employeeDashboard,
        EmployeeDashboardScreen(
          session: session,
          dailySheetService: _tentativeSheetService,
        ),
      );
    },
    adminDashboard: (context) {
      final session = ModalRoute.of(context)?.settings.arguments;
      if (session is! AuthSession ||
          session.user.role != UserRole.administrator) {
        return LoginScreen(authService: _authService);
      }
      return _securityGate(
        session,
        adminDashboard,
        AdminDashboardScreen(
          session: session,
          sheetService: _tentativeSheetService,
        ),
      );
    },
    gmAdminDashboard: (context) {
      final session = ModalRoute.of(context)?.settings.arguments;
      if (session is! AuthSession ||
          session.user.role != UserRole.gmAdministrator) {
        return LoginScreen(authService: _authService);
      }
      return _securityGate(
        session,
        gmAdminDashboard,
        GmAdminDashboardScreen(
          session: session,
          leaveService: const UnconfiguredLeaveManagementService(),
        ),
      );
    },
    ceoDashboard: (context) {
      final session = ModalRoute.of(context)?.settings.arguments;
      if (session is! AuthSession ||
          session.user.role != UserRole.ceoSuperAdmin) {
        return LoginScreen(authService: _authService);
      }
      return _securityGate(
        session,
        ceoDashboard,
        CeoSuperAdminDashboardScreen(session: session),
      );
    },
    storeManagement: (context) {
      final session = ModalRoute.of(context)?.settings.arguments;
      if (session is! AuthSession ||
          (session.user.role != UserRole.ceoSuperAdmin &&
              session.user.role != UserRole.gmAdministrator &&
              session.user.role != UserRole.storeKeeper)) {
        return LoginScreen(authService: _authService);
      }
      return _securityGate(
        session,
        storeManagement,
        StoreManagementScreen(session: session),
      );
    },
    staffAttendance: (context) {
      final session = ModalRoute.of(context)?.settings.arguments;
      if (session is! AuthSession ||
          !{
            UserRole.gmAdministrator,
            UserRole.administrator,
            UserRole.storeKeeper,
          }.contains(session.user.role)) {
        return LoginScreen(authService: _authService);
      }
      return _securityGate(
        session,
        staffAttendance,
        StaffAttendanceScreen(session: session),
      );
    },
    leaveManagement: (context) {
      final session = ModalRoute.of(context)?.settings.arguments;
      if (session is! AuthSession ||
          !{
            UserRole.employee,
            UserRole.manager,
            UserRole.gmAdministrator,
            UserRole.ceoSuperAdmin,
          }.contains(session.user.role)) {
        return LoginScreen(authService: _authService);
      }
      return _securityGate(
        session,
        leaveManagement,
        LeaveManagementScreen(session: session, showBackButton: true),
      );
    },
    securityApprovals: (context) {
      final arguments = ModalRoute.of(context)?.settings.arguments;
      final session = arguments is SecurityApprovalRouteArguments
          ? arguments.session
          : arguments;
      final initialTab = arguments is SecurityApprovalRouteArguments
          ? arguments.initialTab
          : SecurityApprovalTab.accounts;
      if (session is! AuthSession ||
          !{
            UserRole.gmAdministrator,
            UserRole.ceoSuperAdmin,
          }.contains(session.user.role)) {
        return LoginScreen(authService: _authService);
      }
      return _securityGate(
        session,
        securityApprovals,
        SecurityApprovalDashboardScreen(
          session: session,
          securityService: _securityApprovalService,
          initialTab: initialTab,
        ),
      );
    },
  };
}
