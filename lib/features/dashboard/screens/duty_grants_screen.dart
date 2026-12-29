import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/network/api_client.dart';
import '../../auth/models/auth_session.dart';
import '../models/extra_duties.dart';

class DutyGrantsScreen extends StatefulWidget {
  const DutyGrantsScreen({super.key, required this.session});

  final AuthSession session;

  @override
  State<DutyGrantsScreen> createState() => _DutyGrantsScreenState();
}

class _DutyGrantsScreenState extends State<DutyGrantsScreen> {

  List<_Person> _people = const [];
  String _query = '';
  bool _loading = true;
  String? _error;
  String? _savingId;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final response = await ApiClient.instance.get('/auth/duty-grants');
      final rows = response['data'];
      if (!mounted) return;
      setState(() {
        _people = [
          for (final row in rows is List ? rows : const [])
            if (row is Map) _Person.fromJson(Map<String, dynamic>.from(row)),
        ];
        _loading = false;
      });
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.message;
        _loading = false;
      });
    }
  }

  Future<void> _toggle(_Person person, String duty, bool enabled) async {
    final next = {...person.authorities};
    if (duty == 'employeeLeave' || duty == 'staffLeave') {
      final other = duty == 'employeeLeave' ? 'staffLeave' : 'employeeLeave';
      final otherOn = dutyIsOn(person.authorities, other);
      next.remove('leaveApproval');
      if (otherOn) {
        next.add(other);
      } else {
        next.remove(other);
      }
    }
    if (enabled) {
      next.add(duty);
    } else {
      next.remove(duty);
    }
    setState(() => _savingId = person.id);
    try {
      await ApiClient.instance.patch(
        '/auth/users/${person.id}/authorities',
        {'authorities': next.toList()},
        authenticated: true,
      );
      if (!mounted) return;
      setState(() {
        _people = [
          for (final item in _people)
            if (item.id == person.id) item.copyWith(next) else item,
        ];
        _savingId = null;
      });
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() => _savingId = null);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error.message)));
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
    }).toList();
    return Scaffold(
      backgroundColor: AppColors.black,
      appBar: AppBar(title: const Text('Extra duties')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? Center(child: Text(_error!, style: const TextStyle(color: AppColors.white)))
          : Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                  child: TextField(
                    decoration: const InputDecoration(
                      hintText: 'Search employee or admin',
                      prefixIcon: Icon(Icons.search),
                    ),
                    onChanged: (value) => setState(() => _query = value),
                  ),
                ),
                const Padding(
                  padding: EdgeInsets.fromLTRB(16, 12, 16, 0),
                  child: Text(
                    'Turn a duty on for any approved person. Their role stays the same. They can use the duty from their own panel.',
                    style: TextStyle(color: AppColors.white),
                  ),
                ),
                Expanded(
                  child: ListView.builder(
                    padding: const EdgeInsets.all(16),
                    itemCount: visible.length,
                    itemBuilder: (context, index) {
                      final person = visible[index];
                      final busy = _savingId == person.id;
                      return Card(
                        color: AppColors.darkSurface,
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                person.fullName,
                                style: const TextStyle(
                                  color: AppColors.white,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              Text(
                                '${_roleName(person.role)}${person.employeeId.isEmpty ? '' : ' · ${person.employeeId}'}',
                                style: TextStyle(color: AppColors.white.withValues(alpha: 0.66)),
                              ),
                              if (extraDutyOptions.every(
                                (duty) => !dutyIsOn(person.authorities, duty.id),
                              ))
                                const Padding(
                                  padding: EdgeInsets.only(top: 8, bottom: 4),
                                  child: Text(
                                    'No duties assigned',
                                    style: TextStyle(color: AppColors.white),
                                  ),
                                ),
                              for (final duty in extraDutyOptions)
                                SwitchListTile(
                                  contentPadding: EdgeInsets.zero,
                                  title: Text(duty.label, style: const TextStyle(color: AppColors.white)),
                                  value: dutyIsOn(person.authorities, duty.id),
                                  onChanged: busy ? null : (value) => _toggle(person, duty.id, value),
                                ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
    );
  }
}

String _roleName(String role) => switch (role) {
  'GM Admin' => 'GM',
  'CEO Super Admin' => 'Director',
  _ => role,
};

class _Person {
  const _Person({
    required this.id,
    required this.fullName,
    required this.employeeId,
    required this.role,
    required this.authorities,
  });

  final String id;
  final String fullName;
  final String employeeId;
  final String role;
  final Set<String> authorities;

  factory _Person.fromJson(Map<String, dynamic> json) {
    final raw = json['authorities'];
    return _Person(
      id: (json['id'] ?? json['_id']).toString(),
      fullName: (json['fullName'] as String?)?.trim().isNotEmpty == true
          ? json['fullName'] as String
          : 'Unnamed',
      employeeId: json['employeeId'] as String? ?? '',
      role: json['role'] as String? ?? '',
      authorities: {
        for (final item in raw is List ? raw : const [])
          if (item is String) item,
      },
    );
  }

  _Person copyWith(Set<String> authorities) => _Person(
    id: id,
    fullName: fullName,
    employeeId: employeeId,
    role: role,
    authorities: authorities,
  );
}
