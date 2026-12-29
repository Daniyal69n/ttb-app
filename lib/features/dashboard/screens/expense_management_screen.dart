import 'package:flutter/material.dart';
import 'package:printing/printing.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/network/api_client.dart';
import '../../../core/utils/dispose_after_frame.dart';
import '../../auth/models/auth_session.dart';
import '../models/expense_claim.dart';
import '../services/api_expense_service.dart';
import '../services/expense_settlement_pdf.dart';

class ExpenseManagementScreen extends StatefulWidget {
  const ExpenseManagementScreen({
    super.key,
    required this.session,
    this.service = const ApiExpenseService(),
  });

  final AuthSession session;
  final ApiExpenseService service;

  @override
  State<ExpenseManagementScreen> createState() =>
      _ExpenseManagementScreenState();
}

class _ExpenseManagementScreenState extends State<ExpenseManagementScreen> {
  late Future<List<ExpenseClaim>> _claims;
  bool _isUpdating = false;
  late bool _canControl;
  bool get _isCeo => widget.session.user.role == UserRole.ceoSuperAdmin;

  bool _allowsControl(UserRole role, Set<String> authorities) =>
      role == UserRole.ceoSuperAdmin ||
      authorities.contains('expenseControl');

  @override
  void initState() {
    super.initState();
    _canControl = _allowsControl(
      widget.session.user.role,
      widget.session.user.authorities,
    );
    _refreshAccess();
    _claims = widget.service.fetchClaims();
  }

  Future<void> _refreshAccess() async {
    try {
      final response = await ApiClient.instance.get('/auth/me');
      final data = response['data'];
      if (data is! Map || !mounted) return;
      final raw = data['grantedAuthorities'];
      final authorities = {
        for (final item in raw is List ? raw : const [])
          if (item is String) item,
      };
      setState(() {
        _canControl =
            data['role'] == 'CEO Super Admin' ||
            authorities.contains('expenseControl');
      });
    } on ApiException {
      // Keep the permission already stored on the signed-in account.
    }
  }

  Future<void> _refresh() async {
    final next = widget.service.fetchClaims();
    setState(() => _claims = next);
    try {
      await next;
    } on ApiException catch (error) {
      if (mounted) _showError(error.message);
    }
  }

  Future<void> _decide(ExpenseClaim claim, bool approve) async {
    final reasonController = TextEditingController();
    final reason = approve
        ? ''
        : await showDialog<String>(
            context: context,
            builder: (context) => AlertDialog(
              title: const Text('Reject expense claim'),
              content: TextField(
                controller: reasonController,
                autofocus: true,
                maxLength: 500,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Reason for rejection',
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => closeDialog(context),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed: () {
                    final value = reasonController.text.trim();
                    if (value.isNotEmpty) closeDialog(context, value);
                  },
                  child: const Text('Reject'),
                ),
              ],
            ),
          );
    disposeAfterFrame([reasonController]);
    if (!mounted || (!approve && (reason == null || reason.trim().isEmpty))) {
      return;
    }
    setState(() => _isUpdating = true);
    try {
      await widget.service.decide(
        claimId: claim.id,
        approve: approve,
        reason: reason,
      );
      if (!mounted) return;
      await _refresh();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              approve ? 'Expense approved.' : 'Expense rejected.',
            ),
          ),
        );
      }
    } on ApiException catch (error) {
      if (mounted) _showError(error.message);
    } finally {
      if (mounted) setState(() => _isUpdating = false);
    }
  }

  Future<void> _markPaid(ExpenseClaim claim) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Mark expense paid'),
        content: Text(
          'Confirm that PKR ${claim.payableAmount.toStringAsFixed(2)} '
          'for ${claim.employeeName} has been paid.',
        ),
        actions: [
          TextButton(
            onPressed: () => closeDialog(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => closeDialog(context, true),
            child: const Text('Mark paid'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    setState(() => _isUpdating = true);
    try {
      await widget.service.markPaid(claimId: claim.id);
      if (!mounted) return;
      await _refresh();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Expense marked paid.')),
        );
      }
    } on ApiException catch (error) {
      if (mounted) _showError(error.message);
    } finally {
      if (mounted) setState(() => _isUpdating = false);
    }
  }

  Future<void> _openAdvances() async {
    setState(() => _isUpdating = true);
    List<EmployeeAdvanceBalance> people;
    try {
      people = await widget.service.fetchAdvances();
    } on ApiException catch (error) {
      if (mounted) _showError(error.message);
      return;
    } finally {
      if (mounted) setState(() => _isUpdating = false);
    }
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.darkSurface,
      builder: (context) => _AdvanceBalanceSheet(
        people: people,
        onSave: (person, amount) async {
          final saved = await widget.service.setAdvance(
            userId: person.id,
            advanceBalance: amount,
          );
          if (mounted) {
            ScaffoldMessenger.of(this.context).showSnackBar(
              SnackBar(
                content: Text(
                  '${saved.fullName} advance is now PKR '
                  '${saved.advanceBalance.toStringAsFixed(2)}.',
                ),
              ),
            );
          }
          return saved;
        },
      ),
    );
    if (mounted) await _refresh();
  }

  Future<void> _printSettlement(ExpenseClaim claim) async {
    final document = await const ExpenseSettlementPdf().build(claim);
    await Printing.layoutPdf(onLayout: (_) => document.save());
  }

  void _showError(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _showReceipt(ExpenseClaim claim) => showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text('Receipt · ${claim.category}'),
      content: Image.network(
        claim.receiptUrl,
        errorBuilder: (_, _, _) => const Text('Receipt preview is unavailable.'),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppColors.black,
    appBar: AppBar(
      title: const Text('Expense Claims'),
      backgroundColor: AppColors.darkSurface,
      actions: [
        if (_isCeo)
          IconButton(
            tooltip: 'Set advance',
            onPressed: _isUpdating ? null : _openAdvances,
            icon: const Icon(Icons.account_balance_wallet_outlined),
          ),
        IconButton(
          tooltip: 'Refresh',
          onPressed: _isUpdating ? null : _refresh,
          icon: const Icon(Icons.refresh_rounded),
        ),
      ],
    ),
    body: FutureBuilder<List<ExpenseClaim>>(
      future: _claims,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Could not load expense claims: ${snapshot.error}',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 12),
                  FilledButton(
                    onPressed: _refresh,
                    child: const Text('Retry'),
                  ),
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
        final claims = snapshot.data!;
        if (claims.isEmpty) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('No expense claims yet.'),
                  if (_isCeo) ...[
                    const SizedBox(height: 16),
                    FilledButton.icon(
                      onPressed: _openAdvances,
                      icon: const Icon(Icons.account_balance_wallet_outlined),
                      label: const Text('Set employee advance'),
                    ),
                  ],
                ],
              ),
            ),
          );
        }
        return RefreshIndicator(
          onRefresh: _refresh,
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (_isCeo)
                Card(
                  color: AppColors.darkSurface,
                  child: ListTile(
                    leading: const Icon(
                      Icons.account_balance_wallet_outlined,
                      color: AppColors.primaryPurple,
                    ),
                    title: const Text('Employee advances'),
                    subtitle: const Text(
                      'Select any user and record the cash already given.',
                    ),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: _openAdvances,
                  ),
                ),
              for (final claim in claims)
                Card(
                  color: AppColors.darkSurface,
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                claim.otherDetail?.trim().isNotEmpty == true
                                    ? '${claim.expenseType} · ${claim.category} · ${claim.otherDetail}'
                                    : '${claim.expenseType} · ${claim.category}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            Text(
                              _statusLabel(claim.status),
                              style: TextStyle(
                                color: _paymentColor(claim.status),
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                        if (_canControl) Text(claim.employeeName),
                        Text('Shared: ${_dateTime(claim.submittedAt)}'),
                        if (claim.status == ExpenseClaimStatus.approved ||
                            claim.status == ExpenseClaimStatus.paid)
                          Text(
                            'Approved: ${claim.decidedAt == null ? 'time not recorded' : _dateTime(claim.decidedAt!)}',
                          ),
                        if (claim.status == ExpenseClaimStatus.rejected)
                          Text(
                            'Rejected: ${claim.decidedAt == null ? 'time not recorded' : _dateTime(claim.decidedAt!)}',
                          ),
                        Text(
                          claim.status == ExpenseClaimStatus.paid
                              ? 'Paid: ${claim.paidAt == null ? 'time not recorded' : _dateTime(claim.paidAt!)}'
                              : claim.status == ExpenseClaimStatus.approved
                              ? 'Paid: Not yet'
                              : 'Paid: —',
                          style: TextStyle(
                            color: _paymentColor(claim.status),
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          'PKR ${claim.amount.toStringAsFixed(2)} · '
                          '${_date(claim.expenseDate)}',
                        ),
                        Text(
                          'Advance deducted PKR ${claim.advanceApplied.toStringAsFixed(2)}'
                          ' · payable PKR ${claim.payableAmount.toStringAsFixed(2)}',
                        ),
                        if (claim.advanceBalanceBefore > 0 ||
                            claim.advanceBalanceAfter > 0)
                          Text(
                            'Balance before PKR ${claim.advanceBalanceBefore.toStringAsFixed(2)}'
                            ' · after PKR ${claim.advanceBalanceAfter.toStringAsFixed(2)}',
                          ),
                        if (claim.employeeAdvanceBalance != null)
                          Text(
                            'Current advance balance PKR '
                            '${claim.employeeAdvanceBalance!.toStringAsFixed(2)}',
                          ),
                        if (claim.otherDetail?.trim().isNotEmpty == true)
                          Text('Other items: ${claim.otherDetail}'),
                        if (claim.description?.isNotEmpty == true)
                          Text(claim.description!),
                        if (claim.decisionReason?.isNotEmpty == true)
                          Text('Decision note: ${claim.decisionReason}'),
                        Wrap(
                          spacing: 8,
                          children: [
                            TextButton.icon(
                              onPressed: () => _showReceipt(claim),
                              icon: const Icon(Icons.receipt_long_outlined),
                              label: const Text('View receipt'),
                            ),
                            TextButton.icon(
                              onPressed: () => _printSettlement(claim),
                              icon: const Icon(Icons.picture_as_pdf_outlined),
                              label: const Text('Download form'),
                            ),
                            if (_canControl &&
                                claim.status == ExpenseClaimStatus.pending) ...[
                              TextButton(
                                onPressed: _isUpdating
                                    ? null
                                    : () => _decide(claim, false),
                                child: const Text('Reject'),
                              ),
                              FilledButton(
                                onPressed: _isUpdating
                                    ? null
                                    : () => _decide(claim, true),
                                child: const Text('Approve'),
                              ),
                            ],
                            if (_canControl &&
                                claim.status == ExpenseClaimStatus.approved)
                              FilledButton(
                                onPressed: _isUpdating
                                    ? null
                                    : () => _markPaid(claim),
                                child: const Text('Mark paid'),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    ),
  );

  String _statusLabel(ExpenseClaimStatus status) => switch (status) {
    ExpenseClaimStatus.pending => 'PENDING',
    ExpenseClaimStatus.approved => 'UNPAID',
    ExpenseClaimStatus.rejected => 'REJECTED',
    ExpenseClaimStatus.paid => 'PAID',
  };

  String _dateTime(DateTime value) => '${_date(value)} ${_time(value)}';

  Color _paymentColor(ExpenseClaimStatus status) => switch (status) {
    ExpenseClaimStatus.paid => const Color(0xFF31C982),
    ExpenseClaimStatus.approved => const Color(0xFFFFB454),
    ExpenseClaimStatus.rejected => const Color(0xFFE47777),
    ExpenseClaimStatus.pending => AppColors.white,
  };

  String _time(DateTime value) =>
      '${value.hour.toString().padLeft(2, '0')}:'
      '${value.minute.toString().padLeft(2, '0')}';

  String _date(DateTime value) =>
      '${value.day.toString().padLeft(2, '0')}/'
      '${value.month.toString().padLeft(2, '0')}/${value.year}';
}

class _AdvanceBalanceSheet extends StatefulWidget {
  const _AdvanceBalanceSheet({required this.people, required this.onSave});

  final List<EmployeeAdvanceBalance> people;
  final Future<EmployeeAdvanceBalance> Function(
    EmployeeAdvanceBalance person,
    double amount,
  )
  onSave;

  @override
  State<_AdvanceBalanceSheet> createState() => _AdvanceBalanceSheetState();
}

class _AdvanceBalanceSheetState extends State<_AdvanceBalanceSheet> {
  late List<EmployeeAdvanceBalance> _people;
  String _query = '';
  String? _error;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _people = [...widget.people];
  }

  Future<void> _edit(EmployeeAdvanceBalance person) async {
    final controller = TextEditingController(
      text: person.advanceBalance.toStringAsFixed(2),
    );
    final amount = await showDialog<double>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Advance for ${person.fullName}'),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(
            labelText: 'Advance already given (PKR)',
            prefixText: 'PKR ',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => closeDialog(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              final value = double.tryParse(controller.text.trim());
              if (value != null && value >= 0) closeDialog(context, value);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
    disposeAfterFrame([controller]);
    if (!mounted || amount == null) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final saved = await widget.onSave(person, amount);
      if (!mounted) return;
      setState(() {
        _people = [
          for (final item in _people)
            if (item.id == saved.id) saved else item,
        ];
      });
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final query = _query.trim().toLowerCase();
    final visible = _people.where((person) {
      if (query.isEmpty) return true;
      return person.fullName.toLowerCase().contains(query) ||
          person.employeeId.toLowerCase().contains(query) ||
          person.role.toLowerCase().contains(query);
    }).toList(growable: false);
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          left: 16,
          right: 16,
          top: 16,
          bottom: MediaQuery.viewInsetsOf(context).bottom + 16,
        ),
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * 0.75,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Set employee advance',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 6),
              const Text(
                'Choose a user and enter the cash already given. Checkout will deduct this balance from expenses.',
              ),
              const SizedBox(height: 12),
              TextField(
                decoration: const InputDecoration(
                  labelText: 'Search name or ID',
                  prefixIcon: Icon(Icons.search),
                ),
                onChanged: (value) => setState(() => _query = value),
              ),
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(_error!, style: const TextStyle(color: Color(0xFFE47777))),
              ],
              const SizedBox(height: 8),
              Expanded(
                child: visible.isEmpty
                    ? const Center(child: Text('No matching users.'))
                    : ListView.builder(
                        itemCount: visible.length,
                        itemBuilder: (context, index) {
                          final person = visible[index];
                          return ListTile(
                            title: Text(person.fullName),
                            subtitle: Text(
                              [
                                if (person.employeeId.isNotEmpty)
                                  person.employeeId,
                                person.role,
                              ].join(' · '),
                            ),
                            trailing: Text(
                              'PKR ${person.advanceBalance.toStringAsFixed(2)}',
                            ),
                            onTap: _saving ? null : () => _edit(person),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
