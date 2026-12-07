import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opsdesk/features/auth/models/auth_session.dart';
import 'package:opsdesk/features/dashboard/models/daily_work_report.dart';
import 'package:opsdesk/features/dashboard/screens/daily_work_reports_screen.dart';
import 'package:opsdesk/features/dashboard/services/api_daily_work_report_service.dart';

class _EmptyReportService extends ApiDailyWorkReportService {
  const _EmptyReportService();

  @override
  Future<List<DailyWorkReport>> fetchReports({String? status}) async => [];
}

AuthSession _session(UserRole role) => AuthSession(
  user: AuthUser(id: 'user-id', email: 'user@example.test', role: role),
);

void main() {
  testWidgets('employees can submit reports while CEO has oversight only', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: DailyWorkReportsScreen(
          session: _session(UserRole.employee),
          service: const _EmptyReportService(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('No daily work reports yet.'), findsOneWidget);
    expect(find.text('New report'), findsOneWidget);

    await tester.pumpWidget(
      MaterialApp(
        home: DailyWorkReportsScreen(
          session: _session(UserRole.ceoSuperAdmin),
          service: const _EmptyReportService(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('New report'), findsNothing);
  });
}
