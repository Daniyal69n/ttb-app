import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/network/api_client.dart';
import '../../../core/widgets/profile_avatar.dart';
import '../../../core/routes/app_routes.dart';
import '../../auth/screens/security_approval_dashboard_screen.dart';
import '../../auth/screens/admin_account_creation_screen.dart';
import '../../auth/models/auth_session.dart';
import 'attendance_oversight_screen.dart';
import 'late_check_in_approvals_screen.dart';
import 'admin_tentative_sheet_screen.dart';
import 'ceo_account_management_screen.dart';
import 'duty_grants_screen.dart';
import 'director_profile_screen.dart';
import 'my_issued_items_screen.dart';
import 'leave_management_screen.dart';
import '../services/api_leave_management_service.dart';
import '../widgets/notification_popup_host.dart';
import '../widgets/open_session_location_keeper.dart';
import '../services/api_tentative_sheet_service.dart';
import '../services/company_records_export.dart';
import '../../payroll/screens/ceo_payroll_screen.dart';
import '../../payroll/screens/salary_advance_management_screen.dart';

class CeoSuperAdminDashboardScreen extends StatefulWidget {
  const CeoSuperAdminDashboardScreen({super.key, required this.session});

  final AuthSession session;

  @override
  State<CeoSuperAdminDashboardScreen> createState() =>
      _CeoSuperAdminDashboardScreenState();
}

class _CeoSuperAdminDashboardScreenState
    extends State<CeoSuperAdminDashboardScreen> {
  late AuthSession _session;

  @override
  void initState() {
    super.initState();
    _session = widget.session;
  }

  @override
  void didUpdateWidget(covariant CeoSuperAdminDashboardScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.session != widget.session) {
      _session = widget.session;
    }
  }

  Future<void> _openDirectorProfile() async {
    final updated = await Navigator.of(context).push<AuthSession>(
      MaterialPageRoute<AuthSession>(
        builder: (_) => DirectorProfileScreen(session: _session),
      ),
    );
    if (!mounted || updated == null) return;
    setState(() => _session = updated);
  }

  @override
  Widget build(BuildContext context) {
    final session = _session;
    if (session.user.role != UserRole.ceoSuperAdmin) {
      return const Scaffold(
        backgroundColor: AppColors.black,
        body: Center(
          child: Text(
            'Director access is required.',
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
            title: const Text('Director'),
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
                ).pushNamedAndRemoveUntil(AppRoutes.login, (_) => false),
                icon: const Icon(Icons.logout_rounded),
              ),
            ],
          ),
          body: LayoutBuilder(
            builder: (context, constraints) {
              final columns = constraints.maxWidth >= 720 ? 4 : 3;
              return CustomScrollView(
                slivers: [
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                    sliver: SliverList(
                      delegate: SliverChildListDelegate([
                        Row(
                          children: [
                            _DirectorAvatarButton(
                              photoUrl: session.user.profile.photoUrl,
                              onPressed: _openDirectorProfile,
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Text(
                                'Welcome, ${session.user.displayName ?? 'Director'}',
                                style: const TextStyle(
                                  color: AppColors.white,
                                  fontSize: 22,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Highest authority · Company-wide oversight',
                          style: TextStyle(
                            color: AppColors.white.withValues(alpha: 0.64),
                          ),
                        ),
                        const SizedBox(height: 14),
                        const _BackendStatusCard(),
                        const SizedBox(height: 18),
                        const Text(
                          'DIRECTOR CONTROL CENTER',
                          style: TextStyle(
                            color: AppColors.primaryPurple,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 1.1,
                          ),
                        ),
                        const SizedBox(height: 12),
                      ]),
                    ),
                  ),
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                    sliver: SliverGrid(
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: columns,
                        mainAxisSpacing: 14,
                        crossAxisSpacing: 10,
                        childAspectRatio: 0.82,
                      ),
                      delegate: SliverChildListDelegate([
                        _CeoAppTile(
                          icon: Icons.inventory_2_outlined,
                          title: 'My issued items',
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => const MyIssuedItemsScreen(),
                            ),
                          ),
                        ),
                        _CeoAppTile(
                          icon: Icons.admin_panel_settings_outlined,
                          title: 'Extra Duties',
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) =>
                                  DutyGrantsScreen(session: session),
                            ),
                          ),
                        ),
                        _CeoAppTile(
                          icon: Icons.how_to_reg_outlined,
                          title: 'Employee Registrations',
                          onTap: () => Navigator.of(context).pushNamed(
                            AppRoutes.securityApprovals,
                            arguments: SecurityApprovalRouteArguments(
                              session: session,
                              initialTab: SecurityApprovalTab.accounts,
                            ),
                          ),
                        ),
                        _CeoAppTile(
                          icon: Icons.groups_2_outlined,
                          title: 'All User Accounts',
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) =>
                                  CeoAccountManagementScreen(session: session),
                            ),
                          ),
                        ),
                        _CeoAppTile(
                          icon: Icons.fact_check_outlined,
                          title: 'Leave Oversight',
                          onTap: () => Navigator.of(context).pushNamed(
                            AppRoutes.leaveManagement,
                            arguments: session,
                          ),
                        ),
                        _CeoAppTile(
                          icon: Icons.schedule_outlined,
                          title: 'Late Check-in Approvals',
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) =>
                                  LateCheckInApprovalsScreen(session: session),
                            ),
                          ),
                        ),
                        _CeoAppTile(
                          icon: Icons.calendar_month_outlined,
                          title: 'Monthly Attendance Sheet',
                          onTap: () => downloadAttendanceSheet(context),
                        ),
                        _CeoAppTile(
                          icon: Icons.table_view_outlined,
                          title: 'Download Records',
                          onTap: () => downloadCompanyRecords(context),
                        ),
                        _CeoAppTile(
                          icon: Icons.location_on_outlined,
                          title: 'Attendance & GPS Records',
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) =>
                                  AttendanceOversightScreen(session: session),
                            ),
                          ),
                        ),
                        _CeoAppTile(
                          icon: Icons.payments_outlined,
                          title: 'Salary & Payroll',
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) =>
                                  CeoPayrollScreen(session: session),
                            ),
                          ),
                        ),
                        _CeoAppTile(
                          icon: Icons.account_balance_wallet_outlined,
                          title: 'Salary Advance Management',
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => SalaryAdvanceManagementScreen(
                                session: session,
                              ),
                            ),
                          ),
                        ),
                        _CeoAppTile(
                          icon: Icons.assignment_outlined,
                          title: 'Daily Work Reports',
                          onTap: () => Navigator.of(context).pushNamed(
                            AppRoutes.dailyWorkReports,
                            arguments: session,
                          ),
                        ),
                        _CeoAppTile(
                          icon: Icons.receipt_long_outlined,
                          title: 'Expense Claims',
                          onTap: () => Navigator.of(context).pushNamed(
                            AppRoutes.expenseManagement,
                            arguments: session,
                          ),
                        ),
                        _CeoAppTile(
                          icon: Icons.notifications_none_rounded,
                          title: 'Notifications',
                          onTap: () => Navigator.of(context).pushNamed(
                            AppRoutes.notifications,
                            arguments: session,
                          ),
                        ),
                        _CeoAppTile(
                          icon: Icons.description_outlined,
                          title: 'Tentative Sheets',
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => TentativeSheetManagementScreen(
                                session: session,
                                service: const ApiTentativeSheetService(),
                              ),
                            ),
                          ),
                        ),
                        _CeoAppTile(
                          icon: Icons.person_add_alt_1_outlined,
                          title: 'Create Operations Account',
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) =>
                                  const AdminAccountCreationScreen(),
                            ),
                          ),
                        ),
                        _CeoAppTile(
                          icon: Icons.storefront_outlined,
                          title: 'Store Management',
                          onTap: () => Navigator.of(context).pushNamed(
                            AppRoutes.storeManagement,
                            arguments: session,
                          ),
                        ),
                        _CeoAppTile(
                          icon: Icons.apartment_outlined,
                          title: 'Office Inventory',
                          onTap: () => Navigator.of(context).pushNamed(
                            AppRoutes.storeManagement,
                            arguments: session,
                          ),
                        ),
                        _CeoAppTile(
                          icon: Icons.verified_user_outlined,
                          title: 'Account Approval Requests',
                          onTap: () => Navigator.of(context).pushNamed(
                            AppRoutes.securityApprovals,
                            arguments: SecurityApprovalRouteArguments(
                              session: session,
                              initialTab: SecurityApprovalTab.accounts,
                            ),
                          ),
                        ),
                        _CeoAppTile(
                          icon: Icons.phonelink_lock_outlined,
                          title: 'Device Approval Requests',
                          onTap: () => Navigator.of(context).pushNamed(
                            AppRoutes.securityApprovals,
                            arguments: SecurityApprovalRouteArguments(
                              session: session,
                              initialTab: SecurityApprovalTab.devices,
                            ),
                          ),
                        ),
                        _CeoAppTile(
                          icon: Icons.security_outlined,
                          title: 'Security Logs',
                          onTap: () => Navigator.of(context).pushNamed(
                            AppRoutes.securityApprovals,
                            arguments: SecurityApprovalRouteArguments(
                              session: session,
                              initialTab: SecurityApprovalTab.audit,
                            ),
                          ),
                        ),
                        _CeoAppTile(
                          icon: Icons.settings_outlined,
                          title: 'Audit Log & Company Settings',
                          onTap: () => showDialog<void>(
                            context: context,
                            builder: (dialogContext) => AlertDialog(
                              title: const Text('Company Controls'),
                              content: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  ListTile(
                                    leading: const Icon(
                                      Icons.receipt_long_outlined,
                                    ),
                                    title: const Text('Open Audit Log'),
                                    onTap: () {
                                      Navigator.of(dialogContext).pop();
                                      Navigator.of(context).pushNamed(
                                        AppRoutes.securityApprovals,
                                        arguments:
                                            SecurityApprovalRouteArguments(
                                              session: session,
                                              initialTab:
                                                  SecurityApprovalTab.audit,
                                            ),
                                      );
                                    },
                                  ),
                                  ListTile(
                                    leading: const Icon(
                                      Icons.settings_outlined,
                                    ),
                                    title: const Text('Open Leave Policy'),
                                    onTap: () {
                                      Navigator.of(dialogContext).pop();
                                      Navigator.of(context).push(
                                        MaterialPageRoute<void>(
                                          builder: (_) => LeaveManagementScreen(
                                            session: session,
                                            service:
                                                const ApiLeaveManagementService(),
                                            showBackButton: true,
                                            initialPolicyTab: true,
                                          ),
                                        ),
                                      );
                                    },
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ]),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _DirectorAvatarButton extends StatelessWidget {
  const _DirectorAvatarButton({
    required this.photoUrl,
    required this.onPressed,
  });

  final String? photoUrl;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: 'Edit Director profile',
    child: InkWell(
      key: const ValueKey('director-edit-profile'),
      onTap: onPressed,
      customBorder: const CircleBorder(),
      child: SizedBox(
        width: 58,
        height: 58,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            ProfileAvatar(photoUrl: photoUrl),
            Positioned(
              right: -2,
              bottom: -2,
              child: Container(
                width: 22,
                height: 22,
                decoration: BoxDecoration(
                  color: AppColors.primaryPurple,
                  shape: BoxShape.circle,
                  border: Border.all(color: AppColors.black, width: 2),
                ),
                child: const Icon(
                  Icons.edit_rounded,
                  size: 12,
                  color: AppColors.white,
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _CeoAppTile extends StatelessWidget {
  const _CeoAppTile({
    required this.icon,
    required this.title,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.transparent,
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
        child: Column(
          children: [
            Container(
              width: 58,
              height: 58,
              decoration: BoxDecoration(
                color: AppColors.primaryPurple.withValues(alpha: 0.18),
                borderRadius: BorderRadius.circular(18),
              ),
              child: Icon(icon, color: AppColors.primaryPurple, size: 28),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: Text(
                title,
                textAlign: TextAlign.center,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: AppColors.white,
                  fontSize: 12,
                  height: 1.2,
                  fontWeight: FontWeight.w600,
                ),
              ),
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
  Widget build(BuildContext context) {
    final apiUri = Uri.tryParse(ApiClient.instance.baseUrl);
    final usesHttps = apiUri?.scheme.toLowerCase() == 'https';
    final apiHost = apiUri?.host ?? '';
    final statusColor = usesHttps
        ? const Color(0xFF7FE0A0)
        : const Color(0xFFFFD18B);
    final targetLabel = apiHost.isEmpty ? 'configured API' : apiHost;

    return Container(
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: usesHttps ? const Color(0x221EAA62) : const Color(0x22FFB454),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: usesHttps ? const Color(0x667FE0A0) : const Color(0x66FFB454),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            usesHttps ? Icons.cloud_done_outlined : Icons.cloud_sync_outlined,
            color: statusColor,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  usesHttps
                      ? 'HTTPS API endpoint configured'
                      : 'Development API endpoint',
                  style: TextStyle(
                    color: statusColor,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  usesHttps
                      ? 'This build targets $targetLabel. Complete role-based '
                            'staging validation before client rollout.'
                      : 'This build targets $targetLabel. Client phones need '
                            'a public HTTPS API URL, followed by role-based '
                            'staging validation.',
                  style: const TextStyle(
                    color: Color(0xFFFFE6BE),
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
