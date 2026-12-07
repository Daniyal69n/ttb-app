import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/routes/app_routes.dart';
import '../../auth/screens/security_approval_dashboard_screen.dart';
import '../../auth/screens/admin_account_creation_screen.dart';
import '../../auth/models/auth_session.dart';
import 'attendance_oversight_screen.dart';
import 'leave_governance_screen.dart';
import 'ceo_account_management_screen.dart';
import '../../payroll/screens/ceo_payroll_screen.dart';

class CeoSuperAdminDashboardScreen extends StatelessWidget {
  const CeoSuperAdminDashboardScreen({super.key, required this.session});

  final AuthSession session;

  @override
  Widget build(BuildContext context) {
    if (session.user.role != UserRole.ceoSuperAdmin) {
      return const Scaffold(
        backgroundColor: AppColors.black,
        body: Center(
          child: Text(
            'CEO Super Admin access is required.',
            style: TextStyle(color: AppColors.white),
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: AppColors.black,
      appBar: AppBar(
        title: const Text('CEO Super Admin'),
        backgroundColor: AppColors.darkSurface,
        actions: [
          IconButton(
            tooltip: 'Sign out',
            onPressed: () => Navigator.of(
              context,
            ).pushNamedAndRemoveUntil(AppRoutes.login, (_) => false),
            icon: const Icon(Icons.logout_rounded),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          Text(
            'Welcome, ${session.user.displayName ?? 'CEO'}',
            style: const TextStyle(
              color: AppColors.white,
              fontSize: 23,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Highest authority · Company-wide oversight',
            style: TextStyle(color: AppColors.white.withValues(alpha: 0.64)),
          ),
          const SizedBox(height: 18),
          const _BackendStatusCard(),
          const SizedBox(height: 22),
          const Text(
            'CEO CONTROL CENTER',
            style: TextStyle(
              color: AppColors.primaryPurple,
              fontSize: 12,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.1,
            ),
          ),
          const SizedBox(height: 10),
          _CeoModuleCard(
            icon: Icons.how_to_reg_outlined,
            title: 'Employee Registrations',
            subtitle: 'Review pending requests and registration history',
            detail:
                'View and decide employee requests stored by the OpsDesk API.',
          ),
          _CeoModuleCard(
            icon: Icons.groups_2_outlined,
            title: 'All User Accounts',
            subtitle:
                'Manage users, roles, passwords, contact details, and access',
            detail: 'Open the account directory.',
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => CeoAccountManagementScreen(session: session),
              ),
            ),
          ),
          _CeoModuleCard(
            icon: Icons.fact_check_outlined,
            title: 'Leave Oversight',
            subtitle: 'Review employee and staff requests, including GM leave',
            detail:
                'Preview leave requests and decisions are stored only in '
                'device memory. Backend sharing and protected audit storage '
                'are not implemented.',
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => LeaveGovernanceScreen(session: session),
              ),
            ),
          ),
          _CeoModuleCard(
            icon: Icons.location_on_outlined,
            title: 'Attendance & GPS Records',
            subtitle:
                'View employee and staff attendance, locations, and reports',
            detail:
                'Preview attendance and GPS history is illustrative and '
                'stored only in this device memory. No continuous tracking '
                'or backend synchronization is used.',
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => AttendanceOversightScreen(session: session),
              ),
            ),
          ),
          _CeoModuleCard(
            icon: Icons.payments_outlined,
            title: 'Salary & Payroll',
            subtitle: 'Manage salary history, payroll approvals, and reports',
            detail: 'Open salary and payroll management.',
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => CeoPayrollScreen(session: session),
              ),
            ),
          ),
          _CeoModuleCard(
            icon: Icons.description_outlined,
            title: 'Tentative Sheets',
            subtitle: 'View drafts, published versions, and revision history',
            detail:
                'Tentative Sheet data is not connected to shared CEO '
                'oversight. This dashboard cannot edit or republish sheets.',
          ),
          _CeoModuleCard(
            icon: Icons.admin_panel_settings_outlined,
            title: 'Create Operations Account',
            subtitle:
                'Provision a GM Admin, Tentative Sheet Admin, or Store Keeper',
            detail: 'Create a real server-managed role account.',
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const AdminAccountCreationScreen(),
              ),
            ),
          ),
          _CeoStoreModuleCard(session: session),
          _CeoModuleCard(
            icon: Icons.person_add_alt_1_outlined,
            title: 'Account Approval Requests',
            subtitle: 'Review all eligible account registrations',
            detail: 'Review and decide server-stored employee requests.',
            onTap: () => Navigator.of(context).pushNamed(
              AppRoutes.securityApprovals,
              arguments: SecurityApprovalRouteArguments(
                session: session,
                initialTab: SecurityApprovalTab.accounts,
              ),
            ),
          ),
          _CeoModuleCard(
            icon: Icons.phonelink_lock_outlined,
            title: 'Device Approval Requests',
            subtitle: 'Review device bindings, replacements, and old devices',
            detail: 'Review and decide server-stored device requests.',
            onTap: () => Navigator.of(context).pushNamed(
              AppRoutes.securityApprovals,
              arguments: SecurityApprovalRouteArguments(
                session: session,
                initialTab: SecurityApprovalTab.devices,
              ),
            ),
          ),
          _CeoModuleCard(
            icon: Icons.security_outlined,
            title: 'Security Logs',
            subtitle: 'Review company-wide security history',
            detail: 'View server-stored security audit entries.',
            onTap: () => Navigator.of(context).pushNamed(
              AppRoutes.securityApprovals,
              arguments: SecurityApprovalRouteArguments(
                session: session,
                initialTab: SecurityApprovalTab.audit,
              ),
            ),
          ),
          _CeoModuleCard(
            icon: Icons.receipt_long_outlined,
            title: 'Audit Log & Company Settings',
            subtitle: 'System activity, attendance policy, and configuration',
            detail:
                'Audit logs and company settings require server-side access '
                'controls and protected audit storage. Neither is configured.',
          ),
          const SizedBox(height: 20),
          const _AuthorityHierarchyCard(),
        ],
      ),
    );
  }
}

class _CeoStoreModuleCard extends StatelessWidget {
  const _CeoStoreModuleCard({required this.session});

  final AuthSession session;

  @override
  Widget build(BuildContext context) => Card(
    color: AppColors.darkSurface,
    margin: const EdgeInsets.only(bottom: 10),
    child: ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
      leading: CircleAvatar(
        backgroundColor: AppColors.primaryPurple.withValues(alpha: 0.2),
        child: const Icon(
          Icons.inventory_2_outlined,
          color: AppColors.primaryPurple,
        ),
      ),
      title: const Text('Store Management'),
      subtitle: const Text('Inventory, stock movements, returns, and register'),
      trailing: const Icon(Icons.chevron_right_rounded),
      onTap: () => Navigator.of(
        context,
      ).pushNamed(AppRoutes.storeManagement, arguments: session),
    ),
  );
}

class _CeoModuleCard extends StatelessWidget {
  const _CeoModuleCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.detail,
    this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final String detail;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Card(
    color: AppColors.darkSurface,
    margin: const EdgeInsets.only(bottom: 10),
    child: ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
      leading: CircleAvatar(
        backgroundColor: AppColors.primaryPurple.withValues(alpha: 0.2),
        child: Icon(icon, color: AppColors.primaryPurple),
      ),
      title: Text(title),
      subtitle: Text(subtitle),
      trailing: const Icon(Icons.chevron_right_rounded),
      onTap:
          onTap ??
          () => showDialog<void>(
            context: context,
            builder: (context) => AlertDialog(
              title: Text('$title unavailable'),
              content: Text(detail),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Close'),
                ),
              ],
            ),
          ),
    ),
  );
}

class _BackendStatusCard extends StatelessWidget {
  const _BackendStatusCard();

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(15),
    decoration: BoxDecoration(
      color: const Color(0x22FFB454),
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: const Color(0x66FFB454)),
    ),
    child: const Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(Icons.cloud_sync_outlined, color: Color(0xFFFFD18B)),
        SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'OpsDesk API integration',
                style: TextStyle(
                  color: Color(0xFFFFD18B),
                  fontWeight: FontWeight.w700,
                ),
              ),
              SizedBox(height: 5),
              Text(
                'Authentication and approval decisions are server-authorized. '
                'Some operational screens still require backend integration.',
                style: TextStyle(color: Color(0xFFFFE6BE), fontSize: 12),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class _AuthorityHierarchyCard extends StatelessWidget {
  const _AuthorityHierarchyCard();

  @override
  Widget build(BuildContext context) => Card(
    color: AppColors.darkSurface,
    child: const Padding(
      padding: EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'ROLE HIERARCHY',
            style: TextStyle(
              color: AppColors.white,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.8,
            ),
          ),
          SizedBox(height: 12),
          _RoleLine(label: 'CEO Super Admin', description: 'Highest authority'),
          _RoleLine(label: 'GM Admin', description: 'Attendance and leave'),
          _RoleLine(label: 'Store Keeper', description: 'Store operations'),
          _RoleLine(
            label: 'Tentative Sheet Admin',
            description: 'Tentative Sheet management',
          ),
          _RoleLine(label: 'Employee', description: 'Employee application'),
        ],
      ),
    ),
  );
}

class _RoleLine extends StatelessWidget {
  const _RoleLine({required this.label, required this.description});

  final String label;
  final String description;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: const TextStyle(
              color: AppColors.white,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        Text(
          description,
          style: TextStyle(
            color: AppColors.white.withValues(alpha: 0.58),
            fontSize: 12,
          ),
        ),
      ],
    ),
  );
}
