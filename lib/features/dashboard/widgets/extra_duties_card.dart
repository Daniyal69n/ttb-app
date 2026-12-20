import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/network/api_client.dart';
import '../../auth/models/auth_session.dart';
import '../screens/admin_tentative_sheet_screen.dart';
import '../screens/expense_management_screen.dart';
import '../screens/leave_management_screen.dart';
import '../screens/store_keeper_screen.dart';
import '../services/api_leave_management_service.dart';
import '../services/api_tentative_sheet_service.dart';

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
    return switch (duty) {
      'store' =>
        role == UserRole.storeKeeper ||
            role == UserRole.gmAdministrator ||
            role == UserRole.ceoSuperAdmin,
      'tentativeSheet' =>
        role == UserRole.administrator || role == UserRole.ceoSuperAdmin,
      'leaveApproval' =>
        role == UserRole.gmAdministrator || role == UserRole.ceoSuperAdmin,
      'expenseControl' =>
        role == UserRole.gmAdministrator || role == UserRole.ceoSuperAdmin,
      _ => false,
    };
  }

  @override
  Widget build(BuildContext context) {
    final duties = _authorities
        .where((duty) => !_alreadyIncluded(duty) && !widget.exclude.contains(duty))
        .toList();
    if (duties.isEmpty) return const SizedBox.shrink();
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
                'Level 4 assigned these duties in addition to your level.',
                style: TextStyle(color: AppColors.white.withValues(alpha: 0.66)),
              ),
              const SizedBox(height: 12),
              for (final duty in duties) ...[
                FilledButton.icon(
                  onPressed: () => _open(context, duty),
                  icon: Icon(_icon(duty)),
                  label: Text(_label(duty)),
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
    'leaveApproval' => Icons.event_available_outlined,
    'expenseControl' => Icons.payments_outlined,
    _ => Icons.health_and_safety_outlined,
  };

  String _label(String duty) => switch (duty) {
    'store' => 'Store',
    'tentativeSheet' => 'Tentative sheet',
    'leaveApproval' => 'Approve or reject leave',
    'expenseControl' => 'Approve, reject, or pay expenses',
    _ => 'HSSE',
  };

  Future<void> _open(BuildContext context, String duty) async {
    final user = widget.session.user;
    final session = AuthSession(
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
    if (duty == 'hsse') {
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('HSSE duty'),
          content: const Text(
            'Level 4 has assigned HSSE duty to this account. There is no separate HSSE workflow in the app yet.',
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
    final screen = switch (duty) {
      'store' => StoreKeeperScreen(session: session),
      'tentativeSheet' => TentativeSheetManagementScreen(
        session: session,
        service: const ApiTentativeSheetService(),
      ),
      'expenseControl' => ExpenseManagementScreen(session: session),
      _ => LeaveManagementScreen(
        session: session,
        service: const ApiLeaveManagementService(),
        showBackButton: true,
      ),
    };
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen));
  }
}
