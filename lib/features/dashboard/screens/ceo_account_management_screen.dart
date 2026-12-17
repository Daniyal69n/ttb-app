import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/navigation/app_navigator.dart';
import '../../../core/network/api_client.dart';
import '../../auth/models/auth_session.dart';

class CeoAccountManagementScreen extends StatefulWidget {
  const CeoAccountManagementScreen({super.key, required this.session});

  final AuthSession session;

  @override
  State<CeoAccountManagementScreen> createState() =>
      _CeoAccountManagementScreenState();
}

class _CeoAccountManagementScreenState
    extends State<CeoAccountManagementScreen> {
  final _search = TextEditingController();
  List<Map<String, dynamic>> _accounts = const [];
  int _page = 1;
  int _total = 0;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadAccounts();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _loadAccounts({int? page}) async {
    setState(() {
      _loading = true;
      _error = null;
      if (page != null) _page = page;
    });
    try {
      final query = Uri(
        queryParameters: {
          'page': '$_page',
          'limit': '25',
          if (_search.text.trim().isNotEmpty) 'search': _search.text.trim(),
        },
      ).query;
      final response = await ApiClient.instance.get('/auth/users?$query');
      final data = response['data'] as Map<String, dynamic>;
      final rows = data['items'] as List<dynamic>;
      final pagination = data['pagination'] as Map<String, dynamic>;
      if (!mounted) return;
      setState(() {
        _accounts = rows.cast<Map<String, dynamic>>();
        _total = pagination['total'] as int? ?? 0;
      });
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _deleteAccount(Map<String, dynamic> account) async {
    final name = account['fullName'] as String? ?? 'this account';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete account?'),
        content: Text(
          'Permanently delete $name? They will not be able to sign in, '
          'and this cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    setState(() => _loading = true);
    try {
      await ApiClient.instance.delete(
        '/auth/users/${account['_id']}',
        authenticated: true,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$name was deleted.')),
      );
      await _loadAccounts();
    } on ApiException catch (error) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = error.message;
        });
      }
    }
  }

  Future<void> _editAccount(Map<String, dynamic> account) async {
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) =>
            _CeoAccountEditorScreen(session: widget.session, account: account),
      ),
    );
    if (changed == true) await _loadAccounts();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppColors.black,
    appBar: AppBar(
      title: const Text('Manage Accounts'),
      backgroundColor: AppColors.darkSurface,
    ),
    body: SafeArea(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: TextField(
              controller: _search,
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => _loadAccounts(page: 1),
              decoration: InputDecoration(
                labelText: 'Search name, email, phone, CNIC, or ID',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: IconButton(
                  tooltip: 'Search',
                  onPressed: () => _loadAccounts(page: 1),
                  icon: const Icon(Icons.arrow_forward),
                ),
              ),
            ),
          ),
          if (_loading && _accounts.isEmpty)
            const Expanded(child: Center(child: CircularProgressIndicator()))
          else if (_error != null && _accounts.isEmpty)
            Expanded(
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(_error!, textAlign: TextAlign.center),
                      const SizedBox(height: 12),
                      FilledButton(
                        onPressed: _loadAccounts,
                        child: const Text('Try again'),
                      ),
                    ],
                  ),
                ),
              ),
            )
          else
            Expanded(
              child: RefreshIndicator(
                onRefresh: _loadAccounts,
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
                  children: [
                    if (_error != null)
                      Padding(
                        padding: const EdgeInsets.all(8),
                        child: Text(
                          _error!,
                          style: const TextStyle(color: Colors.redAccent),
                        ),
                      ),
                    if (_loading) const LinearProgressIndicator(),
                    for (final account in _accounts)
                      Card(
                        color: AppColors.darkSurface,
                        child: ListTile(
                          leading: CircleAvatar(
                            backgroundColor: AppColors.primaryPurple.withValues(
                              alpha: 0.2,
                            ),
                            child: const Icon(
                              Icons.person_outline,
                              color: AppColors.primaryPurple,
                            ),
                          ),
                          title: Text(
                            account['fullName'] as String? ?? 'Unknown user',
                          ),
                          subtitle: Text(
                            '${_levelName('${account['role']}')} · ${account['status']}\n'
                            '${account['email']}',
                          ),
                          isThreeLine: true,
                          trailing: account['_id'] == widget.session.user.id
                              ? const Icon(Icons.edit_outlined)
                              : IconButton(
                                  tooltip: 'Delete account',
                                  onPressed: () => _deleteAccount(account),
                                  icon: const Icon(
                                    Icons.delete_outline,
                                    color: Color(0xFFFF8D8D),
                                  ),
                                ),
                          onTap: () => _editAccount(account),
                        ),
                      ),
                    if (_accounts.isEmpty && !_loading)
                      const Padding(
                        padding: EdgeInsets.all(28),
                        child: Center(child: Text('No accounts found.')),
                      ),
                  ],
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('$_total accounts · Page $_page'),
                Row(
                  children: [
                    IconButton(
                      tooltip: 'Previous page',
                      onPressed: _loading || _page <= 1
                          ? null
                          : () => _loadAccounts(page: _page - 1),
                      icon: const Icon(Icons.chevron_left),
                    ),
                    IconButton(
                      tooltip: 'Next page',
                      onPressed: _loading || _page * 25 >= _total
                          ? null
                          : () => _loadAccounts(page: _page + 1),
                      icon: const Icon(Icons.chevron_right),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

class _CeoAccountEditorScreen extends StatefulWidget {
  const _CeoAccountEditorScreen({required this.session, required this.account});

  final AuthSession session;
  final Map<String, dynamic> account;

  @override
  State<_CeoAccountEditorScreen> createState() =>
      _CeoAccountEditorScreenState();
}

class _CeoAccountEditorScreenState extends State<_CeoAccountEditorScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _email;
  late final TextEditingController _phone;
  late final TextEditingController _cnic;
  final _password = TextEditingController();
  final _reason = TextEditingController();
  late String _role;
  late String _status;
  bool _saving = false;
  String? _error;

  static const _roles = [
    'Employee',
    'GM Admin',
    'Tentative Sheet Admin',
    'Store Keeper',
  ];
  static const _statuses = ['Approved', 'Rejected', 'Inactive'];

  bool get _isCeo => widget.account['role'] == 'CEO Super Admin';
  bool get _isSelf => widget.account['_id'] == widget.session.user.id;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: widget.account['fullName'] as String?);
    _email = TextEditingController(text: widget.account['email'] as String?);
    _phone = TextEditingController(text: widget.account['phone'] as String?);
    _cnic = TextEditingController(text: widget.account['cnic'] as String?);
    _role = widget.account['role'] as String? ?? _roles.first;
    _status = widget.account['status'] as String? ?? 'Pending';
  }

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _phone.dispose();
    _cnic.dispose();
    _password.dispose();
    _reason.dispose();
    super.dispose();
  }

  Future<void> _delete() async {
    final name = widget.account['fullName'] as String? ?? 'this account';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete account?'),
        content: Text(
          'Permanently delete $name? They will not be able to sign in, '
          'and this cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ApiClient.instance.delete(
        '/auth/users/${widget.account['_id']}',
        authenticated: true,
      );
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    final normalizedPhone = _phone.text.trim().replaceAll(
      RegExp(r'[\s()-]'),
      '',
    );
    final phone = normalizedPhone.startsWith('03')
        ? '+92${normalizedPhone.substring(1)}'
        : normalizedPhone;
    final cnic = _cnic.text.replaceAll(RegExp(r'\D'), '');
    final body = <String, dynamic>{
      'fullName': _name.text.trim(),
      'email': _email.text.trim(),
      'phone': phone,
      'cnic': cnic,
      'reason': _reason.text.trim(),
      if (!_isCeo) 'role': _role,
      if (!_isCeo) 'status': _status,
      if (_password.text.isNotEmpty) 'password': _password.text,
    };
    try {
      await ApiClient.instance.patch(
        '/auth/users/${widget.account['_id']}',
        body,
        authenticated: true,
      );
      if (!mounted) return;
      if (_isSelf) {
        await ApiClient.instance.clearTokens();
        returnToLogin();
        return;
      }
      Navigator.of(context).pop(true);
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppColors.black,
    appBar: AppBar(
      title: const Text('Edit Account'),
      backgroundColor: AppColors.darkSurface,
    ),
    body: SafeArea(
      child: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(18),
          children: [
            Text(
              'Changes end all sessions for this account. The user must sign in again.',
              style: TextStyle(color: AppColors.white.withValues(alpha: 0.8)),
            ),
            const SizedBox(height: 16),
            _field(_name, 'Full name', validator: _required),
            _field(
              _email,
              'Email',
              keyboardType: TextInputType.emailAddress,
              validator: (value) => value != null && value.contains('@')
                  ? null
                  : 'Enter a valid email address.',
            ),
            _field(
              _phone,
              'Phone',
              keyboardType: TextInputType.phone,
              validator: (value) =>
                  value != null &&
                      RegExp(
                        r'^(03\d{9}|\+?923\d{9})$',
                      ).hasMatch(value.replaceAll(RegExp(r'[\s()-]'), ''))
                  ? null
                  : 'Enter a valid Pakistani mobile number.',
            ),
            _field(
              _cnic,
              'CNIC',
              keyboardType: TextInputType.number,
              validator: (value) =>
                  value != null &&
                      value.replaceAll(RegExp(r'\D'), '').length == 13
                  ? null
                  : 'Enter 13 CNIC digits.',
            ),
            if (!_isCeo) ...[
              DropdownButtonFormField<String>(
                initialValue: _role,
                decoration: const InputDecoration(labelText: 'Level'),
                items: _roles
                    .map(
                      (role) => DropdownMenuItem(
                        value: role,
                        child: Text(_levelName(role)),
                      ),
                    )
                    .toList(),
                onChanged: _saving
                    ? null
                    : (value) => setState(() => _role = value!),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: _statuses.contains(_status) ? _status : null,
                decoration: InputDecoration(
                  labelText: _status == 'Pending'
                      ? 'Status (pending)'
                      : 'Status',
                  helperText: _status == 'Pending'
                      ? 'Choose Approved or Rejected to decide this registration.'
                      : null,
                ),
                items: _statuses
                    .map(
                      (status) =>
                          DropdownMenuItem(value: status, child: Text(status)),
                    )
                    .toList(),
                validator: (value) =>
                    value == null ? 'Choose an account status.' : null,
                onChanged: _saving
                    ? null
                    : (value) => setState(() => _status = value!),
              ),
            ] else
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Text(
                  'The primary Level 4 role and status are protected.',
                  style: TextStyle(color: AppColors.primaryPurple),
                ),
              ),
            const SizedBox(height: 12),
            _field(
              _password,
              'New password (leave blank to keep current)',
              obscure: true,
              validator: (value) =>
                  value == null || value.isEmpty || value.length >= 12
                  ? null
                  : 'Use at least 12 characters.',
            ),
            const Padding(
              padding: EdgeInsets.only(bottom: 12),
              child: Text(
                'If you set a password, share it with the user securely.',
                style: TextStyle(color: Colors.orangeAccent),
              ),
            ),
            _field(
              _reason,
              'Reason for change (required)',
              maxLines: 3,
              validator: (value) => (value?.trim().length ?? 0) >= 3
                  ? null
                  : 'Enter a reason for the audit log.',
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(_error!, style: const TextStyle(color: Colors.redAccent)),
            ],
            const SizedBox(height: 18),
            FilledButton(
              onPressed: _saving ? null : _save,
              child: _saving
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Text(_isSelf ? 'Save and sign out' : 'Save changes'),
            ),
            if (!_isSelf) ...[
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: _saving ? null : _delete,
                icon: const Icon(Icons.delete_outline),
                label: const Text('Delete account permanently'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFFFF8D8D),
                  side: const BorderSide(color: Color(0xFFFF8D8D)),
                ),
              ),
            ],
          ],
        ),
      ),
    ),
  );

  String? _required(String? value) =>
      (value?.trim().length ?? 0) >= 2 ? null : 'This field is required.';

  Widget _field(
    TextEditingController controller,
    String label, {
    TextInputType? keyboardType,
    bool obscure = false,
    int maxLines = 1,
    String? Function(String?)? validator,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextFormField(
      controller: controller,
      keyboardType: keyboardType,
      obscureText: obscure,
      maxLines: obscure ? 1 : maxLines,
      validator: validator,
      decoration: InputDecoration(labelText: label),
    ),
  );
}

String _levelName(String role) => switch (role) {
  'Employee' => 'Level 1',
  'Tentative Sheet Admin' || 'Store Keeper' => 'Level 2',
  'GM Admin' => 'Level 3',
  'CEO Super Admin' => 'Level 4',
  _ => role,
};
