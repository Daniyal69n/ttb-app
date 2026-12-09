import '../../../core/network/api_client.dart';

class StoreInventoryItem {
  const StoreInventoryItem({
    required this.id,
    required this.name,
    required this.description,
    required this.usableStock,
    required this.damagedStock,
    required this.lostStock,
  });

  final String id;
  final String name;
  final String description;
  final int usableStock;
  final int damagedStock;
  final int lostStock;

  factory StoreInventoryItem.fromJson(Map<String, dynamic> json) =>
      StoreInventoryItem(
        id: _requiredString(json['_id']),
        name: _requiredString(json['name']),
        description: json['description'] as String? ?? '',
        usableStock: _requiredInt(json['usableStock']),
        damagedStock: _requiredInt(json['damagedStock']),
        lostStock: _requiredInt(json['lostStock']),
      );
}

class StoreEmployee {
  const StoreEmployee({required this.id, required this.name, this.employeeId});

  final String id;
  final String name;
  final String? employeeId;

  factory StoreEmployee.fromJson(Map<String, dynamic> json) => StoreEmployee(
    id: _requiredString(json['_id']),
    name: _requiredString(json['fullName']),
    employeeId: json['employeeId'] as String?,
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
  });

  final String id;
  final String itemName;
  final String employeeName;
  final int quantity;
  final int returnedQuantity;
  final String status;
  final String disposition;

  int get outstanding => quantity - returnedQuantity;

  factory StoreItemIssue.fromJson(Map<String, dynamic> json) {
    final item = _requiredMap(json['item']);
    final employee = _requiredMap(json['employee']);
    return StoreItemIssue(
      id: _requiredString(json['_id']),
      itemName: _requiredString(item['name']),
      employeeName: _requiredString(employee['fullName']),
      quantity: _requiredInt(json['quantity']),
      returnedQuantity: _requiredInt(json['returnedQuantity']),
      status: _requiredString(json['status']),
      disposition: json['disposition'] as String? ?? 'Returnable',
    );
  }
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

String _requiredString(Object? value) {
  if (value is! String || value.isEmpty) {
    throw const ApiException('The store response was invalid.');
  }
  return value;
}

int _requiredInt(Object? value) {
  if (value is! num) {
    throw const ApiException('The store response was invalid.');
  }
  return value.toInt();
}

Map<String, dynamic> _requiredMap(Object? value) {
  if (value is! Map) {
    throw const ApiException('The store response was invalid.');
  }
  return Map<String, dynamic>.from(value);
}
