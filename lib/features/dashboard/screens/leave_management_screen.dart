import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:printing/printing.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/utils/dispose_after_frame.dart';
import '../../auth/models/auth_session.dart';
import '../models/leave_management_data.dart';
import '../services/leave_application_pdf.dart';
import '../services/leave_management_service.dart';

enum _LeaveSection { mine, team, approvals, policy }

enum _StatusFilter { all, pending, approved, rejected, cancelled }

class LeaveManagementScreen extends StatefulWidget {
  const LeaveManagementScreen({
    super.key,
    required this.session,
    this.service = const UnconfiguredLeaveManagementService(),
    this.showBackButton = false,
    this.reviewScope = LeaveReviewScope.all,
    this.initialPolicyTab = false,
  });

  final AuthSession session;
  final LeaveManagementService service;
  final bool showBackButton;
  final LeaveReviewScope reviewScope;
  final bool initialPolicyTab;

  @override
  State<LeaveManagementScreen> createState() => _LeaveManagementScreenState();
}

class _LeaveManagementScreenState extends State<LeaveManagementScreen> {
  _LeaveSection _section = _LeaveSection.mine;
  _StatusFilter _statusFilter = _StatusFilter.all;
  LeaveType? _typeFilter;
  final List<LeaveApplication> _justSubmitted = [];
  final int _year = DateTime.now().year;
  late Stream<LeaveManagementOverview> _overviewStream;
  bool _isRefreshing = false;

  bool get _canAccessPrivilegedSections =>
      widget.session.user.role == UserRole.ceoSuperAdmin ||
      widget.session.user.hasAnyDuty(const [
        'leaveApproval',
        'employeeLeave',
        'staffLeave',
      ]);

  bool get _canManagePolicy =>
      widget.session.user.role == UserRole.ceoSuperAdmin;

  bool get _canApplyForLeave =>
      widget.session.user.role != UserRole.ceoSuperAdmin;

  @override
  void initState() {
    super.initState();
    if (widget.initialPolicyTab && _canManagePolicy) {
      _section = _LeaveSection.policy;
    } else if (widget.session.user.role == UserRole.ceoSuperAdmin ||
        widget.session.user.hasAnyDuty(const [
          'leaveApproval',
          'employeeLeave',
          'staffLeave',
        ])) {
      _section = _LeaveSection.approvals;
    }
    _overviewStream = _watch();
  }

  @override
  void didUpdateWidget(covariant LeaveManagementScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.service != widget.service ||
        oldWidget.session.user.id != widget.session.user.id) {
      _overviewStream = _watch();
    }
  }

  Stream<LeaveManagementOverview> _watch() {
    return widget.service.watchForEmployee(
      employeeId: widget.session.user.id,
      year: _year,
    );
  }

  Future<void> _refresh() async {
    setState(() {
      _isRefreshing = true;
      _overviewStream = _watch();
    });
    await Future<void>.delayed(const Duration(milliseconds: 350));
    if (mounted) setState(() => _isRefreshing = false);
  }

  Future<void> _showTypeFilter() async {
    final selected = await showModalBottomSheet<Object?>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (context) => _TypeFilterSheet(selected: _typeFilter),
    );
    if (selected is LeaveType) {
      setState(() => _typeFilter = selected);
    } else if (selected == false) {
      setState(() => _typeFilter = null);
    }
  }

  Future<void> _applyLeave(
    LeaveManagementOverview? overview, {
    LeaveApplication? existing,
  }) async {
    final submitted = await showModalBottomSheet<LeaveApplication>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => _LeaveApplicationForm(
        service: widget.service,
        employeeId: widget.session.user.id,
        balances: overview?.balances ?? const [],
        policy: overview?.policy,
        existingApplications: overview?.applications ?? const [],
        existingApplication: existing,
      ),
    );
    if (!mounted || submitted == null) return;
    setState(() {
      _justSubmitted.removeWhere((application) => application.id == submitted.id);
      _justSubmitted.insert(0, submitted);
    });
    await _refresh();
    if (!mounted) return;
    _showMessage(
      existing == null
          ? 'Application submitted · ${submitted.status.label}'
          : 'Leave dates updated · ${submitted.status.label}',
    );
  }

  List<LeaveApplication> _filteredApplications(
    List<LeaveApplication> applications,
  ) {
    return applications.where((application) {
      final matchesStatus = switch (_statusFilter) {
        _StatusFilter.all => true,
        _StatusFilter.pending => application.status == LeaveStatus.pending,
        _StatusFilter.approved => application.status == LeaveStatus.approved,
        _StatusFilter.rejected => application.status == LeaveStatus.rejected,
        _StatusFilter.cancelled => application.status == LeaveStatus.cancelled,
      };
      return matchesStatus &&
          (_typeFilter == null || application.type == _typeFilter);
    }).toList()..sort((a, b) => b.submittedAt.compareTo(a.submittedAt));
  }

  bool _matchesReviewScope(String? role) => switch (widget.reviewScope) {
    LeaveReviewScope.all => true,
    LeaveReviewScope.employees => role == 'Employee' || role == 'Manager',
    LeaveReviewScope.staff =>
      role == 'Tentative Sheet Admin' ||
          role == 'Store Keeper' ||
          role == 'GM Admin',
  };

  Future<void> _openDetails(
    LeaveApplication application,
    LeaveManagementOverview overview, {
    bool canEdit = false,
  }) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => _LeaveDetailsSheet(
        application: application,
        policy: overview.policy,
        canCancel:
            application.status == LeaveStatus.pending &&
            overview.policy?.allowPendingCancellation == true,
        onCancel: () => _cancelApplication(application),
        onEdit: canEdit && application.status == LeaveStatus.pending
            ? () => Navigator.of(context).pop('edit')
            : null,
        onRequestChange: application.status == LeaveStatus.approved
            ? () => _requestLeaveChange(application)
            : null,
      ),
    );
    if (action == 'edit' && mounted) {
      await _applyLeave(overview, existing: application);
    }
  }

  Future<void> _requestLeaveChange(LeaveApplication application) async {
    final reason = await showDialog<String>(
      context: context,
      builder: (dialogContext) => const _LeaveChangeReasonDialog(),
    );
    if (!mounted || reason == null || reason.length < 3) return;
    try {
      await widget.service.requestApprovedLeaveChange(
        applicationId: application.id,
        reason: reason,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Change request sent for approval.')),
        );
      }
    } on LeaveManagementServiceException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error.message)));
      }
    }
  }

  Future<void> _cancelApplication(LeaveApplication application) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Cancel leave application?'),
        content: const Text(
          'This will request cancellation of the pending application.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep Application'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Cancel Application'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    try {
      final updated = await widget.service.cancelApplication(
        employeeId: widget.session.user.id,
        applicationId: application.id,
      );
      if (!mounted) return;
      Navigator.of(context).pop();
      await _refresh();
      if (mounted) _showMessage('Application ${updated.status.label}.');
    } on LeaveManagementServiceException catch (error) {
      if (mounted) _showMessage(error.message);
    }
  }

  Future<void> _decideApplication(
    LeaveApplication application,
    LeaveDecision decision,
  ) async {
    String? comment;
    if (decision == LeaveDecision.rejected) {
      comment = await _askRejectionReason();
      if (!mounted || comment == null) return;
    } else {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Approve leave application?'),
          content: Text(
            'Approve ${application.type.label} for '
            '${_dateRange(application.fromDate, application.toDate)}?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Approve'),
            ),
          ],
        ),
      );
      if (!mounted || confirmed != true) return;
    }

    try {
      final updated = await widget.service.decideApproval(
        approverId: widget.session.user.id,
        applicationId: application.id,
        decision: decision,
        comment: comment,
      );
      if (!mounted) return;
      await _refresh();
      if (mounted) _showMessage('Decision recorded · ${updated.status.label}');
    } on LeaveManagementServiceException catch (error) {
      if (mounted) _showMessage(error.message);
    }
  }

  Future<void> _savePolicy({
    required Map<LeaveType, double> annualEntitlements,
    required Iterable<DateTime> holidays,
    required bool active,
    Iterable<DateTime> gazettedHolidays = const [],
    Iterable<DateTime>? companyHolidays,
  }) async {
    try {
      await widget.service.savePolicy(
        annualEntitlements: annualEntitlements,
        holidays: holidays,
        active: active,
        gazettedHolidays: gazettedHolidays,
        companyHolidays: companyHolidays,
      );
      if (!mounted) return;
      await _refresh();
      if (mounted) {
        _showMessage(
          active
              ? 'Leave policy activated.'
              : 'Leave policy saved as inactive.',
        );
      }
    } on LeaveManagementServiceException catch (error) {
      if (mounted) _showMessage(error.message);
    }
  }

  Future<void> _saveEmployeePolicy({
    required String userId,
    required Map<LeaveType, double> annualEntitlements,
    bool useCompanyDefault = false,
  }) async {
    try {
      await widget.service.saveEmployeePolicy(
        userId: userId,
        annualEntitlements: annualEntitlements,
        useCompanyDefault: useCompanyDefault,
      );
      if (!mounted) return;
      await _refresh();
      if (mounted) {
        _showMessage(
          useCompanyDefault
              ? 'Employee now uses the company leave policy.'
              : 'Employee leave policy saved.',
        );
      }
    } on LeaveManagementServiceException catch (error) {
      if (mounted) _showMessage(error.message);
    }
  }

  Future<String?> _askRejectionReason() {
    return showDialog<String>(
      context: context,
      builder: (context) => const _RejectionReasonDialog(),
    );
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.black,
      child: SafeArea(
        child: StreamBuilder<LeaveManagementOverview>(
        stream: _overviewStream,
        builder: (context, snapshot) {
          final overview = snapshot.data;
          final sections = _availableSections(overview);
          final section = sections.contains(_section)
              ? _section
              : sections.first;

          return Column(
            children: [
              _LeaveHeader(
                year: _year,
                isRefreshing: _isRefreshing,
                hasTypeFilter: _typeFilter != null,
                showBackButton: widget.showBackButton,
                onBack: () => Navigator.of(context).pop(),
                onRefresh: _refresh,
                onFilter: _showTypeFilter,
              ),
              if (sections.length > 1)
                _SectionSelector(
                  selected: section,
                  sections: sections,
                  onSelected: (selected) => setState(() => _section = selected),
                ),
              Expanded(
                child: RefreshIndicator(
                  color: AppColors.primaryPurple,
                  onRefresh: _refresh,
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(18, 8, 18, 16),
                    children: [
                      if (snapshot.connectionState == ConnectionState.waiting &&
                          overview == null)
                        const _LoadingLeaveContent()
                      else if (snapshot.hasError && overview == null)
                        _LeaveUnavailableCard(
                          message:
                              snapshot.error
                                  is LeaveManagementServiceUnavailableException
                              ? (snapshot.error
                                        as LeaveManagementServiceUnavailableException)
                                    .message
                              : 'Leave information could not be loaded. '
                                    '${snapshot.error}',
                          onRetry: _refresh,
                        )
                      else if (overview != null) ...[
                        if (overview.policy?.isActive == true &&
                            (widget.session.user.role == UserRole.employee ||
                                widget.session.user.role ==
                                    UserRole.manager)) ...[
                          _LeaveBalancesSection(balances: overview.balances),
                          const SizedBox(height: 17),
                        ] else ...[
                          _LeavePolicyNotice(policy: overview.policy),
                          const SizedBox(height: 17),
                        ],
                        switch (section) {
                          _LeaveSection.mine => _myLeavesSection(overview),
                          _LeaveSection.team => _teamLeavesSection(overview),
                          _LeaveSection.approvals => _approvalsSection(
                            overview,
                          ),
                          _LeaveSection.policy => _LeavePolicyEditor(
                            policy: overview.policy,
                            employees: overview.employees,
                            onSave: _savePolicy,
                            onSaveEmployeePolicy: _saveEmployeePolicy,
                          ),
                        },
                        if (overview.policy?.isActive == true &&
                            section != _LeaveSection.policy) ...[
                          const SizedBox(height: 17),
                          _HolidayCalendar(
                            companyHolidays: overview.policy!.companyHolidays,
                            gazettedHolidays: overview.policy!.gazettedHolidays,
                            approvedLeaveDates: _approvedLeaveDatesFor(
                              overview.applications,
                            ),
                          ),
                        ],
                      ],
                      const SizedBox(height: 18),
                    ],
                  ),
                ),
              ),
              if (_canApplyForLeave)
                _ApplyLeaveBottomButton(onPressed: () => _applyLeave(overview)),
            ],
          );
        },
      ),
      ),
    );
  }

  List<_LeaveSection> _availableSections(LeaveManagementOverview? overview) {
    final canViewTeam =
        _canAccessPrivilegedSections &&
        (overview == null || overview.canViewTeamLeaves);
    final canApprove =
        _canAccessPrivilegedSections &&
        (overview == null || overview.canApproveLeaves);
    final sections = <_LeaveSection>[
      if (_canApplyForLeave) _LeaveSection.mine,
      if (canViewTeam) _LeaveSection.team,
      if (canApprove) _LeaveSection.approvals,
      if (_canManagePolicy) _LeaveSection.policy,
    ];
    if (sections.isEmpty) sections.add(_LeaveSection.mine);
    return sections;
  }

  Widget _myLeavesSection(LeaveManagementOverview overview) {
    final knownIds = overview.applications.map((application) => application.id);
    final applications = _filteredApplications([
      ..._justSubmitted.where(
        (application) => !knownIds.contains(application.id),
      ),
      ...overview.applications,
    ]);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                'My Applications',
                style: TextStyle(
                  color: AppColors.white,
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            if (_typeFilter != null)
              TextButton(
                onPressed: () => setState(() => _typeFilter = null),
                child: const Text('Clear type'),
              ),
          ],
        ),
        const SizedBox(height: 10),
        _StatusFilters(
          selected: _statusFilter,
          onSelected: (filter) => setState(() => _statusFilter = filter),
        ),
        const SizedBox(height: 12),
        if (applications.isEmpty)
          _EmptyLeaveState(
            title: _statusFilter == _StatusFilter.all
                ? 'No leave applications yet'
                : 'No ${_statusFilter.label.toLowerCase()} applications',
            message: 'Your leave applications will appear here.',
            icon: Icons.event_note_outlined,
          )
        else
          for (final application in applications)
            Padding(
              padding: const EdgeInsets.only(bottom: 11),
              child: _ApplicationCard(
                application: application,
                onDetails: () => _openDetails(
                  application,
                  overview,
                  canEdit: true,
                ),
              ),
            ),
      ],
    );
  }

  Widget _teamLeavesSection(LeaveManagementOverview overview) {
    if (!_canAccessPrivilegedSections || !overview.canViewTeamLeaves) {
      return const _EmptyLeaveState(
        title: 'Team access unavailable',
        message: 'Your account does not have permission to view team leave.',
        icon: Icons.lock_outline_rounded,
      );
    }
    final visibleLeaves = overview.teamLeaves
        .where((leave) => _matchesReviewScope(leave.department))
        .toList();
    if (visibleLeaves.isEmpty) {
      return const _EmptyLeaveState(
        title: 'No team leave records',
        message: 'There are no team leave records for this period.',
        icon: Icons.groups_outlined,
      );
    }
    final sorted = [...visibleLeaves]
      ..sort((a, b) => a.fromDate.compareTo(b.fromDate));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Team Leave Timeline',
          style: TextStyle(
            color: AppColors.white,
            fontSize: 17,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 12),
        const _LeaveLegend(),
        const SizedBox(height: 12),
        for (final leave in sorted)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: _TeamLeaveCard(leave: leave),
          ),
      ],
    );
  }

  Widget _approvalsSection(LeaveManagementOverview overview) {
    if (!_canAccessPrivilegedSections || !overview.canApproveLeaves) {
      return const _EmptyLeaveState(
        title: 'Approval access unavailable',
        message: 'Your account is not authorized to approve leave.',
        icon: Icons.lock_outline_rounded,
      );
    }
    final pending =
        overview.approvalRequests
            .where(
              (application) =>
                  application.status == LeaveStatus.pending &&
                  _matchesReviewScope(application.employeeRole),
            )
            .toList()
          ..sort((a, b) => a.submittedAt.compareTo(b.submittedAt));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Pending Approvals  ·  ${pending.length}',
          style: const TextStyle(
            color: AppColors.white,
            fontSize: 17,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 12),
        const _LeaveLegend(),
        const SizedBox(height: 12),
        if (pending.isEmpty)
          const _EmptyLeaveState(
            title: 'All caught up',
            message: 'There are no pending leave approvals.',
            icon: Icons.task_alt_rounded,
          )
        else
          for (final application in pending)
            Padding(
              padding: const EdgeInsets.only(bottom: 11),
              child: _ApplicationCard(
                application: application,
                showEmployeeId: true,
                onDetails: () => _openDetails(application, overview),
                approvalActions: Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => _decideApplication(
                          application,
                          LeaveDecision.rejected,
                        ),
                        child: const Text('Reject'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: FilledButton(
                        onPressed: () => _decideApplication(
                          application,
                          LeaveDecision.approved,
                        ),
                        child: const Text('Approve'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
      ],
    );
  }
}

class _LeaveLegend extends StatelessWidget {
  const _LeaveLegend();

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
    decoration: BoxDecoration(
      color: AppColors.darkSurface,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: AppColors.white.withValues(alpha: 0.08)),
    ),
    child: const Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Leave key',
          style: TextStyle(
            color: AppColors.white,
            fontSize: 13,
            fontWeight: FontWeight.w700,
          ),
        ),
        SizedBox(height: 8),
        Wrap(
          spacing: 12,
          runSpacing: 8,
          children: [
            _LeaveLegendDot(label: 'WS · Present', color: Color(0xFF31C982)),
            _LeaveLegendDot(label: 'LWP', color: Color(0xFFBD83F2)),
            _LeaveLegendDot(label: 'CL', color: Color(0xFFF2C14E)),
            _LeaveLegendDot(label: 'SL', color: Color(0xFFE8943A)),
            _LeaveLegendDot(label: 'EOL', color: Color(0xFFE56B8A)),
            _LeaveLegendDot(label: 'Half Day / STL', color: Color(0xFF64B5F6)),
            _LeaveLegendDot(label: 'H · Holiday', color: Color(0xFF8A8A92)),
            _LeaveLegendDot(label: 'SB · Standby', color: Color(0xFFFFB454)),
            _LeaveLegendDot(
              label: 'Weekend · No record',
              color: Color(0xFF65656A),
            ),
          ],
        ),
      ],
    ),
  );
}

class _LeaveLegendDot extends StatelessWidget {
  const _LeaveLegendDot({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 8,
        height: 8,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      ),
      const SizedBox(width: 5),
      Text(
        label,
        style: TextStyle(
          color: AppColors.white.withValues(alpha: 0.72),
          fontSize: 11,
        ),
      ),
    ],
  );
}

class _LeaveHeader extends StatelessWidget {
  const _LeaveHeader({
    required this.year,
    required this.isRefreshing,
    required this.hasTypeFilter,
    required this.showBackButton,
    required this.onBack,
    required this.onRefresh,
    required this.onFilter,
  });

  final int year;
  final bool isRefreshing;
  final bool hasTypeFilter;
  final bool showBackButton;
  final VoidCallback onBack;
  final VoidCallback onRefresh;
  final VoidCallback onFilter;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(18, 14, 14, 8),
    child: Row(
      children: [
        if (showBackButton)
          IconButton(
            constraints: const BoxConstraints.tightFor(width: 36, height: 36),
            padding: EdgeInsets.zero,
            tooltip: 'Back',
            onPressed: onBack,
            icon: const Icon(Icons.arrow_back_rounded, color: AppColors.white),
          ),
        Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            color: AppColors.primaryPurple.withValues(alpha: 0.18),
            borderRadius: BorderRadius.circular(14),
          ),
          child: const Icon(
            Icons.beach_access_outlined,
            color: AppColors.primaryPurple,
          ),
        ),
        const SizedBox(width: 11),
        const Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Leave Management',
                style: TextStyle(
                  color: AppColors.white,
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                ),
              ),
              SizedBox(height: 3),
              Text(
                'My Leave Overview',
                style: TextStyle(color: Colors.white60, fontSize: 11),
              ),
            ],
          ),
        ),
        if (!showBackButton)
          Text(
            '$year',
            style: TextStyle(
              color: AppColors.white.withValues(alpha: 0.55),
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
          ),
        IconButton(
          tooltip: 'Filter leave types',
          onPressed: onFilter,
          icon: Icon(
            hasTypeFilter
                ? Icons.filter_alt_rounded
                : Icons.filter_alt_outlined,
            color: hasTypeFilter
                ? AppColors.primaryPurple
                : AppColors.white.withValues(alpha: 0.75),
          ),
        ),
        IconButton(
          tooltip: 'Refresh leave data',
          onPressed: isRefreshing ? null : onRefresh,
          icon: isRefreshing
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.refresh_rounded, color: AppColors.white),
        ),
      ],
    ),
  );
}

class _SectionSelector extends StatelessWidget {
  const _SectionSelector({
    required this.selected,
    required this.sections,
    required this.onSelected,
  });

  final _LeaveSection selected;
  final List<_LeaveSection> sections;
  final ValueChanged<_LeaveSection> onSelected;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 46,
    child: ListView(
      padding: const EdgeInsets.symmetric(horizontal: 18),
      scrollDirection: Axis.horizontal,
      children: [
        for (final section in sections)
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: ChoiceChip(
              label: Text(_sectionLabel(section)),
              selected: selected == section,
              onSelected: (_) => onSelected(section),
              selectedColor: AppColors.primaryPurple.withValues(alpha: 0.25),
              backgroundColor: AppColors.darkSurface,
              side: BorderSide(
                color: selected == section
                    ? AppColors.primaryPurple
                    : AppColors.white.withValues(alpha: 0.08),
              ),
              labelStyle: TextStyle(
                color: selected == section
                    ? AppColors.white
                    : AppColors.white.withValues(alpha: 0.65),
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
      ],
    ),
  );
}

class _LeavePolicyNotice extends StatelessWidget {
  const _LeavePolicyNotice({required this.policy});

  final LeavePolicy? policy;

  @override
  Widget build(BuildContext context) {
    final isActive = policy?.isActive == true;
    final isConfigured = policy != null;
    return Card(
      color: isActive ? const Color(0xFF1E382B) : const Color(0xFF3A2D1D),
      child: ListTile(
        leading: Icon(
          isActive ? Icons.check_circle_outline : Icons.info_outline_rounded,
          color: isActive ? const Color(0xFF7FE0A0) : const Color(0xFFFFBD67),
        ),
        title: Text(
          isActive
              ? 'Leave policy active'
              : isConfigured
              ? 'Leave policy inactive'
              : 'Leave policy not configured',
        ),
        subtitle: Text(
          isActive
              ? 'Company leave applications use the active policy settings.'
              : isConfigured
              ? 'Saved policy settings are not active. The Director can activate '
                    'them from the Policy section.'
              : 'CL, SL, and EOL balances will not be calculated and those '
                    'applications cannot be submitted until the Director activates '
                    'the policy.',
        ),
      ),
    );
  }
}

class _LeavePolicyEditor extends StatefulWidget {
  const _LeavePolicyEditor({
    required this.policy,
    required this.employees,
    required this.onSave,
    required this.onSaveEmployeePolicy,
  });

  final LeavePolicy? policy;
  final List<LeavePolicyEmployee> employees;
  final Future<void> Function({
    required Map<LeaveType, double> annualEntitlements,
    required Iterable<DateTime> holidays,
    required bool active,
    Iterable<DateTime> gazettedHolidays,
    Iterable<DateTime> companyHolidays,
  })
  onSave;
  final Future<void> Function({
    required String userId,
    required Map<LeaveType, double> annualEntitlements,
    bool useCompanyDefault,
  })
  onSaveEmployeePolicy;

  @override
  State<_LeavePolicyEditor> createState() => _LeavePolicyEditorState();
}

class _LeavePolicyEditorState extends State<_LeavePolicyEditor> {
  final _formKey = GlobalKey<FormState>();
  late final _controllers = {
    LeaveType.casual: _controllerFor(LeaveType.casual),
    LeaveType.sick: _controllerFor(LeaveType.sick),
    LeaveType.extraordinary: _controllerFor(LeaveType.extraordinary),
  };
  late bool _active = widget.policy?.isActive ?? false;
  late final _companyHolidaysController = TextEditingController(
    text:
        (widget.policy?.companyHolidays.toList() ??
                widget.policy?.holidays.toList() ??
                [])
            .map(_dateKey)
            .toList()
            .join('\n'),
  );
  late final _gazettedHolidaysController = TextEditingController(
    text: (widget.policy?.gazettedHolidays.toList() ?? [])
        .map(_dateKey)
        .toList()
        .join('\n'),
  );
  String? _holidayCategoryError;
  bool _isSaving = false;
  String? _selectedEmployeeId;
  late final _employeeControllers = {
    LeaveType.casual: TextEditingController(),
    LeaveType.sick: TextEditingController(),
    LeaveType.extraordinary: TextEditingController(),
  };
  bool _savingEmployeePolicy = false;

  TextEditingController _controllerFor(LeaveType type) => TextEditingController(
    text: widget.policy?.annualEntitlements[type]?.toString() ?? '',
  );

  @override
  void initState() {
    super.initState();
    _companyHolidaysController.addListener(_refreshCalendar);
    _gazettedHolidaysController.addListener(_refreshCalendar);
  }

  void _refreshCalendar() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    _companyHolidaysController
      ..removeListener(_refreshCalendar)
      ..dispose();
    _gazettedHolidaysController
      ..removeListener(_refreshCalendar)
      ..dispose();
    for (final controller in _employeeControllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  void _selectEmployee(String? userId) {
    setState(() {
      _selectedEmployeeId = userId;
      final override = userId == null
          ? null
          : widget.policy?.entitlementFor(userId);
      for (final type in const [
        LeaveType.casual,
        LeaveType.sick,
        LeaveType.extraordinary,
      ]) {
        final value =
            override?.annualEntitlements[type] ??
            widget.policy?.annualEntitlements[type];
        _employeeControllers[type]!.text = value?.toString() ?? '';
      }
    });
  }

  Future<void> _saveSelectedEmployeePolicy({
    bool useCompanyDefault = false,
  }) async {
    final userId = _selectedEmployeeId;
    if (userId == null || _savingEmployeePolicy) return;
    final entitlements = <LeaveType, double>{};
    if (!useCompanyDefault) {
      for (final type in const [
        LeaveType.casual,
        LeaveType.sick,
        LeaveType.extraordinary,
      ]) {
        final parsed = double.tryParse(_employeeControllers[type]!.text.trim());
        if (parsed == null || !parsed.isFinite || parsed < 0) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Enter a non-negative number of days.'),
            ),
          );
          return;
        }
        entitlements[type] = parsed;
      }
    }
    setState(() => _savingEmployeePolicy = true);
    try {
      await widget.onSaveEmployeePolicy(
        userId: userId,
        annualEntitlements: entitlements,
        useCompanyDefault: useCompanyDefault,
      );
    } finally {
      if (mounted) setState(() => _savingEmployeePolicy = false);
    }
  }

  List<DateTime> _previewHolidayDates(TextEditingController controller) {
    return controller.text
        .split(RegExp(r'[\s,;]+'))
        .where((value) => value.isNotEmpty)
        .map(DateTime.tryParse)
        .whereType<DateTime>()
        .map(_dateOnly)
        .toList(growable: false);
  }

  String? _validateEntitlement(String? value) {
    final parsed = double.tryParse(value?.trim() ?? '');
    if (parsed == null || !parsed.isFinite || parsed < 0) {
      return 'Enter a non-negative number of days.';
    }
    return null;
  }

  List<DateTime> _holidayDates(TextEditingController controller) => controller
      .text
      .split(RegExp(r'[\s,;]+'))
      .where((value) => value.isNotEmpty)
      .map(DateTime.parse)
      .toList(growable: false);

  String? _validateHolidays(String? value) {
    final dates = (value ?? '')
        .split(RegExp(r'[\s,;]+'))
        .where((date) => date.isNotEmpty)
        .toList();
    if (dates.length > 500) return 'Enter no more than 500 holiday dates.';
    final parsedDates = <String>{};
    for (final date in dates) {
      final parsed = DateTime.tryParse(date);
      if (parsed == null || _dateKey(parsed) != date) {
        return 'Use valid dates in YYYY-MM-DD format.';
      }
      if (!parsedDates.add(date)) return 'Remove duplicate holiday dates.';
    }
    return null;
  }

  Future<void> _save() async {
    if (_isSaving || !_formKey.currentState!.validate()) return;
    final companyHolidays = _holidayDates(_companyHolidaysController);
    final gazettedHolidays = _holidayDates(_gazettedHolidaysController);
    if (companyHolidays
        .toSet()
        .intersection(gazettedHolidays.toSet())
        .isNotEmpty) {
      setState(
        () => _holidayCategoryError =
            'A holiday date cannot be both company and gazetted.',
      );
      return;
    }
    setState(() => _holidayCategoryError = null);
    final entitlements = {
      for (final entry in _controllers.entries)
        entry.key: double.parse(entry.value.text.trim()),
    };
    setState(() => _isSaving = true);
    try {
      await widget.onSave(
        annualEntitlements: entitlements,
        holidays: {...companyHolidays, ...gazettedHolidays},
        active: _active,
        companyHolidays: companyHolidays,
        gazettedHolidays: gazettedHolidays,
      );
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) => Form(
    key: _formKey,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Director Leave Policy', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 6),
        const Text(
          'Configure annual entitlements. No day limits are assumed. '
          'Balances use approved leave only; unused days do not carry over.',
        ),
        const SizedBox(height: 18),
        const Text(
          'Employee leave policy',
          style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
        ),
        const SizedBox(height: 6),
        const Text(
          'Select an employee to set a separate CL, SL, and EOL policy. '
          'If none is saved, that employee uses the company policy below.',
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          initialValue: _selectedEmployeeId,
          decoration: const InputDecoration(labelText: 'Select employee'),
          items: [
            for (final employee in widget.employees)
              DropdownMenuItem(
                value: employee.id,
                child: Text(
                  employee.employeeId.isEmpty
                      ? employee.fullName
                      : '${employee.fullName} · ${employee.employeeId}',
                ),
              ),
          ],
          onChanged: _savingEmployeePolicy ? null : _selectEmployee,
        ),
        if (_selectedEmployeeId != null) ...[
          const SizedBox(height: 12),
          for (final type in const [
            LeaveType.casual,
            LeaveType.sick,
            LeaveType.extraordinary,
          ]) ...[
            TextFormField(
              controller: _employeeControllers[type],
              decoration: InputDecoration(
                labelText: '${type.label} days for this employee',
                suffixText: 'days',
              ),
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
            ),
            const SizedBox(height: 12),
          ],
          FilledButton.icon(
            onPressed: _savingEmployeePolicy
                ? null
                : () => _saveSelectedEmployeePolicy(),
            icon: const Icon(Icons.person_outline),
            label: const Text('Save employee leave policy'),
          ),
          const SizedBox(height: 8),
          OutlinedButton(
            onPressed: _savingEmployeePolicy
                ? null
                : () => _saveSelectedEmployeePolicy(useCompanyDefault: true),
            child: const Text('Use company policy for this employee'),
          ),
        ],
        const SizedBox(height: 22),
        const Text(
          'Company leave policy',
          style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
        ),
        const SizedBox(height: 12),
        const SizedBox(height: 16),
        for (final type in const [
          LeaveType.casual,
          LeaveType.sick,
          LeaveType.extraordinary,
        ]) ...[
          TextFormField(
            controller: _controllers[type],
            decoration: InputDecoration(
              labelText: '${type.label} annual days',
              suffixText: 'days',
            ),
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            validator: _validateEntitlement,
          ),
          const SizedBox(height: 12),
        ],
        TextFormField(
          controller: _companyHolidaysController,
          minLines: 2,
          maxLines: 6,
          decoration: const InputDecoration(
            labelText: 'Company holiday dates',
            hintText: 'YYYY-MM-DD, one date per line',
            helperText:
                'These dates lock on the calendar. Leave cannot be applied on them.',
            alignLabelWithHint: true,
          ),
          validator: _validateHolidays,
        ),
        const SizedBox(height: 12),
        TextFormField(
          controller: _gazettedHolidaysController,
          minLines: 2,
          maxLines: 6,
          decoration: const InputDecoration(
            labelText: 'Gazetted holiday dates',
            hintText: 'YYYY-MM-DD, one date per line',
            helperText:
                'These dates lock on the calendar. Leave cannot be applied on them.',
            alignLabelWithHint: true,
          ),
          validator: _validateHolidays,
        ),
        if (_holidayCategoryError != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              _holidayCategoryError!,
              style: const TextStyle(color: Colors.redAccent),
            ),
          ),
        const SizedBox(height: 12),
        _HolidayCalendar(
          companyHolidays: _previewHolidayDates(_companyHolidaysController),
          gazettedHolidays: _previewHolidayDates(_gazettedHolidaysController),
        ),
        const SizedBox(height: 12),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Activate leave policy'),
          subtitle: Text(
            _active
                ? 'Employees can apply against these configured balances.'
                : 'Annual leave balances remain unavailable while inactive.',
          ),
          value: _active,
          onChanged: _isSaving
              ? null
              : (value) => setState(() => _active = value),
        ),
        const SizedBox(height: 8),
        FilledButton.icon(
          onPressed: _isSaving ? null : _save,
          icon: _isSaving
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.save_outlined),
          label: Text(_active ? 'Save and activate' : 'Save inactive policy'),
        ),
      ],
    ),
  );
}

class _HolidayCalendar extends StatefulWidget {
  const _HolidayCalendar({
    required this.companyHolidays,
    required this.gazettedHolidays,
    this.approvedLeaveDates = const {},
  });

  final Iterable<DateTime> companyHolidays;
  final Iterable<DateTime> gazettedHolidays;
  final Iterable<DateTime> approvedLeaveDates;

  @override
  State<_HolidayCalendar> createState() => _HolidayCalendarState();
}

class _HolidayCalendarState extends State<_HolidayCalendar> {
  late DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);

  Set<String> get _companyKeys => widget.companyHolidays.map(_dateKey).toSet();
  Set<String> get _gazettedKeys =>
      widget.gazettedHolidays.map(_dateKey).toSet();
  Set<String> get _leaveKeys => widget.approvedLeaveDates.map(_dateKey).toSet();

  @override
  Widget build(BuildContext context) {
    final firstWeekday = DateTime(_month.year, _month.month, 1).weekday;
    final daysInMonth = DateTime(_month.year, _month.month + 1, 0).day;
    final leading = firstWeekday - 1;
    final cells = leading + daysInMonth;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.darkSurface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.white.withValues(alpha: 0.08)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Holiday calendar',
            style: TextStyle(
              color: AppColors.white,
              fontSize: 16,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Locked dates cannot be used for leave.',
            style: TextStyle(
              color: AppColors.white.withValues(alpha: 0.64),
              fontSize: 12,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              IconButton(
                tooltip: 'Previous month',
                onPressed: () => setState(() {
                  _month = DateTime(_month.year, _month.month - 1);
                }),
                icon: const Icon(Icons.chevron_left_rounded),
              ),
              Expanded(
                child: Text(
                  '${_monthNames[_month.month - 1]} ${_month.year}',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: AppColors.white,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Next month',
                onPressed: () => setState(() {
                  _month = DateTime(_month.year, _month.month + 1);
                }),
                icon: const Icon(Icons.chevron_right_rounded),
              ),
            ],
          ),
          Row(
            children: [
              for (final label in const ['M', 'T', 'W', 'T', 'F', 'S', 'S'])
                Expanded(
                  child: Text(
                    label,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: AppColors.white.withValues(alpha: 0.55),
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: cells,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 7,
              mainAxisSpacing: 4,
              crossAxisSpacing: 4,
            ),
            itemBuilder: (context, index) {
              if (index < leading) return const SizedBox.shrink();
              final day = index - leading + 1;
              final date = DateTime(_month.year, _month.month, day);
              final key = _dateKey(date);
              final gazetted = _gazettedKeys.contains(key);
              final company = _companyKeys.contains(key);
              final onLeave = _leaveKeys.contains(key);
              final locked = gazetted || company || onLeave;
              final color = onLeave
                  ? const Color(0xFFE53935)
                  : gazetted
                  ? const Color(0xFFE56B8A)
                  : company
                  ? const Color(0xFFF2C14E)
                  : AppColors.white.withValues(alpha: 0.08);
              return Container(
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  '$day',
                  style: TextStyle(
                    color: onLeave
                        ? AppColors.white
                        : locked
                        ? AppColors.black
                        : AppColors.white,
                    fontWeight: locked ? FontWeight.w800 : FontWeight.w500,
                    fontSize: 12,
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 12,
            runSpacing: 6,
            children: const [
              _HolidayLegend(color: Color(0xFFF2C14E), label: 'Company holiday'),
              _HolidayLegend(color: Color(0xFFE56B8A), label: 'Gazetted holiday'),
              _HolidayLegend(color: Color(0xFFE53935), label: 'Approved leave'),
            ],
          ),
        ],
      ),
    );
  }
}

class _HolidayLegend extends StatelessWidget {
  const _HolidayLegend({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 10,
        height: 10,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      ),
      const SizedBox(width: 6),
      Text(label, style: const TextStyle(color: AppColors.white, fontSize: 11)),
    ],
  );
}

Set<DateTime> _approvedLeaveDatesFor(Iterable<LeaveApplication> applications) {
  final dates = <DateTime>{};
  for (final application in applications) {
    if (application.status != LeaveStatus.approved) continue;
    var cursor = _dateOnly(application.fromDate);
    final end = _dateOnly(application.toDate);
    while (!cursor.isAfter(end)) {
      dates.add(cursor);
      cursor = cursor.add(const Duration(days: 1));
    }
    for (final day in application.dayBreakdown) {
      dates.add(_dateOnly(day.date));
    }
  }
  return dates;
}

const _monthNames = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

class _LeaveBalancesSection extends StatelessWidget {
  const _LeaveBalancesSection({required this.balances});
  final List<LeaveBalance> balances;

  static const _types = [
    LeaveType.casual,
    LeaveType.sick,
    LeaveType.extraordinary,
  ];

  @override
  Widget build(BuildContext context) {
    final byType = {for (final balance in balances) balance.type: balance};
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Leave Balances',
          style: TextStyle(
            color: AppColors.white,
            fontSize: 17,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 11),
        LayoutBuilder(
          builder: (context, constraints) {
            final itemWidth = (constraints.maxWidth - 10) / 2;
            return Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (final type in _types)
                  SizedBox(
                    width: itemWidth,
                    child: _LeaveBalanceCard(type: type, balance: byType[type]),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _LeaveBalanceCard extends StatelessWidget {
  const _LeaveBalanceCard({required this.type, required this.balance});
  final LeaveType type;
  final LeaveBalance? balance;

  @override
  Widget build(BuildContext context) {
    final values = switch (type) {
      LeaveType.casual => (
        icon: Icons.wb_sunny_outlined,
        color: const Color(0xFFFFBD67),
        tint: const Color(0xFF3A2D1D),
      ),
      LeaveType.sick => (
        icon: Icons.healing_outlined,
        color: const Color(0xFF72D6C1),
        tint: const Color(0xFF18352F),
      ),
      LeaveType.extraordinary => (
        icon: Icons.flight_takeoff_rounded,
        color: const Color(0xFFBD83F2),
        tint: const Color(0xFF30213C),
      ),
      LeaveType.shortTime => (
        icon: Icons.schedule_rounded,
        color: const Color(0xFF64B5F6),
        tint: const Color(0xFF1E3040),
      ),
    };
    final currentBalance = balance;
    final progress =
        currentBalance == null || currentBalance.entitlementDays <= 0
        ? 0.0
        : (currentBalance.usedDays / currentBalance.entitlementDays).clamp(
            0.0,
            1.0,
          );
    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: values.tint.withValues(alpha: 0.72),
        borderRadius: BorderRadius.circular(17),
        border: Border.all(color: values.color.withValues(alpha: 0.24)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(values.icon, color: values.color, size: 18),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  type.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: AppColors.white,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (currentBalance == null)
            Text(
              'Balance unavailable',
              style: TextStyle(
                color: AppColors.white.withValues(alpha: 0.62),
                fontSize: 12,
              ),
            )
          else ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  _daysLabel(currentBalance.availableDays),
                  style: TextStyle(
                    color: values.color,
                    fontSize: 23,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(width: 4),
                Padding(
                  padding: const EdgeInsets.only(bottom: 3),
                  child: Text(
                    '/ ${_daysLabel(currentBalance.entitlementDays)} days',
                    style: TextStyle(
                      color: AppColors.white.withValues(alpha: 0.55),
                      fontSize: 10,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(99),
              child: LinearProgressIndicator(
                value: progress,
                minHeight: 5,
                backgroundColor: AppColors.white.withValues(alpha: 0.1),
                valueColor: AlwaysStoppedAnimation(values.color),
              ),
            ),
            const SizedBox(height: 7),
            Text(
              '${_daysLabel(currentBalance.usedDays)} days used',
              style: TextStyle(
                color: AppColors.white.withValues(alpha: 0.56),
                fontSize: 10,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _StatusFilters extends StatelessWidget {
  const _StatusFilters({required this.selected, required this.onSelected});
  final _StatusFilter selected;
  final ValueChanged<_StatusFilter> onSelected;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 39,
    child: ListView(
      scrollDirection: Axis.horizontal,
      children: [
        for (final filter in _StatusFilter.values)
          Padding(
            padding: const EdgeInsets.only(right: 7),
            child: ChoiceChip(
              label: Text(filter.label),
              selected: selected == filter,
              onSelected: (_) => onSelected(filter),
              selectedColor: AppColors.primaryPurple,
              backgroundColor: AppColors.darkSurface,
              side: BorderSide(
                color: selected == filter
                    ? AppColors.primaryPurple
                    : AppColors.white.withValues(alpha: 0.1),
              ),
              labelStyle: TextStyle(
                color: selected == filter
                    ? AppColors.white
                    : AppColors.white.withValues(alpha: 0.68),
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
      ],
    ),
  );
}

class _ApplicationCard extends StatelessWidget {
  const _ApplicationCard({
    required this.application,
    required this.onDetails,
    this.showEmployeeId = false,
    this.approvalActions,
  });

  final LeaveApplication application;
  final VoidCallback onDetails;
  final bool showEmployeeId;
  final Widget? approvalActions;

  @override
  Widget build(BuildContext context) {
    final color = _statusColor(application.status);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.darkSurface,
        borderRadius: BorderRadius.circular(17),
        border: Border.all(color: AppColors.white.withValues(alpha: 0.08)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  application.type.label,
                  style: const TextStyle(
                    color: AppColors.white,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              _StatusBadge(label: application.status.label, color: color),
            ],
          ),
          if (showEmployeeId) ...[
            const SizedBox(height: 5),
            Text(
              '${application.employeeName ?? 'Employee'} · '
              '${application.employeeId}',
              style: TextStyle(
                color: AppColors.white.withValues(alpha: 0.52),
                fontSize: 10,
              ),
            ),
          ],
          const SizedBox(height: 10),
          Row(
            children: [
              const Icon(
                Icons.date_range_outlined,
                color: AppColors.primaryPurple,
                size: 15,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  _dateRange(application.fromDate, application.toDate),
                  style: TextStyle(
                    color: AppColors.white.withValues(alpha: 0.77),
                    fontSize: 11,
                  ),
                ),
              ),
              Text(
                _applicationRequestLabel(application),
                style: const TextStyle(
                  color: AppColors.white,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 7),
          Text(
            'Submitted ${_dateLabel(application.submittedAt)}',
            style: TextStyle(
              color: AppColors.white.withValues(alpha: 0.48),
              fontSize: 10,
            ),
          ),
          const SizedBox(height: 7),
          Text(
            application.reason,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: AppColors.white.withValues(alpha: 0.68),
              fontSize: 11,
              height: 1.35,
            ),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: onDetails,
              icon: const Icon(Icons.open_in_new_rounded, size: 14),
              label: const Text('View Details'),
              style: TextButton.styleFrom(
                foregroundColor: AppColors.primaryPurple,
                visualDensity: VisualDensity.compact,
              ),
            ),
          ),
          if (approvalActions != null) ...[
            const SizedBox(height: 2),
            approvalActions!,
          ],
        ],
      ),
    );
  }
}

class _StatusBadge extends StatelessWidget {
  const _StatusBadge({required this.label, required this.color});
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.13),
      borderRadius: BorderRadius.circular(30),
    ),
    child: Text(
      label,
      style: TextStyle(color: color, fontSize: 10, fontWeight: FontWeight.w700),
    ),
  );
}

class _TeamLeaveCard extends StatelessWidget {
  const _TeamLeaveCard({required this.leave});
  final TeamLeaveRecord leave;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: AppColors.darkSurface,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: AppColors.white.withValues(alpha: 0.08)),
    ),
    child: Row(
      children: [
        Container(
          width: 39,
          height: 39,
          decoration: BoxDecoration(
            color: AppColors.primaryPurple.withValues(alpha: 0.17),
            borderRadius: BorderRadius.circular(12),
          ),
          child: const Icon(
            Icons.person_outline_rounded,
            color: AppColors.primaryPurple,
          ),
        ),
        const SizedBox(width: 11),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                leave.employeeName,
                style: const TextStyle(
                  color: AppColors.white,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                '${leave.department} · ${leave.type.label}',
                style: TextStyle(
                  color: AppColors.white.withValues(alpha: 0.58),
                  fontSize: 10,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                _dateRange(leave.fromDate, leave.toDate),
                style: TextStyle(
                  color: AppColors.white.withValues(alpha: 0.74),
                  fontSize: 10,
                ),
              ),
            ],
          ),
        ),
        _StatusBadge(
          label: leave.status.label,
          color: _statusColor(leave.status),
        ),
      ],
    ),
  );
}

class _EmptyLeaveState extends StatelessWidget {
  const _EmptyLeaveState({
    required this.title,
    required this.message,
    required this.icon,
  });
  final String title;
  final String message;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 26),
    decoration: BoxDecoration(
      color: AppColors.darkSurface,
      borderRadius: BorderRadius.circular(17),
      border: Border.all(color: AppColors.white.withValues(alpha: 0.07)),
    ),
    child: Column(
      children: [
        Icon(icon, size: 30, color: AppColors.primaryPurple),
        const SizedBox(height: 10),
        Text(
          title,
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: AppColors.white,
            fontWeight: FontWeight.w700,
            fontSize: 13,
          ),
        ),
        const SizedBox(height: 5),
        Text(
          message,
          textAlign: TextAlign.center,
          style: TextStyle(
            color: AppColors.white.withValues(alpha: 0.56),
            fontSize: 11,
            height: 1.4,
          ),
        ),
      ],
    ),
  );
}

class _LeaveUnavailableCard extends StatelessWidget {
  const _LeaveUnavailableCard({required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(18),
    decoration: BoxDecoration(
      color: AppColors.darkSurface,
      borderRadius: BorderRadius.circular(17),
      border: Border.all(color: AppColors.white.withValues(alpha: 0.08)),
    ),
    child: Column(
      children: [
        const Icon(
          Icons.cloud_off_outlined,
          size: 30,
          color: AppColors.primaryPurple,
        ),
        const SizedBox(height: 10),
        const Text(
          'Leave data unavailable',
          style: TextStyle(
            color: AppColors.white,
            fontSize: 13,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 5),
        Text(
          message,
          textAlign: TextAlign.center,
          style: TextStyle(
            color: AppColors.white.withValues(alpha: 0.58),
            fontSize: 11,
            height: 1.4,
          ),
        ),
        const SizedBox(height: 9),
        TextButton.icon(
          onPressed: onRetry,
          icon: const Icon(Icons.refresh_rounded, size: 16),
          label: const Text('Try again'),
        ),
      ],
    ),
  );
}

class _LoadingLeaveContent extends StatelessWidget {
  const _LoadingLeaveContent();

  @override
  Widget build(BuildContext context) => const Padding(
    padding: EdgeInsets.symmetric(vertical: 45),
    child: Center(
      child: CircularProgressIndicator(color: AppColors.primaryPurple),
    ),
  );
}

class _ApplyLeaveBottomButton extends StatelessWidget {
  const _ApplyLeaveBottomButton({required this.onPressed});
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(18, 10, 18, 12),
    decoration: BoxDecoration(
      color: AppColors.black.withValues(alpha: 0.93),
      border: Border(
        top: BorderSide(color: AppColors.white.withValues(alpha: 0.07)),
      ),
    ),
    child: SizedBox(
      width: double.infinity,
      child: FilledButton.icon(
        onPressed: onPressed,
        icon: const Icon(Icons.add_rounded),
        label: const Text('Apply Leave'),
        style: FilledButton.styleFrom(
          backgroundColor: AppColors.primaryPurple,
          foregroundColor: AppColors.white,
          padding: const EdgeInsets.symmetric(vertical: 14),
          textStyle: const TextStyle(fontWeight: FontWeight.w700),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
      ),
    ),
  );
}

class _TypeFilterSheet extends StatelessWidget {
  const _TypeFilterSheet({required this.selected});
  final LeaveType? selected;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Container(
      padding: const EdgeInsets.fromLTRB(18, 15, 18, 22),
      decoration: const BoxDecoration(
        color: AppColors.darkSurface,
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Filter applications',
            style: TextStyle(
              color: AppColors.white,
              fontSize: 17,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 10),
          for (final type in LeaveType.values)
            Material(
              color: AppColors.darkSurface,
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(type.label),
                trailing: selected == type
                    ? const Icon(
                        Icons.check_rounded,
                        color: AppColors.primaryPurple,
                      )
                    : null,
                onTap: () => Navigator.pop(context, type),
              ),
            ),
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Clear filter'),
          ),
        ],
      ),
    ),
  );
}

class _LeaveApplicationForm extends StatefulWidget {
  const _LeaveApplicationForm({
    required this.service,
    required this.employeeId,
    required this.balances,
    required this.policy,
    required this.existingApplications,
    this.existingApplication,
  });

  final LeaveManagementService service;
  final String employeeId;
  final List<LeaveBalance> balances;
  final LeavePolicy? policy;
  final List<LeaveApplication> existingApplications;
  final LeaveApplication? existingApplication;

  @override
  State<_LeaveApplicationForm> createState() => _LeaveApplicationFormState();
}

class _LeaveApplicationFormState extends State<_LeaveApplicationForm> {
  final _reasonController = TextEditingController();
  final Map<String, LeaveDayPart> _dayParts = {};
  final int _year = DateTime.now().year;
  LeaveType _type = LeaveType.casual;
  DateTime? _fromDate;
  DateTime? _toDate;
  int? _startMinuteOfDay;
  int? _endMinuteOfDay;
  String? _error;
  bool _isSubmitting = false;
  Uint8List? _doctorBytes;
  String? _doctorName;
  String? _doctorContentType;

  @override
  void initState() {
    super.initState();
    final existing = widget.existingApplication;
    if (existing == null) return;
    _type = existing.type;
    _fromDate = _dateOnly(existing.fromDate);
    _toDate = _dateOnly(existing.toDate);
    _reasonController.text = existing.reason;
    _startMinuteOfDay = existing.startMinuteOfDay;
    _endMinuteOfDay = existing.endMinuteOfDay;
    for (final day in existing.dayBreakdown) {
      if (day.part != null) {
        _dayParts[_dateKey(day.date)] = day.part!;
      }
    }
  }

  @override
  void dispose() {
    _reasonController.dispose();
    super.dispose();
  }

  LeaveBalance? get _balance {
    for (final balance in widget.balances) {
      if (balance.type == _type) return balance;
    }
    return null;
  }

  DateTime? get _minimumDate {
    final today = DateTime.now();
    return DateTime(today.year, today.month, today.day);
  }

  Set<DateTime> get _approvedLeaveDates =>
      _approvedLeaveDatesFor(widget.existingApplications);

  bool _isLockedHoliday(DateTime date) =>
      widget.policy?.holidays.contains(_dateOnly(date)) ?? false;

  bool _isApprovedLeaveDate(DateTime date) =>
      _approvedLeaveDates.contains(_dateOnly(date));

  bool _isLockedDate(DateTime date) =>
      _isLockedHoliday(date) || _isApprovedLeaveDate(date);

  DateTime _firstOpenDate(DateTime initial, DateTime first, DateTime last) {
    var cursor = _dateOnly(initial);
    while (!cursor.isAfter(last) && _isLockedDate(cursor)) {
      cursor = cursor.add(const Duration(days: 1));
    }
    if (!cursor.isAfter(last) && !cursor.isBefore(first)) return cursor;
    cursor = _dateOnly(initial);
    while (!cursor.isBefore(first) && _isLockedDate(cursor)) {
      cursor = cursor.subtract(const Duration(days: 1));
    }
    return cursor.isBefore(first) ? first : cursor;
  }

  List<DateTime> get _dates {
    final from = _fromDate;
    final to = _toDate;
    if (from == null || to == null || to.isBefore(from)) return const [];
    return List.generate(
      to.difference(from).inDays + 1,
      (index) => DateTime(from.year, from.month, from.day + index),
    );
  }

  LeaveDayPart _partFor(DateTime date) =>
      _dayParts[_dateKey(date)] ?? LeaveDayPart.fullDay;

  List<LeaveDayBreakdown> get _breakdown => [
    for (final date in _dates)
      LeaveDayBreakdown(
        date: date,
        part: _type == LeaveType.shortTime ? null : _partFor(date),
      ),
  ];

  double get _totalDays =>
      _breakdown.fold(0, (total, day) => total + day.requestedDays);

  int get _requestedMinutes {
    final start = _startMinuteOfDay;
    final end = _endMinuteOfDay;
    return start == null || end == null || end <= start ? 0 : end - start;
  }

  Future<void> _pickDate({required bool isStart}) async {
    final minDate = _minimumDate!;
    final now = DateTime.now();
    final first = isStart
        ? minDate
        : (_fromDate != null && _fromDate!.isAfter(minDate)
              ? _fromDate!
              : minDate);
    final initial = isStart
        ? (_fromDate ?? first)
        : (_toDate ?? _fromDate ?? first);
    final lastDate = DateTime(now.year + 5, 12, 31);
    final safeInitial = _firstOpenDate(
      initial.isBefore(first) ? first : initial,
      first,
      lastDate,
    );
    final selected = await showDialog<DateTime>(
      context: context,
      builder: (dialogContext) => _CasualLeaveDatePicker(
        helpText: isStart ? 'Select from date' : 'Select to date',
        initialDate: safeInitial.isAfter(lastDate) ? lastDate : safeInitial,
        firstDate: first,
        lastDate: lastDate,
        otherDate: isStart ? _toDate : _fromDate,
        pickingStart: isStart,
        lockedDates: widget.policy?.holidays ?? const {},
        approvedLeaveDates: _approvedLeaveDates,
        limitFourDays: _type == LeaveType.casual || _type == LeaveType.sick,
      ),
    );
    if (!mounted || selected == null) return;
    final picked = _dateOnly(selected);
    if (_isLockedHoliday(picked)) {
      setState(() => _error = 'This date is a locked holiday. Leave cannot be applied on it.');
      return;
    }
    if (_isApprovedLeaveDate(picked)) {
      setState(
        () => _error =
            'This date already has approved leave and is locked on the calendar.',
      );
      return;
    }
    var nextFrom = _fromDate;
    var nextTo = _toDate;
    if (_type == LeaveType.shortTime) {
      nextFrom = nextTo = picked;
    } else if (isStart) {
      nextFrom = picked;
      if (nextTo == null || nextTo.isBefore(nextFrom)) nextTo = nextFrom;
    } else {
      nextTo = picked;
    }
    if ((_type == LeaveType.casual || _type == LeaveType.sick) &&
        nextFrom != null &&
        !nextTo.isBefore(nextFrom) &&
        _calendarDayCount(nextFrom, nextTo) > 4) {
      setState(
        () => _error = _type == LeaveType.sick
            ? 'You can select only 4 days. Sick leave cannot be more than 4 calendar days.'
            : 'You can select only 4 days. Casual leave cannot be more than 4 calendar days, including Sundays and gazetted holidays.',
      );
      return;
    }
    setState(() {
      _error = null;
      _fromDate = nextFrom;
      _toDate = nextTo;
      final from = _fromDate;
      final to = _toDate;
      if (from == null || to == null) {
        _dayParts.clear();
      } else {
        _dayParts.removeWhere((key, _) {
          final date = DateTime.tryParse(key);
          return date == null || date.isBefore(from) || date.isAfter(to);
        });
      }
    });
  }

  Future<void> _pickDoctorNote() async {
    final result = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['jpg', 'jpeg', 'png', 'pdf'],
    );
    final file = result.isEmpty ? null : result.first;
    if (!mounted || file == null) return;
    final bytes = await file.readAsBytes();
    final extension = file.extension?.toLowerCase();
    setState(() {
      _doctorBytes = bytes;
      _doctorName = file.name;
      _doctorContentType = extension == 'pdf'
          ? 'application/pdf'
          : extension == 'png'
          ? 'image/png'
          : 'image/jpeg';
      _error = null;
    });
  }

  Future<void> _pickTime({required bool isStart}) async {
    final current = isStart ? _startMinuteOfDay : _endMinuteOfDay;
    final initial = current == null
        ? TimeOfDay(hour: isStart ? 9 : 13, minute: 0)
        : TimeOfDay(hour: current ~/ 60, minute: current % 60);
    final selected = await showTimePicker(
      context: context,
      initialTime: initial,
      helpText: isStart ? 'SELECT START TIME' : 'SELECT END TIME',
    );
    if (!mounted || selected == null) return;
    setState(() {
      _error = null;
      final minutes = selected.hour * 60 + selected.minute;
      if (isStart) {
        _startMinuteOfDay = minutes;
      } else {
        _endMinuteOfDay = minutes;
      }
    });
  }

  String? _leaveConflict() {
    final waiting = widget.existingApplications.any(
      (application) =>
          application.status == LeaveStatus.pending &&
          application.id != widget.existingApplication?.id,
    );
    if (waiting) {
      return 'You already have a leave waiting for approval. You can apply '
          'again after it is approved or rejected.';
    }
    if (_fromDate == null || _toDate == null) return null;
    if (_dates.any(_isLockedHoliday) ||
        (_type == LeaveType.shortTime && _isLockedHoliday(_fromDate!))) {
      return 'Leave cannot be applied on a locked company or gazetted holiday.';
    }
    if (_dates.any(_isApprovedLeaveDate) ||
        (_type == LeaveType.shortTime && _isApprovedLeaveDate(_fromDate!))) {
      return 'These dates already have approved leave and are locked in red on the calendar.';
    }
    final requestedDates = _type == LeaveType.shortTime
        ? {_dateKey(_fromDate!)}
        : _dates.map(_dateKey).toSet();
    if (requestedDates.isEmpty) return null;
    final overlapsApproved = widget.existingApplications.any((application) {
      if (application.status != LeaveStatus.approved) return false;
      return requestedDates.any(_coveredDates(application).contains);
    });
    if (!overlapsApproved) return null;
    return 'These dates already have an approved leave. You cannot apply for '
        'another leave, including a half day or a different leave type, on '
        'the same day.';
  }

  Set<String> _coveredDates(LeaveApplication application) {
    final dates = <String>{};
    var cursor = _dateOnly(application.fromDate);
    final end = _dateOnly(application.toDate);
    while (!cursor.isAfter(end)) {
      dates.add(_dateKey(cursor));
      cursor = cursor.add(const Duration(days: 1));
    }
    for (final day in application.dayBreakdown) {
      dates.add(_dateKey(day.date));
    }
    return dates;
  }

  String? _validate() {
    if (_fromDate == null || _toDate == null) {
      return _type == LeaveType.shortTime
          ? 'Select the STL date.'
          : 'Select both a from date and a to date.';
    }
    if (_toDate!.isBefore(_fromDate!)) {
      return 'The to date must be on or after the from date.';
    }
    if (_dates.any(_isLockedHoliday) ||
        (_fromDate != null && _isLockedHoliday(_fromDate!))) {
      return 'Leave cannot be applied on a locked company or gazetted holiday.';
    }
    if (_dates.any(_isApprovedLeaveDate) ||
        (_fromDate != null && _isApprovedLeaveDate(_fromDate!))) {
      return 'These dates already have approved leave and are locked in red on the calendar.';
    }
    if (_type == LeaveType.shortTime) {
      if ((widget.policy?.nonWorkingWeekdays.contains(_fromDate!.weekday) ??
              _fromDate!.weekday == DateTime.sunday) ||
          (widget.policy?.holidays.contains(_dateOnly(_fromDate!)) ?? false)) {
        return 'STL can only be requested on a scheduled working day.';
      }
      if (_startMinuteOfDay == null || _endMinuteOfDay == null) {
        return 'Select both an STL start time and end time.';
      }
      if (_startMinuteOfDay! < 9 * 60 ||
          _endMinuteOfDay! > 18 * 60 ||
          _endMinuteOfDay! <= _startMinuteOfDay!) {
        return 'STL must be within 9:00 AM–6:00 PM and end after it starts.';
      }
    } else if (_dates.isEmpty || _totalDays <= 0) {
      return 'Select at least one leave day.';
    } else if (_type == LeaveType.sick && _dates.length > 4) {
      return 'Sick leave cannot be more than 4 calendar days.';
    } else if (_type != LeaveType.casual &&
        _type != LeaveType.sick &&
        _dates.length > 5) {
      return 'Continuous leave cannot exceed 5 calendar days.';
    } else if (_dates.length > 31) {
      return 'Leave cannot exceed 31 calendar days.';
    }
    if (_reasonController.text.trim().isEmpty) {
      return 'Enter a reason for your leave application.';
    }
    if (_type != LeaveType.shortTime && widget.policy?.isActive != true) {
      return 'Leave policy not configured. Contact the Director.';
    }
    if (_type != LeaveType.shortTime && _balance == null) {
      return 'Your available balance is unavailable. Try refreshing.';
    }
    final requestYears = _breakdown
        .where((day) => day.requestedDays > 0)
        .map((day) => day.date.year)
        .toSet();
    if (_type != LeaveType.shortTime &&
        requestYears.length == 1 &&
        requestYears.single == _year &&
        _totalDays > _balance!.availableDays) {
      final left = _balance!.availableDays;
      final leftLabel = left == left.roundToDouble()
          ? left.toStringAsFixed(0)
          : left.toStringAsFixed(1);
      final asked = _totalDays == _totalDays.roundToDouble()
          ? _totalDays.toStringAsFixed(0)
          : _totalDays.toStringAsFixed(1);
      return 'You have $leftLabel ${_type.label.toLowerCase()} days left. This request is $asked days.';
    }
    final conflict = _leaveConflict();
    if (conflict != null) return conflict;
    return null;
  }

  Future<void> _submit() async {
    final validation = _validate();
    if (validation != null) {
      setState(() => _error = validation);
      return;
    }
    final needsExecutiveExtension =
        _type == LeaveType.casual && _dates.length > 4;
    if (needsExecutiveExtension) {
      final allow = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Casual leave extension'),
          content: const Text(
            'Casual leave is limited to 4 calendar days, including Sundays '
            'and gazetted holidays. A longer extension cannot be applied '
            'without GM, Admin, or Director approval.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Request approval'),
            ),
          ],
        ),
      );
      if (!mounted || allow != true) return;
    }
    final draft = LeaveApplicationDraft(
      employeeId: widget.employeeId,
      type: _type,
      dayBreakdown: _breakdown,
      reason: _reasonController.text.trim(),
      startMinuteOfDay: _type == LeaveType.shortTime ? _startMinuteOfDay : null,
      endMinuteOfDay: _type == LeaveType.shortTime ? _endMinuteOfDay : null,
      executiveExtension: needsExecutiveExtension,
      doctorAttachmentName: _doctorName,
      doctorAttachmentContentType: _doctorContentType,
      doctorAttachmentBytes: _doctorBytes,
    );
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Review leave application'),
        content: Text(
          '${_type.label}\n'
          '${_dateRange(draft.fromDate, draft.toDate)}\n'
          '${_type == LeaveType.shortTime ? '${_timeRangeLabel(draft.startMinuteOfDay!, draft.endMinuteOfDay!)} · ${_durationLabel(draft.endMinuteOfDay! - draft.startMinuteOfDay!)}' : '${_daysLabel(draft.days)} leave days'}\n\n'
          '${draft.reason}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Edit'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Submit'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    setState(() {
      _isSubmitting = true;
      _error = null;
    });
    try {
      final existing = widget.existingApplication;
      final application = existing == null
          ? await widget.service.submitApplication(draft)
          : await widget.service.updateApplication(
              applicationId: existing.id,
              draft: draft,
            );
      if (!mounted) return;
      Navigator.pop(context, application);
    } on LeaveManagementServiceException catch (error) {
      if (mounted) {
        setState(() {
          _error = error.message;
          _isSubmitting = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final inset = MediaQuery.viewInsetsOf(context).bottom;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(bottom: inset),
        child: Container(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.9,
          ),
          decoration: const BoxDecoration(
            color: AppColors.darkSurface,
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        widget.existingApplication == null
                            ? 'Apply for Leave'
                            : 'Edit leave dates',
                        style: TextStyle(
                          color: AppColors.white,
                          fontSize: 19,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
                  children: [
                    DropdownButtonFormField<LeaveType>(
                      initialValue: _type,
                      items: LeaveType.values
                          .map(
                            (type) => DropdownMenuItem(
                              value: type,
                              child: Text(type.label),
                            ),
                          )
                          .toList(),
                      onChanged: (type) {
                        if (type != null) {
                          setState(() {
                            _type = type;
                            _fromDate = null;
                            _toDate = null;
                            _startMinuteOfDay = null;
                            _endMinuteOfDay = null;
                            _dayParts.clear();
                            _error = null;
                          });
                        }
                      },
                      decoration: _leaveInputDecoration('Leave Type'),
                      dropdownColor: AppColors.darkSurface,
                    ),
                    const SizedBox(height: 10),
                    if (_type == LeaveType.shortTime)
                      const _AvailableBalanceNote(
                        balance: null,
                        message:
                            'STL is time-based · Company hours 9:00 AM–6:00 PM',
                      )
                    else
                      _AvailableBalanceNote(balance: _balance),
                    const SizedBox(height: 15),
                    Text(
                      _type == LeaveType.shortTime
                          ? 'Date and Time'
                          : 'Date Selection',
                      style: TextStyle(
                        color: AppColors.white,
                        fontWeight: FontWeight.w700,
                        fontSize: 13,
                      ),
                    ),
                    const SizedBox(height: 8),
                    if (_type == LeaveType.shortTime)
                      _DateSelectButton(
                        label: 'STL Date',
                        date: _fromDate,
                        onTap: () => _pickDate(isStart: true),
                      )
                    else
                      Row(
                        children: [
                          Expanded(
                            child: _DateSelectButton(
                              label: 'From Date',
                              date: _fromDate,
                              onTap: () => _pickDate(isStart: true),
                            ),
                          ),
                          const SizedBox(width: 9),
                          Expanded(
                            child: _DateSelectButton(
                              label: 'To Date',
                              date: _toDate,
                              onTap: () => _pickDate(isStart: false),
                            ),
                          ),
                        ],
                      ),
                    if (_type == LeaveType.casual || _type == LeaveType.sick)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          'You can select up to 4 calendar days. Company and gazetted holidays are locked.',
                          style: TextStyle(
                            color: AppColors.white.withValues(alpha: 0.62),
                            fontSize: 11,
                          ),
                        ),
                      ),
                    if (_type == LeaveType.sick) ...[
                      const SizedBox(height: 10),
                      OutlinedButton.icon(
                        onPressed: _pickDoctorNote,
                        icon: const Icon(Icons.attach_file_rounded),
                        label: Text(_doctorName ?? 'Attach doctor note (optional)'),
                      ),
                    ],
                    if (_type == LeaveType.shortTime) ...[
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: _TimeSelectButton(
                              label: 'From Time',
                              minuteOfDay: _startMinuteOfDay,
                              onTap: () => _pickTime(isStart: true),
                            ),
                          ),
                          const SizedBox(width: 9),
                          Expanded(
                            child: _TimeSelectButton(
                              label: 'To Time',
                              minuteOfDay: _endMinuteOfDay,
                              onTap: () => _pickTime(isStart: false),
                            ),
                          ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'Requested Duration',
                            style: TextStyle(
                              color: AppColors.white,
                              fontWeight: FontWeight.w700,
                              fontSize: 13,
                            ),
                          ),
                        ),
                        Text(
                          _type == LeaveType.shortTime
                              ? _durationLabel(_requestedMinutes)
                              : '${_daysLabel(_totalDays)} days',
                          style: const TextStyle(
                            color: AppColors.primaryPurple,
                            fontWeight: FontWeight.w700,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                    if (_dates.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 13),
                        child: Text(
                          _type == LeaveType.shortTime
                              ? 'Choose the date and requested time range.'
                              : 'Choose a valid date range to select full or half days.',
                          style: TextStyle(
                            color: AppColors.white.withValues(alpha: 0.55),
                            fontSize: 11,
                          ),
                        ),
                      )
                    else ...[
                      const SizedBox(height: 8),
                      Container(
                        constraints: const BoxConstraints(maxHeight: 210),
                        decoration: BoxDecoration(
                          color: AppColors.black.withValues(alpha: 0.24),
                          borderRadius: BorderRadius.circular(13),
                        ),
                        child: ListView.separated(
                          shrinkWrap: true,
                          itemCount: _dates.length,
                          separatorBuilder: (_, _) => Divider(
                            height: 1,
                            color: AppColors.white.withValues(alpha: 0.06),
                          ),
                          itemBuilder: (context, index) {
                            final date = _dates[index];
                            return Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 4,
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          _fullDate(date),
                                          style: const TextStyle(
                                            color: AppColors.white,
                                            fontSize: 11,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  if (_type == LeaveType.shortTime)
                                    Text(
                                      _startMinuteOfDay == null ||
                                              _endMinuteOfDay == null
                                          ? 'Select time range'
                                          : _timeRangeLabel(
                                              _startMinuteOfDay!,
                                              _endMinuteOfDay!,
                                            ),
                                      style: const TextStyle(
                                        color: AppColors.primaryPurple,
                                        fontSize: 10,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    )
                                  else
                                    DropdownButton<LeaveDayPart>(
                                      value: _partFor(date),
                                      underline: const SizedBox.shrink(),
                                      dropdownColor: AppColors.darkSurface,
                                      style: const TextStyle(
                                        color: AppColors.white,
                                        fontSize: 10,
                                      ),
                                      items: LeaveDayPart.values
                                          .map(
                                            (part) => DropdownMenuItem(
                                              value: part,
                                              child: Text(part.label),
                                            ),
                                          )
                                          .toList(),
                                      onChanged: (part) {
                                        if (part != null) {
                                          setState(
                                            () => _dayParts[_dateKey(date)] =
                                                part,
                                          );
                                        }
                                      },
                                    ),
                                ],
                              ),
                            );
                          },
                        ),
                      ),
                      if (widget.policy == null &&
                          _type != LeaveType.shortTime) ...[
                        const SizedBox(height: 7),
                        Text(
                          'Leave policy is unavailable. You can review the '
                          'calendar-day total, but cannot apply until it loads.',
                          style: TextStyle(
                            color: AppColors.white.withValues(alpha: 0.47),
                            fontSize: 10,
                          ),
                        ),
                      ],
                    ],
                    if (_leaveConflict() != null) ...[
                      const SizedBox(height: 12),
                      _FormError(message: _leaveConflict()!),
                    ],
                    const SizedBox(height: 15),
                    TextField(
                      controller: _reasonController,
                      maxLines: 3,
                      maxLength: 500,
                      decoration: _leaveInputDecoration(
                        'Reason',
                        hint: 'Briefly explain why you need this leave.',
                      ),
                    ),
                    if (_error != null) ...[
                      const SizedBox(height: 5),
                      _FormError(message: _error!),
                    ],
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        onPressed: _isSubmitting || _leaveConflict() != null
                            ? null
                            : _submit,
                        style: FilledButton.styleFrom(
                          backgroundColor: AppColors.primaryPurple,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                        ),
                        child: _isSubmitting
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : Text(
                                widget.existingApplication == null
                                    ? 'Submit Application'
                                    : 'Save leave dates',
                              ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AvailableBalanceNote extends StatelessWidget {
  const _AvailableBalanceNote({required this.balance, this.message});
  final LeaveBalance? balance;
  final String? message;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
    decoration: BoxDecoration(
      color: AppColors.primaryPurple.withValues(alpha: 0.13),
      borderRadius: BorderRadius.circular(12),
      border: Border.all(
        color: AppColors.primaryPurple.withValues(alpha: 0.24),
      ),
    ),
    child: Row(
      children: [
        const Icon(
          Icons.account_balance_wallet_outlined,
          size: 16,
          color: AppColors.primaryPurple,
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            message ??
                (balance == null
                    ? 'Available balance unavailable'
                    : 'Available Balance: ${_daysLabel(balance!.availableDays)} / '
                          '${_daysLabel(balance!.entitlementDays)} days'),
            style: const TextStyle(color: AppColors.white, fontSize: 11),
          ),
        ),
      ],
    ),
  );
}

int _calendarDayCount(DateTime from, DateTime to) {
  final start = DateTime(from.year, from.month, from.day);
  final end = DateTime(to.year, to.month, to.day);
  return end.difference(start).inDays + 1;
}

class _CasualLeaveDatePicker extends StatefulWidget {
  const _CasualLeaveDatePicker({
    required this.helpText,
    required this.initialDate,
    required this.firstDate,
    required this.lastDate,
    required this.otherDate,
    required this.pickingStart,
    required this.lockedDates,
    this.approvedLeaveDates = const {},
    this.limitFourDays = false,
  });

  final String helpText;
  final DateTime initialDate;
  final DateTime firstDate;
  final DateTime lastDate;
  final DateTime? otherDate;
  final bool pickingStart;
  final Set<DateTime> lockedDates;
  final Set<DateTime> approvedLeaveDates;
  final bool limitFourDays;

  @override
  State<_CasualLeaveDatePicker> createState() => _CasualLeaveDatePickerState();
}

class _CasualLeaveDatePickerState extends State<_CasualLeaveDatePicker> {
  late DateTime _selected = widget.initialDate;
  late DateTime _month = DateTime(_selected.year, _selected.month);
  String? _message;

  bool _overFourDays(DateTime picked) {
    if (!widget.limitFourDays) return false;
    final other = widget.otherDate;
    if (other == null) return false;
    final from = widget.pickingStart ? picked : other;
    final to = widget.pickingStart ? other : picked;
    if (to.isBefore(from)) return false;
    return _calendarDayCount(from, to) > 4;
  }

  bool _inRange(DateTime date) {
    final day = _dateOnly(date);
    return !day.isBefore(_dateOnly(widget.firstDate)) &&
        !day.isAfter(_dateOnly(widget.lastDate));
  }

  void _pick(DateTime date) {
    final picked = _dateOnly(date);
    if (!_inRange(picked)) return;
    if (widget.approvedLeaveDates.contains(picked)) {
      setState(() => _message = 'Approved leave dates are locked in red.');
      return;
    }
    if (widget.lockedDates.contains(picked)) {
      setState(() => _message = 'This holiday date is locked.');
      return;
    }
    if (_overFourDays(picked)) {
      setState(() => _message = 'You can select only 4 days.');
      return;
    }
    setState(() {
      _selected = picked;
      _message = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final firstWeekday = DateTime(_month.year, _month.month, 1).weekday;
    final daysInMonth = DateTime(_month.year, _month.month + 1, 0).day;
    final leading = firstWeekday - 1;
    return AlertDialog(
      title: Text(widget.helpText),
      content: SizedBox(
        width: 340,
        height: 420,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _message ??
                  (widget.limitFourDays
                      ? 'Select up to 4 calendar days. Holidays are locked. Approved leave is red.'
                      : 'Holiday dates are locked. Approved leave is red.'),
              style: TextStyle(
                color: _message == null
                    ? AppColors.white.withValues(alpha: 0.7)
                    : const Color(0xFFE47777),
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                IconButton(
                  onPressed: () => setState(() {
                    _month = DateTime(_month.year, _month.month - 1);
                  }),
                  icon: const Icon(Icons.chevron_left_rounded),
                ),
                Expanded(
                  child: Text(
                    '${_monthNames[_month.month - 1]} ${_month.year}',
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                IconButton(
                  onPressed: () => setState(() {
                    _month = DateTime(_month.year, _month.month + 1);
                  }),
                  icon: const Icon(Icons.chevron_right_rounded),
                ),
              ],
            ),
            Row(
              children: [
                for (final label in const ['M', 'T', 'W', 'T', 'F', 'S', 'S'])
                  Expanded(
                    child: Text(
                      label,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: AppColors.white.withValues(alpha: 0.55),
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            Expanded(
              child: GridView.builder(
                itemCount: leading + daysInMonth,
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 7,
                  mainAxisSpacing: 4,
                  crossAxisSpacing: 4,
                ),
                itemBuilder: (context, index) {
                  if (index < leading) return const SizedBox.shrink();
                  final date = DateTime(
                    _month.year,
                    _month.month,
                    index - leading + 1,
                  );
                  final onLeave = widget.approvedLeaveDates.contains(date);
                  final holiday = widget.lockedDates.contains(date);
                  final enabled = _inRange(date) && !onLeave && !holiday;
                  final selected = _dateOnly(_selected) == date;
                  final color = onLeave
                      ? const Color(0xFFE53935)
                      : holiday
                      ? const Color(0xFFF2C14E)
                      : selected
                      ? AppColors.primaryPurple
                      : AppColors.white.withValues(alpha: 0.08);
                  return InkWell(
                    onTap: () => _pick(date),
                    borderRadius: BorderRadius.circular(8),
                    child: Container(
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: color,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        '${date.day}',
                        style: TextStyle(
                          color: enabled || onLeave || selected
                              ? AppColors.white
                              : AppColors.white.withValues(alpha: 0.35),
                          fontWeight: selected || onLeave
                              ? FontWeight.w800
                              : FontWeight.w500,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, _selected),
          child: const Text('Select'),
        ),
      ],
    );
  }
}

class _DateSelectButton extends StatelessWidget {
  const _DateSelectButton({
    required this.label,
    required this.date,
    required this.onTap,
  });
  final String label;
  final DateTime? date;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(12),
    child: Container(
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: AppColors.black.withValues(alpha: 0.25),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.white.withValues(alpha: 0.1)),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.calendar_today_outlined,
            size: 15,
            color: AppColors.primaryPurple,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    color: AppColors.white.withValues(alpha: 0.5),
                    fontSize: 9,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  date == null ? 'Select date' : _shortDate(date!),
                  style: const TextStyle(
                    color: AppColors.white,
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

class _TimeSelectButton extends StatelessWidget {
  const _TimeSelectButton({
    required this.label,
    required this.minuteOfDay,
    required this.onTap,
  });

  final String label;
  final int? minuteOfDay;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(12),
    child: Container(
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: AppColors.black.withValues(alpha: 0.25),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.white.withValues(alpha: 0.1)),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.schedule_rounded,
            size: 15,
            color: AppColors.primaryPurple,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    color: AppColors.white.withValues(alpha: 0.5),
                    fontSize: 9,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  minuteOfDay == null
                      ? 'Select time'
                      : _minuteTimeLabel(minuteOfDay!),
                  style: const TextStyle(
                    color: AppColors.white,
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

class _FormError extends StatelessWidget {
  const _FormError({required this.message});
  final String message;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(10),
    decoration: BoxDecoration(
      color: const Color(0xFF4A2026).withValues(alpha: 0.6),
      borderRadius: BorderRadius.circular(10),
    ),
    child: Text(
      message,
      style: const TextStyle(color: Color(0xFFFFA0A8), fontSize: 11),
    ),
  );
}

class _LeaveDetailsSheet extends StatelessWidget {
  const _LeaveDetailsSheet({
    required this.application,
    required this.policy,
    required this.canCancel,
    required this.onCancel,
    this.onRequestChange,
    this.onEdit,
  });

  final LeaveApplication application;
  final LeavePolicy? policy;
  final bool canCancel;
  final VoidCallback onCancel;
  final VoidCallback? onRequestChange;
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.86,
      ),
      decoration: const BoxDecoration(
        color: AppColors.darkSurface,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  application.type.label,
                  style: const TextStyle(
                    color: AppColors.white,
                    fontSize: 19,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              _StatusBadge(
                label: application.status.label,
                color: _statusColor(application.status),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'Application ID · ${application.id}',
            style: TextStyle(
              color: AppColors.white.withValues(alpha: 0.52),
              fontSize: 10,
            ),
          ),
          const SizedBox(height: 14),
          _DetailsPair(
            label: 'Dates',
            value: _dateRange(application.fromDate, application.toDate),
          ),
          _DetailsPair(
            label: application.type == LeaveType.shortTime
                ? 'Requested time'
                : 'Total requested',
            value: _applicationRequestLabel(application),
          ),
          _DetailsPair(
            label: 'Submitted',
            value: _dateLabel(application.submittedAt),
          ),
          const SizedBox(height: 10),
          const Text(
            'Reason',
            style: TextStyle(
              color: AppColors.white,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 5),
          Text(
            application.reason,
            style: TextStyle(
              color: AppColors.white.withValues(alpha: 0.66),
              fontSize: 12,
              height: 1.4,
            ),
          ),
          if (application.dayBreakdown.isNotEmpty) ...[
            const SizedBox(height: 16),
            const Text(
              'Day Breakdown',
              style: TextStyle(
                color: AppColors.white,
                fontSize: 13,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            for (final day in application.dayBreakdown)
              _DayBreakdownDetail(day: day),
          ],
          if (application.approvalComment != null &&
              application.approvalComment!.isNotEmpty) ...[
            const SizedBox(height: 14),
            const Text(
              'Approval comments',
              style: TextStyle(
                color: AppColors.white,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              application.approvalComment!,
              style: TextStyle(
                color: AppColors.white.withValues(alpha: 0.65),
                fontSize: 11,
              ),
            ),
          ],
          const SizedBox(height: 16),
          const Text(
            'Approval Timeline',
            style: TextStyle(
              color: AppColors.white,
              fontSize: 13,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          _TimelineEntry(
            title: 'Application submitted',
            subtitle: _dateTimeLabel(application.submittedAt),
            color: AppColors.primaryPurple,
          ),
          for (final record in application.approvalRecords)
            _TimelineEntry(
              title:
                  '${record.decision == LeaveDecision.approved ? 'Approved' : 'Rejected'} · '
                  '${record.approverName}',
              subtitle: [
                _dateTimeLabel(record.decidedAt),
                if (record.comment != null && record.comment!.isNotEmpty)
                  record.comment!,
              ].join('\n'),
              color: record.decision == LeaveDecision.approved
                  ? const Color(0xFF31C982)
                  : const Color(0xFFFF6474),
            ),
          if (application.status == LeaveStatus.pending)
            _TimelineEntry(
              title: 'Awaiting decision',
              subtitle: 'Pending approval',
              color: const Color(0xFFFFB454),
            ),
          const SizedBox(height: 16),
          OutlinedButton.icon(
            onPressed: () async {
              final document = await const LeaveApplicationPdf().build(application);
              await Printing.layoutPdf(onLayout: (_) => document.save());
            },
            icon: const Icon(Icons.print_outlined),
            label: const Text('Print leave application'),
          ),
          if (onRequestChange != null) ...[
            const SizedBox(height: 18),
            const Text(
              'Approved leave locks this calendar. Changing the plan needs GM, Admin, or Director approval.',
              style: TextStyle(color: Color(0xFFFFD18B), fontSize: 12),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: onRequestChange,
              icon: const Icon(Icons.lock_outline_rounded),
              label: const Text('Request leave change'),
            ),
          ],
          if (onEdit != null) ...[
            const SizedBox(height: 18),
            FilledButton.icon(
              onPressed: onEdit,
              icon: const Icon(Icons.edit_calendar_outlined),
              label: const Text('Edit leave dates'),
            ),
          ],
          if (canCancel && policy?.allowPendingCancellation == true) ...[
            const SizedBox(height: 18),
            OutlinedButton.icon(
              onPressed: onCancel,
              icon: const Icon(Icons.cancel_outlined),
              label: const Text('Cancel Application'),
              style: OutlinedButton.styleFrom(
                foregroundColor: const Color(0xFFFF8B8B),
              ),
            ),
          ],
        ],
      ),
    ),
  );
}

class _DayBreakdownDetail extends StatelessWidget {
  const _DayBreakdownDetail({required this.day});
  final LeaveDayBreakdown day;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      children: [
        const Icon(Icons.circle, size: 6, color: AppColors.primaryPurple),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            _fullDate(day.date),
            style: TextStyle(
              color: AppColors.white.withValues(alpha: 0.75),
              fontSize: 11,
            ),
          ),
        ),
        Text(
          day.part?.label ?? 'Non-working day',
          style: TextStyle(
            color: AppColors.white.withValues(alpha: 0.58),
            fontSize: 10,
          ),
        ),
      ],
    ),
  );
}

class _DetailsPair extends StatelessWidget {
  const _DetailsPair({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: TextStyle(
              color: AppColors.white.withValues(alpha: 0.52),
              fontSize: 11,
            ),
          ),
        ),
        Text(
          value,
          style: const TextStyle(color: AppColors.white, fontSize: 11),
        ),
      ],
    ),
  );
}

class _TimelineEntry extends StatelessWidget {
  const _TimelineEntry({
    required this.title,
    required this.subtitle,
    required this.color,
  });
  final String title;
  final String subtitle;
  final Color color;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 7),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 3),
          child: Icon(Icons.circle, size: 8, color: color),
        ),
        const SizedBox(width: 9),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  color: AppColors.white,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (subtitle.isNotEmpty) ...[
                const SizedBox(height: 3),
                Text(
                  subtitle,
                  style: TextStyle(
                    color: AppColors.white.withValues(alpha: 0.52),
                    fontSize: 10,
                    height: 1.35,
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    ),
  );
}

InputDecoration _leaveInputDecoration(String label, {String? hint}) =>
    InputDecoration(
      labelText: label,
      hintText: hint,
      filled: true,
      fillColor: AppColors.black.withValues(alpha: 0.25),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: AppColors.white.withValues(alpha: 0.1)),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: AppColors.white.withValues(alpha: 0.1)),
      ),
    );

String _sectionLabel(_LeaveSection section) => switch (section) {
  _LeaveSection.mine => 'My Leaves',
  _LeaveSection.team => 'Team Leaves',
  _LeaveSection.approvals => 'Leave Approvals',
  _LeaveSection.policy => 'Policy',
};

extension on _StatusFilter {
  String get label => switch (this) {
    _StatusFilter.all => 'All',
    _StatusFilter.pending => 'Pending',
    _StatusFilter.approved => 'Approved',
    _StatusFilter.rejected => 'Rejected',
    _StatusFilter.cancelled => 'Cancelled',
  };
}

Color _statusColor(LeaveStatus status) => switch (status) {
  LeaveStatus.pending => const Color(0xFFFFB454),
  LeaveStatus.approved => const Color(0xFF31C982),
  LeaveStatus.rejected => const Color(0xFFFF6474),
  LeaveStatus.cancelled => const Color(0xFF96969C),
};

String _daysLabel(double days) => days == days.truncateToDouble()
    ? days.toStringAsFixed(0)
    : days.toStringAsFixed(1);

String _applicationRequestLabel(LeaveApplication application) {
  if (application.type != LeaveType.shortTime) {
    return '${_daysLabel(application.days)} days';
  }
  final start = application.startMinuteOfDay;
  final end = application.endMinuteOfDay;
  if (start == null || end == null) return 'Time range unavailable';
  return '${_timeRangeLabel(start, end)} · ${_durationLabel(end - start)}';
}

String _timeRangeLabel(int start, int end) =>
    '${_minuteTimeLabel(start)} – ${_minuteTimeLabel(end)}';

String _minuteTimeLabel(int minuteOfDay) {
  final hour24 = minuteOfDay ~/ 60;
  final hour12 = hour24 % 12 == 0 ? 12 : hour24 % 12;
  return '$hour12:${(minuteOfDay % 60).toString().padLeft(2, '0')} '
      '${hour24 < 12 ? 'AM' : 'PM'}';
}

String _durationLabel(int minutes) {
  final hours = minutes ~/ 60;
  final remainingMinutes = minutes % 60;
  if (hours == 0) return '$remainingMinutes min';
  if (remainingMinutes == 0) return '$hours hr';
  return '$hours hr $remainingMinutes min';
}

String _dateKey(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-'
    '${date.month.toString().padLeft(2, '0')}-'
    '${date.day.toString().padLeft(2, '0')}';

DateTime _dateOnly(DateTime date) => DateTime(date.year, date.month, date.day);

String _dateRange(DateTime from, DateTime to) =>
    '${_shortDate(from)} – ${_shortDate(to)}';

String _shortDate(DateTime date) =>
    '${_shortMonthNames[date.month - 1]} ${date.day}, ${date.year}';

String _dateLabel(DateTime date) =>
    '${_shortMonthNames[date.month - 1]} ${date.day}, ${date.year}';

String _dateTimeLabel(DateTime date) =>
    '${_dateLabel(date)} · ${_timeLabel(date)}';

String _fullDate(DateTime date) =>
    '${_weekdayNames[date.weekday - 1]}, ${_shortMonthNames[date.month - 1]} '
    '${date.day}, ${date.year}';

String _timeLabel(DateTime date) {
  final hour = date.hour % 12 == 0 ? 12 : date.hour % 12;
  return '$hour:${date.minute.toString().padLeft(2, '0')} '
      '${date.hour < 12 ? 'AM' : 'PM'}';
}

const _shortMonthNames = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

const _weekdayNames = [
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
  'Sunday',
];

class _RejectionReasonDialog extends StatefulWidget {
  const _RejectionReasonDialog();

  @override
  State<_RejectionReasonDialog> createState() => _RejectionReasonDialogState();
}

class _RejectionReasonDialogState extends State<_RejectionReasonDialog> {
  final _controller = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final value = _controller.text.trim();
    if (value.isEmpty) {
      setState(() => _error = 'A rejection reason is required.');
      return;
    }
    closeDialog(context, value);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Reject application'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _controller,
            autofocus: true,
            maxLines: 3,
            decoration: const InputDecoration(
              labelText: 'Reason for rejection',
              hintText: 'Provide a reason for the employee.',
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: Text(
                _error!,
                style: const TextStyle(color: Color(0xFFFF6474), fontSize: 11),
              ),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => closeDialog(context),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _submit, child: const Text('Reject')),
      ],
    );
  }
}

class _LeaveChangeReasonDialog extends StatefulWidget {
  const _LeaveChangeReasonDialog();

  @override
  State<_LeaveChangeReasonDialog> createState() =>
      _LeaveChangeReasonDialogState();
}

class _LeaveChangeReasonDialogState extends State<_LeaveChangeReasonDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Locked leave plan'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text(
            'This leave is approved, so the calendar is locked. A change needs GM, Admin, or Director approval.',
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _controller,
            decoration: const InputDecoration(labelText: 'Reason for change'),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => closeDialog(context),
          child: const Text('Close'),
        ),
        FilledButton(
          onPressed: () => closeDialog(context, _controller.text.trim()),
          child: const Text('Request approval'),
        ),
      ],
    );
  }
}
