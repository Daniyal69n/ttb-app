import 'package:flutter/foundation.dart';

import '../../auth/models/auth_session.dart';

enum StoreTransactionType { stockIn, stockOut, returnItem, adjustment }

enum StoreItemCondition { good, damaged, lost, inUse }

class StoreItem {
  StoreItem({
    required this.id,
    required this.name,
    required this.code,
    required this.category,
    required this.unit,
    required this.available,
    required this.issued,
    required this.minimum,
    this.description = '',
    this.writtenOff = 0,
  });

  final String id;
  String name;
  String code;
  String category;
  String unit;
  String description;
  int available;
  int issued;
  int minimum;
  int writtenOff;

  int get total => available + issued + writtenOff;
  String get status => available == 0
      ? 'Out of Stock'
      : available <= minimum
      ? 'Low Stock'
      : 'In Stock';
}

class StoreIssue {
  StoreIssue({
    required this.reference,
    required this.employeeName,
    required this.employeeId,
    required this.itemId,
    required this.quantity,
    required this.issueDate,
    required this.issuedBy,
    this.expectedReturnDate,
    this.returned = 0,
  });

  final String reference;
  final String employeeName;
  final String employeeId;
  final String itemId;
  final int quantity;
  final DateTime issueDate;
  final String issuedBy;
  final DateTime? expectedReturnDate;
  int returned;

  int get outstanding => quantity - returned;
}

class StoreActivity {
  const StoreActivity({
    required this.reference,
    required this.type,
    required this.itemName,
    required this.quantity,
    required this.balance,
    required this.recordedBy,
    required this.role,
    required this.date,
    this.employeeName = '',
    this.remarks = '',
  });

  final String reference;
  final StoreTransactionType type;
  final String itemName;
  final int quantity;
  final int balance;
  final String recordedBy;
  final String role;
  final DateTime date;
  final String employeeName;
  final String remarks;
}

class StorePreviewData extends ChangeNotifier {
  StorePreviewData() {
    items.addAll([
      StoreItem(
        id: 'item-lights',
        name: 'Lights',
        code: 'LGT-001',
        category: 'Electrical',
        unit: 'Piece',
        available: 10,
        issued: 0,
        minimum: 3,
      ),
      StoreItem(
        id: 'item-penche',
        name: 'Penche',
        code: 'PEN-001',
        category: 'Tools',
        unit: 'Piece',
        available: 12,
        issued: 0,
        minimum: 4,
      ),
      StoreItem(
        id: 'item-torches',
        name: 'Torches',
        code: 'TOR-001',
        category: 'Electrical',
        unit: 'Piece',
        available: 8,
        issued: 2,
        minimum: 3,
      ),
      StoreItem(
        id: 'item-carts',
        name: 'Hand Carts',
        code: 'HCT-001',
        category: 'Equipment',
        unit: 'Piece',
        available: 5,
        issued: 0,
        minimum: 1,
      ),
    ]);
    issues.add(
      StoreIssue(
        reference: 'ISS-DEMO-001',
        employeeName: 'Ahmed Khan',
        employeeId: 'EMP-1042',
        itemId: 'item-torches',
        quantity: 2,
        issueDate: DateTime.now().subtract(const Duration(days: 2)),
        expectedReturnDate: DateTime.now().add(const Duration(days: 5)),
        issuedBy: 'Demo Store Keeper',
      ),
    );
    activities.addAll([
      StoreActivity(
        reference: 'ISS-DEMO-001',
        type: StoreTransactionType.stockOut,
        itemName: 'Torches',
        quantity: 2,
        balance: 8,
        recordedBy: 'Demo Store Keeper',
        role: 'Store Keeper',
        employeeName: 'Ahmed Khan',
        date: DateTime.now().subtract(const Duration(days: 2)),
        remarks: 'Sample issue for preview',
      ),
      StoreActivity(
        reference: 'IN-DEMO-001',
        type: StoreTransactionType.stockIn,
        itemName: 'Lights',
        quantity: 10,
        balance: 10,
        recordedBy: 'Demo GM Admin',
        role: 'GM Admin',
        date: DateTime.now().subtract(const Duration(days: 1)),
        remarks: 'Sample opening stock',
      ),
    ]);
  }

  static final StorePreviewData instance = StorePreviewData();

  final List<StoreItem> items = [];
  final List<StoreIssue> issues = [];
  final List<StoreActivity> activities = [];
  int _referenceNumber = 1;

  List<String> get employees => const [
    'Ahmed Khan|EMP-1042',
    'Sara Ali|EMP-1088',
    'Bilal Hussain|EMP-1103',
    'Usman Raza|EMP-1120',
  ];

  String nextReference(String prefix) =>
      '$prefix-${DateTime.now().year}-${(_referenceNumber++).toString().padLeft(4, '0')}';

  void addItem({
    required String name,
    required String code,
    required String category,
    required String unit,
    required String description,
    required int openingQuantity,
    required int minimum,
    required AuthUser actor,
  }) {
    final item = StoreItem(
      id: 'item-${DateTime.now().microsecondsSinceEpoch}',
      name: name,
      code: code,
      category: category,
      unit: unit,
      description: description,
      available: openingQuantity,
      issued: 0,
      minimum: minimum,
    );
    items.add(item);
    if (openingQuantity > 0) {
      _record(
        item: item,
        type: StoreTransactionType.stockIn,
        quantity: openingQuantity,
        actor: actor,
        reference: nextReference('OPEN'),
        remarks: 'Opening quantity',
      );
    }
    notifyListeners();
  }

  void updateItem(
    StoreItem item, {
    required String name,
    required String code,
    required String category,
    required String unit,
    required String description,
    required int minimum,
  }) {
    item
      ..name = name
      ..code = code
      ..category = category
      ..unit = unit
      ..description = description
      ..minimum = minimum;
    notifyListeners();
  }

  void stockIn({
    required StoreItem item,
    required int quantity,
    required String source,
    required String referenceNumber,
    required String notes,
    required AuthUser actor,
    required DateTime date,
  }) {
    item.available += quantity;
    _record(
      item: item,
      type: StoreTransactionType.stockIn,
      quantity: quantity,
      actor: actor,
      reference: referenceNumber.isEmpty
          ? nextReference('IN')
          : referenceNumber,
      date: date,
      remarks: [source, notes].where((value) => value.isNotEmpty).join(' · '),
    );
    notifyListeners();
  }

  void issue({
    required StoreItem item,
    required String employee,
    required int quantity,
    required DateTime? expectedReturnDate,
    required String purpose,
    required AuthUser actor,
    required DateTime issueDate,
  }) {
    final details = employee.split('|');
    final reference = nextReference('ISS');
    item
      ..available -= quantity
      ..issued += quantity;
    issues.insert(
      0,
      StoreIssue(
        reference: reference,
        employeeName: details.first,
        employeeId: details.last,
        itemId: item.id,
        quantity: quantity,
        issueDate: issueDate,
        expectedReturnDate: expectedReturnDate,
        issuedBy: actor.displayName ?? actor.email,
      ),
    );
    _record(
      item: item,
      type: StoreTransactionType.stockOut,
      quantity: quantity,
      actor: actor,
      reference: reference,
      date: issueDate,
      employeeName: details.first,
      remarks: purpose,
    );
    notifyListeners();
  }

  void receiveReturn({
    required StoreIssue issue,
    required int quantity,
    required StoreItemCondition condition,
    required String notes,
    required AuthUser actor,
  }) {
    final item = items.firstWhere((item) => item.id == issue.itemId);
    if (condition == StoreItemCondition.inUse) {
      _record(
        item: item,
        type: StoreTransactionType.returnItem,
        quantity: quantity,
        actor: actor,
        reference: nextReference('RET'),
        employeeName: issue.employeeName,
        remarks: [
          'From ${issue.reference}',
          'In use',
          notes,
        ].where((value) => value.isNotEmpty).join(' · '),
      );
      notifyListeners();
      return;
    }
    issue.returned += quantity;
    item.issued -= quantity;
    if (condition == StoreItemCondition.good) {
      item.available += quantity;
    } else {
      item.writtenOff += quantity;
    }
    _record(
      item: item,
      type: StoreTransactionType.returnItem,
      quantity: quantity,
      actor: actor,
      reference: nextReference('RET'),
      employeeName: issue.employeeName,
      remarks: [
        'From ${issue.reference}',
        condition == StoreItemCondition.good
            ? 'Returned'
            : condition == StoreItemCondition.damaged
            ? 'Damaged'
            : 'Lost',
        notes,
      ].where((value) => value.isNotEmpty).join(' · '),
    );
    notifyListeners();
  }

  void adjustStock({
    required StoreItem item,
    required int quantityDelta,
    required String reason,
    required AuthUser actor,
  }) {
    if (quantityDelta == 0 || item.available + quantityDelta < 0) {
      throw ArgumentError.value(quantityDelta, 'quantityDelta');
    }
    item.available += quantityDelta;
    _record(
      item: item,
      type: StoreTransactionType.adjustment,
      quantity: quantityDelta.abs(),
      actor: actor,
      reference: nextReference('ADJ'),
      remarks: '${quantityDelta > 0 ? 'Increase' : 'Decrease'} · $reason',
    );
    notifyListeners();
  }

  void _record({
    required StoreItem item,
    required StoreTransactionType type,
    required int quantity,
    required AuthUser actor,
    required String reference,
    String employeeName = '',
    String remarks = '',
    DateTime? date,
  }) {
    activities.insert(
      0,
      StoreActivity(
        reference: reference,
        type: type,
        itemName: item.name,
        quantity: quantity,
        balance: item.available,
        recordedBy: actor.displayName ?? actor.email,
        role: _roleLabel(actor.role),
        employeeName: employeeName,
        remarks: remarks,
        date: date ?? DateTime.now(),
      ),
    );
  }

  String _roleLabel(UserRole role) => role.levelLabel;
}
