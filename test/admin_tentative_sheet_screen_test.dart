import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:opsdesk/features/auth/models/auth_session.dart';
import 'package:opsdesk/features/dashboard/models/tentative_sheet.dart';
import 'package:opsdesk/features/dashboard/screens/admin_tentative_sheet_screen.dart';
import 'package:opsdesk/features/dashboard/services/tentative_sheet_pdf_generator.dart';
import 'package:opsdesk/features/dashboard/services/tentative_sheet_service.dart';

const _adminSession = AuthSession(
  user: AuthUser(
    id: 'test-admin',
    email: 'admin@example.test',
    displayName: 'Test Admin',
    role: UserRole.administrator,
  ),
);

Future<void> _openEditor(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1280, 1200);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => TentativeSheetEditorScreen(
                    session: _adminSession,
                    service: const UnconfiguredTentativeSheetService(),
                  ),
                ),
              ),
              child: const Text('Open editor'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open editor'));
  await tester.pumpAndSettle();
}

Finder _field(String label) => find.byWidgetPredicate(
  (widget) => widget is TextField && widget.decoration?.labelText == label,
);

void main() {
  testWidgets('row save, add, and section save preserve entered values', (
    tester,
  ) async {
    await _openEditor(tester);
    await tester.tap(find.text('Add Row').first);
    await tester.pumpAndSettle();

    const values = {
      'W/O': 'WO-01',
      'Site Name': 'Giga Mall',
      'Job Detail': 'Electrical inspection',
      'Target Date': '04-Dec-2026',
      'Worker Name': 'Worker One',
      'Client name': 'Client One',
    };
    for (final entry in values.entries) {
      await tester.enterText(_field(entry.key), entry.value);
    }

    await tester.tap(find.text('Save').first);
    await tester.pumpAndSettle();
    expect(find.text('Saved'), findsOneWidget);
    await tester.tap(find.text('Save Section').first);
    await tester.pumpAndSettle();
    expect(find.text('Section Saved'), findsOneWidget);

    await tester.tap(find.text('Edit').first);
    await tester.pumpAndSettle();
    await tester.enterText(_field('W/O').first, 'WO-01-EDITED');
    await tester.tap(find.text('Save').first);
    await tester.pumpAndSettle();
    expect(
      tester.widgetList<TextField>(_field('W/O')).first.controller!.text,
      'WO-01-EDITED',
    );

    await tester.tap(find.text('Add Row').first);
    await tester.pumpAndSettle();
    expect(
      tester.widgetList<TextField>(_field('W/O')).first.controller!.text,
      'WO-01-EDITED',
    );
    expect(find.text('Row 2'), findsOneWidget);

    final otherSectionAdd = find.text('Add Row').at(1);
    await tester.ensureVisible(otherSectionAdd);
    await tester.tap(otherSectionAdd);
    await tester.pumpAndSettle();
    expect(
      tester.widgetList<TextField>(_field('W/O')).first.controller!.text,
      'WO-01-EDITED',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('cancel offers continue editing and discard without a crash', (
    tester,
  ) async {
    await _openEditor(tester);
    await tester.tap(find.text('Add Row').first);
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(find.text('Discard Changes?'), findsOneWidget);
    await tester.tap(find.text('Continue Editing'));
    await tester.pumpAndSettle();
    expect(find.text('Tentative Daily Movement Report'), findsWidgets);

    await tester.tap(find.byTooltip('Cancel'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Discard Changes'));
    await tester.pumpAndSettle();
    expect(find.text('Open editor'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'deleting a row asks for confirmation and disposes after removal',
    (tester) async {
      await _openEditor(tester);
      await tester.tap(find.text('Add Row').first);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Delete row').first);
      await tester.pumpAndSettle();

      expect(find.text('Delete row?'), findsOneWidget);
      await tester.tap(find.text('Keep'));
      await tester.pumpAndSettle();
      expect(find.text('Row 1'), findsOneWidget);

      await tester.tap(find.byTooltip('Delete row').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete').last);
      await tester.pumpAndSettle();
      expect(find.text('Row 1'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('publish requires confirmation and reports unavailable storage', (
    tester,
  ) async {
    await _openEditor(tester);
    await tester.tap(find.text('Publish Sheet'));
    await tester.pumpAndSettle();
    expect(find.text('Publish this sheet?'), findsOneWidget);
    await tester.tap(find.text('Review'));
    await tester.pumpAndSettle();
    expect(find.text('Publish this sheet?'), findsNothing);

    await tester.tap(find.text('Publish Sheet'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm Publish'));
    await tester.pumpAndSettle();
    expect(find.textContaining('shared backend'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test(
    'PDF generator returns a valid PDF for the default five sections',
    () async {
      final draft = createTentativeSheetDraft(adminId: _adminSession.user.id);
      final bytes = await const TentativeSheetPdfGenerator().generate(draft);

      expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
      expect(draft.sections.map((section) => section.title), [
        'MHT',
        'PGL',
        'APL',
        'Cleaning Work PGL',
        'HVAC PGL',
      ]);

      final manyRows = [
        for (var index = 0; index < 60; index++)
          TentativeSheetRow(
            id: 'row-$index',
            values: {
              for (final column in draft.columns)
                column.id: 'Entry ${index + 1}',
            },
          ),
      ];
      final longDocument = TentativeSheetDocument(
        id: draft.id,
        date: draft.date,
        title: draft.title,
        cbre: draft.cbre,
        preparedBy: draft.preparedBy,
        columns: draft.columns,
        sections: [
          TentativeSheetSection(
            id: draft.sections.first.id,
            title: draft.sections.first.title,
            rows: manyRows,
          ),
          ...draft.sections.skip(1),
        ],
      );
      final paginatedBytes = await const TentativeSheetPdfGenerator().generate(
        longDocument,
      );
      expect(String.fromCharCodes(paginatedBytes.take(5)), '%PDF-');
    },
  );
}
