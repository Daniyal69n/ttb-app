import '../../../core/network/api_client.dart';

class StoreInventoryItem {
  const StoreInventoryItem({
    required this.id,
    required this.name,
    required this.description,
    required this.usableStock,
    required this.damagedStock,
    required this.lostStock,
    this.inUseStock = 0,
  });

  final String id;
  final String name;
  final String description;
  final int usableStock;
  final int damagedStock;
  final int lostStock;
  final int inUseStock;

  factory StoreInventoryItem.fromJson(Map<String, dynamic> json) =>
      StoreInventoryItem(
        id: _text(json['_id'], 'unknown'),
        name: _text(json['name'], 'Unnamed item'),
        description: json['description'] is String ? json['description'] as String : '',
        usableStock: _int(json['usableStock']),
        damagedStock: _int(json['damagedStock']),
        lostStock: _int(json['lostStock']),
        inUseStock: _int(json['inUseStock']),
      );
}

class StoreEmployee {
  const StoreEmployee({
    required this.id,
    required this.name,
    this.employeeId,
    this.role = '',
  });

  final String id;
  final String name;
  final String? employeeId;
  final String role;

  String get label {
    final id = employeeId?.trim() ?? '';
    final named = id.isEmpty ? name : '$name ($id)';
    return role.isEmpty ? named : '$named · $role';
  }

  bool matches(String query) {
    final needle = query.trim().toLowerCase();
    if (needle.isEmpty) return true;
    return name.toLowerCase().contains(needle) ||
        (employeeId ?? '').toLowerCase().contains(needle) ||
        role.toLowerCase().contains(needle);
  }

  factory StoreEmployee.fromJson(Map<String, dynamic> json) => StoreEmployee(
    id: _text(json['_id'], 'unknown'),
    name: _text(json['fullName'], 'Unknown person'),
    employeeId: json['employeeId'] is String ? json['employeeId'] as String : null,
    role: json['role'] is String ? json['role'] as String : '',
  );
}

class StoreItemIssue {
  const StoreItemIssue({
    required this.id,
    required this.itemName,
    required this.employeeName,
    required this.quantity,
    required this.returnedQuantity,
    required this.status,
    this.disposition = 'Returnable',
    this.purpose = '',
    this.returnedCount = 0,
    this.damagedCount = 0,
    this.lostCount = 0,
    this.history = const [],
  });

  final String id;
  final String itemName;
  final String employeeName;
  final int quantity;
  final int returnedQuantity;
  final String status;
  final String disposition;
  final String purpose;
  final int returnedCount;
  final int damagedCount;
  final int lostCount;
  final List<StoreIssueHistory> history;

  int get outstanding => quantity - returnedQuantity;

  factory StoreItemIssue.fromJson(Map<String, dynamic> json) {
    final item = json['item'] is Map
        ? Map<String, dynamic>.from(json['item'] as Map)
        : const <String, dynamic>{};
    final employee = json['employee'] is Map
        ? Map<String, dynamic>.from(json['employee'] as Map)
        : const <String, dynamic>{};
    final history = json['history'] is List ? json['history'] as List : const [];
    return StoreItemIssue(
      id: _text(json['_id'], 'unknown'),
      itemName: _text(item['name'], 'Unknown item'),
      employeeName: _text(employee['fullName'], 'Unknown employee'),
      quantity: _int(json['quantity']),
      returnedQuantity: _int(json['returnedQuantity']),
      status: _text(json['status'], 'Issued'),
      disposition: json['disposition'] is String
          ? json['disposition'] as String
          : 'Returnable',
      purpose: json['purpose'] is String ? json['purpose'] as String : '',
      returnedCount: _int(json['returnedCount']),
      damagedCount: _int(json['damagedCount']),
      lostCount: _int(json['lostCount']),
      history: [
        for (final row in history)
          if (row is Map) StoreIssueHistory.fromJson(Map<String, dynamic>.from(row)),
      ],
    );
  }
}

class StoreIssueHistory {
  const StoreIssueHistory({
    required this.quantity,
    required this.title,
    this.notes = '',
  });

  final int quantity;
  final String title;
  final String notes;

  factory StoreIssueHistory.fromJson(Map<String, dynamic> json) =>
      StoreIssueHistory(
        quantity: _int(json['quantity']),
        title: _text(json['title'], 'Returned'),
        notes: json['notes'] is String ? json['notes'] as String : '',
      );
}

class ApiStoreService {
  const ApiStoreService();

  Future<List<StoreInventoryItem>> fetchItems() async {
    final records = await _list('/inventory');
    return records.map(StoreInventoryItem.fromJson).toList(growable: false);
  }

  Future<List<StoreEmployee>> fetchEmployees() async {
    final records = await _list('/inventory/employees');
    return records.map(StoreEmployee.fromJson).toList(growable: false);
  }

  Future<List<StoreItemIssue>> fetchOpenIssues() async {
    final records = await _list('/inventory/issues?open=true');
    return records.map(StoreItemIssue.fromJson).toList(growable: false);
  }

  Future<List<StoreItemIssue>> fetchIssues() async {
    final records = await _list('/inventory/issues');
    return records.map(StoreItemIssue.fromJson).toList(growable: false);
  }

  Future<List<StoreItemIssue>> fetchMyIssues() async {
    final records = await _list('/inventory/my-issues');
    return records.map(StoreItemIssue.fromJson).toList(growable: false);
  }

  Future<void> createItem({
    required String name,
    required String description,
    required int openingStock,
  }) async {
    await ApiClient.instance.post('/inventory', {
      'name': name.trim(),
      'description': description.trim(),
      'openingStock': openingStock,
    }, authenticated: true);
  }

  Future<void> updateItem({
    required String itemId,
    required String name,
    required String description,
  }) async {
    await ApiClient.instance.patch('/inventory/$itemId', {
      'name': name.trim(),
      'description': description.trim(),
    }, authenticated: true);
  }

  Future<void> recordStockIn({
    required String itemId,
    required int quantity,
    required String notes,
  }) async {
    await ApiClient.instance.post('/inventory/$itemId/transaction', {
      'type': 'Stock In',
      'quantity': quantity,
      'notes': notes.trim(),
    }, authenticated: true);
  }

  Future<void> issueItem({
    required String itemId,
    required String employeeId,
    required int quantity,
    required String purpose,
    String disposition = 'Returnable',
  }) async {
    await ApiClient.instance.post('/inventory/$itemId/issues', {
      'employeeId': employeeId,
      'quantity': quantity,
      'purpose': purpose.trim(),
      'disposition': disposition,
    }, authenticated: true);
  }

  Future<void> receiveReturn({
    required String issueId,
    required int quantity,
    required String condition,
    required String notes,
  }) async {
    await ApiClient.instance.post('/inventory/issues/$issueId/returns', {
      'quantity': quantity,
      'condition': condition,
      'notes': notes.trim(),
    }, authenticated: true);
  }

  Future<List<Map<String, dynamic>>> _list(String path) async {
    final response = await ApiClient.instance.get(path);
    final data = response['data'];
    if (data is! List) {
      throw const ApiException('The store response was invalid.');
    }
    final records = <Map<String, dynamic>>[];
    for (final item in data) {
      if (item is! Map) {
        throw const ApiException('The store response was invalid.');
      }
      records.add(Map<String, dynamic>.from(item));
    }
    return records;
  }
}

String _text(Object? value, String fallback) =>
    value is String && value.isNotEmpty ? value : fallback;

int _int(Object? value) => value is num ? value.toInt() : 0;
