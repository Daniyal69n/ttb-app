import 'package:flutter_test/flutter_test.dart';
import 'package:opsdesk/features/dashboard/models/daily_work_report.dart';

void main() {
  group('DailyWorkReport', () {
    test(
      'maps populated owner, materials, expenses, attachments and history',
      () {
        final report = DailyWorkReport.fromJson({
          '_id': 'report-1',
          'reportDate': '2026-04-03',
          'siteName': 'North site',
          'siteLocation': 'Block A',
          'assignedWork': 'Install panels',
          'completedWork': 'Installed 4 panels',
          'pendingWork': '',
          'delayReason': '',
          'workingHours': 8,
          'materials': [
            {'name': 'Panel', 'quantity': '4'},
          ],
          'issues': '',
          'additionalRemarks': '',
          'expenses': [
            {'_id': 'expense-1'},
          ],
          'attachments': [
            {
              '_id': 'attachment-1',
              'originalName': 'site.jpg',
              'secureUrl': 'https://example.test/site.jpg',
              'resourceType': 'image',
            },
          ],
          'status': 'Pending',
          'submittedAt': '2026-04-03T10:00:00.000Z',
          'reviewerRole': 'GM Admin',
          'submittedByRole': 'Employee',
          'user': {
            '_id': 'user-1',
            'fullName': 'Test Employee',
            'employeeId': 'E-1',
            'role': 'Employee',
          },
          'history': [
            {'action': 'SUBMITTED', 'actorRole': 'Employee'},
          ],
          'correctionRequests': [],
        });

        expect(report.employeeUserId, 'user-1');
        expect(report.employeeId, 'E-1');
        expect(report.materials.single.quantity, '4');
        expect(report.expenseIds, ['expense-1']);
        expect(report.attachments.single.fileName, 'site.jpg');
        expect(report.history.single['action'], 'SUBMITTED');
        expect(report.hasApprovedCorrection, isFalse);
      },
    );

    test('recognizes approved correction requests', () {
      final report = DailyWorkReport.fromJson({
        '_id': 'report-2',
        'reportDate': '2026-04-03',
        'workingHours': 1,
        'submittedAt': '2026-04-03T10:00:00.000Z',
        'correctionRequests': [
          {
            'requestId': 'correction-1',
            'status': 'Approved',
            'reason': 'Wrong hours',
            'requestedChanges': 'Correct hours',
          },
        ],
      });

      expect(report.hasApprovedCorrection, isTrue);
    });
  });
}
