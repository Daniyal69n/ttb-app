import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/network/api_client.dart';
import '../../../core/utils/dispose_after_frame.dart';
import '../models/auth_session.dart';
import '../models/security_approval.dart';
import '../services/security_approval_service.dart';

enum SecurityApprovalTab { accounts, devices, audit }

class SecurityApprovalRouteArguments {
  const SecurityApprovalRouteArguments({
    required this.session,
    this.initialTab = SecurityApprovalTab.accounts,
  });

  final AuthSession session;
  final SecurityApprovalTab initialTab;
}

class SecurityApprovalDashboardScreen extends StatefulWidget {
  const SecurityApprovalDashboardScreen({
    super.key,
    required this.session,
    required this.securityService,
    this.initialTab = SecurityApprovalTab.accounts,
  });

  final AuthSession session;
  final SecurityApprovalService securityService;
  final SecurityApprovalTab initialTab;

  @override
  State<SecurityApprovalDashboardScreen> createState() =>
      _SecurityApprovalDashboardScreenState();
}

class _SecurityApprovalDashboardScreenState
    extends State<SecurityApprovalDashboardScreen> {
  late SecurityApprovalTab _tab = widget.initialTab;
  Future<_ApprovalData>? _dataFuture;

  bool get _hasAccess =>
      widget.session.user.role == UserRole.ceoSuperAdmin ||
      widget.session.user.hasAnyDuty(const [
        'accountApproval',
        'deviceBinding',
        'securityLogs',
      ]);

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() {
    _dataFuture = _loadData();
  }

  Future<_ApprovalData> _loadData() async {
    final user = widget.session.user;
    final canAccounts = user.role == UserRole.ceoSuperAdmin ||
        user.hasDuty('accountApproval');
    final canDevices = user.role == UserRole.ceoSuperAdmin ||
        user.hasDuty('deviceBinding');
    final canAudit = user.role == UserRole.ceoSuperAdmin ||
        user.hasDuty('securityLogs');
    final accounts = canAccounts
        ? await widget.securityService.accountRequestsFor(user)
        : const <AccountApprovalRequest>[];
    final devices = canDevices
        ? await widget.securityService.deviceRequestsFor(user)
        : const <DeviceBindingRequest>[];
    final activeDevices = user.role == UserRole.ceoSuperAdmin
        ? await widget.securityService.activeDevicesFor(user)
        : const <RegisteredDevice>[];
    final audit = canAudit
        ? await widget.securityService.auditLogFor(user)
        : const <SecurityAuditEntry>[];
    return _ApprovalData(
      accounts: accounts,
      devices: devices,
      activeDevices: activeDevices,
      audit: audit,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!_hasAccess) {
      return const Scaffold(
        backgroundColor: AppColors.black,
        body: Center(
          child: Text(
            'Security approval access is required.',
            style: TextStyle(color: AppColors.white),
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: AppColors.black,
      appBar: AppBar(
        title: const Text('Security Approval Requests'),
        backgroundColor: AppColors.darkSurface,
      ),
      body: Column(
        children: [
          const _ServerManagedBanner(),
          _ApprovalTabs(
            selected: _tab,
            onSelected: (tab) => setState(() => _tab = tab),
          ),
          Expanded(
            child: FutureBuilder<_ApprovalData>(
              future: _dataFuture,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Text(
                        'Could not load security requests: ${snapshot.error}',
                        style: const TextStyle(color: Color(0xFFFF8B8B)),
                      ),
                    ),
                  );
                }
                if (!snapshot.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }
                final data = snapshot.data!;
                return _buildTab(data);
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTab(_ApprovalData data) => switch (_tab) {
    SecurityApprovalTab.accounts => _accountList(data.accounts),
    SecurityApprovalTab.devices => _deviceList(data.devices, data.activeDevices),
    SecurityApprovalTab.audit => _auditList(data.audit),
  };

  Widget _accountList(List<AccountApprovalRequest> requests) => _RequestList(
    emptyMessage: 'No eligible account approval requests.',
    children: [
      for (final request in requests)
        _AccountRequestCard(
          request: request,
          canDecide:
              request.status == ApprovalDecisionStatus.pending &&
              request.role != UserRole.ceoSuperAdmin &&
              request.userId != widget.session.user.id,
          decisionLockedMessage: request.status != ApprovalDecisionStatus.pending
              ? null
              : request.userId == widget.session.user.id
              ? 'You cannot approve or reject your own account request.'
              : request.role == UserRole.ceoSuperAdmin
              ? 'Director accounts cannot be approved here.'
              : null,
          onDetails: () => _showAccountDetails(request),
          onApprove: () => _decideAccount(request, approve: true),
          onReject: () => _decideAccount(request, approve: false),
        ),
    ],
  );

  Widget _deviceList(
    List<DeviceBindingRequest> requests,
    List<RegisteredDevice> activeDevices,
  ) => _RequestList(
    emptyMessage: 'No eligible device binding requests.',
    children: [
      if (widget.session.user.role == UserRole.ceoSuperAdmin)
        const _SectionHeading(title: 'Your active Director devices (up to 5)'),
      for (final device in activeDevices)
        _ActiveDeviceCard(
          device: device,
          onRemove: () => _removeActiveDevice(device),
        ),
      for (final request in requests)
        _DeviceRequestCard(
          request: request,
          canDecide:
              request.status == ApprovalDecisionStatus.pending &&
              (request.role == UserRole.ceoSuperAdmin
                  ? widget.session.user.role == UserRole.ceoSuperAdmin &&
                        request.userId == widget.session.user.id
                  : request.userId != widget.session.user.id),
          decisionLockedMessage: request.status != ApprovalDecisionStatus.pending
              ? null
              : request.role == UserRole.ceoSuperAdmin &&
                    (widget.session.user.role != UserRole.ceoSuperAdmin ||
                        request.userId != widget.session.user.id)
              ? 'Only the Director, logged in on an active Director device, can approve or reject this request.'
              : request.role != UserRole.ceoSuperAdmin &&
                    request.userId == widget.session.user.id
              ? 'You cannot approve or reject your own device request.'
              : null,
          onDetails: () => _showDeviceDetails(request),
          onApprove: () => _decideDevice(request, approve: true),
          onReject: () => _decideDevice(request, approve: false),
        ),
    ],
  );

  Widget _auditList(List<SecurityAuditEntry> entries) => _RequestList(
    emptyMessage: 'No security audit events.',
    children: [for (final entry in entries) _AuditEntryCard(entry: entry)],
  );

  Future<void> _decideAccount(
    AccountApprovalRequest request, {
    required bool approve,
  }) async {
    final reason = await _askDecisionReason(approve: approve);
    if (!mounted || reason == null) return;
    await _runDecision(
      () => widget.securityService.decideAccountRequest(
        requestId: request.id,
        actor: widget.session.user,
        approve: approve,
        reason: reason,
      ),
    );
  }

  Future<void> _decideDevice(
    DeviceBindingRequest request, {
    required bool approve,
  }) async {
    final reason = await _askDecisionReason(approve: approve);
    if (!mounted || reason == null) return;
    await _runDecision(
      () => widget.securityService.decideDeviceRequest(
        requestId: request.id,
        actor: widget.session.user,
        approve: approve,
        reason: reason,
      ),
    );
  }

  Future<void> _removeActiveDevice(RegisteredDevice device) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Remove this Director device?'),
        content: Text(
          '${device.model} will no longer be able to sign in. '
          'You cannot remove the device currently in use.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Remove device'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    try {
      await widget.securityService.revokeDevice(
        deviceId: device.registrationId,
        actor: widget.session.user,
      );
      if (!mounted) return;
      setState(_reload);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Device removed from the Director account.')),
      );
    } on SecurityApprovalException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.message)));
    } on ApiException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.message)));
    }
  }

  Future<String?> _askDecisionReason({required bool approve}) =>
      showDialog<String>(
        context: context,
        builder: (_) => _SecurityDecisionDialog(approve: approve),
      );

  Future<void> _runDecision(Future<bool> Function() decide) async {
    try {
      final changed = await decide();
      if (!mounted) return;
      setState(_reload);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            changed
                ? 'Decision saved.'
                : 'This request is not eligible or already has a final decision.',
          ),
        ),
      );
    } on SecurityApprovalException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.message)));
    } on ApiException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.message)));
    }
  }

  Future<void> _showAccountDetails(AccountApprovalRequest request) =>
      showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Account Request Details'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _DetailLine(label: 'Name', value: request.fullName),
                _DetailLine(label: 'Employee ID', value: request.employeeId),
                _DetailLine(label: 'Role', value: _roleName(request.role)),
                _DetailLine(
                  label: 'Requested',
                  value: _dateTime(request.requestedAt),
                ),
                _DetailLine(label: 'Request ID', value: request.id),
                if (request.decisionReason != null)
                  _DetailLine(
                    label: 'Decision reason',
                    value: request.decisionReason!,
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Close'),
            ),
          ],
        ),
      );

  Future<void> _showDeviceDetails(
    DeviceBindingRequest request,
  ) => showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Device Request Details'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _DetailLine(label: 'Name', value: request.fullName),
            _DetailLine(label: 'Employee ID', value: request.employeeId),
            _DetailLine(label: 'Role', value: _roleName(request.role)),
            _DetailLine(label: 'Device model', value: request.device.model),
            _DetailLine(
              label: 'Android version',
              value: request.device.androidVersion,
            ),
            _DetailLine(
              label: 'Registration ID',
              value: request.device.registrationId,
            ),
            _DetailLine(
              label: 'Request date',
              value: _dateTime(request.requestedAt),
            ),
            _DetailLine(
              label: 'Request type',
              value: request.isAdditional
                  ? 'Additional Director device'
                  : request.isReplacement
                  ? 'Replacement'
                  : 'New device',
            ),
            if (request.previousDevice != null)
              _DetailLine(
                label: 'Previous device',
                value:
                    '${request.previousDevice!.model} · ${request.previousDevice!.androidVersion} · ${request.previousDevice!.status.name}',
              ),
            _DetailLine(
              label: 'Current device status',
              value: request.isAdditional
                  ? 'Existing Director devices remain active'
                  : request.previousDevice == null
                  ? 'No previously active device'
                  : 'Previous device remains active until approval',
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
      ],
    ),
  );
}

class _ApprovalData {
  const _ApprovalData({
    required this.accounts,
    required this.devices,
    required this.activeDevices,
    required this.audit,
  });

  final List<AccountApprovalRequest> accounts;
  final List<DeviceBindingRequest> devices;
  final List<RegisteredDevice> activeDevices;
  final List<SecurityAuditEntry> audit;
}

class _RequestList extends StatelessWidget {
  const _RequestList({required this.children, required this.emptyMessage});

  final List<Widget> children;
  final String emptyMessage;

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(14),
    children: children.isEmpty
        ? [
            Padding(
              padding: const EdgeInsets.all(20),
              child: Text(
                emptyMessage,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: AppColors.white.withValues(alpha: 0.62),
                ),
              ),
            ),
          ]
        : children,
  );
}

class _AccountRequestCard extends StatelessWidget {
  const _AccountRequestCard({
    required this.request,
    required this.canDecide,
    this.decisionLockedMessage,
    required this.onDetails,
    required this.onApprove,
    required this.onReject,
  });

  final AccountApprovalRequest request;
  final bool canDecide;
  final String? decisionLockedMessage;
  final VoidCallback onDetails;
  final VoidCallback onApprove;
  final VoidCallback onReject;

  @override
  Widget build(BuildContext context) => Card(
    color: AppColors.darkSurface,
    child: Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _RequestHeader(title: request.fullName, status: request.status.name),
          _DetailLine(label: 'Employee ID', value: request.employeeId),
          _DetailLine(label: 'Account role', value: _roleName(request.role)),
          _DetailLine(
            label: 'Requested',
            value: _dateTime(request.requestedAt),
          ),
          if (request.isPreview) const _SampleTag(),
          if (!canDecide && decisionLockedMessage != null)
            _DecisionLockedHint(message: decisionLockedMessage!),
          _RequestActions(
            canDecide: canDecide,
            onDetails: onDetails,
            onApprove: onApprove,
            onReject: onReject,
            approveLabel: 'Approve Account',
          ),
        ],
      ),
    ),
  );
}

class _DeviceRequestCard extends StatelessWidget {
  const _DeviceRequestCard({
    required this.request,
    required this.canDecide,
    this.decisionLockedMessage,
    required this.onDetails,
    required this.onApprove,
    required this.onReject,
  });

  final DeviceBindingRequest request;
  final bool canDecide;
  final String? decisionLockedMessage;
  final VoidCallback onDetails;
  final VoidCallback onApprove;
  final VoidCallback onReject;

  @override
  Widget build(BuildContext context) => Card(
    color: AppColors.darkSurface,
    child: Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _RequestHeader(title: request.fullName, status: request.status.name),
          _DetailLine(label: 'Employee ID', value: request.employeeId),
          _DetailLine(label: 'Account role', value: _roleName(request.role)),
          _DetailLine(
            label: 'Device model',
            value: '${request.device.model} · ${request.device.androidVersion}',
          ),
          _DetailLine(
            label: 'Registration ID',
            value: request.device.registrationId,
          ),
          _DetailLine(
            label: 'Requested',
            value: _dateTime(request.requestedAt),
          ),
          _DetailLine(
            label: 'Request type',
            value: request.isAdditional
                ? 'Additional Director device'
                : request.isReplacement
                ? 'Device replacement'
                : 'New device',
          ),
          _DetailLine(
            label: 'Current device status',
            value: request.isAdditional
                ? 'Existing Director devices remain active'
                : request.previousDevice == null
                ? 'No existing active device'
                : 'Old device active · ${request.previousDevice!.model}',
          ),
          if (request.isPreview) const _SampleTag(),
          if (!canDecide && decisionLockedMessage != null)
            _DecisionLockedHint(message: decisionLockedMessage!),
          _RequestActions(
            canDecide: canDecide,
            onDetails: onDetails,
            onApprove: onApprove,
            onReject: onReject,
            approveLabel: 'Approve Device',
          ),
        ],
      ),
    ),
  );
}

class _ActiveDeviceCard extends StatelessWidget {
  const _ActiveDeviceCard({required this.device, required this.onRemove});

  final RegisteredDevice device;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) => Card(
    color: AppColors.darkSurface,
    child: ListTile(
      title: Text(
        device.model,
        style: const TextStyle(color: AppColors.white),
      ),
      subtitle: Text(
        '${device.androidVersion} · Added ${_dateTime(device.approvedAt)}',
        style: TextStyle(color: AppColors.white.withValues(alpha: 0.65)),
      ),
      trailing: device.isCurrentDevice
          ? const Chip(label: Text('This device'))
          : TextButton(
              onPressed: onRemove,
              child: const Text('Remove'),
            ),
    ),
  );
}

class _SectionHeading extends StatelessWidget {
  const _SectionHeading({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 8, 4, 2),
    child: Text(
      title,
      style: const TextStyle(
        color: AppColors.white,
        fontWeight: FontWeight.w700,
      ),
    ),
  );
}

class _AuditEntryCard extends StatelessWidget {
  const _AuditEntryCard({required this.entry});

  final SecurityAuditEntry entry;

  @override
  Widget build(BuildContext context) => Card(
    color: AppColors.darkSurface,
    child: ListTile(
      leading: const Icon(
        Icons.security_outlined,
        color: AppColors.primaryPurple,
      ),
      title: Text(
        entry.action.replaceAll('_', ' '),
        style: const TextStyle(color: AppColors.white),
      ),
      subtitle: Text(
        '${entry.fullName} · ${_roleName(entry.role)}\n'
        '${entry.employeeId} · ${_dateTime(entry.timestamp)}\n'
        'Actor: ${entry.actor} · ${entry.details}',
      ),
      isThreeLine: true,
    ),
  );
}

class _RequestActions extends StatelessWidget {
  const _RequestActions({
    required this.canDecide,
    required this.onDetails,
    required this.onApprove,
    required this.onReject,
    required this.approveLabel,
  });

  final bool canDecide;
  final VoidCallback onDetails;
  final VoidCallback onApprove;
  final VoidCallback onReject;
  final String approveLabel;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 6,
    runSpacing: 4,
    children: [
      TextButton.icon(
        onPressed: onDetails,
        icon: const Icon(Icons.info_outline, size: 16),
        label: const Text('View Details'),
      ),
      if (canDecide) ...[
        OutlinedButton(onPressed: onApprove, child: Text(approveLabel)),
        OutlinedButton(onPressed: onReject, child: const Text('Reject')),
      ],
    ],
  );
}

class _RequestHeader extends StatelessWidget {
  const _RequestHeader({required this.title, required this.status});

  final String title;
  final String status;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: Text(
          title,
          style: const TextStyle(
            color: AppColors.white,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      Text(
        status.toUpperCase(),
        style: const TextStyle(
          color: Color(0xFFFFD18B),
          fontSize: 9,
          fontWeight: FontWeight.w700,
        ),
      ),
    ],
  );
}

class _DetailLine extends StatelessWidget {
  const _DetailLine({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 5),
    child: Text(
      '$label: $value',
      style: TextStyle(
        color: AppColors.white.withValues(alpha: 0.66),
        fontSize: 11,
      ),
    ),
  );
}

class _SampleTag extends StatelessWidget {
  const _SampleTag();

  @override
  Widget build(BuildContext context) => const Padding(
    padding: EdgeInsets.only(top: 8),
    child: Text(
      'PREVIEW DATA',
      style: TextStyle(
        color: Color(0xFFFFD18B),
        fontSize: 9,
        fontWeight: FontWeight.w700,
      ),
    ),
  );
}

class _DecisionLockedHint extends StatelessWidget {
  const _DecisionLockedHint({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: Text(
      message,
      style: const TextStyle(
        color: Color(0xFFFFD18B),
        fontSize: 11,
      ),
    ),
  );
}

class _ApprovalTabs extends StatelessWidget {
  const _ApprovalTabs({required this.selected, required this.onSelected});

  final SecurityApprovalTab selected;
  final ValueChanged<SecurityApprovalTab> onSelected;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
    child: Row(
      children: [
        for (final tab in SecurityApprovalTab.values)
          Padding(
            padding: const EdgeInsets.only(right: 7),
            child: ChoiceChip(
              label: Text(switch (tab) {
                SecurityApprovalTab.accounts => 'Account Requests',
                SecurityApprovalTab.devices => 'Device Requests',
                SecurityApprovalTab.audit => 'Security Logs',
              }),
              selected: selected == tab,
              onSelected: (_) => onSelected(tab),
              selectedColor: AppColors.primaryPurple.withValues(alpha: 0.3),
              labelStyle: TextStyle(
                color: selected == tab
                    ? AppColors.white
                    : AppColors.white.withValues(alpha: 0.65),
                fontSize: 11,
              ),
            ),
          ),
      ],
    ),
  );
}

class _ServerManagedBanner extends StatelessWidget {
  const _ServerManagedBanner();

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(10),
    color: const Color(0xFF30213C),
    child: const Text(
      'Requests and decisions are verified and stored by the OpsDesk server.',
      textAlign: TextAlign.center,
      style: TextStyle(color: AppColors.white, fontSize: 10),
    ),
  );
}

class _SecurityDecisionDialog extends StatefulWidget {
  const _SecurityDecisionDialog({required this.approve});

  final bool approve;

  @override
  State<_SecurityDecisionDialog> createState() =>
      _SecurityDecisionDialogState();
}

class _SecurityDecisionDialogState extends State<_SecurityDecisionDialog> {
  final _reasonController = TextEditingController();
  final _formKey = GlobalKey<FormState>();

  @override
  void dispose() {
    _reasonController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.approve ? 'Approve request?' : 'Reject request?'),
    content: Form(
      key: _formKey,
      child: TextFormField(
        controller: _reasonController,
        maxLines: 3,
        decoration: InputDecoration(
          labelText: widget.approve ? 'Approval note (optional)' : 'Reason *',
        ),
        validator: (value) =>
            !widget.approve && (value == null || value.trim().isEmpty)
            ? 'A rejection reason is required.'
            : null,
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => closeDialog(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () {
          if (!_formKey.currentState!.validate()) return;
          closeDialog(context, _reasonController.text.trim());
        },
        child: Text(widget.approve ? 'Approve' : 'Reject'),
      ),
    ],
  );
}

String _roleName(UserRole role) => role.roleLabel;

String _dateTime(DateTime value) =>
    '${value.day.toString().padLeft(2, '0')}/${value.month.toString().padLeft(2, '0')}/${value.year} ${value.hour.toString().padLeft(2, '0')}:${value.minute.toString().padLeft(2, '0')}';
