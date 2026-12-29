import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/network/api_client.dart';
import '../../../core/widgets/profile_avatar.dart';
import '../../../core/routes/app_routes.dart';
import '../../auth/models/auth_session.dart';
import '../../auth/services/api_auth_service.dart';
import '../services/api_store_service.dart';
import '../widgets/notification_popup_host.dart';
import '../widgets/extra_duties_card.dart';
import '../widgets/open_session_location_keeper.dart';

class StoreKeeperScreen extends StatefulWidget {
  const StoreKeeperScreen({
    super.key,
    required this.session,
    this.storeService = const ApiStoreService(),
  });

  final AuthSession session;
  final ApiStoreService storeService;

  @override
  State<StoreKeeperScreen> createState() => _StoreKeeperScreenState();
}

class _StoreKeeperScreenState extends State<StoreKeeperScreen> {
  final _issueFormKey = GlobalKey<FormState>();
  final _quantityController = TextEditingController();
  final _purposeController = TextEditingController();
  final _personSearchController = TextEditingController();
  List<StoreInventoryItem> _items = const [];
  List<StoreEmployee> _employees = const [];
  List<StoreItemIssue> _issues = const [];
  List<StoreItemIssue> _records = const [];
  String _recordFilter = 'All';
  int _visibleRecordCount = 5;
  String? _selectedItemId;
  String? _selectedEmployeeId;
  String _disposition = 'Returnable';
  String? _error;
  String? _personError;
  int _selectedPage = 0;
  int _issueFormVersion = 0;
  bool _isLoading = true;
  bool _isSaving = false;
  bool _personMenuOpen = false;

  List<StoreEmployee> get _visiblePeople => _employees
      .where((person) => person.matches(_personSearchController.text))
      .toList();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _quantityController.dispose();
    _purposeController.dispose();
    _personSearchController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (mounted) {
      setState(() {
        _isLoading = true;
        _error = null;
      });
    }
    try {
      final items = await widget.storeService.fetchItems();
      final employees = await widget.storeService.fetchEmployees();
      final issues = await widget.storeService.fetchOpenIssues();
      final records = await widget.storeService.fetchIssues();
      if (!mounted) return;
      setState(() {
        _items = items;
        _employees = employees;
        _issues = issues;
        _records = records;
        if (!items.any((item) => item.id == _selectedItemId)) {
          _selectedItemId = null;
        }
        if (!employees.any((employee) => employee.id == _selectedEmployeeId)) {
          _selectedEmployeeId = null;
        }
      });
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _runAction(
    Future<void> Function() action, {
    required String successMessage,
  }) async {
    if (_isSaving) return;
    setState(() {
      _isSaving = true;
      _error = null;
    });
    try {
      await action();
      if (!mounted) return;
      await _load();
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(successMessage)));
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Future<void> _showCreateItemDialog() async {
    final values = await showDialog<_NewInventoryItem>(
      context: context,
      builder: (_) => const _CreateInventoryItemDialog(),
    );
    if (values == null || !mounted) return;
    await _runAction(
      () => widget.storeService.createItem(
        name: values.name,
        description: values.description,
        openingStock: values.openingStock,
      ),
      successMessage: 'Inventory item saved.',
    );
  }

  Future<void> _showEditItemDialog(StoreInventoryItem item) async {
    final values = await showDialog<_ItemDetails>(
      context: context,
      builder: (_) => _EditInventoryItemDialog(item: item),
    );
    if (values == null || !mounted) return;
    await _runAction(
      () => widget.storeService.updateItem(
        itemId: item.id,
        name: values.name,
        description: values.description,
      ),
      successMessage: 'Inventory item updated.',
    );
  }

  Future<void> _showStockInDialog(StoreInventoryItem item) async {
    final details = await showDialog<_StockInDetails>(
      context: context,
      builder: (_) => _StockInDialog(itemName: item.name),
    );
    if (details == null || !mounted) return;
    await _runAction(
      () => widget.storeService.recordStockIn(
        itemId: item.id,
        quantity: details.quantity,
        notes: details.notes,
      ),
      successMessage: 'Stock entry recorded.',
    );
  }

  Future<void> _issueItem() async {
    if (_isSaving || !_issueFormKey.currentState!.validate()) return;
    final itemId = _selectedItemId;
    final employeeId = _selectedEmployeeId;
    if (itemId == null || employeeId == null) return;
    final quantity = int.parse(_quantityController.text.trim());
    final purpose = _purposeController.text.trim();
    await _runAction(
      () => widget.storeService.issueItem(
        itemId: itemId,
        employeeId: employeeId,
        quantity: quantity,
        purpose: purpose,
        disposition: _disposition,
      ),
      successMessage: 'Item issue recorded.',
    );
    if (mounted && _error == null) {
      _resetIssueForm();
    }
  }

  void _resetIssueForm() {
    _quantityController.clear();
    _purposeController.clear();
    _personSearchController.clear();
    setState(() {
      _selectedItemId = null;
      _selectedEmployeeId = null;
      _disposition = 'Returnable';
      _personError = null;
      _personMenuOpen = false;
      _issueFormVersion++;
    });
  }

  Future<void> _showReturnDialog(StoreItemIssue issue) async {
    final result = await showDialog<_ReturnDetails>(
      context: context,
      builder: (_) => _ReturnItemDialog(issue: issue),
    );
    if (result == null || !mounted) return;
    await _runAction(
      () => widget.storeService.receiveReturn(
        issueId: issue.id,
        quantity: result.quantity,
        condition: result.condition,
        notes: result.notes,
      ),
      successMessage: 'Item return recorded.',
    );
  }

  @override
  Widget build(BuildContext context) => OpenSessionLocationKeeper(
    child: NotificationPopupHost(
      child: Scaffold(
        backgroundColor: AppColors.black,
        appBar: AppBar(
          leading: Padding(
            padding: const EdgeInsets.all(8),
            child: ProfileAvatar(
              photoUrl: widget.session.user.profile.photoUrl,
              radius: 16,
            ),
          ),
          title: Text(switch (_selectedPage) {
            0 => 'Store Inventory',
            1 => 'Issue Items',
            2 => 'Item Returns',
            _ => 'Record',
          }),
          backgroundColor: AppColors.darkSurface,
          actions: [
            NotificationBellButton(
              onPressed: () => Navigator.of(
                context,
              ).pushNamed(AppRoutes.notifications, arguments: widget.session),
            ),
            IconButton(
              tooltip: 'My Leave',
              onPressed: () => Navigator.of(
                context,
              ).pushNamed(AppRoutes.leaveManagement, arguments: widget.session),
              icon: const Icon(Icons.beach_access_outlined),
            ),
            IconButton(
              tooltip: 'Daily work reports',
              onPressed: () => Navigator.of(context).pushNamed(
                AppRoutes.dailyWorkReports,
                arguments: widget.session,
              ),
              icon: const Icon(Icons.assignment_outlined),
            ),
            IconButton(
              tooltip: 'Refresh',
              onPressed: _isLoading ? null : _load,
              icon: const Icon(Icons.refresh_rounded),
            ),
            IconButton(
              tooltip: 'Sign out',
              onPressed: _signOut,
              icon: const Icon(Icons.logout_rounded),
            ),
          ],
        ),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: ExtraDutiesCard(
                session: widget.session,
                exclude: const {'store', 'officeInventory'},
              ),
            ),
            if (_error != null) _ErrorBanner(message: _error!, onRetry: _load),
            if (_isLoading && _items.isEmpty && _issues.isEmpty)
              const Expanded(child: Center(child: CircularProgressIndicator()))
            else
              Expanded(
                child: IndexedStack(
                  index: _selectedPage,
                  children: [
                    _inventoryPage(),
                    _issuePage(),
                    _returnsPage(),
                    _recordsPage(),
                  ],
                ),
              ),
          ],
        ),
        floatingActionButton: _selectedPage == 0
            ? FloatingActionButton.extended(
                onPressed: _isSaving ? null : _showCreateItemDialog,
                icon: const Icon(Icons.add),
                label: const Text('Add item'),
              )
            : null,
        bottomNavigationBar: NavigationBar(
          selectedIndex: _selectedPage,
          onDestinationSelected: (index) {
            setState(() => _selectedPage = index);
          },
          backgroundColor: AppColors.darkSurface,
          indicatorColor: AppColors.primaryPurple.withValues(alpha: 0.22),
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.inventory_2_outlined),
              selectedIcon: Icon(Icons.inventory_2_rounded),
              label: 'Inventory',
            ),
            NavigationDestination(
              icon: Icon(Icons.outbox_outlined),
              selectedIcon: Icon(Icons.outbox_rounded),
              label: 'Issue',
            ),
            NavigationDestination(
              icon: Icon(Icons.assignment_return_outlined),
              selectedIcon: Icon(Icons.assignment_return_rounded),
              label: 'Returns',
            ),
            NavigationDestination(
              icon: Icon(Icons.receipt_long_outlined),
              selectedIcon: Icon(Icons.receipt_long_rounded),
              label: 'Record',
            ),
          ],
        ),
      ),
    ),
  );

  Widget _inventoryPage() => RefreshIndicator(
    onRefresh: _load,
    child: ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(16),
      children: [
        _PageIntro(
          title: 'Live inventory',
          subtitle: 'Stock levels are loaded from the server.',
        ),
        if (_items.isEmpty)
          const _EmptyState(
            icon: Icons.inventory_2_outlined,
            message: 'No inventory items yet. Add the first item to begin.',
          )
        else
          ..._items.map(
            (item) => Card(
              color: AppColors.darkSurface,
              child: ListTile(
                leading: const CircleAvatar(
                  child: Icon(Icons.inventory_2_outlined),
                ),
                title: Text(item.name),
                subtitle: Text(
                  [
                    if (item.description.isNotEmpty) item.description,
                    'In use: ${item.inUseStock}  •  Damaged: ${item.damagedStock}  •  Lost: ${item.lostStock}',
                    if (item.updatedAt != null)
                      'Updated ${formatStoreDateTime(item.updatedAt)}',
                  ].join('\n'),
                ),
                isThreeLine: true,
                onTap: _isSaving ? null : () => _showEditItemDialog(item),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '${item.usableStock}',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        const Text('usable'),
                      ],
                    ),
                    IconButton(
                      tooltip: 'Edit item',
                      visualDensity: VisualDensity.compact,
                      onPressed: _isSaving
                          ? null
                          : () => _showEditItemDialog(item),
                      icon: const Icon(Icons.edit_outlined),
                    ),
                    IconButton(
                      tooltip: 'Record stock in',
                      visualDensity: VisualDensity.compact,
                      onPressed: _isSaving
                          ? null
                          : () => _showStockInDialog(item),
                      icon: const Icon(Icons.add_circle_outline_rounded),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    ),
  );

  Widget _issuePage() => RefreshIndicator(
    onRefresh: _load,
    child: ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(16),
      children: [
        _PageIntro(
          title: 'Issue stock to a person',
          subtitle:
              'Approved employees, admins, and the Director are shown. Search by name.',
        ),
        if (_items.isEmpty)
          const _EmptyState(
            icon: Icons.inventory_2_outlined,
            message: 'Create an inventory item before issuing stock.',
          )
        else
          Form(
            key: _issueFormKey,
            child: Column(
              key: ValueKey('issue-form-$_issueFormVersion'),
              children: [
                DropdownButtonFormField<String>(
                  key: ValueKey('issue-item-$_issueFormVersion'),
                  initialValue: _selectedItemId,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Item'),
                  items: _items
                      .map(
                        (item) => DropdownMenuItem(
                          value: item.id,
                          child: Text(
                            '${item.name} (${item.usableStock} available)',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      )
                      .toList(),
                  onChanged: (value) => setState(() => _selectedItemId = value),
                  validator: (value) =>
                      value == null ? 'Select an item.' : null,
                ),
                const SizedBox(height: 12),
                if (_employees.isEmpty)
                  const Align(
                    alignment: Alignment.centerLeft,
                    child: Text('No approved people are available.'),
                  )
                else ...[
                  TextFormField(
                    key: const ValueKey('person-search'),
                    controller: _personSearchController,
                    decoration: InputDecoration(
                      labelText: 'Search name',
                      prefixIcon: const Icon(Icons.search),
                      errorText: _personError,
                      suffixIcon: _selectedEmployeeId == null
                          ? null
                          : const Icon(Icons.check_circle_outline),
                    ),
                    onChanged: (value) => setState(() {
                      _selectedEmployeeId = null;
                      _personError = null;
                      _personMenuOpen = value.trim().isNotEmpty;
                    }),
                    validator: (_) => _selectedEmployeeId == null
                        ? 'Select a name from the list.'
                        : null,
                  ),
                  if (_personMenuOpen) ...[
                    const SizedBox(height: 8),
                    if (_visiblePeople.isEmpty)
                      const Align(
                        alignment: Alignment.centerLeft,
                        child: Text('No matching name.'),
                      )
                    else
                      ..._visiblePeople.take(8).map(
                        (person) => ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: Text(person.label),
                          onTap: () => setState(() {
                            _selectedEmployeeId = person.id;
                            _personSearchController.text = person.name;
                            _personMenuOpen = false;
                            _personError = null;
                          }),
                        ),
                      ),
                  ],
                ],
                const SizedBox(height: 12),
                TextFormField(
                  controller: _quantityController,
                  decoration: const InputDecoration(labelText: 'Quantity'),
                  keyboardType: TextInputType.number,
                  validator: (value) {
                    final parsed = int.tryParse(value?.trim() ?? '');
                    if (parsed == null || parsed <= 0) {
                      return 'Enter a positive whole number.';
                    }
                    final item = _items.where(
                      (candidate) => candidate.id == _selectedItemId,
                    );
                    if (item.isNotEmpty && parsed > item.first.usableStock) {
                      return 'Only ${item.first.usableStock} available.';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  key: ValueKey('issue-type-$_issueFormVersion'),
                  initialValue: _disposition,
                  decoration: const InputDecoration(
                    labelText: 'Stock out type',
                  ),
                  items: const [
                    DropdownMenuItem(
                      value: 'Returnable',
                      child: Text('Returnable'),
                    ),
                    DropdownMenuItem(
                      value: 'Permanent',
                      child: Text('Permanent'),
                    ),
                    DropdownMenuItem(
                      value: 'Consumable',
                      child: Text('Consumable'),
                    ),
                  ],
                  onChanged: (value) {
                    if (value != null) setState(() => _disposition = value);
                  },
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _purposeController,
                  decoration: const InputDecoration(labelText: 'Purpose'),
                  maxLength: 500,
                  validator: _requiredText,
                  textCapitalization: TextCapitalization.sentences,
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: _isSaving || _employees.isEmpty
                        ? null
                        : _issueItem,
                    icon: const Icon(Icons.outbox_rounded),
                    label: const Text('Record issue'),
                  ),
                ),
              ],
            ),
          ),
      ],
    ),
  );

  Widget _returnsPage() => RefreshIndicator(
    onRefresh: _load,
    child: ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(16),
      children: [
        _PageIntro(
          title: 'Items still out',
          subtitle: 'Record full or partial returns and item condition.',
        ),
        if (_issues.isEmpty)
          const _EmptyState(
            icon: Icons.assignment_return_outlined,
            message: 'There are no items awaiting return.',
          )
        else
          ..._issues.map(
            (issue) => Card(
              color: AppColors.darkSurface,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            issue.itemName,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                        if (issue.canReturn)
                          IconButton(
                            tooltip: 'Record return',
                            onPressed: _isSaving
                                ? null
                                : () => _showReturnDialog(issue),
                            icon: const Icon(Icons.assignment_return_rounded),
                          ),
                      ],
                    ),
                    Text(issue.employeeName),
                    Text(
                      '${issue.disposition}  •  Issued ${issue.quantity}'
                      '${issue.countSummary.isEmpty ? '' : '  •  ${issue.countSummary}'}',
                    ),
                    if (issue.issuedAt != null)
                      Text('Issued ${formatStoreDateTime(issue.issuedAt)}'),
                    if (issue.updatedAt != null)
                      Text('Updated ${formatStoreDateTime(issue.updatedAt)}'),
                    for (final row in issue.history)
                      Text(
                        '${row.title}: ${row.quantity}'
                        '${row.notes.isEmpty ? '' : ' · ${row.notes}'}'
                        '${row.at == null ? '' : ' · ${formatStoreDateTime(row.at)}'}',
                      ),
                  ],
                ),
              ),
            ),
          ),
      ],
    ),
  );

  Widget _recordsPage() {
    final records = _records.where((issue) {
      return switch (_recordFilter) {
        'Returnable' ||
        'Permanent' ||
        'Consumable' => issue.disposition == _recordFilter,
        'Lost' => issue.lostCount > 0,
        'Return' => issue.history.isNotEmpty || issue.returnedQuantity > 0,
        _ => true,
      };
    }).toList();
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        children: [
          const _PageIntro(
            title: 'All store records',
            subtitle: 'Returnable, permanent, lost, and consumable records.',
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final filter in const [
                'All',
                'Returnable',
                'Permanent',
                'Lost',
                'Consumable',
              ])
                ChoiceChip(
                  label: Text(filter),
                  selected: _recordFilter == filter,
                  onSelected: (_) => setState(() {
                    _recordFilter = filter;
                    _visibleRecordCount = 5;
                  }),
                ),
            ],
          ),
          const SizedBox(height: 12),
          if (records.isEmpty)
            const _EmptyState(
              icon: Icons.receipt_long_outlined,
              message: 'No records match this filter.',
            )
          else
            ...records
                .take(_visibleRecordCount)
                .map(
                  (issue) => Card(
                    color: AppColors.darkSurface,
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            issue.itemName,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          Text(issue.employeeName),
                          Text(
                            '${issue.disposition}  •  Quantity ${issue.quantity}  •  ${issue.outcomeLabel}',
                          ),
                          if (issue.purpose.isNotEmpty) Text(issue.purpose),
                          if (issue.issuedAt != null)
                            Text('Issued ${formatStoreDateTime(issue.issuedAt)}'),
                          if (issue.updatedAt != null)
                            Text(
                              'Updated ${formatStoreDateTime(issue.updatedAt)}',
                            ),
                          if (issue.countSummary.isNotEmpty)
                            Text(issue.countSummary),
                          for (final row in issue.history)
                            Text(
                              '${row.title}: ${row.quantity}'
                              '${row.notes.isEmpty ? '' : ' · ${row.notes}'}'
                              '${row.at == null ? '' : ' · ${formatStoreDateTime(row.at)}'}',
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
          if (records.length > _visibleRecordCount)
            TextButton(
              onPressed: () =>
                  setState(() => _visibleRecordCount = records.length),
              child: const Text('Show more'),
            ),
        ],
      ),
    );
  }

  Future<void> _signOut() async {
    await const ApiAuthService().signOut();
    if (mounted) {
      Navigator.of(
        context,
      ).pushNamedAndRemoveUntil(AppRoutes.login, (_) => false);
    }
  }
}

class _NewInventoryItem {
  const _NewInventoryItem({
    required this.name,
    required this.description,
    required this.openingStock,
  });

  final String name;
  final String description;
  final int openingStock;
}

class _ItemDetails {
  const _ItemDetails({required this.name, required this.description});

  final String name;
  final String description;
}

class _ReturnDetails {
  const _ReturnDetails({
    required this.quantity,
    required this.condition,
    required this.notes,
  });

  final int quantity;
  final String condition;
  final String notes;
}

class _StockInDetails {
  const _StockInDetails({required this.quantity, required this.notes});

  final int quantity;
  final String notes;
}

class _CreateInventoryItemDialog extends StatefulWidget {
  const _CreateInventoryItemDialog();

  @override
  State<_CreateInventoryItemDialog> createState() =>
      _CreateInventoryItemDialogState();
}

class _CreateInventoryItemDialogState
    extends State<_CreateInventoryItemDialog> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _description = TextEditingController();
  final _openingStock = TextEditingController(text: '0');

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    _openingStock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Add inventory item'),
    content: Form(
      key: _formKey,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              controller: _name,
              decoration: const InputDecoration(labelText: 'Item name'),
              validator: _requiredText,
              textCapitalization: TextCapitalization.words,
            ),
            TextFormField(
              controller: _description,
              decoration: const InputDecoration(
                labelText: 'Description (optional)',
              ),
              textCapitalization: TextCapitalization.sentences,
            ),
            TextFormField(
              controller: _openingStock,
              decoration: const InputDecoration(labelText: 'Opening stock'),
              keyboardType: TextInputType.number,
              validator: _nonNegativeInteger,
            ),
          ],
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
          Navigator.pop(
            context,
            _NewInventoryItem(
              name: _name.text.trim(),
              description: _description.text.trim(),
              openingStock: int.parse(_openingStock.text.trim()),
            ),
          );
        },
        child: const Text('Save item'),
      ),
    ],
  );
}

class _EditInventoryItemDialog extends StatefulWidget {
  const _EditInventoryItemDialog({required this.item});

  final StoreInventoryItem item;

  @override
  State<_EditInventoryItemDialog> createState() =>
      _EditInventoryItemDialogState();
}

class _EditInventoryItemDialogState extends State<_EditInventoryItemDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _description;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: widget.item.name);
    _description = TextEditingController(text: widget.item.description);
  }

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Edit inventory item'),
    content: Form(
      key: _formKey,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextFormField(
            controller: _name,
            decoration: const InputDecoration(labelText: 'Item name'),
            validator: _requiredText,
            textCapitalization: TextCapitalization.words,
          ),
          TextFormField(
            controller: _description,
            decoration: const InputDecoration(
              labelText: 'Description (optional)',
            ),
            textCapitalization: TextCapitalization.sentences,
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
        onPressed: () {
          if (!_formKey.currentState!.validate()) return;
          Navigator.pop(
            context,
            _ItemDetails(
              name: _name.text.trim(),
              description: _description.text.trim(),
            ),
          );
        },
        child: const Text('Save item'),
      ),
    ],
  );
}

class _StockInDialog extends StatefulWidget {
  const _StockInDialog({required this.itemName});

  final String itemName;

  @override
  State<_StockInDialog> createState() => _StockInDialogState();
}

class _StockInDialogState extends State<_StockInDialog> {
  final _formKey = GlobalKey<FormState>();
  final _quantity = TextEditingController();
  final _notes = TextEditingController();

  @override
  void dispose() {
    _quantity.dispose();
    _notes.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('Stock in: ${widget.itemName}'),
    content: Form(
      key: _formKey,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextFormField(
            controller: _quantity,
            decoration: const InputDecoration(labelText: 'Quantity'),
            keyboardType: TextInputType.number,
            validator: (value) {
              final parsed = int.tryParse(value?.trim() ?? '');
              return parsed == null || parsed <= 0
                  ? 'Enter a positive whole number.'
                  : null;
            },
          ),
          TextFormField(
            controller: _notes,
            decoration: const InputDecoration(labelText: 'Notes (optional)'),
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
        onPressed: () {
          if (!_formKey.currentState!.validate()) return;
          Navigator.pop(
            context,
            _StockInDetails(
              quantity: int.parse(_quantity.text.trim()),
              notes: _notes.text.trim(),
            ),
          );
        },
        child: const Text('Record stock in'),
      ),
    ],
  );
}

class _ReturnItemDialog extends StatefulWidget {
  const _ReturnItemDialog({required this.issue});

  final StoreItemIssue issue;

  @override
  State<_ReturnItemDialog> createState() => _ReturnItemDialogState();
}

class _ReturnItemDialogState extends State<_ReturnItemDialog> {
  final _formKey = GlobalKey<FormState>();
  late final _quantity = TextEditingController(
    text: '${widget.issue.outstanding}',
  );
  final _notes = TextEditingController();
  var _condition = 'Returned';

  @override
  void dispose() {
    _quantity.dispose();
    _notes.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final issue = widget.issue;
    return AlertDialog(
      title: Text('Return ${issue.itemName}'),
      content: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Still with employee: ${issue.outstanding}'),
            TextFormField(
              controller: _quantity,
              decoration: InputDecoration(
                labelText: _condition == 'InUse'
                    ? 'Quantity still in use'
                    : 'Quantity',
              ),
              keyboardType: TextInputType.number,
              validator: (value) {
                final parsed = int.tryParse(value?.trim() ?? '');
                if (parsed == null || parsed <= 0) {
                  return 'Enter a positive whole number.';
                }
                if (parsed > issue.outstanding) {
                  return 'Cannot exceed ${issue.outstanding}.';
                }
                return null;
              },
            ),
            DropdownButtonFormField<String>(
              initialValue: _condition,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Condition'),
              items: [
                const DropdownMenuItem(value: 'Returned', child: Text('Returned')),
                const DropdownMenuItem(value: 'Damaged', child: Text('Damaged')),
                const DropdownMenuItem(value: 'Lost', child: Text('Lost')),
                const DropdownMenuItem(value: 'InUse', child: Text('In use')),
                if (issue.disposition == 'Consumable')
                  const DropdownMenuItem(value: 'Used', child: Text('Used')),
              ],
              onChanged: (value) {
                if (value != null) setState(() => _condition = value);
              },
            ),
            const SizedBox(height: 8),
            Text(
              _condition == 'InUse'
                  ? 'This quantity stays with the employee and can come back later. It is not lost.'
                  : _condition == 'Returned'
                  ? issue.disposition == 'Consumable'
                        ? 'Unused quantity comes back into usable stock.'
                        : 'This quantity comes back into usable stock.'
                  : _condition == 'Damaged'
                  ? 'This quantity is recorded as damaged and leaves the employee.'
                  : _condition == 'Used'
                  ? 'This quantity was used and does not come back into stock.'
                  : 'This quantity is recorded as lost and cannot be returned.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            TextFormField(
              controller: _notes,
              decoration: const InputDecoration(labelText: 'Notes (optional)'),
              maxLength: 500,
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
          onPressed: () {
            if (!_formKey.currentState!.validate()) return;
            Navigator.pop(
              context,
              _ReturnDetails(
                quantity: int.parse(_quantity.text.trim()),
                condition: _condition,
                notes: _notes.text.trim(),
              ),
            );
          },
          child: Text(_condition == 'InUse' ? 'Mark in use' : 'Record return'),
        ),
      ],
    );
  }
}

String? _requiredText(String? value) =>
    value == null || value.trim().isEmpty ? 'This field is required.' : null;

String? _nonNegativeInteger(String? value) {
  final parsed = int.tryParse(value?.trim() ?? '');
  return parsed == null || parsed < 0
      ? 'Enter zero or a positive whole number.'
      : null;
}

class _PageIntro extends StatelessWidget {
  const _PageIntro({required this.title, required this.subtitle});

  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 4),
        Text(subtitle, style: Theme.of(context).textTheme.bodyMedium),
      ],
    ),
  );
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.icon, required this.message});

  final IconData icon;
  final String message;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 36, horizontal: 12),
    child: Column(
      children: [
        Icon(icon, size: 40, color: AppColors.primaryPurple),
        const SizedBox(height: 12),
        Text(message, textAlign: TextAlign.center),
      ],
    ),
  );
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => MaterialBanner(
    content: Text(message),
    leading: const Icon(Icons.error_outline_rounded),
    actions: [TextButton(onPressed: onRetry, child: const Text('Retry'))],
  );
}
