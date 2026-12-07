import 'package:flutter_test/flutter_test.dart';
import 'package:opsdesk/features/dashboard/models/employee_dashboard_data.dart';
import 'package:opsdesk/features/dashboard/services/api_employee_dashboard_data_service.dart';

void main() {
  test('maps scoped attendance, leave, expenses, and reports', () {
    final data = employeeDashboardDataFromJson({
      'year': 2026,
      'today': '2026-12-07',
      'holidays': <String>[],
      'attendanceDays': [
        {
          'date': '2026-12-07',
          'status': 'Present',
          'sessions': [
            {
              'checkInAt': '2026-12-07T04:00:00.000Z',
              'checkOutAt': '2026-12-07T12:00:00.000Z',
              'sessionType': 'WS',
              'checkInLocation': {'latitude': 33.6, 'longitude': 73.0},
              'checkOutLocation': {'latitude': 33.7, 'longitude': 73.1},
            },
          ],
        },
        {
          'date': '2026-12-05',
          'status': 'H',
          'sessions': [
            {
              'checkInAt': '2026-12-05T04:00:00.000Z',
              'checkOutAt': '2026-12-05T08:00:00.000Z',
              'sessionType': 'WS',
            },
          ],
        },
        {'date': '2026-12-06', 'status': 'LWP', 'sessions': <Object>[]},
      ],
      'approvedLeaves': [
        {
          'category': 'CL',
          'dayBreakdown': [
            {'date': '2026-12-03', 'part': 'fullDay'},
            {'date': '2026-12-04', 'part': 'firstHalf'},
          ],
        },
      ],
      'expenses': [
        {
          'category': 'Travel',
          'amount': 12.5,
          'expenseDate': '2026-12-07',
          'approvalStatus': 'Pending',
          'createdAt': '2026-12-07T04:30:00.000Z',
        },
        {
          'category': 'Supplies',
          'amount': 25,
          'expenseDate': '2026-12-08',
          'approvalStatus': 'Approved',
          'createdAt': '2026-12-08T04:30:00.000Z',
        },
      ],
      'reports': [
        {
          'reportDate': '2026-12-07',
          'siteName': 'Site A',
          'status': 'Pending',
          'submittedAt': '2026-12-07T05:00:00.000Z',
        },
        {
          'reportDate': '2026-12-08',
          'siteName': 'Future Site',
          'status': 'Pending',
          'submittedAt': '2026-12-08T05:00:00.000Z',
        },
      ],
    });

    final december = data.attendance!.months.singleWhere(
      (month) => month.month == 12,
    );
    expect(december.workingDays, 6);
    expect(december.presentDays, 1);
    expect(december.leaveDays, 1);
    expect(december.halfDays, 2);
    expect(december.lwpDays, 1);
    expect(data.todayAttendanceStatus, AttendanceDayStatus.present);
    expect(data.expenses!.claimsSubmitted, 1);
    expect(data.expenses!.yearToDateAmount, 12.5);
    expect(data.dailyReports!.reportsThisMonth, 1);
    expect(data.dailyReports!.reportsThisYear, 1);
    expect(data.dailyReports!.submittedReports, 1);
    expect(data.dailyReports!.pendingReports, 1);
    expect(data.dailyReports!.recentReports.single.title, 'Site A');
  });

  test(
    'rejects malformed dashboard payloads rather than showing empty data',
    () {
      expect(
        () => employeeDashboardDataFromJson({'year': '2026'}),
        throwsA(isA<Exception>()),
      );
    },
  );
}
