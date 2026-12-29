class ExtraDuty {
  const ExtraDuty(this.id, this.label);

  final String id;
  final String label;
}

const extraDutyOptions = [
  ExtraDuty('store', 'Store Management'),
  ExtraDuty('officeInventory', 'Office Inventory'),
  ExtraDuty('tentativeSheet', 'Tentative sheet'),
  ExtraDuty('dailyReports', 'Daily Work Reports'),
  ExtraDuty('expenseControl', 'Expense Claims'),
  ExtraDuty('accountApproval', 'Account Approval Requests'),
  ExtraDuty('deviceBinding', 'Device Approval Requests'),
  ExtraDuty('securityLogs', 'Security Logs'),
  ExtraDuty('lateCheckIn', 'Late Check-in Approvals'),
  ExtraDuty('attendanceSheet', 'Monthly Attendance Sheet'),
  ExtraDuty('downloadRecords', 'Download Records'),
  ExtraDuty('employeeAttendance', 'Employee Attendance'),
  ExtraDuty('staffAttendance', 'Staff Attendance'),
  ExtraDuty('attendanceCalendar', 'Attendance Calendar'),
  ExtraDuty('gpsRecords', 'GPS Location Records'),
  ExtraDuty('missingCheckOut', 'Missing Check-out Review'),
  ExtraDuty('lwpRecords', 'LWP Records'),
  ExtraDuty('attendanceReports', 'Attendance Reports'),
  ExtraDuty('employeeLeave', 'Employee Leave Approvals'),
  ExtraDuty('staffLeave', 'Staff Leave Approvals'),
  ExtraDuty('hsse', 'HSSE'),
];

const attendanceDutyIds = {
  'employeeAttendance',
  'staffAttendance',
  'attendanceCalendar',
  'gpsRecords',
  'missingCheckOut',
  'lwpRecords',
  'attendanceReports',
};

bool dutyIsOn(Set<String> authorities, String duty) {
  if (authorities.contains(duty)) return true;
  if (duty == 'employeeLeave' || duty == 'staffLeave') {
    return authorities.contains('leaveApproval');
  }
  return false;
}
