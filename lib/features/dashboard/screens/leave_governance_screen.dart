import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../auth/models/auth_session.dart';
import '../services/leave_approval_preview_data.dart';

enum LeaveGovernanceScope { all, employees, staff }

class LeaveGovernanceScreen extends StatefulWidget {
  const LeaveGovernanceScreen({
    super.key,
    required this.session,
    this.scope = LeaveGovernanceScope.all,
  });

  final AuthSession session;
  final LeaveGovernanceScope scope;

  @override
  State<LeaveGovernanceScreen> createState() => _LeaveGovernanceScreenState();
}

class _LeaveGovernanceScreenState extends State<LeaveGovernanceScreen> {
  final _data = LeaveApprovalPreviewData.instance;

  bool get _isCeo => widget.session.user.role == UserRole.ceoSuperAdmin;

  @override
  Widget build(BuildContext context) {
    if (!_isCeo && widget.session.user.role != UserRole.gmAdministrator) {
      return const Scaffold(
        backgroundColor: AppColors.black,
        body: Center(
          child: Text(
            'Leave approval access is required.',
            style: TextStyle(color: AppColors.white),
          ),
        ),
      );
    }

    return AnimatedBuilder(
      animation: _data,
      builder: (context, _) {
        final requests = _data.requests.where(_matchesScope).toList()
          ..sort((first, second) {
            final firstPending = first.status == LeaveApprovalStatus.pending
                ? 0
                : 1;
            final secondPending = second.status == LeaveApprovalStatus.pending
                ? 0
                : 1;
            return firstPending.compareTo(secondPending);
          });
        return Scaffold(
          backgroundColor: AppColors.black,
          appBar: AppBar(
            title: Text(_title),
            backgroundColor: AppColors.darkSurface,
          ),
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              const _PreviewNotice(),
              const SizedBox(height: 12),
              _HierarchyNote(isCeo: _isCeo),
              const SizedBox(height: 14),
              Text(
                'Leave applications · CL · SL · EOL · STL',
                style: TextStyle(
                  color: AppColors.white.withValues(alpha: 0.72),
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              if (requests.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(20),
                  child: Text(
                    'No preview leave applications in this category.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: AppColors.white),
                  ),
                ),
              for (final request in requests)
                _LeaveRequestCard(
                  request: request,
                  canDecide:
                      request.status == LeaveApprovalStatus.pending &&
                      (_isCeo || request.role != UserRole.gmAdministrator),
                  onApprove: () => _decide(request, approve: true),
                  onReject: () => _decide(request, approve: false),
                ),
            ],
          ),
        );
      },
    );
  }

  String get _title => switch (widget.scope) {
    LeaveGovernanceScope.all =>
      _isCeo ? 'Company Leave Oversight' : 'Leave Approvals',
    LeaveGovernanceScope.employees => 'Employee Leave Approvals',
    LeaveGovernanceScope.staff => 'Staff Leave Approvals',
  };

  bool _matchesScope(LeaveRequestPreview request) {
    if (!_isCeo && request.role == UserRole.gmAdministrator) return false;
    return switch (widget.scope) {
      LeaveGovernanceScope.all => true,
      LeaveGovernanceScope.employees =>
        request.role == UserRole.employee || request.role == UserRole.manager,
      LeaveGovernanceScope.staff =>
        request.role == UserRole.gmAdministrator ||
            request.role == UserRole.administrator ||
            request.role == UserRole.storeKeeper,
    };
  }

  Future<void> _decide(
    LeaveRequestPreview request, {
    required bool approve,
  }) async {
    final reason = await showDialog<String>(
      context: context,
      builder: (_) => _LeaveDecisionDialog(request: request, approve: approve),
    );
    if (!mounted || reason == null) return;
    final changed = _data.decide(
      requestId: request.id,
      actor: widget.session.user,
      approve: approve,
      reason: reason,
    );
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          changed
              ? 'Leave decision saved in preview history.'
              : 'This request already has a final decision.',
        ),
      ),
    );
  }
}

class _LeaveDecisionDialog extends StatefulWidget {
  const _LeaveDecisionDialog({required this.request, required this.approve});

  final LeaveRequestPreview request;
  final bool approve;

  @override
  State<_LeaveDecisionDialog> createState() => _LeaveDecisionDialogState();
}

class _LeaveDecisionDialogState extends State<_LeaveDecisionDialog> {
  final _reasonController = TextEditingController();
  final _formKey = GlobalKey<FormState>();

  @override
  void dispose() {
    _reasonController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.approve ? 'Approve leave?' : 'Reject leave?'),
    content: Form(
      key: _formKey,
      child: SizedBox(
        width: 380,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${widget.request.employeeName} · ${widget.request.category}',
              ),
              const SizedBox(height: 10),
              TextFormField(
                controller: _reasonController,
                maxLines: 3,
                decoration: InputDecoration(
                  labelText: widget.approve
                      ? 'Decision note (optional)'
                      : 'Reason *',
                  hintText: widget.approve
                      ? 'Add an optional note'
                      : 'Required to reject',
                ),
                validator: (value) =>
                    !widget.approve && (value == null || value.trim().isEmpty)
                    ? 'Enter a rejection reason.'
                    : null,
              ),
            ],
          ),
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () {
          if (!_formKey.currentState!.validate()) return;
          Navigator.pop(context, _reasonController.text.trim());
        },
        child: Text(widget.approve ? 'Approve' : 'Reject'),
      ),
    ],
  );
}

class _LeaveRequestCard extends StatelessWidget {
  const _LeaveRequestCard({
    required this.request,
    required this.canDecide,
    required this.onApprove,
    required this.onReject,
  });

  final LeaveRequestPreview request;
  final bool canDecide;
  final VoidCallback onApprove;
  final VoidCallback onReject;

  @override
  Widget build(BuildContext context) {
    final statusColor = switch (request.status) {
      LeaveApprovalStatus.pending => const Color(0xFFFFB454),
      LeaveApprovalStatus.approved => const Color(0xFF63D69A),
      LeaveApprovalStatus.rejected => const Color(0xFFFF7373),
    };
    return Card(
      color: AppColors.darkSurface,
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    request.employeeName,
                    style: const TextStyle(
                      color: AppColors.white,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Text(
                  request.status.name.toUpperCase(),
                  style: TextStyle(
                    color: statusColor,
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 5),
            Text(
              '${_roleLabel(request.role)} · ${request.category}'
              '${request.isSample ? ' · SAMPLE' : ''}',
              style: TextStyle(
                color: AppColors.white.withValues(alpha: 0.58),
                fontSize: 11,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              request.category == 'STL'
                  ? 'Date: ${_date(request.fromDate)} · From ${request.fromTime} to ${request.toTime}'
                  : 'From ${_date(request.fromDate)} to ${_date(request.toDate)}',
              style: const TextStyle(color: AppColors.white, fontSize: 12),
            ),
            if (request.status != LeaveApprovalStatus.pending) ...[
              const Divider(height: 18),
              Text(
                '${request.status == LeaveApprovalStatus.approved ? 'Decided' : 'Rejected'} by ${request.decisionBy ?? 'Unknown'}'
                '${request.decisionAt == null ? '' : ' · ${_date(request.decisionAt!)}'}',
                style: TextStyle(
                  color: AppColors.white.withValues(alpha: 0.7),
                  fontSize: 11,
                ),
              ),
              if (request.decisionReason?.isNotEmpty == true)
                Padding(
                  padding: const EdgeInsets.only(top: 5),
                  child: Text(
                    'Reason / note: ${request.decisionReason}',
                    style: TextStyle(
                      color: AppColors.white.withValues(alpha: 0.58),
                      fontSize: 11,
                    ),
                  ),
                ),
            ],
            if (canDecide) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: onApprove,
                    icon: const Icon(Icons.check_circle_outline, size: 17),
                    label: const Text('Approve'),
                  ),
                  OutlinedButton.icon(
                    onPressed: onReject,
                    icon: const Icon(Icons.cancel_outlined, size: 17),
                    label: const Text('Reject'),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _HierarchyNote extends StatelessWidget {
  const _HierarchyNote({required this.isCeo});

  final bool isCeo;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: AppColors.primaryPurple.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(12),
    ),
    child: Text(
      isCeo
          ? 'CEO sees eligible pending requests and decision history, including GM leave. First decision is final in this preview.'
          : 'GM can decide employee, Tentative Sheet Admin, and Store Keeper leave. GM leave is visible to CEO only.',
      style: const TextStyle(color: AppColors.white, fontSize: 11),
    ),
  );
}

class _PreviewNotice extends StatelessWidget {
  const _PreviewNotice();

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(9),
    decoration: BoxDecoration(
      color: const Color(0xFF30213C),
      borderRadius: BorderRadius.circular(9),
    ),
    child: const Text(
      'Preview data only · decisions are stored in memory on this device and are not shared with other users.',
      textAlign: TextAlign.center,
      style: TextStyle(color: AppColors.white, fontSize: 10),
    ),
  );
}

String _roleLabel(UserRole role) => switch (role) {
  UserRole.employee || UserRole.manager => 'Employee',
  UserRole.administrator => 'Tentative Sheet Admin',
  UserRole.gmAdministrator => 'GM Admin',
  UserRole.ceoSuperAdmin => 'CEO',
  UserRole.storeKeeper => 'Store Keeper',
};

String _date(DateTime date) =>
    '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}';
