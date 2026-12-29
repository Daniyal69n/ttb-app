import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:opsdesk/features/auth/models/auth_session.dart';
import 'package:opsdesk/features/dashboard/screens/store_keeper_screen.dart';
import 'package:opsdesk/features/dashboard/services/api_store_service.dart';

class _MemoryStoreService extends ApiStoreService {
  final List<StoreInventoryItem> items = [
    const StoreInventoryItem(
      id: 'item-1',
      name: 'Safety vest',
      description: '',
      usableStock: 5,
      damagedStock: 0,
      lostStock: 0,
    ),
  ];
  final List<StoreEmployee> employees = [
    const StoreEmployee(
      id: 'employee-1',
      name: 'Ayesha Khan',
      employeeId: 'EMP-01',
    ),
  ];
  final List<StoreItemIssue> issues = [];

  @override
  Future<List<StoreInventoryItem>> fetchItems() async => List.of(items);

  @override
  Future<List<StoreEmployee>> fetchEmployees() async => List.of(employees);

  @override
  Future<List<StoreItemIssue>> fetchOpenIssues() async => List.of(issues);

  @override
  Future<List<StoreItemIssue>> fetchIssues() async => List.of(issues);

  @override
  Future<void> updateItem({
    required String itemId,
    required String name,
    required String description,
  }) async {
    final itemIndex = items.indexWhere((item) => item.id == itemId);
    final item = items[itemIndex];
    items[itemIndex] = StoreInventoryItem(
      id: item.id,
      name: name,
      description: description,
      usableStock: item.usableStock,
      damagedStock: item.damagedStock,
      lostStock: item.lostStock,
      inUseStock: item.inUseStock,
    );
  }

  @override
  Future<void> issueItem({
    required String itemId,
    required String employeeId,
    required int quantity,
    required String purpose,
    String disposition = 'Returnable',
  }) async {
    final itemIndex = items.indexWhere((item) => item.id == itemId);
    final item = items[itemIndex];
    items[itemIndex] = StoreInventoryItem(
      id: item.id,
      name: item.name,
      description: item.description,
      usableStock: item.usableStock - quantity,
      damagedStock: item.damagedStock,
      lostStock: item.lostStock,
    );
    issues.add(
      StoreItemIssue(
        id: 'issue-1',
        itemName: item.name,
        employeeName: 'Ayesha Khan',
        quantity: quantity,
        returnedQuantity: 0,
        status: 'Issued',
      ),
    );
  }

  @override
  Future<void> receiveReturn({
    required String issueId,
    required int quantity,
    required String condition,
    required String notes,
  }) async {
    final issueIndex = issues.indexWhere((issue) => issue.id == issueId);
    final issue = issues[issueIndex];
    issues[issueIndex] = StoreItemIssue(
      id: issue.id,
      itemName: issue.itemName,
      employeeName: issue.employeeName,
      quantity: issue.quantity,
      returnedQuantity: condition == 'InUse'
          ? issue.returnedQuantity
          : issue.returnedQuantity + quantity,
      status: condition == 'InUse'
          ? issue.status
          : issue.returnedQuantity + quantity == issue.quantity
          ? 'Returned'
          : 'Partially Returned',
      returnedCount: issue.returnedCount +
          (condition == 'Returned' || condition == 'Good' ? quantity : 0),
      damagedCount: issue.damagedCount + (condition == 'Damaged' ? quantity : 0),
      lostCount: issue.lostCount + (condition == 'Lost' ? quantity : 0),
    );
    final itemIndex = items.indexWhere((item) => item.name == issue.itemName);
    final item = items[itemIndex];
    items[itemIndex] = StoreInventoryItem(
      id: item.id,
      name: item.name,
      description: item.description,
      usableStock: item.usableStock +
          (condition == 'Good' || condition == 'Returned' ? quantity : 0),
      damagedStock: item.damagedStock + (condition == 'Damaged' ? quantity : 0),
      lostStock: item.lostStock + (condition == 'Lost' ? quantity : 0),
    );
  }
}

void main() {
  testWidgets('Store Keeper can issue stock and record a partial return', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final store = _MemoryStoreService();
    const session = AuthSession(
      user: AuthUser(
        id: 'store-keeper-1',
        email: 'store@example.com',
        displayName: 'Store Keeper',
        role: UserRole.storeKeeper,
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: StoreKeeperScreen(session: session, storeService: store),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Safety vest'), findsOneWidget);

    await tester.tap(find.text('Issue').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownButtonFormField<String>).at(0));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Safety vest (5 available)').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('person-search')), 'A');
    await tester.pumpAndSettle();
    expect(find.text('Ayesha Khan (EMP-01)'), findsOneWidget);
    await tester.tap(find.text('Ayesha Khan (EMP-01)'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, 'Quantity'), '2');
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Purpose'),
      'Site assignment',
    );
    await tester.ensureVisible(find.text('Record issue'));
    await tester.tap(find.text('Record issue'));
    await tester.pumpAndSettle();

    expect(store.items.single.usableStock, 3);
    expect(store.issues.single.outstanding, 2);
    expect(find.text('Ayesha'), findsNothing);
    expect(
      tester
          .widget<TextFormField>(find.byKey(const ValueKey('person-search')))
          .controller
          ?.text,
      isEmpty,
    );

    await tester.tap(find.text('Returns').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Record return'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, '1');
    await tester.tap(find.byType(DropdownButtonFormField<String>).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Damaged').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Record return'));
    await tester.pumpAndSettle();

    expect(store.issues.single.outstanding, 1);
    expect(store.issues.single.status, 'Partially Returned');
    expect(store.items.single.damagedStock, 1);
  });
}
