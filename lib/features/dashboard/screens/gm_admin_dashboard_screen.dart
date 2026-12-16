import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/routes/app_routes.dart';
import '../../auth/screens/security_approval_dashboard_screen.dart';
import '../../auth/models/auth_session.dart';
import '../models/leave_management_data.dart';
import '../services/leave_management_service.dart';
import '../services/company_records_export.dart';
import 'attendance_oversight_screen.dart';
import 'late_check_in_approvals_screen.dart';
import 'leave_governance_screen.dart' show LeaveGovernanceScope;
import 'leave_management_screen.dart';
import '../widgets/notification_popup_host.dart';
import '../widgets/extra_duties_card.dart';
import '../widgets/open_session_location_keeper.dart';

class GmAdminDashboardScreen extends StatelessWidget {
  const GmAdminDashboardScreen({
    super.key,
    required this.session,
    this.leaveService = const UnconfiguredLeaveManagementService(),
  });

  final AuthSession session;
  final LeaveManagementService leaveService;

  @override
  Widget build(BuildContext context) {
    if (session.user.role != UserRole.gmAdministrator) {
      return const Scaffold(
        backgroundColor: AppColors.black,
        body: Center(
          child: Text(
            'GM Admin access is required.',
            style: TextStyle(color: AppColors.white),
          ),
        ),
      );
    }

    return OpenSessionLocationKeeper(
      child: NotificationPopupHost(
      child: Scaffold(
      backgroundColor: AppColors.black,
      appBar: AppBar(
        title: const Text('GM Admin Dashboard'),
        backgroundColor: AppColors.darkSurface,
        actions: [
          NotificationBellButton(
            onPressed: () => Navigator.of(
              context,
            ).pushNamed(AppRoutes.notifications, arguments: session),
          ),
          IconButton(
            tooltip: 'Sign out',
            onPressed: () => Navigator.of(
              context,
            ).pushNamedAndRemoveUntil('/login', (_) => false),
            icon: const Icon(Icons.logout_rounded),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          Text(
            'Welcome, ${session.user.displayName ?? 'GM Admin'}',
            style: const TextStyle(
              color: AppColors.white,
              fontSize: 22,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Review leave requests and attendance records.',
            style: TextStyle(color: AppColors.white.withValues(alpha: 0.62)),
          ),
          const SizedBox(height: 20),
          ExtraDutiesCard(session: session),
          _GmFeatureCard(
            icon: Icons.inventory_2_outlined,
            title: 'Store Management',
            subtitle: 'Inventory, stock movements, returns, and register',
            onTap: () => Navigator.of(
              context,
            ).pushNamed(AppRoutes.storeManagement, arguments: session),
          ),
          const SizedBox(height: 12),
          _GmFeatureCard(
            icon: Icons.assignment_outlined,
            title: 'Daily Work Reports',
            subtitle: 'Submit your report and review assigned staff reports',
            onTap: () => Navigator.of(
              context,
            ).pushNamed(AppRoutes.dailyWorkReports, arguments: session),
          ),
          const SizedBox(height: 12),
          _GmFeatureCard(
            icon: Icons.receipt_long_outlined,
            title: 'Expense Claims',
            subtitle: 'Review employee receipts and claim decisions',
            onTap: () => Navigator.of(
              context,
            ).pushNamed(AppRoutes.expenseManagement, arguments: session),
          ),
          const SizedBox(height: 12),
          _GmFeatureCard(
            icon: Icons.notifications_none_rounded,
            title: 'Notifications',
            subtitle: 'Review account, leave, and device updates',
            onTap: () => Navigator.of(
              context,
            ).pushNamed(AppRoutes.notifications, arguments: session),
          ),
          const SizedBox(height: 12),
          for (final item in _securityItems) ...[
            _GmFeatureCard(
              icon: item.icon,
              title: item.title,
              subtitle: item.subtitle,
              onTap: () => Navigator.of(context).pushNamed(
                AppRoutes.securityApprovals,
                arguments: SecurityApprovalRouteArguments(
                  session: session,
                  initialTab: item.tab,
                ),
              ),
            ),
            const SizedBox(height: 12),
          ],
          _GmFeatureCard(
            icon: Icons.schedule_outlined,
            title: 'Late Check-in Approvals',
            subtitle: 'Approve or reject check-ins after 11:00 AM',
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => LateCheckInApprovalsScreen(session: session),
              ),
            ),
          ),
          const SizedBox(height: 12),
          _GmFeatureCard(
            icon: Icons.calendar_month_outlined,
            title: 'Monthly Attendance Sheet',
            subtitle: 'Download everyone, admins only, or selected people',
            onTap: () => downloadAttendanceSheet(context),
          ),
          const SizedBox(height: 12),
          _GmFeatureCard(
            icon: Icons.table_view_outlined,
            title: 'Download Records',
            subtitle: 'Excel file of accounts, attendance, leave, expenses, and inventory',
            onTap: () => downloadCompanyRecords(context),
          ),
          const SizedBox(height: 12),
          _GmFeatureCard(
            icon: Icons.fingerprint_rounded,
            title: 'My Staff Attendance',
            subtitle: 'GPS check-in/out, monthly calendar, and history',
            onTap: () => Navigator.of(
              context,
            ).pushNamed(AppRoutes.staffAttendance, arguments: session),
          ),
          const SizedBox(height: 12),
          for (final item in _attendanceItems) ...[
            _GmFeatureCard(
              icon: item.icon,
              title: item.title,
              subtitle: item.subtitle,
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => AttendanceOversightScreen(
                    session: session,
                    initialSection: item.section,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
          ],
          _GmFeatureCard(
            icon: Icons.badge_outlined,
            title: 'Employee Leave Approvals',
            subtitle: 'Review employee CL, SL, EOL, and STL requests',
            onTap: () => _openLeave(context, LeaveGovernanceScope.employees),
          ),
          const SizedBox(height: 12),
          _GmFeatureCard(
            icon: Icons.groups_outlined,
            title: 'Staff Leave Approvals',
            subtitle: 'Review Tentative Sheet Admin and Store Keeper leave',
            onTap: () => _openLeave(context, LeaveGovernanceScope.staff),
          ),
          const SizedBox(height: 18),
          const _GmBackendNotice(),
        ],
      ),
    ),
    ),
    );
  }

  void _openLeave(BuildContext context, LeaveGovernanceScope scope) =>
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => LeaveManagementScreen(
            session: session,
            service: leaveService,
            showBackButton: true,
            reviewScope: switch (scope) {
              LeaveGovernanceScope.all => LeaveReviewScope.all,
              LeaveGovernanceScope.employees => LeaveReviewScope.employees,
              LeaveGovernanceScope.staff => LeaveReviewScope.staff,
            },
          ),
        ),
      );
}

const _attendanceItems = [
  (
    icon: Icons.person_search_outlined,
    title: 'Employee Attendance',
    subtitle: 'Employee WS/SB sessions and check-in/out details',
    section: AttendanceOversightSection.employees,
  ),
  (
    icon: Icons.groups_2_outlined,
    title: 'Staff Attendance',
    subtitle: 'GM, Tentative Sheet Admin, and Store Keeper attendance',
    section: AttendanceOversightSection.staff,
  ),
  (
    icon: Icons.calendar_month_outlined,
    title: 'Attendance Calendar',
    subtitle: 'Monthly attendance summaries and calendar records',
    section: AttendanceOversightSection.calendar,
  ),
  (
    icon: Icons.location_on_outlined,
    title: 'GPS Location Records',
    subtitle: 'Event-only check-in and check-out location details',
    section: AttendanceOversightSection.gpsLocations,
  ),
  (
    icon: Icons.warning_amber_outlined,
    title: 'Missing Check-out Review',
    subtitle: 'Review open attendance sessions and make corrections',
    section: AttendanceOversightSection.missingCheckOuts,
  ),
  (
    icon: Icons.money_off_csred_outlined,
    title: 'LWP Records',
    subtitle: 'Review preview leave-without-pay records',
    section: AttendanceOversightSection.lwp,
  ),
  (
    icon: Icons.assessment_outlined,
    title: 'Attendance Reports',
    subtitle: 'Monthly attendance summary by role',
    section: AttendanceOversightSection.reports,
  ),
];

const _securityItems = [
  (
    icon: Icons.person_add_alt_1_outlined,
    title: 'Account Approval Requests',
    subtitle: 'Approve or reject eligible account registrations',
    tab: SecurityApprovalTab.accounts,
  ),
  (
    icon: Icons.phonelink_lock_outlined,
    title: 'Device Approval Requests',
    subtitle: 'Review device registrations and replacements',
    tab: SecurityApprovalTab.devices,
  ),
  (
    icon: Icons.security_outlined,
    title: 'Security Logs',
    subtitle: 'View eligible account and device audit entries',
    tab: SecurityApprovalTab.audit,
  ),
];

class _GmFeatureCard extends StatelessWidget {
  const _GmFeatureCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Card(
    color: AppColors.darkSurface,
    child: ListTile(
      leading: CircleAvatar(
        backgroundColor: AppColors.primaryPurple.withValues(alpha: 0.2),
        child: Icon(icon, color: AppColors.primaryPurple),
      ),
      title: Text(title),
      subtitle: Text(subtitle),
      trailing: const Icon(Icons.chevron_right_rounded),
      onTap: onTap,
    ),
  );
}

class _GmBackendNotice extends StatelessWidget {
  const _GmBackendNotice();

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: const Color(0x22FFB454),
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: const Color(0x66FFB454)),
    ),
    child: const Text(
      'Attendance and leave records are loaded from the server. GPS is '
      'captured only when staff check in or out.',
      style: TextStyle(color: Color(0xFFFFD18B), fontSize: 12),
    ),
  );
}
