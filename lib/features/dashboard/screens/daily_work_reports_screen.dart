import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/network/api_client.dart';
import '../../../core/utils/dispose_after_frame.dart';
import '../../auth/models/auth_session.dart';
import '../models/daily_work_report.dart';
import '../services/api_daily_work_report_service.dart';

class DailyWorkReportsScreen extends StatefulWidget {
  const DailyWorkReportsScreen({
    super.key,
    required this.session,
    this.service = const ApiDailyWorkReportService(),
  });

  final AuthSession session;
  final ApiDailyWorkReportService service;

  @override
  State<DailyWorkReportsScreen> createState() => _DailyWorkReportsScreenState();
}

class _DailyWorkReportsScreenState extends State<DailyWorkReportsScreen> {
  late Future<List<DailyWorkReport>> _reports;
  bool _isUpdating = false;

  UserRole get _role => widget.session.user.role;
  bool get _canSubmit => _role != UserRole.ceoSuperAdmin;
  bool get _canReview =>
      _role == UserRole.gmAdministrator || _role == UserRole.ceoSuperAdmin;

  String get _roleName => switch (_role) {
    UserRole.employee || UserRole.manager => 'Employee',
    UserRole.administrator => 'Tentative Sheet Admin',
    UserRole.gmAdministrator => 'GM Admin',
    UserRole.storeKeeper => 'Store Keeper',
    UserRole.ceoSuperAdmin => 'CEO Super Admin',
  };

  @override
  void initState() {
    super.initState();
    _reports = widget.service.fetchReports();
  }

  Future<void> _refresh() async {
    final next = widget.service.fetchReports();
    setState(() {
      _reports = next;
    });
    try {
      await next;
    } on ApiException catch (error) {
      if (mounted) _showError(error.message);
    }
  }

  Future<void> _createReport() async {
    await _editReport();
  }

  Future<void> _editReport([DailyWorkReport? report]) async {
    List<DailyReportExpense> expenses;
    try {
      expenses = await widget.service.fetchExpenses();
    } on ApiException catch (error) {
      if (!mounted) return;
      _showError(error.message);
      return;
    }
    if (!mounted) return;
    final draft = await showDialog<_DailyReportDraft>(
      context: context,
      builder: (_) => _DailyReportEditor(
        report: report,
        expenses: expenses,
        remainingAttachmentCount: 10 - (report?.attachments.length ?? 0),
        allowAttachments:
            report == null ||
            report.status == 'Pending' ||
            report.status == 'Rejected',
      ),
    );
    if (draft == null || !mounted) return;
    setState(() => _isUpdating = true);
    try {
      final saved = report == null
          ? await widget.service.create(draft.fields)
          : await widget.service.edit(report.id, draft.fields);
      for (final file in draft.files) {
        late final Uint8List bytes;
        try {
          bytes = await file.readAsBytes();
        } on PlatformException catch (error) {
          throw ApiException(
            error.message ?? 'Could not read ${file.name}. Select it again.',
          );
        }
        await widget.service.uploadAttachment(
          reportId: saved.id,
          fileName: file.name,
          contentType: _contentType(file.extension),
          bytes: bytes,
        );
      }
      if (!mounted) return;
      await _refresh();
      if (mounted) {
        _showMessage(
          report == null ? 'Daily report submitted.' : 'Daily report saved.',
        );
      }
    } on ApiException catch (error) {
      if (mounted) {
        _showError(
          '${error.message} Your report may already be saved; refresh and retry any missing attachments.',
        );
        await _refresh();
      }
    } finally {
      if (mounted) setState(() => _isUpdating = false);
    }
  }

  String _contentType(String? extension) => switch (extension?.toLowerCase()) {
    'jpg' || 'jpeg' => 'image/jpeg',
    'png' => 'image/png',
    'webp' => 'image/webp',
    'pdf' => 'application/pdf',
    _ => 'application/octet-stream',
  };

  bool _isOwner(DailyWorkReport report) =>
      report.employeeUserId == widget.session.user.id;

  bool _isAssignedReviewer(DailyWorkReport report) =>
      report.reviewerRole == _roleName;

  bool _canOverride(DailyWorkReport report) =>
      _role == UserRole.ceoSuperAdmin &&
      (!_isAssignedReviewer(report) || report.status != 'Pending');

  Future<void> _withdraw(DailyWorkReport report) async {
    final confirmed = await _confirm(
      title: 'Withdraw report?',
      message: 'This pending report will no longer be sent for review.',
    );
    if (!confirmed || !mounted) return;
    await _perform(
      () => widget.service.withdraw(report.id),
      success: 'Report withdrawn.',
    );
  }

  Future<void> _resubmit(DailyWorkReport report) async {
    await _perform(
      () => widget.service.resubmit(report.id),
      success: 'Report resubmitted for review.',
    );
  }

  Future<void> _requestCorrection(DailyWorkReport report) async {
    final values = await _textPrompt(
      title: 'Request report correction',
      firstLabel: 'Reason for correction',
      secondLabel: 'Describe the requested changes',
    );
    if (values == null || !mounted) return;
    await _perform(
      () => widget.service.requestCorrection(
        reportId: report.id,
        reason: values.$1,
        requestedChanges: values.$2,
      ),
      success: 'Correction request sent to ${report.reviewerRole}.',
    );
  }

  Future<void> _review(DailyWorkReport report, {String? correctionId}) async {
    final override = _canOverride(report);
    final values = await _reviewPrompt(
      rejectReasonRequired: true,
      override: override,
    );
    if (values == null || !mounted) return;
    await _perform(
      () => correctionId == null
          ? widget.service.decide(
              reportId: report.id,
              approve: values.approve,
              remarks: values.remarks,
              overrideReason: override ? values.reason : null,
            )
          : widget.service.decideCorrection(
              reportId: report.id,
              requestId: correctionId,
              approve: values.approve,
              remarks: values.remarks,
              overrideReason: override ? values.reason : null,
            ),
      success: correctionId == null
          ? 'Report ${values.approve ? 'approved' : 'rejected'}.'
          : 'Correction request ${values.approve ? 'approved' : 'rejected'}.',
    );
  }

  Future<void> _perform(
    Future<void> Function() action, {
    required String success,
  }) async {
    setState(() => _isUpdating = true);
    try {
      await action();
      if (!mounted) return;
      await _refresh();
      if (mounted) _showMessage(success);
    } on ApiException catch (error) {
      if (mounted) {
        _showError(error.message);
      }
    } finally {
      if (mounted) setState(() => _isUpdating = false);
    }
  }

  Future<bool> _confirm({
    required String title,
    required String message,
  }) async {
    return await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text(title),
            content: Text(message),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Continue'),
              ),
            ],
          ),
        ) ??
        false;
  }

  Future<(String, String)?> _textPrompt({
    required String title,
    required String firstLabel,
    required String secondLabel,
  }) async {
    final reason = TextEditingController();
    final changes = TextEditingController();
    final result = await showDialog<(String, String)>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: reason,
                maxLength: 500,
                decoration: InputDecoration(labelText: firstLabel),
              ),
              TextField(
                controller: changes,
                maxLength: 3000,
                minLines: 2,
                maxLines: 5,
                decoration: InputDecoration(labelText: secondLabel),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => closeDialog(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              if (reason.text.trim().isNotEmpty &&
                  changes.text.trim().isNotEmpty) {
                closeDialog(context, (
                  reason.text.trim(),
                  changes.text.trim(),
                ));
              }
            },
            child: const Text('Send request'),
          ),
        ],
      ),
    );
    disposeAfterFrame([reason, changes]);
    return result;
  }

  Future<_ReviewDecision?> _reviewPrompt({
    required bool rejectReasonRequired,
    required bool override,
  }) async {
    final remarks = TextEditingController();
    final reason = TextEditingController();
    final result = await showDialog<_ReviewDecision>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(override ? 'CEO override review' : 'Review report'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: remarks,
                maxLength: 2000,
                minLines: 2,
                maxLines: 4,
                decoration: const InputDecoration(
                  labelText: 'Review remarks (required for rejection)',
                ),
              ),
              if (override)
                TextField(
                  controller: reason,
                  maxLength: 500,
                  decoration: const InputDecoration(
                    labelText: 'CEO override reason (required)',
                  ),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => closeDialog(context),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () {
              if ((rejectReasonRequired && remarks.text.trim().isEmpty) ||
                  (override && reason.text.trim().isEmpty)) {
                return;
              }
              closeDialog(
                context,
                _ReviewDecision(
                  approve: false,
                  remarks: remarks.text.trim(),
                  reason: reason.text.trim(),
                ),
              );
            },
            child: const Text('Reject'),
          ),
          FilledButton(
            onPressed: () {
              if (override && reason.text.trim().isEmpty) return;
              closeDialog(
                context,
                _ReviewDecision(
                  approve: true,
                  remarks: remarks.text.trim(),
                  reason: reason.text.trim(),
                ),
              );
            },
            child: const Text('Approve'),
          ),
        ],
      ),
    );
    disposeAfterFrame([remarks, reason]);
    return result;
  }

  void _showError(String message) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));

  void _showMessage(String message) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppColors.black,
    appBar: AppBar(
      title: const Text('Daily Work Reports'),
      backgroundColor: AppColors.darkSurface,
      actions: [
        IconButton(
          tooltip: 'Refresh',
          onPressed: _isUpdating ? null : _refresh,
          icon: const Icon(Icons.refresh_rounded),
        ),
      ],
    ),
    floatingActionButton: _canSubmit
        ? FloatingActionButton.extended(
            onPressed: _isUpdating ? null : _createReport,
            icon: const Icon(Icons.add),
            label: const Text('New report'),
          )
        : null,
    body: FutureBuilder<List<DailyWorkReport>>(
      future: _reports,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Could not load reports: ${snapshot.error}',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 12),
                  FilledButton(onPressed: _refresh, child: const Text('Retry')),
                ],
              ),
            ),
          );
        }
        if (!snapshot.hasData) {
          return const Center(
            child: CircularProgressIndicator(color: AppColors.primaryPurple),
          );
        }
        final reports = snapshot.data!;
        if (reports.isEmpty) {
          return const Center(child: Text('No daily work reports yet.'));
        }
        return RefreshIndicator(
          onRefresh: _refresh,
          child: ListView.builder(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 90),
            itemCount: reports.length,
            itemBuilder: (context, index) => _reportCard(reports[index]),
          ),
        );
      },
    ),
  );

  Widget _reportCard(DailyWorkReport report) {
    final owner = _isOwner(report);
    final canReviewReport =
        _canReview &&
        ((_isAssignedReviewer(report) && report.status == 'Pending') ||
            (_role == UserRole.ceoSuperAdmin &&
                const {
                  'Pending',
                  'Approved',
                  'Rejected',
                }.contains(report.status)));
    final canEdit =
        owner &&
        (report.status == 'Pending' ||
            report.status == 'Rejected' ||
            (report.status == 'Approved' && report.hasApprovedCorrection));
    final pendingCorrections = report.correctionRequests.where(
      (request) => request.status == 'Pending',
    );

    return Card(
      color: AppColors.darkSurface,
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${report.siteName} · ${_dateLabel(report.reportDate)}',
                    style: const TextStyle(
                      color: AppColors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                _StatusBadge(status: report.status),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              '${report.employeeName ?? 'Employee'}'
              '${report.employeeId == null ? '' : ' · ${report.employeeId}'}'
              ' · ${report.employeeRole ?? 'Staff'}',
              style: TextStyle(color: AppColors.white.withValues(alpha: 0.65)),
            ),
            const SizedBox(height: 10),
            Text('Site: ${report.siteLocation}'),
            Text('Working hours: ${report.workingHours.toStringAsFixed(1)}'),
            const SizedBox(height: 6),
            Text('Assigned: ${report.assignedWork}'),
            Text('Completed: ${report.completedWork}'),
            if (report.pendingWork.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text('Pending: ${report.pendingWork}'),
              Text('Delay reason: ${report.delayReason}'),
            ],
            if (report.materials.isNotEmpty)
              Text(
                'Materials: ${report.materials.map((item) => '${item.name} (${item.quantity})').join(', ')}',
              ),
            if (report.issues.isNotEmpty) Text('Issues: ${report.issues}'),
            if (report.additionalRemarks.isNotEmpty)
              Text('Remarks: ${report.additionalRemarks}'),
            if (report.reviewRemarks?.isNotEmpty == true)
              Text('Review: ${report.reviewRemarks}'),
            if (report.attachments.isNotEmpty) ...[
              const SizedBox(height: 8),
              for (final file in report.attachments)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    file.resourceType == 'raw'
                        ? Icons.picture_as_pdf_outlined
                        : Icons.image_outlined,
                  ),
                  title: Text(file.fileName, maxLines: 1),
                  subtitle: SelectableText(file.url, maxLines: 1),
                ),
            ],
            for (final correction in report.correctionRequests)
              _correctionTile(correction),
            if (canEdit || (owner && report.status == 'Approved'))
              Wrap(
                spacing: 8,
                children: [
                  if (canEdit)
                    TextButton.icon(
                      onPressed: _isUpdating ? null : () => _editReport(report),
                      icon: const Icon(Icons.edit_outlined),
                      label: const Text('Edit'),
                    ),
                  if (owner && report.status == 'Pending')
                    TextButton(
                      onPressed: _isUpdating ? null : () => _withdraw(report),
                      child: const Text('Withdraw'),
                    ),
                  if (owner && report.status == 'Rejected')
                    TextButton(
                      onPressed: _isUpdating ? null : () => _resubmit(report),
                      child: const Text('Resubmit'),
                    ),
                  if (owner &&
                      report.status == 'Approved' &&
                      !report.hasApprovedCorrection &&
                      !report.correctionRequests.any(
                        (request) => request.status == 'Pending',
                      ))
                    TextButton(
                      onPressed: _isUpdating
                          ? null
                          : () => _requestCorrection(report),
                      child: const Text('Request correction'),
                    ),
                ],
              ),
            if (canReviewReport)
              Wrap(
                spacing: 8,
                children: [
                  TextButton(
                    onPressed: _isUpdating ? null : () => _review(report),
                    child: Text(
                      _canOverride(report) ? 'CEO review / override' : 'Review',
                    ),
                  ),
                ],
              ),
            if (pendingCorrections.isNotEmpty && _canReview)
              for (final correction in pendingCorrections)
                if (_isAssignedReviewer(report) ||
                    _role == UserRole.ceoSuperAdmin)
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Correction request: ${correction.reason}\n'
                          '${correction.requestedChanges}',
                        ),
                      ),
                      TextButton(
                        onPressed: _isUpdating
                            ? null
                            : () =>
                                  _review(report, correctionId: correction.id),
                        child: Text(
                          _canOverride(report) ? 'CEO decide' : 'Decide',
                        ),
                      ),
                    ],
                  ),
            if (report.history.isNotEmpty)
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: const Text('Submission and review history'),
                children: [
                  for (final entry in report.history.reversed)
                    ListTile(
                      dense: true,
                      title: Text(_historyActor(entry)),
                      subtitle: Text(
                        '${_historyAction(entry)} · ${entry['at'] ?? ''}',
                      ),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  Widget _correctionTile(DailyReportCorrectionRequest correction) => Padding(
    padding: const EdgeInsets.only(top: 6),
    child: Text(
      'Correction: ${correction.status} · ${correction.reason}'
      '${correction.reviewerRemarks == null ? '' : ' · ${correction.reviewerRemarks}'}',
      style: TextStyle(color: AppColors.white.withValues(alpha: 0.72)),
    ),
  );

  String _historyActor(Map<String, dynamic> entry) {
    final name = entry['actorName'];
    if (name is String && name.trim().isNotEmpty) return name.trim();
    final role = entry['actorRole'];
    if (role is String && role.trim().isNotEmpty) return role.trim();
    return 'Team member';
  }

  String _historyAction(Map<String, dynamic> entry) {
    final action = '${entry['action'] ?? 'Updated'}'.replaceAll('_', ' ');
    return action.isEmpty ? 'Updated' : action;
  }

  String _dateLabel(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';
}

class _DailyReportEditor extends StatefulWidget {
  const _DailyReportEditor({
    required this.report,
    required this.expenses,
    required this.remainingAttachmentCount,
    required this.allowAttachments,
  });

  final DailyWorkReport? report;
  final List<DailyReportExpense> expenses;
  final int remainingAttachmentCount;
  final bool allowAttachments;

  @override
  State<_DailyReportEditor> createState() => _DailyReportEditorState();
}

class _DailyReportEditorState extends State<_DailyReportEditor> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _date;
  late final TextEditingController _site;
  late final TextEditingController _location;
  late final TextEditingController _assigned;
  late final TextEditingController _completed;
  late final TextEditingController _pending;
  late final TextEditingController _delay;
  late final TextEditingController _hours;
  final List<_MaterialEntry> _materials = [];
  late final TextEditingController _issues;
  late final TextEditingController _remarks;
  final Set<String> _expenseIds = {};
  List<PlatformFile> _files = const [];

  @override
  void initState() {
    super.initState();
    final report = widget.report;
    final now = DateTime.now();
    _date = TextEditingController(
      text: report == null ? _formatDate(now) : _formatDate(report.reportDate),
    );
    _site = TextEditingController(text: report?.siteName ?? '');
    _location = TextEditingController(text: report?.siteLocation ?? '');
    _assigned = TextEditingController(text: report?.assignedWork ?? '');
    _completed = TextEditingController(text: report?.completedWork ?? '');
    _pending = TextEditingController(text: report?.pendingWork ?? '');
    _delay = TextEditingController(text: report?.delayReason ?? '');
    _hours = TextEditingController(
      text: report == null ? '' : report.workingHours.toString(),
    );
    final savedMaterials = report?.materials ?? const <DailyReportMaterial>[];
    if (savedMaterials.isEmpty) {
      _materials.add(_MaterialEntry());
    } else {
      for (final item in savedMaterials) {
        _materials.add(_MaterialEntry(name: item.name, quantity: item.quantity));
      }
    }
    _issues = TextEditingController(text: report?.issues ?? '');
    _remarks = TextEditingController(text: report?.additionalRemarks ?? '');
    _expenseIds.addAll(report?.expenseIds ?? const []);
  }

  @override
  void dispose() {
    _date.dispose();
    _site.dispose();
    _location.dispose();
    _assigned.dispose();
    _completed.dispose();
    _pending.dispose();
    _delay.dispose();
    _hours.dispose();
    for (final item in _materials) {
      item.dispose();
    }
    _issues.dispose();
    _remarks.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final current = DateTime.tryParse(_date.text) ?? DateTime.now();
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: current.isAfter(now) ? now : current,
      firstDate: DateTime(2000),
      lastDate: now,
    );
    if (picked != null) _date.text = _formatDate(picked);
  }

  Future<void> _pickFiles() async {
    final result = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['jpg', 'jpeg', 'png', 'webp', 'pdf'],
    );
    if (result.isEmpty) return;
    if (result.length > widget.remainingAttachmentCount) {
      _showError('A report can have no more than ten attachments.');
      return;
    }
    setState(() => _files = result);
  }

  void _showError(String message) => ScaffoldMessenger.of(
    context,
  ).showSnackBar(SnackBar(content: Text(message)));

  void _save() {
    if (!_formKey.currentState!.validate()) return;
    final materials = <Map<String, String>>[];
    for (final item in _materials) {
      final name = item.name.text.trim();
      final quantity = item.quantity.text.trim();
      if (name.isEmpty && quantity.isEmpty) continue;
      materials.add({'name': name, 'quantity': quantity});
    }
    Navigator.pop(
      context,
      _DailyReportDraft(
        fields: {
          'reportDate': _date.text.trim(),
          'siteName': _site.text.trim(),
          'siteLocation': _location.text.trim(),
          'assignedWork': _assigned.text.trim(),
          'completedWork': _completed.text.trim(),
          'pendingWork': _pending.text.trim(),
          'delayReason': _delay.text.trim(),
          'workingHours': double.parse(_hours.text.trim()),
          'materials': materials,
          'issues': _issues.text.trim(),
          'additionalRemarks': _remarks.text.trim(),
          'expenseIds': _expenseIds.toList(growable: false),
        },
        files: _files,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final reportDate = DateTime.tryParse(_date.text);
    final matchingExpenses = reportDate == null
        ? const <DailyReportExpense>[]
        : widget.expenses
              .where(
                (expense) =>
                    expense.date.year == reportDate.year &&
                    expense.date.month == reportDate.month &&
                    expense.date.day == reportDate.day,
              )
              .toList(growable: false);
    return AlertDialog(
      title: Text(widget.report == null ? 'New daily report' : 'Edit report'),
      content: SizedBox(
        width: 520,
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  controller: _date,
                  readOnly: true,
                  onTap: _pickDate,
                  decoration: const InputDecoration(
                    labelText: 'Report date',
                    suffixIcon: Icon(Icons.calendar_today_outlined),
                  ),
                  validator: (value) => value == null || value.isEmpty
                      ? 'Choose a report date'
                      : null,
                ),
                _field(_site, 'Site name', required: true),
                _field(_location, 'Site location', required: true),
                _field(_assigned, 'Assigned work', required: true, lines: 2),
                _field(_completed, 'Completed work', required: true, lines: 3),
                _field(_pending, 'Pending work (if any)', lines: 2),
                _field(
                  _delay,
                  'Delay reason (required when work is pending)',
                  lines: 2,
                ),
                TextFormField(
                  controller: _hours,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(labelText: 'Working hours'),
                  validator: (value) {
                    final hours = double.tryParse(value ?? '');
                    if (hours == null || hours < 0 || hours > 24) {
                      return 'Enter a value between 0 and 24';
                    }
                    return null;
                  },
                ),
                const Align(
                  alignment: Alignment.centerLeft,
                  child: Padding(
                    padding: EdgeInsets.only(top: 12, bottom: 4),
                    child: Text(
                      'Materials / equipment',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                ),
                for (var index = 0; index < _materials.length; index++)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          flex: 3,
                          child: TextFormField(
                            controller: _materials[index].name,
                            textInputAction: TextInputAction.next,
                            decoration: const InputDecoration(
                              labelText: 'Item name',
                            ),
                            validator: (value) {
                              final name = value?.trim() ?? '';
                              final quantity = _materials[index].quantity.text
                                  .trim();
                              if (name.isEmpty && quantity.isNotEmpty) {
                                return 'Enter the item name';
                              }
                              return null;
                            },
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          flex: 2,
                          child: TextFormField(
                            controller: _materials[index].quantity,
                            decoration: const InputDecoration(
                              labelText: 'Quantity',
                            ),
                            validator: (value) {
                              final quantity = value?.trim() ?? '';
                              final name = _materials[index].name.text.trim();
                              if (name.isNotEmpty && quantity.isEmpty) {
                                return 'Enter quantity';
                              }
                              return null;
                            },
                          ),
                        ),
                        IconButton(
                          tooltip: 'Remove item',
                          onPressed: () => setState(() {
                            _materials.removeAt(index).dispose();
                            if (_materials.isEmpty) {
                              _materials.add(_MaterialEntry());
                            }
                          }),
                          icon: const Icon(Icons.close),
                        ),
                      ],
                    ),
                  ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () =>
                        setState(() => _materials.add(_MaterialEntry())),
                    icon: const Icon(Icons.add),
                    label: const Text('Add item'),
                  ),
                ),
                _field(_issues, 'Issues and observations', lines: 2),
                _field(_remarks, 'Additional remarks', lines: 2),
                if (matchingExpenses.isNotEmpty) ...[
                  const Align(
                    alignment: Alignment.centerLeft,
                    child: Padding(
                      padding: EdgeInsets.only(top: 14),
                      child: Text(
                        'Link expenses for this date',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                  for (final expense in matchingExpenses)
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      value: _expenseIds.contains(expense.id),
                      title: Text(expense.label),
                      onChanged: (selected) => setState(() {
                        if (selected == true) {
                          _expenseIds.add(expense.id);
                        } else {
                          _expenseIds.remove(expense.id);
                        }
                      }),
                    ),
                ],
                if (widget.allowAttachments)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: _pickFiles,
                      icon: const Icon(Icons.attach_file),
                      label: Text(
                        _files.isEmpty
                            ? 'Add photo or PDF'
                            : '${_files.length} attachment(s) selected',
                      ),
                    ),
                  ),
                for (final file in _files)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(file.name, maxLines: 1),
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
        FilledButton(onPressed: _save, child: const Text('Save report')),
      ],
    );
  }

  Widget _field(
    TextEditingController controller,
    String label, {
    bool required = false,
    int lines = 1,
  }) => TextFormField(
    controller: controller,
    minLines: lines,
    maxLines: lines > 1 ? lines : 1,
    decoration: InputDecoration(labelText: label),
    validator: required
        ? (value) => value == null || value.trim().isEmpty ? 'Required' : null
        : null,
  );

  static String _formatDate(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';
}

class _MaterialEntry {
  _MaterialEntry({String name = '', String quantity = ''})
    : name = TextEditingController(text: name),
      quantity = TextEditingController(text: quantity);

  final TextEditingController name;
  final TextEditingController quantity;

  void dispose() {
    name.dispose();
    quantity.dispose();
  }
}

class _DailyReportDraft {
  const _DailyReportDraft({required this.fields, required this.files});

  final Map<String, dynamic> fields;
  final List<PlatformFile> files;
}

class _ReviewDecision {
  const _ReviewDecision({
    required this.approve,
    required this.remarks,
    required this.reason,
  });

  final bool approve;
  final String remarks;
  final String reason;
}

class _StatusBadge extends StatelessWidget {
  const _StatusBadge({required this.status});

  final String status;

  @override
  Widget build(BuildContext context) => Chip(
    label: Text(status),
    visualDensity: VisualDensity.compact,
    backgroundColor: switch (status) {
      'Approved' => const Color(0xFF245D3A),
      'Rejected' => const Color(0xFF6D3030),
      'Withdrawn' => const Color(0xFF555555),
      _ => const Color(0xFF654717),
    },
  );
}
