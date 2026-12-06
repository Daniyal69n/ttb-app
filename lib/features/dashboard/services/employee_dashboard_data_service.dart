import 'dart:async';

import '../models/employee_dashboard_data.dart';

abstract interface class EmployeeDashboardDataService {
  Stream<EmployeeDashboardData> watchForEmployee({
    required String employeeId,
    required int year,
  });
}

class UnconfiguredEmployeeDashboardDataService
    implements EmployeeDashboardDataService {
  const UnconfiguredEmployeeDashboardDataService();

  @override
  Stream<EmployeeDashboardData> watchForEmployee({
    required String employeeId,
    required int year,
  }) => Stream.value(const EmployeeDashboardData());
}
