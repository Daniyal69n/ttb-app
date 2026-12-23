import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/network/api_client.dart';
import '../../auth/models/auth_session.dart';
import '../../auth/screens/security_approval_dashboard_screen.dart';
import '../../auth/services/api_security_approval_service.dart';
import '../models/extra_duties.dart';
import '../screens/admin_tentative_sheet_screen.dart';
import '../screens/attendance_oversight_screen.dart';
import '../screens/daily_work_reports_screen.dart';
import '../screens/expense_management_screen.dart';
import '../screens/late_check_in_approvals_screen.dart';
import '../screens/leave_management_screen.dart';
import '../screens/store_keeper_screen.dart';
import '../services/api_leave_management_service.dart';
import '../services/api_tentative_sheet_service.dart';
import '../services/company_records_export.dart';
import '../models/leave_management_data.dart';

class ExtraDutiesCard extends StatefulWidget {
  const ExtraDutiesCard({super.key, required this.session, this.exclude = const {}});

  final AuthSession session;
  final Set<String> exclude;

  @override
  State<ExtraDutiesCard> createState() => _ExtraDutiesCardState();
}

class _ExtraDutiesCardState extends State<ExtraDutiesCard> {
  Set<String> _authorities = const {};

  @override
  void initState() {
    super.initState();
    _authorities = widget.session.user.authorities;
    _refresh();
  }

  Future<void> _refresh() async {
    try {
      final response = await ApiClient.instance.get('/auth/me');
      final data = response['data'];
      if (data is! Map || !mounted) return;
      final raw = data['grantedAuthorities'];
      setState(() {
        _authorities = {
          for (final item in raw is List ? raw : const [])
            if (item is String) item,
        };
      });
    } on ApiException {
      // Keep the duties already stored on the signed-in account.
    }
  }

  bool _alreadyIncluded(String duty) {
    final role = widget.session.user.role;
    if (role == UserRole.ceoSuperAdmin) return true;
    return switch (duty) {
      'store' => role == UserRole.storeKeeper,
      'tentativeSheet' => role == UserRole.administrator,
      _ => false,
    };
  }

  @override
  Widget build(BuildContext context) {
    final duties = extraDutyOptions
        .where(
          (duty) =>
              dutyIsOn(_authorities, duty.id) &&
              !_alreadyIncluded(duty.id) &&
              !widget.exclude.contains(duty.id),
        )
        .toList();
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: AppColors.darkSurface,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: AppColors.primaryPurple.withValues(alpha: 0.45)),
        ),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Extra duties',
                style: TextStyle(
                  color: AppColors.white,
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                duties.isEmpty
                    ? 'No duties assigned'
                    : 'The CEO assigned these duties in addition to your role.',
                style: TextStyle(color: AppColors.white.withValues(alpha: 0.66)),
              ),
              if (duties.isNotEmpty) const SizedBox(height: 12),
              for (final duty in duties) ...[
                FilledButton.icon(
                  onPressed: () => _open(context, duty.id),
                  icon: Icon(_icon(duty.id)),
                  label: Text(duty.label),
                ),
                const SizedBox(height: 8),
              ],
            ],
          ),
        ),
      ),
    );
  }

  IconData _icon(String duty) => switch (duty) {
    'store' => Icons.inventory_2_outlined,
    'tentativeSheet' => Icons.table_chart_outlined,
    'dailyReports' => Icons.assignment_outlined,
    'expenseControl' => Icons.payments_outlined,
    'accountApproval' => Icons.person_add_alt_1_outlined,
    'deviceBinding' => Icons.phonelink_lock_outlined,
    'securityLogs' => Icons.security_outlined,
    'lateCheckIn' => Icons.schedule_outlined,
    'attendanceSheet' => Icons.calendar_month_outlined,
    'downloadRecords' => Icons.table_view_outlined,
    'employeeLeave' || 'staffLeave' || 'leaveApproval' => Icons.event_available_outlined,
    'hsse' => Icons.health_and_safety_outlined,
    _ => Icons.fact_check_outlined,
  };

  AuthSession _session() {
    final user = widget.session.user;
    return AuthSession(
      user: AuthUser(
        id: user.id,
        email: user.email,
        role: user.role,
        employeeId: user.employeeId,
        displayName: user.displayName,
        profile: user.profile,
        authorities: _authorities,
      ),
    );
  }

  Future<void> _open(BuildContext context, String duty) async {
    final session = _session();
    if (duty == 'hsse') {
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('HSSE duty'),
          content: const Text(
            'The CEO has assigned HSSE duty to this account. There is no separate HSSE workflow in the app yet.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Close'),
            ),
          ],
        ),
      );
      return;
    }
    if (duty == 'attendanceSheet') {
      await downloadAttendanceSheet(context);
      return;
    }
    if (duty == 'downloadRecords') {
      await downloadCompanyRecords(context);
      return;
    }
    final screen = switch (duty) {
      'store' => StoreKeeperScreen(session: session),
      'tentativeSheet' => TentativeSheetManagementScreen(
        session: session,
        service: const ApiTentativeSheetService(),
      ),
      'dailyReports' => DailyWorkReportsScreen(session: session),
      'expenseControl' => ExpenseManagementScreen(session: session),
      'accountApproval' => SecurityApprovalDashboardScreen(
        session: session,
        securityService: const ApiSecurityApprovalService(),
        initialTab: SecurityApprovalTab.accounts,
      ),
      'deviceBinding' => SecurityApprovalDashboardScreen(
        session: session,
        securityService: const ApiSecurityApprovalService(),
        initialTab: SecurityApprovalTab.devices,
      ),
      'securityLogs' => SecurityApprovalDashboardScreen(
        session: session,
        securityService: const ApiSecurityApprovalService(),
        initialTab: SecurityApprovalTab.audit,
      ),
      'lateCheckIn' => LateCheckInApprovalsScreen(session: session),
      'employeeAttendance' => AttendanceOversightScreen(
        session: session,
        initialSection: AttendanceOversightSection.employees,
      ),
      'staffAttendance' => AttendanceOversightScreen(
        session: session,
        initialSection: AttendanceOversightSection.staff,
      ),
      'attendanceCalendar' => AttendanceOversightScreen(
        session: session,
        initialSection: AttendanceOversightSection.calendar,
      ),
      'gpsRecords' => AttendanceOversightScreen(
        session: session,
        initialSection: AttendanceOversightSection.gpsLocations,
      ),
      'missingCheckOut' => AttendanceOversightScreen(
        session: session,
        initialSection: AttendanceOversightSection.missingCheckOuts,
      ),
      'lwpRecords' => AttendanceOversightScreen(
        session: session,
        initialSection: AttendanceOversightSection.lwp,
      ),
      'attendanceReports' => AttendanceOversightScreen(
        session: session,
        initialSection: AttendanceOversightSection.reports,
      ),
      'staffLeave' => LeaveManagementScreen(
        session: session,
        service: const ApiLeaveManagementService(),
        showBackButton: true,
        reviewScope: LeaveReviewScope.staff,
      ),
      _ => LeaveManagementScreen(
        session: session,
        service: const ApiLeaveManagementService(),
        showBackButton: true,
        reviewScope: duty == 'employeeLeave'
            ? LeaveReviewScope.employees
            : LeaveReviewScope.all,
      ),
    };
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen));
  }
}
