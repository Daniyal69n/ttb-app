import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/routes/app_routes.dart';
import '../../../core/widgets/profile_avatar.dart';
import '../../auth/models/auth_session.dart';
import '../services/store_preview_data.dart';

enum _StoreSection {
  dashboard,
  inventory,
  stockIn,
  issue,
  returns,
  pendingReturns,
  employees,
  register,
  activity,
}

class StoreManagementScreen extends StatefulWidget {
  const StoreManagementScreen({super.key, required this.session});

  final AuthSession session;

  @override
  State<StoreManagementScreen> createState() => _StoreManagementScreenState();
}

class _StoreManagementScreenState extends State<StoreManagementScreen> {
  final _data = StorePreviewData.instance;
  _StoreSection _section = _StoreSection.dashboard;

  bool get _isStoreKeeper => widget.session.user.role == UserRole.storeKeeper;

  String get _title => switch (_section) {
    _StoreSection.dashboard => _isStoreKeeper ? 'Store' : 'Store Management',
    _StoreSection.inventory => 'Current Inventory',
    _StoreSection.stockIn => 'Stock In',
    _StoreSection.issue => 'Issue Item',
    _StoreSection.returns => 'Receive Returns',
    _StoreSection.pendingReturns => 'Pending Returns',
    _StoreSection.employees => 'Employee Inventory',
    _StoreSection.register => 'Inventory Register',
    _StoreSection.activity => 'Store Activity',
  };

  @override
  Widget build(BuildContext context) {
    if (widget.session.user.role != UserRole.ceoSuperAdmin &&
        widget.session.user.role != UserRole.storeKeeper &&
        !widget.session.user.hasAnyDuty(const ['store', 'officeInventory'])) {
      return const Scaffold(
        backgroundColor: AppColors.black,
        body: Center(
          child: Text(
            'Store Management or Office Inventory access is required.',
            style: TextStyle(color: AppColors.white),
          ),
        ),
      );
    }

    return AnimatedBuilder(
      animation: _data,
      builder: (context, _) => Scaffold(
        backgroundColor: AppColors.black,
        appBar: AppBar(
          title: Text(_title),
          backgroundColor: AppColors.darkSurface,
          actions: [
            if (_isStoreKeeper)
              IconButton(
                tooltip: 'My attendance',
                onPressed: () => Navigator.of(context).pushNamed(
                  AppRoutes.staffAttendance,
                  arguments: widget.session,
                ),
                icon: const Icon(Icons.fingerprint_rounded),
              ),
            IconButton(
              tooltip: 'Sign out',
              onPressed: () => Navigator.of(
                context,
              ).pushNamedAndRemoveUntil('/login', (_) => false),
              icon: const Icon(Icons.logout_rounded),
            ),
          ],
        ),
        drawer: _StoreDrawer(
          selected: _section,
          isStoreKeeper: _isStoreKeeper,
          onSelected: (section) {
            Navigator.pop(context);
            setState(() => _section = section);
          },
        ),
        body: Column(
          children: [
            const _PreviewNotice(),
            Expanded(child: _buildSection()),
          ],
        ),
        bottomNavigationBar: NavigationBar(
          selectedIndex: _bottomIndex,
          onDestinationSelected: (index) {
            setState(
              () => _section = [
                _StoreSection.dashboard,
                _StoreSection.inventory,
                _StoreSection.returns,
                _StoreSection.register,
              ][index],
            );
          },
          backgroundColor: AppColors.darkSurface,
          indicatorColor: AppColors.primaryPurple.withValues(alpha: 0.22),
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.dashboard_outlined),
              selectedIcon: Icon(Icons.dashboard_rounded),
              label: 'Overview',
            ),
            NavigationDestination(
              icon: Icon(Icons.inventory_2_outlined),
              selectedIcon: Icon(Icons.inventory_2_rounded),
              label: 'Inventory',
            ),
            NavigationDestination(
              icon: Icon(Icons.assignment_return_outlined),
              selectedIcon: Icon(Icons.assignment_return_rounded),
              label: 'Returns',
            ),
            NavigationDestination(
              icon: Icon(Icons.receipt_long_outlined),
              selectedIcon: Icon(Icons.receipt_long_rounded),
              label: 'Register',
            ),
          ],
        ),
      ),
    );
  }

  int get _bottomIndex => switch (_section) {
    _StoreSection.inventory => 1,
    _StoreSection.returns || _StoreSection.pendingReturns => 2,
    _StoreSection.register || _StoreSection.activity => 3,
    _ => 0,
  };

  Widget _buildSection() => switch (_section) {
    _StoreSection.dashboard => _StoreDashboard(
      data: _data,
      actor: widget.session.user,
      onNavigate: (section) => setState(() => _section = section),
    ),
    _StoreSection.inventory => _InventoryPage(
      data: _data,
      actor: widget.session.user,
      onNavigate: (section) => setState(() => _section = section),
    ),
    _StoreSection.stockIn => _StockInPage(
      data: _data,
      actor: widget.session.user,
      onComplete: () => setState(() => _section = _StoreSection.inventory),
    ),
    _StoreSection.issue => _IssuePage(
      data: _data,
      actor: widget.session.user,
      onComplete: () => setState(() => _section = _StoreSection.returns),
    ),
    _StoreSection.returns => _ReturnsPage(
      data: _data,
      actor: widget.session.user,
      pendingOnly: false,
    ),
    _StoreSection.pendingReturns => _ReturnsPage(
      data: _data,
      actor: widget.session.user,
      pendingOnly: true,
    ),
    _StoreSection.employees => _EmployeeInventoryPage(data: _data),
    _StoreSection.register => _RegisterPage(data: _data),
    _StoreSection.activity => _ActivityPage(data: _data),
  };
}

class _StoreDrawer extends StatelessWidget {
  const _StoreDrawer({
    required this.selected,
    required this.isStoreKeeper,
    required this.onSelected,
  });

  final _StoreSection selected;
  final bool isStoreKeeper;
  final ValueChanged<_StoreSection> onSelected;

  @override
  Widget build(BuildContext context) => Drawer(
    backgroundColor: AppColors.darkSurface,
    child: SafeArea(
      child: ListView(
        padding: const EdgeInsets.symmetric(vertical: 10),
        children: [
          const ListTile(
            leading: CircleAvatar(
              backgroundColor: AppColors.primaryPurple,
              child: Icon(Icons.inventory_2_rounded, color: AppColors.white),
            ),
            title: Text(
              'STORE MANAGEMENT',
              style: TextStyle(
                color: AppColors.white,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.7,
              ),
            ),
            subtitle: Text('Sample data · preview only'),
          ),
          const Divider(),
          _drawerEntry(
            context,
            _StoreSection.dashboard,
            'Dashboard',
            Icons.dashboard_outlined,
          ),
          _drawerEntry(
            context,
            _StoreSection.inventory,
            'Current Stock',
            Icons.inventory_2_outlined,
          ),
          _drawerEntry(
            context,
            _StoreSection.stockIn,
            'Stock In',
            Icons.add_box_outlined,
          ),
          _drawerEntry(
            context,
            _StoreSection.issue,
            'Stock Out / Issue',
            Icons.outbox_outlined,
          ),
          _drawerEntry(
            context,
            _StoreSection.returns,
            'Receive Returns',
            Icons.assignment_return_outlined,
          ),
          _drawerEntry(
            context,
            _StoreSection.pendingReturns,
            'Pending Returns',
            Icons.pending_actions_outlined,
          ),
          _drawerEntry(
            context,
            _StoreSection.employees,
            'Employee-wise Items',
            Icons.people_outline_rounded,
          ),
          _drawerEntry(
            context,
            _StoreSection.register,
            'Inventory Register',
            Icons.receipt_long_outlined,
          ),
          _drawerEntry(
            context,
            _StoreSection.activity,
            'Activity History',
            Icons.history_rounded,
          ),
          const Divider(),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(
              isStoreKeeper
                  ? 'Store keeper access'
                  : 'Authorized store access · Director / GM',
              style: TextStyle(
                color: AppColors.white.withValues(alpha: 0.55),
                fontSize: 11,
              ),
            ),
          ),
        ],
      ),
    ),
  );

  Widget _drawerEntry(
    BuildContext context,
    _StoreSection section,
    String title,
    IconData icon,
  ) => ListTile(
    selected: selected == section,
    selectedTileColor: AppColors.primaryPurple.withValues(alpha: 0.15),
    leading: Icon(
      icon,
      color: selected == section
          ? AppColors.primaryPurple
          : AppColors.white.withValues(alpha: 0.7),
    ),
    title: Text(title, style: const TextStyle(color: AppColors.white)),
    onTap: () => onSelected(section),
  );
}

class _PreviewNotice extends StatelessWidget {
  const _PreviewNotice();

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    color: const Color(0xFF30213C),
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
    child: const Row(
      children: [
        Icon(Icons.visibility_outlined, size: 16, color: Color(0xFFBD83F2)),
        SizedBox(width: 8),
        Expanded(
          child: Text(
            'UI preview only · sample changes are temporary and not saved',
            style: TextStyle(color: AppColors.white, fontSize: 11),
          ),
        ),
      ],
    ),
  );
}

class _StoreDashboard extends StatelessWidget {
  const _StoreDashboard({
    required this.data,
    required this.actor,
    required this.onNavigate,
  });

  final StorePreviewData data;
  final AuthUser actor;
  final ValueChanged<_StoreSection> onNavigate;

  @override
  Widget build(BuildContext context) {
    final today = DateTime.now();
    final todayActivities = data.activities.where(
      (activity) =>
          activity.date.year == today.year &&
          activity.date.month == today.month &&
          activity.date.day == today.day,
    );
    final todayIn = todayActivities
        .where((activity) => activity.type == StoreTransactionType.stockIn)
        .fold<int>(0, (total, activity) => total + activity.quantity);
    final todayOut = todayActivities
        .where((activity) => activity.type == StoreTransactionType.stockOut)
        .fold<int>(0, (total, activity) => total + activity.quantity);
    final issued = data.items.fold<int>(
      0,
      (total, item) => total + item.issued,
    );
    final pending = data.issues
        .where((issue) => issue.outstanding > 0)
        .fold<int>(0, (total, issue) => total + issue.outstanding);
    final mostIssued = data.items.where((item) => item.issued > 0).toList()
      ..sort((a, b) => b.issued.compareTo(a.issued));
    final allActivityToday = todayIn + todayOut;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
      children: [
        Row(
          children: [
            ProfileAvatar(photoUrl: actor.profile.photoUrl),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                'Welcome, ${actor.displayName ?? 'Store team'}',
                style: const TextStyle(
                  color: AppColors.white,
                  fontSize: 21,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          'Inventory overview · ${_actorRole(actor.role)}',
          style: TextStyle(color: AppColors.white.withValues(alpha: 0.58)),
        ),
        const SizedBox(height: 16),
        LayoutBuilder(
          builder: (context, constraints) {
            final columns = constraints.maxWidth > 640 ? 3 : 2;
            return GridView.count(
              crossAxisCount: columns,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              childAspectRatio: columns == 3 ? 1.65 : 1.8,
              children: [
                _MetricCard(
                  label: 'Total Items',
                  value: '${data.items.length}',
                  icon: Icons.inventory_2_outlined,
                  color: AppColors.primaryPurple,
                ),
                _MetricCard(
                  label: 'Available Stock',
                  value:
                      '${data.items.fold<int>(0, (sum, item) => sum + item.available)}',
                  icon: Icons.warehouse_outlined,
                  color: const Color(0xFF31C982),
                ),
                _MetricCard(
                  label: 'Items Issued',
                  value: '$issued',
                  icon: Icons.outbox_outlined,
                  color: const Color(0xFF64B5F6),
                ),
                _MetricCard(
                  label: 'With Employees',
                  value: '$issued',
                  icon: Icons.people_outline,
                  color: const Color(0xFFBD83F2),
                ),
                _MetricCard(
                  label: 'Pending Returns',
                  value: '$pending',
                  icon: Icons.pending_actions_outlined,
                  color: const Color(0xFFFFB454),
                ),
                _MetricCard(
                  label: "Today's In / Out",
                  value: '$todayIn / $todayOut',
                  icon: Icons.swap_vert_rounded,
                  color: const Color(0xFF54B6D1),
                ),
                if (allActivityToday > 0)
                  _MetricCard(
                    label: "Today's Transactions",
                    value: '$allActivityToday',
                    icon: Icons.today_outlined,
                    color: const Color(0xFF8A78D6),
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: 20),
        _SectionHeading(
          title: 'Quick Actions',
          action: 'Inventory',
          onAction: () => onNavigate(_StoreSection.inventory),
        ),
        const SizedBox(height: 10),
        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 9,
          crossAxisSpacing: 9,
          childAspectRatio: 2.45,
          children: [
            _QuickAction(
              title: 'Add New Item',
              icon: Icons.add_circle_outline,
              onTap: () => _showAddItem(context, data, actor),
            ),
            _QuickAction(
              title: 'Stock In',
              icon: Icons.add_box_outlined,
              onTap: () => onNavigate(_StoreSection.stockIn),
            ),
            _QuickAction(
              title: 'Issue Item',
              icon: Icons.outbox_outlined,
              onTap: () => onNavigate(_StoreSection.issue),
            ),
            _QuickAction(
              title: 'Receive Return',
              icon: Icons.assignment_return_outlined,
              onTap: () => onNavigate(_StoreSection.returns),
            ),
            _QuickAction(
              title: 'View Inventory',
              icon: Icons.inventory_2_outlined,
              onTap: () => onNavigate(_StoreSection.inventory),
            ),
            _QuickAction(
              title: 'View Register',
              icon: Icons.receipt_long_outlined,
              onTap: () => onNavigate(_StoreSection.register),
            ),
          ],
        ),
        const SizedBox(height: 20),
        _SectionHeading(
          title: 'Low Stock Items',
          action: 'View all',
          onAction: () => onNavigate(_StoreSection.inventory),
        ),
        const SizedBox(height: 8),
        ...data.items
            .where((item) => item.status != 'In Stock')
            .take(3)
            .map((item) => _CompactItemTile(item: item)),
        if (data.items.every((item) => item.status == 'In Stock'))
          const _EmptyCard(
            icon: Icons.check_circle_outline,
            message: 'No low-stock items in this sample inventory.',
          ),
        const SizedBox(height: 18),
        _SectionHeading(title: 'Most Issued Items'),
        const SizedBox(height: 8),
        ...mostIssued.take(3).map((item) => _CompactItemTile(item: item)),
        if (mostIssued.isEmpty)
          const _EmptyCard(
            icon: Icons.outbox_outlined,
            message: 'No issued items in this sample.',
          ),
        const SizedBox(height: 18),
        _SectionHeading(
          title: 'Recent Inventory Activity',
          action: 'Activity',
          onAction: () => onNavigate(_StoreSection.activity),
        ),
        const SizedBox(height: 8),
        ...data.activities
            .take(4)
            .map((activity) => _ActivityTile(activity: activity)),
        if (data.activities.isEmpty)
          const _EmptyCard(
            icon: Icons.history_rounded,
            message: 'No preview activity yet.',
          ),
        const SizedBox(height: 18),
        _SectionHeading(
          title: 'Pending Returns',
          action: 'Open',
          onAction: () => onNavigate(_StoreSection.pendingReturns),
        ),
        const SizedBox(height: 8),
        ...data.issues
            .where((issue) => issue.outstanding > 0)
            .take(3)
            .map((issue) => _IssueTile(issue: issue, data: data)),
        const SizedBox(height: 18),
        const _SectionHeading(title: 'Recent Returns'),
        const SizedBox(height: 8),
        ...data.activities
            .where(
              (activity) => activity.type == StoreTransactionType.returnItem,
            )
            .take(3)
            .map((activity) => _ActivityTile(activity: activity)),
        if (data.activities.every(
          (activity) => activity.type != StoreTransactionType.returnItem,
        ))
          const _EmptyCard(
            icon: Icons.assignment_return_outlined,
            message: 'No sample returns recorded yet.',
          ),
      ],
    );
  }
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({
    required this.label,
    required this.value,
    required this.icon,
    required this.color,
  });

  final String label;
  final String value;
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(13),
    decoration: BoxDecoration(
      color: AppColors.darkSurface,
      borderRadius: BorderRadius.circular(15),
      border: Border.all(color: color.withValues(alpha: 0.3)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Icon(icon, size: 20, color: color),
        Text(
          value,
          style: const TextStyle(
            color: AppColors.white,
            fontWeight: FontWeight.w800,
            fontSize: 21,
          ),
        ),
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: AppColors.white.withValues(alpha: 0.62),
            fontSize: 11,
          ),
        ),
      ],
    ),
  );
}

class _SectionHeading extends StatelessWidget {
  const _SectionHeading({required this.title, this.action, this.onAction});

  final String title;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: Text(
          title,
          style: const TextStyle(
            color: AppColors.white,
            fontSize: 16,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      if (action != null)
        TextButton(
          onPressed: onAction,
          child: Text(action!, style: const TextStyle(fontSize: 12)),
        ),
    ],
  );
}

class _QuickAction extends StatelessWidget {
  const _QuickAction({
    required this.title,
    required this.icon,
    required this.onTap,
  });

  final String title;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
    onPressed: onTap,
    icon: Icon(icon, size: 18),
    label: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
    style: OutlinedButton.styleFrom(
      foregroundColor: AppColors.white,
      side: BorderSide(color: AppColors.primaryPurple.withValues(alpha: 0.55)),
      alignment: Alignment.centerLeft,
      padding: const EdgeInsets.symmetric(horizontal: 11),
      textStyle: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
    ),
  );
}

class _CompactItemTile extends StatelessWidget {
  const _CompactItemTile({required this.item});

  final StoreItem item;

  @override
  Widget build(BuildContext context) => Card(
    color: AppColors.darkSurface,
    child: ListTile(
      dense: true,
      leading: const Icon(
        Icons.inventory_2_outlined,
        color: AppColors.primaryPurple,
      ),
      title: Text(item.name, style: const TextStyle(color: AppColors.white)),
      subtitle: Text('${item.code} · ${item.available} ${item.unit} available'),
      trailing: _StatusChip(label: item.status),
    ),
  );
}

class _InventoryPage extends StatefulWidget {
  const _InventoryPage({
    required this.data,
    required this.actor,
    required this.onNavigate,
  });

  final StorePreviewData data;
  final AuthUser actor;
  final ValueChanged<_StoreSection> onNavigate;

  @override
  State<_InventoryPage> createState() => _InventoryPageState();
}

class _InventoryPageState extends State<_InventoryPage> {
  final _search = TextEditingController();
  String _category = 'All categories';
  String _status = 'All statuses';
  bool _sortByName = true;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final categories = widget.data.items.map((item) => item.category).toSet();
    final items =
        widget.data.items.where((item) {
          final query = _search.text.trim().toLowerCase();
          return (query.isEmpty ||
                  item.name.toLowerCase().contains(query) ||
                  item.code.toLowerCase().contains(query)) &&
              (_category == 'All categories' || item.category == _category) &&
              (_status == 'All statuses' || item.status == _status);
        }).toList()..sort(
          (a, b) => _sortByName
              ? a.name.compareTo(b.name)
              : a.available.compareTo(b.available),
        );

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                'Current Stock',
                style: TextStyle(
                  color: AppColors.white,
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            FilledButton.icon(
              onPressed: () => _showAddItem(context, widget.data, widget.actor),
              icon: const Icon(Icons.add, size: 18),
              label: const Text('Add Item'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _search,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(
            hintText: 'Search name or item code',
            prefixIcon: Icon(Icons.search),
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            _filterMenu(
              value: _category,
              values: ['All categories', ...categories],
              onSelected: (value) => setState(() => _category = value),
            ),
            _filterMenu(
              value: _status,
              values: const [
                'All statuses',
                'In Stock',
                'Low Stock',
                'Out of Stock',
              ],
              onSelected: (value) => setState(() => _status = value),
            ),
            OutlinedButton.icon(
              onPressed: () => setState(() => _sortByName = !_sortByName),
              icon: const Icon(Icons.sort),
              label: Text(_sortByName ? 'Sort: Name' : 'Sort: Available'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (items.isEmpty)
          const _EmptyCard(
            icon: Icons.search_off_rounded,
            message: 'No items match these filters.',
          ),
        for (final item in items)
          _InventoryItemCard(
            item: item,
            onTap: () => _showItemDetails(
              context,
              widget.data,
              item,
              widget.actor,
              widget.onNavigate,
            ),
          ),
      ],
    );
  }

  Widget _filterMenu({
    required String value,
    required List<String> values,
    required ValueChanged<String> onSelected,
  }) => PopupMenuButton<String>(
    initialValue: value,
    onSelected: onSelected,
    itemBuilder: (context) => values
        .map((item) => PopupMenuItem(value: item, child: Text(item)))
        .toList(),
    child: Chip(
      label: Text(value, style: const TextStyle(color: AppColors.white)),
      backgroundColor: AppColors.darkSurface,
      side: BorderSide(color: AppColors.white.withValues(alpha: 0.15)),
    ),
  );
}

class _InventoryItemCard extends StatelessWidget {
  const _InventoryItemCard({required this.item, required this.onTap});

  final StoreItem item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Card(
    color: AppColors.darkSurface,
    margin: const EdgeInsets.only(bottom: 9),
    child: InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          children: [
            Row(
              children: [
                CircleAvatar(
                  backgroundColor: AppColors.primaryPurple.withValues(
                    alpha: 0.17,
                  ),
                  child: const Icon(
                    Icons.inventory_2_outlined,
                    color: AppColors.primaryPurple,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.name,
                        style: const TextStyle(
                          color: AppColors.white,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        '${item.code} · ${item.category}',
                        style: TextStyle(
                          color: AppColors.white.withValues(alpha: 0.55),
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                ),
                _StatusChip(label: item.status),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                _QuantityLabel('Available', item.available),
                _QuantityLabel('Issued', item.issued),
                _QuantityLabel('Total', item.total),
                Text(
                  'Min ${item.minimum}',
                  style: TextStyle(
                    color: AppColors.white.withValues(alpha: 0.48),
                    fontSize: 10,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}

class _QuantityLabel extends StatelessWidget {
  const _QuantityLabel(this.label, this.value);

  final String label;
  final int value;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        '$value',
        style: const TextStyle(
          color: AppColors.white,
          fontWeight: FontWeight.w700,
        ),
      ),
      Text(
        label,
        style: TextStyle(
          color: AppColors.white.withValues(alpha: 0.5),
          fontSize: 10,
        ),
      ),
    ],
  );
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final color = switch (label) {
      'In Stock' || 'Good' || 'Fully Returned' => const Color(0xFF31C982),
      'Low Stock' || 'Pending' => const Color(0xFFFFB454),
      'Out of Stock' || 'Lost' || 'Damaged' => const Color(0xFFFF6474),
      _ => const Color(0xFF64B5F6),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.13),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Text(label, style: TextStyle(color: color, fontSize: 10)),
    );
  }
}

class _StockInPage extends StatefulWidget {
  const _StockInPage({
    required this.data,
    required this.actor,
    required this.onComplete,
  });

  final StorePreviewData data;
  final AuthUser actor;
  final VoidCallback onComplete;

  @override
  State<_StockInPage> createState() => _StockInPageState();
}

class _StockInPageState extends State<_StockInPage> {
  final _form = GlobalKey<FormState>();
  final _quantity = TextEditingController();
  final _source = TextEditingController();
  final _reference = TextEditingController();
  final _notes = TextEditingController();
  String? _itemId;
  DateTime _date = DateTime.now();

  @override
  void dispose() {
    _quantity.dispose();
    _source.dispose();
    _reference.dispose();
    _notes.dispose();
    super.dispose();
  }

  StoreItem? get _item =>
      widget.data.items.where((item) => item.id == _itemId).firstOrNull;

  int get _qty => int.tryParse(_quantity.text.trim()) ?? 0;

  @override
  Widget build(BuildContext context) {
    final item = _item;
    return _FormScaffold(
      title: 'Record Stock In',
      subtitle: 'Receive stock and preview the updated available balance.',
      child: Form(
        key: _form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DropdownButtonFormField<String>(
              initialValue: _itemId,
              decoration: const InputDecoration(labelText: 'Select Item *'),
              items: widget.data.items
                  .map(
                    (item) => DropdownMenuItem(
                      value: item.id,
                      child: Text('${item.name} · ${item.code}'),
                    ),
                  )
                  .toList(),
              onChanged: (value) => setState(() => _itemId = value),
              validator: (value) => value == null ? 'Select an item.' : null,
            ),
            const SizedBox(height: 12),
            _numberField(
              _quantity,
              'Quantity Received *',
              required: true,
              onChanged: (_) => setState(() {}),
            ),
            _textField(_source, 'Source / Supplier *', required: true),
            _textField(_reference, 'Reference Number (optional)'),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(
                Icons.calendar_today_outlined,
                color: AppColors.primaryPurple,
              ),
              title: const Text('Date'),
              subtitle: Text(_dateLabel(_date)),
              trailing: const Icon(Icons.edit_calendar_outlined),
              onTap: () async {
                final now = DateTime.now();
                final today = DateTime(now.year, now.month, now.day);
                final selected = await showDatePicker(
                  context: context,
                  initialDate: today,
                  firstDate: DateTime(2020),
                  lastDate: today.add(const Duration(days: 365)),
                  currentDate: today,
                );
                if (selected != null) setState(() => _date = selected);
              },
            ),
            _textField(_notes, 'Notes', maxLines: 2),
            _ReadOnlyValue(
              label: 'Recorded By',
              value:
                  '${widget.actor.displayName ?? widget.actor.email} · ${_actorRole(widget.actor.role)}',
            ),
            _PreviewBalance(
              title: 'Stock Preview',
              rows: [
                (
                  'Current Stock',
                  '${item?.available ?? 0} ${item?.unit ?? ''}',
                ),
                ('Quantity Being Added', '$_qty ${item?.unit ?? ''}'),
                (
                  'New Available Stock',
                  '${(item?.available ?? 0) + _qty} ${item?.unit ?? ''}',
                ),
              ],
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: () {
                if (!_form.currentState!.validate() ||
                    _qty <= 0 ||
                    item == null) {
                  if (_qty <= 0) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Quantity must be greater than zero.'),
                      ),
                    );
                  }
                  return;
                }
                widget.data.stockIn(
                  item: item,
                  quantity: _qty,
                  source: _source.text.trim(),
                  referenceNumber: _reference.text.trim(),
                  notes: _notes.text.trim(),
                  actor: widget.actor,
                  date: _date,
                );
                _showSaved(context, 'Stock-in preview recorded.');
                widget.onComplete();
              },
              icon: const Icon(Icons.add_box_outlined),
              label: const Text('Record Stock In'),
            ),
          ],
        ),
      ),
    );
  }
}

class _IssuePage extends StatefulWidget {
  const _IssuePage({
    required this.data,
    required this.actor,
    required this.onComplete,
  });

  final StorePreviewData data;
  final AuthUser actor;
  final VoidCallback onComplete;

  @override
  State<_IssuePage> createState() => _IssuePageState();
}

class _IssuePageState extends State<_IssuePage> {
  final _form = GlobalKey<FormState>();
  final _quantity = TextEditingController();
  final _purpose = TextEditingController();
  final _notes = TextEditingController();
  String? _employee;
  String? _itemId;
  DateTime _issueDate = DateTime.now();
  DateTime? _expectedReturn;

  @override
  void dispose() {
    _quantity.dispose();
    _purpose.dispose();
    _notes.dispose();
    super.dispose();
  }

  StoreItem? get _item =>
      widget.data.items.where((item) => item.id == _itemId).firstOrNull;

  int get _qty => int.tryParse(_quantity.text.trim()) ?? 0;

  @override
  Widget build(BuildContext context) {
    final item = _item;
    final employeeId = _employee?.split('|').last;
    return _FormScaffold(
      title: 'Stock Out / Issue Item',
      subtitle: 'Issue inventory to an employee with a clear audit identity.',
      child: Form(
        key: _form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DropdownButtonFormField<String>(
              initialValue: _employee,
              decoration: const InputDecoration(labelText: 'Select Employee *'),
              items: widget.data.employees
                  .map(
                    (employee) => DropdownMenuItem(
                      value: employee,
                      child: Text(employee.replaceFirst('|', ' · ')),
                    ),
                  )
                  .toList(),
              onChanged: (value) => setState(() => _employee = value),
              validator: (value) =>
                  value == null ? 'Select an employee.' : null,
            ),
            if (employeeId != null)
              _ReadOnlyValue(label: 'Employee ID', value: employeeId),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: _itemId,
              decoration: const InputDecoration(labelText: 'Select Item *'),
              items: widget.data.items
                  .map(
                    (item) => DropdownMenuItem(
                      value: item.id,
                      child: Text('${item.name} · ${item.available} available'),
                    ),
                  )
                  .toList(),
              onChanged: (value) => setState(() => _itemId = value),
              validator: (value) => value == null ? 'Select an item.' : null,
            ),
            const SizedBox(height: 12),
            _numberField(
              _quantity,
              'Issue Quantity *',
              required: true,
              onChanged: (_) => setState(() {}),
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(
                Icons.event_outlined,
                color: AppColors.primaryPurple,
              ),
              title: const Text('Issue Date'),
              subtitle: Text(_dateLabel(_issueDate)),
              onTap: () async {
                final now = DateTime.now();
                final today = DateTime(now.year, now.month, now.day);
                final selected = await showDatePicker(
                  context: context,
                  initialDate: today,
                  firstDate: DateTime(2020),
                  lastDate: today.add(const Duration(days: 365)),
                  currentDate: today,
                );
                if (selected != null) setState(() => _issueDate = selected);
              },
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(
                Icons.assignment_return_outlined,
                color: AppColors.primaryPurple,
              ),
              title: const Text('Expected Return Date'),
              subtitle: Text(
                _expectedReturn == null
                    ? 'Optional'
                    : _dateLabel(_expectedReturn!),
              ),
              trailing: _expectedReturn == null
                  ? null
                  : IconButton(
                      icon: const Icon(Icons.clear),
                      onPressed: () => setState(() => _expectedReturn = null),
                    ),
              onTap: () async {
                final now = DateTime.now();
                final today = DateTime(now.year, now.month, now.day);
                final selected = await showDatePicker(
                  context: context,
                  initialDate: today,
                  firstDate: today,
                  lastDate: today.add(const Duration(days: 730)),
                  currentDate: today,
                );
                if (selected != null) {
                  setState(() => _expectedReturn = selected);
                }
              },
            ),
            _textField(_purpose, 'Purpose / Reason *', required: true),
            _textField(_notes, 'Notes', maxLines: 2),
            _ReadOnlyValue(
              label: 'Issued By',
              value: widget.actor.displayName ?? widget.actor.email,
            ),
            const SizedBox(height: 12),
            _PreviewBalance(
              title: 'Issue Preview',
              rows: [
                (
                  'Available ${item?.name ?? 'Stock'}',
                  '${item?.available ?? 0}',
                ),
                ('Issue Quantity', '$_qty'),
                ('Remaining Available', '${(item?.available ?? 0) - _qty}'),
              ],
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: () {
                if (!_form.currentState!.validate() || item == null) return;
                if (_qty <= 0 || _qty > item.available) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        _qty <= 0
                            ? 'Issue quantity must be greater than zero.'
                            : 'Issue quantity cannot exceed available stock (${item.available}).',
                      ),
                    ),
                  );
                  return;
                }
                widget.data.issue(
                  item: item,
                  employee: _employee!,
                  quantity: _qty,
                  expectedReturnDate: _expectedReturn,
                  purpose: _purpose.text.trim(),
                  actor: widget.actor,
                  issueDate: _issueDate,
                );
                _showSaved(context, 'Issue preview recorded.');
                widget.onComplete();
              },
              icon: const Icon(Icons.outbox_outlined),
              label: const Text('Issue Item'),
            ),
          ],
        ),
      ),
    );
  }
}

class _ReturnsPage extends StatefulWidget {
  const _ReturnsPage({
    required this.data,
    required this.actor,
    required this.pendingOnly,
  });

  final StorePreviewData data;
  final AuthUser actor;
  final bool pendingOnly;

  @override
  State<_ReturnsPage> createState() => _ReturnsPageState();
}

class _ReturnsPageState extends State<_ReturnsPage> {
  final _search = TextEditingController();
  String _status = 'All statuses';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final issues = widget.pendingOnly
        ? widget.data.issues.where((issue) => issue.outstanding > 0).toList()
        : widget.data.issues;
    final filtered = issues.where((issue) {
      final item = widget.data.items.firstWhere(
        (item) => item.id == issue.itemId,
      );
      final status = issue.outstanding == 0
          ? 'Fully Returned'
          : issue.returned > 0
          ? 'Partially Returned'
          : 'Pending';
      final query = _search.text.trim().toLowerCase();
      return (_status == 'All statuses' || status == _status) &&
          (query.isEmpty ||
              issue.employeeName.toLowerCase().contains(query) ||
              issue.employeeId.toLowerCase().contains(query) ||
              item.name.toLowerCase().contains(query));
    }).toList();
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          widget.pendingOnly
              ? 'Items Currently with Employees'
              : 'Return Items',
          style: const TextStyle(
            color: AppColors.white,
            fontSize: 20,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          widget.pendingOnly
              ? 'Items still with employees, and partial returns.'
              : 'Returns are linked to their original issue reference.',
          style: TextStyle(color: AppColors.white.withValues(alpha: 0.57)),
        ),
        const SizedBox(height: 14),
        TextField(
          controller: _search,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(
            hintText: 'Search employee or item',
            prefixIcon: Icon(Icons.search),
          ),
        ),
        const SizedBox(height: 8),
        DropdownButtonFormField<String>(
          initialValue: _status,
          decoration: const InputDecoration(labelText: 'Return Status'),
          items:
              const [
                    'All statuses',
                    'Pending',
                    'Partially Returned',
                    'Fully Returned',
                  ]
                  .map(
                    (value) =>
                        DropdownMenuItem(value: value, child: Text(value)),
                  )
                  .toList(),
          onChanged: (value) =>
              setState(() => _status = value ?? 'All statuses'),
        ),
        const SizedBox(height: 10),
        if (filtered.isEmpty)
          const _EmptyCard(
            icon: Icons.assignment_turned_in_outlined,
            message: 'No outstanding sample returns.',
          ),
        for (final issue in filtered)
          _IssueTile(
            issue: issue,
            data: widget.data,
            onReturn: issue.outstanding == 0
                ? null
                : () => _showReturnDialog(
                    context,
                    widget.data,
                    issue,
                    widget.actor,
                  ),
          ),
      ],
    );
  }
}

class _IssueTile extends StatelessWidget {
  const _IssueTile({required this.issue, required this.data, this.onReturn});

  final StoreIssue issue;
  final StorePreviewData data;
  final VoidCallback? onReturn;

  @override
  Widget build(BuildContext context) {
    final item = data.items.firstWhere((item) => item.id == issue.itemId);
    final status = issue.outstanding == 0
        ? 'Fully Returned'
        : issue.returned > 0
        ? 'Partially Returned'
        : 'Pending';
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
                    item.name,
                    style: const TextStyle(
                      color: AppColors.white,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                _StatusChip(label: status),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              '${issue.employeeName} · ${issue.employeeId}',
              style: TextStyle(color: AppColors.white.withValues(alpha: 0.7)),
            ),
            const SizedBox(height: 8),
            Text(
              '${issue.reference} · Issued ${issue.quantity} · Returned ${issue.returned} · In use ${issue.outstanding}',
              style: TextStyle(
                color: AppColors.white.withValues(alpha: 0.58),
                fontSize: 11,
              ),
            ),
            Text(
              'Issue ${_dateLabel(issue.issueDate)} · Expected ${issue.expectedReturnDate == null ? 'not set' : _dateLabel(issue.expectedReturnDate!)} · By ${issue.issuedBy}',
              style: TextStyle(
                color: AppColors.white.withValues(alpha: 0.48),
                fontSize: 10,
              ),
            ),
            if (onReturn != null) ...[
              const SizedBox(height: 10),
              Align(
                alignment: Alignment.centerRight,
                child: OutlinedButton.icon(
                  onPressed: onReturn,
                  icon: const Icon(Icons.assignment_return_outlined, size: 18),
                  label: const Text('Receive Return'),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

Future<void> _showReturnDialog(
  BuildContext context,
  StorePreviewData data,
  StoreIssue issue,
  AuthUser actor,
) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (_) => _ReturnDialog(data: data, issue: issue, actor: actor),
  );
  if (result == true && context.mounted) {
    _showSaved(
      context,
      'Return preview recorded and linked to ${issue.reference}.',
    );
  }
}

class _ReturnDialog extends StatefulWidget {
  const _ReturnDialog({
    required this.data,
    required this.issue,
    required this.actor,
  });

  final StorePreviewData data;
  final StoreIssue issue;
  final AuthUser actor;

  @override
  State<_ReturnDialog> createState() => _ReturnDialogState();
}

class _ReturnDialogState extends State<_ReturnDialog> {
  final _quantity = TextEditingController(text: '1');
  final _notes = TextEditingController();
  final _form = GlobalKey<FormState>();
  var _condition = StoreItemCondition.good;

  StoreItem get _item =>
      widget.data.items.firstWhere((item) => item.id == widget.issue.itemId);

  @override
  void dispose() {
    _quantity.dispose();
    _notes.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    backgroundColor: AppColors.darkSurface,
    title: const Text('Receive Item Return'),
    content: Form(
      key: _form,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _ReadOnlyValue(
              label: 'Issue Reference',
              value: widget.issue.reference,
            ),
            _ReadOnlyValue(label: 'Employee', value: widget.issue.employeeName),
            _ReadOnlyValue(label: 'Item', value: _item.name),
            _ReadOnlyValue(
              label: 'In use',
              value: '${widget.issue.outstanding} ${_item.unit}',
            ),
            _numberField(
              _quantity,
              'Return Quantity *',
              required: true,
              onChanged: (_) => setState(() {}),
              validator: (value) {
                final parsed = int.tryParse(value ?? '');
                if (parsed == null || parsed <= 0) {
                  return 'Enter a quantity greater than zero.';
                }
                if (parsed > widget.issue.outstanding) {
                  return 'Cannot exceed ${widget.issue.outstanding} outstanding.';
                }
                return null;
              },
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<StoreItemCondition>(
              initialValue: _condition,
              decoration: const InputDecoration(labelText: 'Item Condition'),
              items: StoreItemCondition.values
                  .map(
                    (value) => DropdownMenuItem(
                      value: value,
                      child: Text(_conditionLabel(value)),
                    ),
                  )
                  .toList(),
              onChanged: (value) =>
                  setState(() => _condition = value ?? StoreItemCondition.good),
            ),
            const SizedBox(height: 12),
            _textField(_notes, 'Notes', maxLines: 2),
            _ReadOnlyValue(
              label: 'Received By',
              value: widget.actor.displayName ?? widget.actor.email,
            ),
            const SizedBox(height: 10),
            Text(
              _condition == StoreItemCondition.good
                  ? 'This quantity comes back into usable stock.'
                  : _condition == StoreItemCondition.inUse
                  ? 'This quantity stays with the employee and can come back later. It is not lost.'
                  : 'Damaged or lost quantity leaves the employee and does not increase usable stock.',
              style: TextStyle(
                color: AppColors.white.withValues(alpha: 0.63),
                fontSize: 11,
              ),
            ),
            const SizedBox(height: 7),
            Text(
              'Remaining with employee: ${widget.issue.outstanding - (int.tryParse(_quantity.text) ?? 0)}',
              style: const TextStyle(
                color: AppColors.primaryPurple,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context, false),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: _recordReturn,
        child: const Text('Record Return'),
      ),
    ],
  );

  void _recordReturn() {
    if (!_form.currentState!.validate()) return;
    widget.data.receiveReturn(
      issue: widget.issue,
      quantity: int.parse(_quantity.text),
      condition: _condition,
      notes: _notes.text.trim(),
      actor: widget.actor,
    );
    Navigator.pop(context, true);
  }
}

class _EmployeeInventoryPage extends StatefulWidget {
  const _EmployeeInventoryPage({required this.data});

  final StorePreviewData data;

  @override
  State<_EmployeeInventoryPage> createState() => _EmployeeInventoryPageState();
}

class _EmployeeInventoryPageState extends State<_EmployeeInventoryPage> {
  String? _employee;

  @override
  Widget build(BuildContext context) {
    final issues = _employee == null
        ? <StoreIssue>[]
        : widget.data.issues
              .where(
                (issue) =>
                    '${issue.employeeName}|${issue.employeeId}' == _employee,
              )
              .toList();
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text(
          'Employee-wise Inventory',
          style: TextStyle(
            color: AppColors.white,
            fontSize: 20,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          initialValue: _employee,
          decoration: const InputDecoration(labelText: 'Select Employee'),
          items: widget.data.employees
              .map(
                (employee) => DropdownMenuItem(
                  value: employee,
                  child: Text(employee.replaceFirst('|', ' · ')),
                ),
              )
              .toList(),
          onChanged: (value) => setState(() => _employee = value),
        ),
        const SizedBox(height: 12),
        if (_employee != null) ...[
          _SummaryPanel(
            title: _employee!.split('|').first,
            subtitle: 'Employee ID · ${_employee!.split('|').last}',
            icon: Icons.badge_outlined,
          ),
          const SizedBox(height: 10),
          if (issues.isEmpty)
            const _EmptyCard(
              icon: Icons.inventory_2_outlined,
              message: 'No item history for this sample employee.',
            ),
          ...issues.map((issue) => _IssueTile(issue: issue, data: widget.data)),
        ] else
          const _EmptyCard(
            icon: Icons.people_outline,
            message:
                'Choose an employee to view current and past item history.',
          ),
      ],
    );
  }
}

class _RegisterPage extends StatefulWidget {
  const _RegisterPage({required this.data});

  final StorePreviewData data;

  @override
  State<_RegisterPage> createState() => _RegisterPageState();
}

class _RegisterPageState extends State<_RegisterPage> {
  final _search = TextEditingController();
  String _type = 'All types';
  DateTime? _dateFrom;
  DateTime? _dateTo;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final activities = widget.data.activities.where((activity) {
      final query = _search.text.toLowerCase();
      return (_type == 'All types' ||
              _type == _transactionLabel(activity.type)) &&
          _dateMatches(activity.date, _dateFrom, _dateTo) &&
          (query.isEmpty ||
              activity.reference.toLowerCase().contains(query) ||
              activity.itemName.toLowerCase().contains(query) ||
              activity.employeeName.toLowerCase().contains(query) ||
              activity.recordedBy.toLowerCase().contains(query));
    }).toList();
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text(
          'Inventory Register',
          style: TextStyle(
            color: AppColors.white,
            fontSize: 20,
            fontWeight: FontWeight.w700,
          ),
        ),
        _dateFilterRow(
          context,
          _dateFrom,
          _dateTo,
          onFrom: (date) => setState(() => _dateFrom = date),
          onTo: (date) => setState(() => _dateTo = date),
          onClear: () => setState(() {
            _dateFrom = null;
            _dateTo = null;
          }),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _search,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(
            hintText: 'Search reference, item, employee, recorded by',
            prefixIcon: Icon(Icons.search),
          ),
        ),
        const SizedBox(height: 8),
        DropdownButtonFormField<String>(
          initialValue: _type,
          decoration: const InputDecoration(labelText: 'Transaction Type'),
          items:
              [
                    'All types',
                    ...StoreTransactionType.values.map(_transactionLabel),
                  ]
                  .map(
                    (type) => DropdownMenuItem(value: type, child: Text(type)),
                  )
                  .toList(),
          onChanged: (value) => setState(() => _type = value ?? 'All types'),
        ),
        const SizedBox(height: 10),
        if (activities.isEmpty)
          const _EmptyCard(
            icon: Icons.receipt_long_outlined,
            message: 'No sample transactions match your search.',
          ),
        for (final activity in activities)
          _ActivityTile(activity: activity, showBalance: true),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: () => _showSaved(
            context,
            'Export options are visual only in this preview.',
          ),
          icon: const Icon(Icons.file_download_outlined),
          label: const Text('Export PDF / Excel (Preview)'),
        ),
      ],
    );
  }
}

class _ActivityPage extends StatefulWidget {
  const _ActivityPage({required this.data});

  final StorePreviewData data;

  @override
  State<_ActivityPage> createState() => _ActivityPageState();
}

class _ActivityPageState extends State<_ActivityPage> {
  final _search = TextEditingController();
  String _role = 'All roles';
  String _type = 'All types';
  String _recordedBy = 'All users';
  DateTime? _dateFrom;
  DateTime? _dateTo;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final roles = widget.data.activities.map((item) => item.role).toSet();
    final users = widget.data.activities.map((item) => item.recordedBy).toSet();
    final query = _search.text.trim().toLowerCase();
    final activities = widget.data.activities.where(
      (activity) =>
          (_role == 'All roles' || activity.role == _role) &&
          (_recordedBy == 'All users' || activity.recordedBy == _recordedBy) &&
          (_type == 'All types' || _transactionLabel(activity.type) == _type) &&
          _dateMatches(activity.date, _dateFrom, _dateTo) &&
          (query.isEmpty ||
              activity.itemName.toLowerCase().contains(query) ||
              activity.employeeName.toLowerCase().contains(query) ||
              activity.reference.toLowerCase().contains(query)),
    );
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text(
          'Store Activity History',
          style: TextStyle(
            color: AppColors.white,
            fontSize: 20,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _search,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(
            hintText: 'Search item, employee, or reference',
            prefixIcon: Icon(Icons.search),
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          children: [
            _simpleFilter(_role, [
              'All roles',
              ...roles,
            ], (value) => setState(() => _role = value)),
            _simpleFilter(_recordedBy, [
              'All users',
              ...users,
            ], (value) => setState(() => _recordedBy = value)),
            _simpleFilter(_type, [
              'All types',
              ...StoreTransactionType.values.map(_transactionLabel),
            ], (value) => setState(() => _type = value)),
          ],
        ),
        _dateFilterRow(
          context,
          _dateFrom,
          _dateTo,
          onFrom: (date) => setState(() => _dateFrom = date),
          onTo: (date) => setState(() => _dateTo = date),
          onClear: () => setState(() {
            _dateFrom = null;
            _dateTo = null;
          }),
        ),
        const SizedBox(height: 10),
        for (final activity in activities)
          _ActivityTile(activity: activity, showBalance: true),
        if (activities.isEmpty)
          const _EmptyCard(
            icon: Icons.history,
            message: 'No activities for the selected filters.',
          ),
        const _InfoNote(
          text:
              'Historical transactions are not deleted in this preview. Corrections require an authorized adjustment workflow with a reason.',
        ),
      ],
    );
  }
}

class _ActivityTile extends StatelessWidget {
  const _ActivityTile({required this.activity, this.showBalance = false});

  final StoreActivity activity;
  final bool showBalance;

  @override
  Widget build(BuildContext context) => Card(
    color: AppColors.darkSurface,
    margin: const EdgeInsets.only(bottom: 8),
    child: ListTile(
      leading: CircleAvatar(
        backgroundColor: AppColors.primaryPurple.withValues(alpha: 0.16),
        child: Icon(
          _transactionIcon(activity.type),
          color: AppColors.primaryPurple,
          size: 19,
        ),
      ),
      title: Text(
        '${_transactionLabel(activity.type)} · ${activity.itemName}',
        style: const TextStyle(
          color: AppColors.white,
          fontWeight: FontWeight.w600,
        ),
      ),
      subtitle: Text(
        '${activity.reference} · ${activity.employeeName.isEmpty ? 'No employee' : activity.employeeName}\n'
        'Recorded by ${activity.recordedBy} · ${activity.role} · ${_dateTimeLabel(activity.date)}'
        '${activity.remarks.isEmpty ? '' : '\n${activity.remarks}'}',
        style: TextStyle(
          color: AppColors.white.withValues(alpha: 0.58),
          fontSize: 10,
        ),
      ),
      isThreeLine: true,
      trailing: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            '${activity.quantity}',
            style: const TextStyle(
              color: AppColors.white,
              fontWeight: FontWeight.w800,
            ),
          ),
          if (showBalance)
            Text(
              'Bal ${activity.balance}',
              style: TextStyle(
                color: AppColors.white.withValues(alpha: 0.5),
                fontSize: 9,
              ),
            ),
        ],
      ),
    ),
  );
}

class _FormScaffold extends StatelessWidget {
  const _FormScaffold({
    required this.title,
    required this.subtitle,
    required this.child,
  });

  final String title;
  final String subtitle;
  final Widget child;

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      Text(
        title,
        style: const TextStyle(
          color: AppColors.white,
          fontSize: 20,
          fontWeight: FontWeight.w700,
        ),
      ),
      const SizedBox(height: 5),
      Text(
        subtitle,
        style: TextStyle(
          color: AppColors.white.withValues(alpha: 0.58),
          fontSize: 12,
        ),
      ),
      const SizedBox(height: 15),
      Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppColors.darkSurface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.white.withValues(alpha: 0.08)),
        ),
        child: child,
      ),
    ],
  );
}

class _ReadOnlyValue extends StatelessWidget {
  const _ReadOnlyValue({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 10),
    child: Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: TextStyle(
              color: AppColors.white.withValues(alpha: 0.55),
              fontSize: 12,
            ),
          ),
        ),
        Text(
          value,
          style: const TextStyle(
            color: AppColors.white,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    ),
  );
}

class _PreviewBalance extends StatelessWidget {
  const _PreviewBalance({required this.title, required this.rows});

  final String title;
  final List<(String, String)> rows;

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(top: 14),
    padding: const EdgeInsets.all(13),
    decoration: BoxDecoration(
      color: AppColors.black.withValues(alpha: 0.38),
      borderRadius: BorderRadius.circular(13),
      border: Border.all(color: AppColors.primaryPurple.withValues(alpha: 0.3)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(
            color: AppColors.white,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 8),
        for (final row in rows)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    row.$1,
                    style: TextStyle(
                      color: AppColors.white.withValues(alpha: 0.62),
                      fontSize: 12,
                    ),
                  ),
                ),
                Text(
                  row.$2,
                  style: const TextStyle(
                    color: AppColors.white,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
      ],
    ),
  );
}

class _SummaryPanel extends StatelessWidget {
  const _SummaryPanel({
    required this.title,
    required this.subtitle,
    required this.icon,
  });

  final String title;
  final String subtitle;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Card(
    color: AppColors.darkSurface,
    child: ListTile(
      leading: Icon(icon, color: AppColors.primaryPurple),
      title: Text(title, style: const TextStyle(color: AppColors.white)),
      subtitle: Text(subtitle),
    ),
  );
}

class _EmptyCard extends StatelessWidget {
  const _EmptyCard({required this.icon, required this.message});

  final IconData icon;
  final String message;

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: 10),
    padding: const EdgeInsets.all(18),
    decoration: BoxDecoration(
      color: AppColors.darkSurface,
      borderRadius: BorderRadius.circular(14),
    ),
    child: Column(
      children: [
        Icon(icon, color: AppColors.primaryPurple, size: 28),
        const SizedBox(height: 8),
        Text(
          message,
          textAlign: TextAlign.center,
          style: TextStyle(
            color: AppColors.white.withValues(alpha: 0.62),
            fontSize: 12,
          ),
        ),
      ],
    ),
  );
}

class _InfoNote extends StatelessWidget {
  const _InfoNote({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 12),
    child: Text(
      text,
      style: TextStyle(
        color: AppColors.white.withValues(alpha: 0.5),
        fontSize: 11,
      ),
    ),
  );
}

Future<void> _showAddItem(
  BuildContext context,
  StorePreviewData data,
  AuthUser actor,
) async {
  final result = await showDialog<_ItemDraft>(
    context: context,
    builder: (context) => _ItemFormDialog(),
  );
  if (result == null) return;
  data.addItem(
    name: result.name,
    code: result.code,
    category: result.category,
    unit: result.unit,
    description: result.description,
    openingQuantity: result.openingQuantity,
    minimum: result.minimum,
    actor: actor,
  );
  if (context.mounted) {
    _showSaved(context, 'Item added to the temporary preview.');
  }
}

Future<void> _showItemDetails(
  BuildContext context,
  StorePreviewData data,
  StoreItem item,
  AuthUser actor,
  ValueChanged<_StoreSection> onNavigate,
) async {
  final parentContext = context;
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.darkSurface,
    builder: (context) {
      final history = data.activities.where(
        (activity) => activity.itemName == item.name,
      );
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: ListView(
            shrinkWrap: true,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      item.name,
                      style: const TextStyle(
                        color: AppColors.white,
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  _StatusChip(label: item.status),
                ],
              ),
              const SizedBox(height: 7),
              Text(
                '${item.code} · ${item.category} · ${item.unit}',
                style: TextStyle(color: AppColors.white.withValues(alpha: 0.6)),
              ),
              if (item.description.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(item.description),
              ],
              const SizedBox(height: 14),
              _PreviewBalance(
                title: 'Stock Summary',
                rows: [
                  ('Total Stock', '${item.total} ${item.unit}'),
                  ('Available', '${item.available} ${item.unit}'),
                  ('Issued', '${item.issued} ${item.unit}'),
                  ('Written off', '${item.writtenOff} ${item.unit}'),
                  ('Minimum Level', '${item.minimum} ${item.unit}'),
                ],
              ),
              const SizedBox(height: 16),
              const _SectionHeading(title: 'Current Holders'),
              ...data.issues
                  .where(
                    (issue) => issue.itemId == item.id && issue.outstanding > 0,
                  )
                  .map(
                    (issue) => _SummaryPanel(
                      title: issue.employeeName,
                      subtitle:
                          '${issue.employeeId} · ${issue.outstanding} ${item.unit} outstanding · ${issue.reference}',
                      icon: Icons.person_outline_rounded,
                    ),
                  ),
              if (data.issues.every(
                (issue) => issue.itemId != item.id || issue.outstanding == 0,
              ))
                const _InfoNote(text: 'No employees currently hold this item.'),
              const SizedBox(height: 16),
              const _SectionHeading(title: 'Item Transaction History'),
              if (history.isEmpty)
                const _EmptyCard(
                  icon: Icons.history,
                  message: 'No item history yet.',
                )
              else
                ...history.map((activity) => _ActivityTile(activity: activity)),
              Wrap(
                spacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: () async {
                      Navigator.pop(context);
                      await _editItem(parentContext, data, item);
                    },
                    icon: const Icon(Icons.edit_outlined),
                    label: const Text('Edit Item'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () async {
                      Navigator.pop(context);
                      await _showAdjustmentDialog(
                        parentContext,
                        data,
                        item,
                        actor,
                      );
                    },
                    icon: const Icon(Icons.tune_rounded),
                    label: const Text('Adjustment'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () {
                      Navigator.pop(context);
                      onNavigate(_StoreSection.stockIn);
                    },
                    icon: const Icon(Icons.add_box_outlined),
                    label: const Text('Stock In'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () {
                      Navigator.pop(context);
                      onNavigate(_StoreSection.issue);
                    },
                    icon: const Icon(Icons.outbox_outlined),
                    label: const Text('Issue Item'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () {
                      Navigator.pop(context);
                      onNavigate(_StoreSection.register);
                    },
                    icon: const Icon(Icons.receipt_long_outlined),
                    label: const Text('View Register'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close),
                    label: const Text('Close'),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    },
  );
}

Future<void> _showAdjustmentDialog(
  BuildContext context,
  StorePreviewData data,
  StoreItem item,
  AuthUser actor,
) async {
  final quantity = TextEditingController();
  final reason = TextEditingController();
  var increase = true;
  final form = GlobalKey<FormState>();
  final result = await showDialog<(int, String)>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, update) => AlertDialog(
        backgroundColor: AppColors.darkSurface,
        title: const Text('Inventory Adjustment'),
        content: Form(
          key: form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _ReadOnlyValue(label: 'Item', value: item.name),
              _ReadOnlyValue(
                label: 'Available Stock',
                value: '${item.available}',
              ),
              const SizedBox(height: 10),
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: true, label: Text('Increase')),
                  ButtonSegment(value: false, label: Text('Decrease')),
                ],
                selected: {increase},
                onSelectionChanged: (value) =>
                    update(() => increase = value.first),
              ),
              const SizedBox(height: 12),
              _numberField(quantity, 'Quantity *', required: true),
              const SizedBox(height: 12),
              _textField(
                reason,
                'Mandatory reason *',
                required: true,
                maxLines: 2,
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
              if (!form.currentState!.validate()) return;
              final amount = int.parse(quantity.text);
              if (!increase && amount > item.available) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      'Cannot reduce more than ${item.available} available.',
                    ),
                  ),
                );
                return;
              }
              Navigator.pop(context, (
                increase ? amount : -amount,
                reason.text.trim(),
              ));
            },
            child: const Text('Record Adjustment'),
          ),
        ],
      ),
    ),
  );
  quantity.dispose();
  reason.dispose();
  if (result == null) return;
  data.adjustStock(
    item: item,
    quantityDelta: result.$1,
    reason: result.$2,
    actor: actor,
  );
  if (context.mounted) {
    _showSaved(context, 'Inventory adjustment preview recorded.');
  }
}

Future<void> _editItem(
  BuildContext context,
  StorePreviewData data,
  StoreItem item,
) async {
  final result = await showDialog<_ItemDraft>(
    context: context,
    builder: (context) => _ItemFormDialog(item: item),
  );
  if (result == null) return;
  data.updateItem(
    item,
    name: result.name,
    code: result.code,
    category: result.category,
    unit: result.unit,
    description: result.description,
    minimum: result.minimum,
  );
  if (context.mounted) {
    _showSaved(context, 'Item details updated in the preview.');
  }
}

class _ItemDraft {
  const _ItemDraft({
    required this.name,
    required this.code,
    required this.category,
    required this.unit,
    required this.description,
    required this.openingQuantity,
    required this.minimum,
  });

  final String name;
  final String code;
  final String category;
  final String unit;
  final String description;
  final int openingQuantity;
  final int minimum;
}

class _ItemFormDialog extends StatefulWidget {
  const _ItemFormDialog({this.item});

  final StoreItem? item;

  @override
  State<_ItemFormDialog> createState() => _ItemFormDialogState();
}

class _ItemFormDialogState extends State<_ItemFormDialog> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.item?.name);
  late final _code = TextEditingController(text: widget.item?.code);
  late final _description = TextEditingController(
    text: widget.item?.description,
  );
  late final _opening = TextEditingController(text: '0');
  late final _minimum = TextEditingController(
    text: '${widget.item?.minimum ?? 0}',
  );
  late String _category = widget.item?.category ?? 'General';
  late String _unit = widget.item?.unit ?? 'Piece';
  final _categories = const [
    'General',
    'Electrical',
    'Tools',
    'Equipment',
    'Safety',
    'Office',
  ];
  final _units = const ['Piece', 'Box', 'Set', 'Pack', 'Pair', 'Meter'];

  @override
  void dispose() {
    _name.dispose();
    _code.dispose();
    _description.dispose();
    _opening.dispose();
    _minimum.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    backgroundColor: AppColors.darkSurface,
    title: Text(widget.item == null ? 'Add New Item' : 'Edit Item'),
    content: SizedBox(
      width: 440,
      child: Form(
        key: _form,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _textField(_name, 'Item Name *', required: true),
              const SizedBox(height: 12),
              _textField(_code, 'Item Code / SKU *', required: true),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: _category,
                decoration: const InputDecoration(labelText: 'Category'),
                items: _categories
                    .map(
                      (value) =>
                          DropdownMenuItem(value: value, child: Text(value)),
                    )
                    .toList(),
                onChanged: (value) =>
                    setState(() => _category = value ?? _category),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: _unit,
                decoration: const InputDecoration(labelText: 'Unit'),
                items: _units
                    .map(
                      (value) =>
                          DropdownMenuItem(value: value, child: Text(value)),
                    )
                    .toList(),
                onChanged: (value) => setState(() => _unit = value ?? _unit),
              ),
              const SizedBox(height: 12),
              _textField(_description, 'Description', maxLines: 2),
              if (widget.item == null) ...[
                const SizedBox(height: 12),
                _numberField(_opening, 'Opening Quantity'),
              ],
              const SizedBox(height: 12),
              _numberField(_minimum, 'Minimum Stock Level'),
              const _InfoNote(
                text: 'Item image attachment is not available in this preview.',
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
          if (!_form.currentState!.validate()) return;
          final openingQuantity = int.tryParse(_opening.text) ?? 0;
          final minimum = int.tryParse(_minimum.text) ?? 0;
          if (openingQuantity < 0 || minimum < 0) return;
          Navigator.pop(
            context,
            _ItemDraft(
              name: _name.text.trim(),
              code: _code.text.trim(),
              category: _category,
              unit: _unit,
              description: _description.text.trim(),
              openingQuantity: openingQuantity,
              minimum: minimum,
            ),
          );
        },
        child: Text(widget.item == null ? 'Save Item' : 'Save Changes'),
      ),
    ],
  );
}

Widget _textField(
  TextEditingController controller,
  String label, {
  bool required = false,
  int maxLines = 1,
}) => TextFormField(
  controller: controller,
  maxLines: maxLines,
  decoration: InputDecoration(labelText: label),
  validator: required
      ? (value) => value == null || value.trim().isEmpty
            ? 'This field is required.'
            : null
      : null,
);

Widget _numberField(
  TextEditingController controller,
  String label, {
  bool required = false,
  String? Function(String?)? validator,
  ValueChanged<String>? onChanged,
}) => TextFormField(
  controller: controller,
  keyboardType: TextInputType.number,
  onChanged: onChanged,
  decoration: InputDecoration(labelText: label),
  validator:
      validator ??
      (required
          ? (value) {
              final parsed = int.tryParse(value ?? '');
              if (parsed == null || parsed <= 0) {
                return 'Enter a quantity greater than zero.';
              }
              return null;
            }
          : (value) {
              if (value == null || value.trim().isEmpty) return null;
              final parsed = int.tryParse(value);
              if (parsed == null) return 'Enter a whole number.';
              if (parsed < 0) {
                return 'Enter zero or a positive number.';
              }
              return null;
            }),
);

Widget _simpleFilter(
  String current,
  List<String> values,
  ValueChanged<String> onSelected,
) => PopupMenuButton<String>(
  onSelected: onSelected,
  itemBuilder: (context) => values
      .map((value) => PopupMenuItem(value: value, child: Text(value)))
      .toList(),
  child: Chip(
    label: Text(current),
    backgroundColor: AppColors.darkSurface,
    side: BorderSide(color: AppColors.white.withValues(alpha: 0.16)),
  ),
);

Widget _dateFilterRow(
  BuildContext context,
  DateTime? from,
  DateTime? to, {
  required ValueChanged<DateTime?> onFrom,
  required ValueChanged<DateTime?> onTo,
  required VoidCallback onClear,
}) => Padding(
  padding: const EdgeInsets.only(top: 8),
  child: Wrap(
    spacing: 6,
    children: [
      OutlinedButton.icon(
        onPressed: () async {
          final now = DateTime.now();
          final today = DateTime(now.year, now.month, now.day);
          final date = await showDatePicker(
            context: context,
            initialDate: today,
            firstDate: DateTime(2010),
            lastDate: today.add(const Duration(days: 365 * 5)),
            currentDate: today,
            helpText: 'FILTER FROM DATE',
          );
          if (date != null) onFrom(date);
        },
        icon: const Icon(Icons.calendar_today_outlined, size: 15),
        label: Text(from == null ? 'From date' : 'From ${_dateLabel(from)}'),
      ),
      OutlinedButton.icon(
        onPressed: () async {
          final now = DateTime.now();
          final today = DateTime(now.year, now.month, now.day);
          final date = await showDatePicker(
            context: context,
            initialDate: today,
            firstDate: DateTime(2010),
            lastDate: today.add(const Duration(days: 365 * 5)),
            currentDate: today,
            helpText: 'FILTER TO DATE',
          );
          if (date != null) onTo(date);
        },
        icon: const Icon(Icons.event_outlined, size: 15),
        label: Text(to == null ? 'To date' : 'To ${_dateLabel(to)}'),
      ),
      if (from != null || to != null)
        IconButton(
          tooltip: 'Clear date filters',
          onPressed: onClear,
          icon: const Icon(Icons.clear),
        ),
    ],
  ),
);

bool _dateMatches(DateTime value, DateTime? from, DateTime? to) {
  final date = DateTime(value.year, value.month, value.day);
  if (from != null &&
      date.isBefore(DateTime(from.year, from.month, from.day))) {
    return false;
  }
  if (to != null && date.isAfter(DateTime(to.year, to.month, to.day))) {
    return false;
  }
  return true;
}

void _showSaved(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

String _actorRole(UserRole role) => role.roleLabel;

String _conditionLabel(StoreItemCondition condition) => switch (condition) {
  StoreItemCondition.good => 'Returned',
  StoreItemCondition.damaged => 'Damaged',
  StoreItemCondition.lost => 'Lost',
  StoreItemCondition.inUse => 'In use',
};

String _transactionLabel(StoreTransactionType type) => switch (type) {
  StoreTransactionType.stockIn => 'Stock In',
  StoreTransactionType.stockOut => 'Stock Out',
  StoreTransactionType.returnItem => 'Return',
  StoreTransactionType.adjustment => 'Adjustment',
};

IconData _transactionIcon(StoreTransactionType type) => switch (type) {
  StoreTransactionType.stockIn => Icons.add_box_outlined,
  StoreTransactionType.stockOut => Icons.outbox_outlined,
  StoreTransactionType.returnItem => Icons.assignment_return_outlined,
  StoreTransactionType.adjustment => Icons.tune_rounded,
};

String _dateLabel(DateTime date) =>
    '${date.day.toString().padLeft(2, '0')} ${_monthShort(date.month)} ${date.year}';

String _dateTimeLabel(DateTime date) =>
    '${_dateLabel(date)} · ${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';

String _monthShort(int month) => const [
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
][month - 1];
