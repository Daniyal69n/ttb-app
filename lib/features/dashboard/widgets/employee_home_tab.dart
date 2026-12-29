import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/widgets/profile_avatar.dart';
import '../../auth/models/auth_session.dart';
import '../models/employee_dashboard_data.dart';
import '../models/employee_location.dart';
import '../models/offline_place.dart';
import '../screens/my_issued_items_screen.dart';
import '../services/employee_dashboard_data_service.dart';
import 'dashboard_analytics_charts.dart';
import 'notification_popup_host.dart';
import 'extra_duties_card.dart';

class EmployeeHomeTab extends StatefulWidget {
  const EmployeeHomeTab({
    super.key,
    required this.session,
    required this.location,
    required this.dataService,
    required this.onDailyReportTap,
    required this.onExpenseTap,
    required this.onNotificationTap,
    required this.onSignOut,
    required this.onUpdateLocation,
    this.place,
    this.placeLookupError,
    this.isLookingUpPlace = false,
    this.isUpdatingLocation = false,
  });

  final AuthSession session;
  final EmployeeLocation location;
  final EmployeeDashboardDataService dataService;
  final PlaceLookupResult? place;
  final String? placeLookupError;
  final bool isLookingUpPlace;
  final VoidCallback onDailyReportTap;
  final VoidCallback onExpenseTap;
  final VoidCallback onNotificationTap;
  final VoidCallback onSignOut;
  final VoidCallback onUpdateLocation;
  final bool isUpdatingLocation;

  @override
  State<EmployeeHomeTab> createState() => _EmployeeHomeTabState();
}

class _EmployeeHomeTabState extends State<EmployeeHomeTab> {
  late int _selectedMonth;
  late Stream<EmployeeDashboardData> _dashboardData;
  bool _showAllClaims = false;
  bool _showAllReports = false;
  String? _openSection;

  @override
  void initState() {
    super.initState();
    _selectedMonth = _pakistanTime(DateTime.now()).month;
    _dashboardData = _watchDashboardData();
  }

  @override
  void didUpdateWidget(covariant EmployeeHomeTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.session.user.id != widget.session.user.id ||
        oldWidget.dataService != widget.dataService) {
      _dashboardData = _watchDashboardData();
    }
  }

  Stream<EmployeeDashboardData> _watchDashboardData() {
    return widget.dataService.watchForEmployee(
      employeeId: widget.session.user.id,
      year: _pakistanTime(DateTime.now()).year,
    );
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<EmployeeDashboardData>(
      stream: _dashboardData,
      builder: (context, snapshot) {
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 24, 20, 28),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 820),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildWelcomeHeader(context),
                  const SizedBox(height: 18),
                  ExtraDutiesCard(session: widget.session),
                  const SizedBox(height: 12),
                  _HomeIconGrid(
                    items: [
                      _HomeIconItem(
                        id: 'location',
                        icon: Icons.my_location_rounded,
                        label: 'Current GPS Location',
                      ),
                      _HomeIconItem(
                        id: 'attendance',
                        icon: Icons.calendar_month_outlined,
                        label: 'Annual Attendance',
                      ),
                      _HomeIconItem(
                        id: 'expenses',
                        icon: Icons.payments_outlined,
                        label: 'Expense Summary',
                      ),
                      _HomeIconItem(
                        id: 'reports',
                        icon: Icons.description_outlined,
                        label: 'Daily Reports',
                      ),
                      _HomeIconItem(
                        id: 'issued',
                        icon: Icons.inventory_2_outlined,
                        label: 'My issued items',
                      ),
                    ],
                    selectedId: _openSection,
                    onSelected: (id) {
                      if (id == 'issued') {
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => const MyIssuedItemsScreen(),
                          ),
                        );
                        return;
                      }
                      setState(() {
                        _openSection = _openSection == id ? null : id;
                      });
                    },
                  ),
                  if (snapshot.hasError) ...[
                    const SizedBox(height: 16),
                    _DataErrorCard(error: snapshot.error),
                  ],
                  if (_openSection == 'location') ...[
                    const SizedBox(height: 18),
                    _buildLocationCard(context),
                  ],
                  if (_openSection == 'attendance') ...[
                    const SizedBox(height: 18),
                    _buildAnnualAttendance(
                      context,
                      snapshot.data?.attendance,
                      isLoading:
                          snapshot.connectionState == ConnectionState.waiting,
                    ),
                  ],
                  if (_openSection == 'expenses') ...[
                    const SizedBox(height: 18),
                    _buildExpenseSummary(
                      snapshot.data?.expenses,
                      isLoading:
                          snapshot.connectionState == ConnectionState.waiting,
                    ),
                  ],
                  if (_openSection == 'reports') ...[
                    const SizedBox(height: 18),
                    _buildDailyReportSummary(
                      snapshot.data?.dailyReports,
                      isLoading:
                          snapshot.connectionState == ConnectionState.waiting,
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildWelcomeHeader(BuildContext context) {
    final user = widget.session.user;
    final name = user.displayName?.trim();
    final displayName = name != null && name.isNotEmpty
        ? name
        : user.email.split('@').first;
    final place = widget.place;
    final placeName =
        place?.venueName ??
        place?.areaName ??
        place?.cityName ??
        'Location name unavailable';

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ProfileAvatar(photoUrl: user.profile.photoUrl),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Welcome, $displayName',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: AppColors.white,
                  fontSize: 23,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 5),
              Text(
                MaterialLocalizations.of(
                  context,
                ).formatFullDate(_pakistanTime(DateTime.now())),
                style: TextStyle(
                  color: AppColors.white.withValues(alpha: 0.66),
                  fontSize: 13,
                ),
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  const Icon(
                    Icons.location_on_outlined,
                    size: 15,
                    color: AppColors.primaryPurple,
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      widget.isLookingUpPlace ? 'Finding location…' : placeName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: AppColors.white.withValues(alpha: 0.78),
                        fontSize: 12,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        IconButton(
          tooltip: 'Expense claims',
          onPressed: widget.onExpenseTap,
          icon: const Icon(Icons.receipt_long_outlined),
        ),
        IconButton(
          tooltip: 'Notifications',
          onPressed: widget.onNotificationTap,
          icon: Badge(
            isLabelVisible: NotificationScope.unreadOf(context) > 0,
            label: Text('${NotificationScope.unreadOf(context)}'),
            child: const Icon(Icons.notifications_none_rounded),
          ),
        ),
        IconButton(
          key: const ValueKey('employee-sign-out'),
          tooltip: 'Sign out',
          onPressed: widget.onSignOut,
          icon: const Icon(Icons.logout_rounded),
        ),
      ],
    );
  }

  Widget _buildLocationCard(BuildContext context) {
    final place = widget.place;
    final capturedAt = _pakistanTime(widget.location.capturedAt);
    final capturedDate = MaterialLocalizations.of(
      context,
    ).formatFullDate(capturedAt);
    final capturedTime =
        '${TimeOfDay.fromDateTime(capturedAt).format(context)} PKT';

    return _DashboardSectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _SectionHeading(
            title: 'Current GPS Location',
            icon: Icons.my_location_rounded,
            onInfoTap: () => _showLocationAttribution(context),
          ),
          const SizedBox(height: 12),
          Text(
            'Location detected',
            style: TextStyle(
              color: AppColors.white.withValues(alpha: 0.72),
              fontSize: 12,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Detected Location: '
            '${widget.isLookingUpPlace ? 'Finding nearby mapped place…' : place?.primaryLabel ?? 'Location name unavailable'}',
            style: const TextStyle(
              color: AppColors.white,
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
          if (place?.areaName != null && place?.areaName != place?.primaryLabel)
            _LocationDetail(label: 'Area', value: place!.areaName!),
          if (place?.cityName != null)
            _LocationDetail(label: 'City', value: place!.cityName!),
          if (widget.placeLookupError != null)
            _LocationDetail(label: 'Lookup', value: widget.placeLookupError!),
          const SizedBox(height: 4),
          const SizedBox(height: 10),
          Text(
            'Lat ${widget.location.latitude.toStringAsFixed(6)}  ·  '
            'Lon ${widget.location.longitude.toStringAsFixed(6)}',
            style: const TextStyle(
              color: AppColors.white,
              fontSize: 12,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(height: 5),
          Text(
            'Accuracy ±${widget.location.accuracyMeters.toStringAsFixed(1)} m'
            '  ·  $capturedDate at $capturedTime',
            style: TextStyle(
              color: AppColors.white.withValues(alpha: 0.58),
              fontSize: 11,
            ),
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              key: const ValueKey('update-location'),
              onPressed: widget.isUpdatingLocation
                  ? null
                  : widget.onUpdateLocation,
              icon: widget.isUpdatingLocation
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.refresh_rounded, size: 18),
              label: Text(widget.isUpdatingLocation ? 'Updating…' : 'Update'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAnnualAttendance(
    BuildContext context,
    AnnualAttendanceSummary? attendance, {
    required bool isLoading,
  }) {
    final today = _pakistanTime(DateTime.now());
    final year = today.year;
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    final available = attendance?.year == year ? attendance : null;
    MonthlyAttendanceSummary? selectedMonth;
    if (available != null) {
      for (final summary in available.months) {
        if (summary.month == _selectedMonth) {
          selectedMonth = summary;
          break;
        }
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionTitle(
          title: 'Annual Attendance',
          subtitle:
              '1 Jan – ${today.day} ${months[today.month - 1]} $year · through 31 Dec',
        ),
        const SizedBox(height: 12),
        _DashboardSectionCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildKpiGrid([
                _DashboardKpi(
                  label: 'Working days',
                  value: available?.workingDays.toString() ?? '—',
                  note: '1 Jan – today',
                  icon: Icons.calendar_month_outlined,
                  color: AppColors.primaryPurple,
                ),
                _DashboardKpi(
                  label: 'Present days',
                  value: available?.presentDays.toString() ?? '—',
                  note: _attendancePercent(available, available?.presentDays),
                  icon: Icons.check_circle_outline_rounded,
                  color: const Color(0xFF63C98B),
                ),
                _DashboardKpi(
                  label: 'Leave days',
                  value: available?.leaveDays.toString() ?? '—',
                  note: _attendancePercent(available, available?.leaveDays),
                  icon: Icons.event_busy_outlined,
                  color: const Color(0xFF8A78D6),
                ),
                _DashboardKpi(
                  label: 'Half days',
                  value: available?.halfDays.toString() ?? '—',
                  note: _attendancePercent(available, available?.halfDays),
                  icon: Icons.timelapse_rounded,
                  color: const Color(0xFFE9B85C),
                ),
                _DashboardKpi(
                  label: 'LWP days',
                  value: available?.lwpDays.toString() ?? '—',
                  note: _attendancePercent(available, available?.lwpDays),
                  icon: Icons.cancel_outlined,
                  color: const Color(0xFFE47777),
                ),
                _DashboardKpi(
                  label: 'Attendance',
                  value: available?.percentageFor(available.presentDays) == null
                      ? '—'
                      : '${available!.percentageFor(available.presentDays)!.toStringAsFixed(0)}%',
                  note: available == null
                      ? 'No records'
                      : '${available.workingDays} working days',
                  icon: Icons.insights_rounded,
                  color: AppColors.primaryPurple,
                ),
              ]),
              const SizedBox(height: 22),
              _ChartTitle(
                title: 'Monthly attendance trend',
                subtitle: 'Present days compared with working days',
              ),
              const SizedBox(height: 8),
              _ChartLegend(
                series: [
                  DashboardBarSeries(
                    label: 'Present',
                    color: const Color(0xFF63C98B),
                  ),
                  DashboardBarSeries(
                    label: 'Working days',
                    color: AppColors.primaryPurple,
                  ),
                ],
              ),
              const SizedBox(height: 6),
              if (isLoading)
                const _InlineLoadingState()
              else if (available == null || available.months.isEmpty)
                const _EmptyChartState(
                  message: 'Attendance records are not available yet.',
                )
              else
                DashboardGroupedBarChart(
                  groups: [
                    for (var month = 1; month <= 12; month++)
                      _attendanceChartGroup(available, month),
                  ],
                  series: const [
                    DashboardBarSeries(
                      label: 'Present',
                      color: Color(0xFF63C98B),
                    ),
                    DashboardBarSeries(
                      label: 'Working days',
                      color: AppColors.primaryPurple,
                    ),
                  ],
                ),
              const SizedBox(height: 18),
              const _ChartTitle(
                title: 'Attendance distribution',
                subtitle: 'Year-to-date days by recorded status',
              ),
              const SizedBox(height: 8),
              if (isLoading)
                const _InlineLoadingState()
              else
                DashboardDonutChart(
                  centerLabel: 'working days',
                  centerValue: available?.workingDays.toString() ?? '—',
                  emptyMessage: 'No attendance distribution is available.',
                  segments: [
                    if (available != null) ...[
                      DashboardDonutSegment(
                        label: 'Present',
                        value: available.presentDays.toDouble(),
                        color: const Color(0xFF63C98B),
                      ),
                      DashboardDonutSegment(
                        label: 'Leave',
                        value: available.leaveDays.toDouble(),
                        color: const Color(0xFF8A78D6),
                      ),
                      DashboardDonutSegment(
                        label: 'Half day',
                        value: available.halfDays.toDouble(),
                        color: const Color(0xFFE9B85C),
                      ),
                      DashboardDonutSegment(
                        label: 'LWP',
                        value: available.lwpDays.toDouble(),
                        color: const Color(0xFFE47777),
                      ),
                    ],
                  ],
                ),
              const SizedBox(height: 20),
              Row(
                children: [
                  const Expanded(
                    child: _ChartTitle(
                      title: 'Monthly breakdown',
                      subtitle: 'Select a month to view attendance',
                    ),
                  ),
                  DropdownButton<int>(
                    value: _selectedMonth,
                    dropdownColor: AppColors.darkSurface,
                    style: const TextStyle(
                      color: AppColors.white,
                      fontSize: 12,
                    ),
                    underline: const SizedBox.shrink(),
                    items: [
                      for (var month = 1; month <= 12; month++)
                        DropdownMenuItem(
                          value: month,
                          child: Text(
                            MaterialLocalizations.of(
                              context,
                            ).formatMonthYear(DateTime(year, month)),
                          ),
                        ),
                    ],
                    onChanged: (month) {
                      if (month != null) {
                        setState(() => _selectedMonth = month);
                      }
                    },
                  ),
                ],
              ),
              const SizedBox(height: 10),
              if (isLoading)
                const _InlineLoadingState()
              else if (selectedMonth == null)
                const _EmptyChartState(
                  message: 'No attendance records for the selected month.',
                )
              else
                _MonthlyAttendanceBreakdown(summary: selectedMonth),
            ],
          ),
        ),
      ],
    );
  }

  String _attendancePercent(AnnualAttendanceSummary? attendance, int? days) {
    if (attendance == null || days == null) return 'No records';
    final percentage = attendance.percentageFor(days);
    return percentage == null ? '—' : '${percentage.toStringAsFixed(0)}%';
  }

  DashboardBarGroup _attendanceChartGroup(
    AnnualAttendanceSummary attendance,
    int month,
  ) {
    MonthlyAttendanceSummary? summary;
    for (final candidate in attendance.months) {
      if (candidate.month == month) {
        summary = candidate;
        break;
      }
    }

    return DashboardBarGroup(
      label: _monthAbbreviation(month),
      values: [
        summary?.presentDays.toDouble(),
        summary?.workingDays.toDouble(),
      ],
    );
  }

  Widget _buildKpiGrid(List<_DashboardKpi> metrics) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth >= 560 ? 3 : 2;
        final cardWidth =
            (constraints.maxWidth - ((columns - 1) * 9)) / columns;
        return Wrap(
          spacing: 9,
          runSpacing: 9,
          children: [
            for (final metric in metrics)
              SizedBox(
                width: cardWidth,
                child: _AnalyticsKpiCard(metric: metric),
              ),
          ],
        );
      },
    );
  }

  Widget _buildExpenseSummary(
    ExpenseSummary? expenses, {
    required bool isLoading,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _SectionTitle(
          title: 'Expense Summary',
          subtitle: 'Submitted employee expense claims',
        ),
        const SizedBox(height: 12),
        _DashboardSectionCard(
          child: isLoading
              ? const _InlineLoadingState()
              : expenses == null
              ? const _UnavailableDataState(
                  icon: Icons.receipt_long_outlined,
                  message:
                      'Expense records are not connected yet. Submitted '
                      'claims will appear here when available.',
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _buildKpiGrid([
                      _DashboardKpi(
                        label: 'Advance in hand',
                        value: _formatCurrency(expenses.advanceInHand),
                        note: 'Advance already given',
                        icon: Icons.account_balance_wallet_outlined,
                        color: const Color(0xFF64B5F6),
                      ),
                      _DashboardKpi(
                        label: 'This month',
                        value: _formatCurrency(expenses.monthToDateAmount),
                        note: 'Submitted amount',
                        icon: Icons.payments_outlined,
                        color: AppColors.primaryPurple,
                      ),
                      _DashboardKpi(
                        label: 'This year',
                        value: _formatCurrency(expenses.yearToDateAmount),
                        note: 'Submitted amount',
                        icon: Icons.account_balance_wallet_outlined,
                        color: AppColors.primaryPurple,
                      ),
                      _DashboardKpi(
                        label: 'Total claims',
                        value: expenses.claimsSubmitted.toString(),
                        note: 'Submitted',
                        icon: Icons.receipt_long_outlined,
                        color: AppColors.primaryPurple,
                      ),
                      _DashboardKpi(
                        label: 'Approved',
                        value: expenses.approvedClaims.toString(),
                        note: 'Claims',
                        icon: Icons.check_circle_outline_rounded,
                        color: const Color(0xFF63C98B),
                      ),
                      _DashboardKpi(
                        label: 'Pending',
                        value: expenses.pendingClaims.toString(),
                        note: 'Claims',
                        icon: Icons.hourglass_bottom_rounded,
                        color: const Color(0xFFE9B85C),
                      ),
                      _DashboardKpi(
                        label: 'Rejected',
                        value: expenses.rejectedClaims.toString(),
                        note: 'Claims',
                        icon: Icons.cancel_outlined,
                        color: const Color(0xFFE47777),
                      ),
                    ]),
                    const SizedBox(height: 22),
                    const _ChartTitle(
                      title: 'Monthly expense trend',
                      subtitle: 'Submitted amount · PKR',
                    ),
                    const SizedBox(height: 8),
                    if (expenses.months.isEmpty)
                      const _EmptyChartState(
                        message: 'No monthly expense records are available.',
                      )
                    else
                      DashboardGroupedBarChart(
                        groups: [
                          for (var month = 1; month <= 12; month++)
                            DashboardBarGroup(
                              label: _monthAbbreviation(month),
                              values: [
                                _expenseForMonth(expenses.months, month),
                              ],
                            ),
                        ],
                        series: const [
                          DashboardBarSeries(
                            label: 'Expense amount',
                            color: AppColors.primaryPurple,
                          ),
                        ],
                        formatAxisValue: _formatCompactCurrency,
                      ),
                    const SizedBox(height: 18),
                    const _ChartTitle(
                      title: 'Claim status',
                      subtitle: 'Recorded claims by current status',
                    ),
                    const SizedBox(height: 6),
                    DashboardDonutChart(
                      centerLabel: 'claims',
                      centerValue: expenses.claimsSubmitted.toString(),
                      emptyMessage: 'Claim status data is not available yet.',
                      segments: [
                        DashboardDonutSegment(
                          label: 'Approved',
                          value: expenses.approvedClaims.toDouble(),
                          color: const Color(0xFF63C98B),
                        ),
                        DashboardDonutSegment(
                          label: 'Pending',
                          value: expenses.pendingClaims.toDouble(),
                          color: const Color(0xFFE9B85C),
                        ),
                        DashboardDonutSegment(
                          label: 'Rejected',
                          value: expenses.rejectedClaims.toDouble(),
                          color: const Color(0xFFE47777),
                        ),
                      ],
                    ),
                    if (expenses.categories.isNotEmpty) ...[
                      const SizedBox(height: 14),
                      const _ChartTitle(
                        title: 'Expense categories',
                        subtitle: 'Recorded amounts by category',
                      ),
                      const SizedBox(height: 6),
                      DashboardDonutChart(
                        centerLabel: 'categories',
                        centerValue: expenses.categories.length.toString(),
                        segments: [
                          for (var i = 0; i < expenses.categories.length; i++)
                            DashboardDonutSegment(
                              label: expenses.categories[i].category,
                              value: expenses.categories[i].amount,
                              color:
                                  _analyticsPalette[i %
                                      _analyticsPalette.length],
                            ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 14),
                    const _ChartTitle(
                      title: 'Recent expense claims',
                      subtitle: 'Latest submitted claims',
                    ),
                    const SizedBox(height: 6),
                    if (expenses.recentClaims.isEmpty)
                      const _EmptyChartState(
                        message: 'No recent expense claims are available.',
                      )
                    else ...[
                      for (final claim in expenses.recentClaims.take(
                        _showAllClaims ? expenses.recentClaims.length : 4,
                      ))
                        _RecentExpenseClaimTile(claim: claim),
                      if (expenses.recentClaims.length > 4)
                        Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton(
                            onPressed: () => setState(
                              () => _showAllClaims = !_showAllClaims,
                            ),
                            child: Text(
                              _showAllClaims ? 'Show less' : 'Show more',
                            ),
                          ),
                        ),
                    ],
                  ],
                ),
        ),
      ],
    );
  }

  Widget _buildDailyReportSummary(
    DailyReportSummary? reports, {
    required bool isLoading,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _SectionTitle(
          title: 'Daily Reports',
          subtitle: 'Your submitted work updates',
        ),
        const SizedBox(height: 12),
        _DashboardSectionCard(
          child: isLoading
              ? const _InlineLoadingState()
              : reports == null
              ? _UnavailableDataState(
                  icon: Icons.description_outlined,
                  message:
                      'Daily report records are not connected yet. Your '
                      'submissions will appear here when available.',
                  action: FilledButton.icon(
                    onPressed: widget.onDailyReportTap,
                    icon: const Icon(Icons.add_rounded),
                    label: const Text('Submit Daily Report'),
                  ),
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: widget.onDailyReportTap,
                        icon: const Icon(Icons.add_rounded),
                        label: const Text('Submit Daily Report'),
                      ),
                    ),
                    const SizedBox(height: 14),
                    _buildKpiGrid([
                      _DashboardKpi(
                        label: 'This month',
                        value: reports.reportsThisMonth.toString(),
                        note: 'Reports submitted',
                        icon: Icons.today_outlined,
                        color: AppColors.primaryPurple,
                      ),
                      _DashboardKpi(
                        label: 'This year',
                        value: reports.reportsThisYear.toString(),
                        note: 'Reports submitted',
                        icon: Icons.calendar_month_outlined,
                        color: AppColors.primaryPurple,
                      ),
                      if (reports.submittedReports != null)
                        _DashboardKpi(
                          label: 'Submitted',
                          value: reports.submittedReports.toString(),
                          note: 'Reports',
                          icon: Icons.send_outlined,
                          color: const Color(0xFF63C98B),
                        ),
                      if (reports.pendingReports != null)
                        _DashboardKpi(
                          label: 'Pending',
                          value: reports.pendingReports.toString(),
                          note: 'For review',
                          icon: Icons.hourglass_bottom_rounded,
                          color: const Color(0xFFE9B85C),
                        ),
                      if (reports.reviewedReports != null)
                        _DashboardKpi(
                          label: 'Reviewed',
                          value: reports.reviewedReports.toString(),
                          note: 'Reports',
                          icon: Icons.fact_check_outlined,
                          color: const Color(0xFF8A78D6),
                        ),
                    ]),
                    const SizedBox(height: 20),
                    const _ChartTitle(
                      title: 'Weekly report activity',
                      subtitle: 'Submitted reports by day',
                    ),
                    const SizedBox(height: 8),
                    if (reports.weeklyActivity.isEmpty)
                      const _EmptyChartState(
                        message: 'No weekly report activity is available.',
                      )
                    else
                      DashboardGroupedBarChart(
                        groups: [
                          for (final activity in _sortedWeeklyActivity(
                            reports.weeklyActivity,
                          ))
                            DashboardBarGroup(
                              label: _weekdayAbbreviation(activity.date),
                              values: [activity.reportCount.toDouble()],
                            ),
                        ],
                        series: const [
                          DashboardBarSeries(
                            label: 'Reports',
                            color: AppColors.primaryPurple,
                          ),
                        ],
                      ),
                    const SizedBox(height: 18),
                    Row(
                      children: [
                        const Expanded(
                          child: _ChartTitle(
                            title: 'Recent report timeline',
                            subtitle: 'Latest submissions',
                          ),
                        ),
                        TextButton.icon(
                          onPressed: widget.onDailyReportTap,
                          icon: const Icon(Icons.add_rounded, size: 18),
                          label: const Text('Submit'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    if (reports.recentReports.isEmpty)
                      const _EmptyChartState(
                        message: 'No submitted reports are available.',
                      )
                    else ...[
                      for (final report in reports.recentReports.take(
                        _showAllReports ? reports.recentReports.length : 3,
                      ))
                        _RecentReportTile(report: report),
                      if (reports.recentReports.length > 3)
                        Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton(
                            onPressed: () => setState(
                              () => _showAllReports = !_showAllReports,
                            ),
                            child: Text(
                              _showAllReports ? 'Show less' : 'Show more',
                            ),
                          ),
                        ),
                    ],
                  ],
                ),
        ),
      ],
    );
  }

  double? _expenseForMonth(List<MonthlyExpenseSummary> months, int month) {
    for (final summary in months) {
      if (summary.month == month) return summary.amount;
    }
    return null;
  }

  List<DailyReportDayActivity> _sortedWeeklyActivity(
    List<DailyReportDayActivity> activity,
  ) {
    return [...activity]..sort((a, b) => a.date.compareTo(b.date));
  }

  String _weekdayAbbreviation(DateTime date) =>
      const ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'][date.weekday - 1];

  void _showLocationAttribution(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Location data attribution'),
        content: const Text(
          'Location names use OpenStreetMap data.\n\n'
          '© OpenStreetMap contributors\n'
          'Licensed under the Open Database License (ODbL).\n'
          'openstreetmap.org/copyright',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }
}

const _analyticsPalette = [
  AppColors.primaryPurple,
  Color(0xFF63C98B),
  Color(0xFFE9B85C),
  Color(0xFF8A78D6),
  Color(0xFF54B6D1),
  Color(0xFFE47777),
];

String _monthAbbreviation(int month) => const [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
][month - 1];

String _formatCompactCurrency(double amount) {
  if (amount.abs() >= 1000000) {
    return '${(amount / 1000000).toStringAsFixed(1)}m';
  }
  if (amount.abs() >= 1000) {
    return '${(amount / 1000).toStringAsFixed(0)}k';
  }
  return amount.toStringAsFixed(0);
}

DateTime _pakistanTime(DateTime timestamp) =>
    timestamp.toUtc().add(const Duration(hours: 5));

class _LocationDetail extends StatelessWidget {
  const _LocationDetail({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 5),
      child: Text(
        '$label: $value',
        style: TextStyle(
          color: AppColors.white.withValues(alpha: 0.72),
          fontSize: 12,
        ),
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({required this.title, required this.subtitle});

  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(
            color: AppColors.white,
            fontSize: 19,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          subtitle,
          style: TextStyle(
            color: AppColors.white.withValues(alpha: 0.58),
            fontSize: 12,
          ),
        ),
      ],
    );
  }
}

class _SectionHeading extends StatelessWidget {
  const _SectionHeading({
    required this.title,
    required this.icon,
    this.onInfoTap,
  });

  final String title;
  final IconData icon;
  final VoidCallback? onInfoTap;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 19, color: AppColors.primaryPurple),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            title,
            style: const TextStyle(
              color: AppColors.white,
              fontSize: 15,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        if (onInfoTap != null)
          IconButton(
            onPressed: onInfoTap,
            tooltip: 'Location data attribution',
            icon: const Icon(
              Icons.info_outline_rounded,
              size: 18,
              color: AppColors.primaryPurple,
            ),
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
          ),
      ],
    );
  }
}

class _DashboardSectionCard extends StatelessWidget {
  const _DashboardSectionCard({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Card(
      color: AppColors.darkSurface.withValues(alpha: 0.96),
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: AppColors.white.withValues(alpha: 0.1)),
      ),
      child: Padding(padding: const EdgeInsets.all(16), child: child),
    );
  }
}

class _DashboardKpi {
  const _DashboardKpi({
    required this.label,
    required this.value,
    required this.note,
    required this.icon,
    required this.color,
  });

  final String label;
  final String value;
  final String note;
  final IconData icon;
  final Color color;
}

class _AnalyticsKpiCard extends StatelessWidget {
  const _AnalyticsKpiCard({required this.metric});

  final _DashboardKpi metric;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minHeight: 94),
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: AppColors.black.withValues(alpha: 0.27),
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: metric.color.withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(metric.icon, size: 15, color: metric.color),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  metric.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: AppColors.white.withValues(alpha: 0.72),
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            metric.value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: AppColors.white,
              fontSize: 18,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            metric.note,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: AppColors.white.withValues(alpha: 0.5),
              fontSize: 9,
            ),
          ),
        ],
      ),
    );
  }
}

class _ChartTitle extends StatelessWidget {
  const _ChartTitle({required this.title, required this.subtitle});

  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(
            color: AppColors.white,
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          subtitle,
          style: TextStyle(
            color: AppColors.white.withValues(alpha: 0.52),
            fontSize: 10,
          ),
        ),
      ],
    );
  }
}

class _ChartLegend extends StatelessWidget {
  const _ChartLegend({required this.series});

  final List<DashboardBarSeries> series;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 14,
      runSpacing: 6,
      children: [
        for (final item in series)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: item.color,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(width: 6),
              Text(
                item.label,
                style: TextStyle(
                  color: AppColors.white.withValues(alpha: 0.68),
                  fontSize: 10,
                ),
              ),
            ],
          ),
      ],
    );
  }
}

class _MonthlyAttendanceBreakdown extends StatefulWidget {
  const _MonthlyAttendanceBreakdown({required this.summary});

  final MonthlyAttendanceSummary summary;

  @override
  State<_MonthlyAttendanceBreakdown> createState() =>
      _MonthlyAttendanceBreakdownState();
}

class _MonthlyAttendanceBreakdownState
    extends State<_MonthlyAttendanceBreakdown> {
  static const _previewCount = 4;
  bool _showAll = false;

  MonthlyAttendanceSummary get summary => widget.summary;

  @override
  void didUpdateWidget(covariant _MonthlyAttendanceBreakdown oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.summary.month != widget.summary.month) {
      _showAll = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final records = [...summary.records]
      ..sort((left, right) => right.date.compareTo(left.date));
    final visible = _showAll ? records : records.take(_previewCount);
    return Column(
      children: [
        _BreakdownRow(
          label: 'Working days',
          value: summary.workingDays,
          percentage: summary.workingDays > 0 ? 100 : null,
        ),
        _BreakdownRow(
          label: 'Present',
          value: summary.presentDays,
          percentage: summary.presentPercentage,
        ),
        _BreakdownRow(
          label: 'Leave days',
          value: summary.leaveDays,
          percentage: _percentage(summary.leaveDays),
        ),
        _BreakdownRow(
          label: 'Half days',
          value: summary.halfDays,
          percentage: _percentage(summary.halfDays),
        ),
        _BreakdownRow(
          label: 'LWP days',
          value: summary.lwpDays,
          percentage: _percentage(summary.lwpDays),
        ),
        const Divider(height: 24, color: Color(0x24FFFFFF)),
        Align(
          alignment: Alignment.centerLeft,
          child: Text(
            'Attendance history',
            style: TextStyle(
              color: AppColors.white.withValues(alpha: 0.84),
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        if (records.isEmpty)
          const _EmptyChartState(
            message:
                'Daily attendance records are not available for this month.',
          )
        else ...[
          for (final record in visible) _AttendanceHistoryTile(record: record),
          if (records.length > _previewCount)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: () => setState(() => _showAll = !_showAll),
                child: Text(_showAll ? 'Show less' : 'Show more'),
              ),
            ),
        ],
      ],
    );
  }

  double? _percentage(int days) =>
      summary.workingDays > 0 ? days * 100 / summary.workingDays : null;
}

class _AttendanceHistoryTile extends StatelessWidget {
  const _AttendanceHistoryTile({required this.record});

  final AttendanceHistoryRecord record;

  @override
  Widget build(BuildContext context) {
    final date = MaterialLocalizations.of(context).formatShortDate(record.date);
    final checkIn = record.checkInAt == null
        ? null
        : TimeOfDay.fromDateTime(
            _pakistanTime(record.checkInAt!),
          ).format(context);
    final checkOut = record.checkOutAt == null
        ? null
        : TimeOfDay.fromDateTime(
            _pakistanTime(record.checkOutAt!),
          ).format(context);
    final hours = [
      if (checkIn != null) 'In $checkIn',
      if (checkOut != null) 'Out $checkOut',
    ].join(' · ');

    return ListTile(
      contentPadding: EdgeInsets.zero,
      dense: true,
      title: Text(
        date,
        style: const TextStyle(color: AppColors.white, fontSize: 12),
      ),
      subtitle: hours.isEmpty
          ? null
          : Text(
              hours,
              style: TextStyle(
                color: AppColors.white.withValues(alpha: 0.54),
                fontSize: 10,
              ),
            ),
      trailing: Text(
        record.status.label,
        style: TextStyle(
          color: AppColors.white.withValues(alpha: 0.74),
          fontSize: 10,
        ),
      ),
    );
  }
}

class _BreakdownRow extends StatelessWidget {
  const _BreakdownRow({
    required this.label,
    required this.value,
    this.percentage,
  });

  final String label;
  final int value;
  final double? percentage;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                color: AppColors.white.withValues(alpha: 0.7),
                fontSize: 12,
              ),
            ),
          ),
          Text(
            '$value days'
            '${percentage == null ? '' : ' · ${percentage!.toStringAsFixed(0)}%'}',
            style: const TextStyle(
              color: AppColors.white,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _RecentReportTile extends StatelessWidget {
  const _RecentReportTile({required this.report});

  final DailyReportItem report;

  @override
  Widget build(BuildContext context) {
    final date = MaterialLocalizations.of(
      context,
    ).formatShortDate(_pakistanTime(report.submittedAt));
    return ListTile(
      contentPadding: EdgeInsets.zero,
      dense: true,
      leading: const Icon(
        Icons.description_outlined,
        color: AppColors.primaryPurple,
      ),
      title: Text(
        report.title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(color: AppColors.white, fontSize: 12),
      ),
      subtitle: Text(
        date,
        style: TextStyle(
          color: AppColors.white.withValues(alpha: 0.56),
          fontSize: 10,
        ),
      ),
      trailing: report.status == null
          ? null
          : Text(
              report.status!,
              style: TextStyle(
                color: AppColors.white.withValues(alpha: 0.66),
                fontSize: 10,
              ),
            ),
    );
  }
}

class _RecentExpenseClaimTile extends StatelessWidget {
  const _RecentExpenseClaimTile({required this.claim});

  final ExpenseClaimSummary claim;

  @override
  Widget build(BuildContext context) {
    final date = MaterialLocalizations.of(
      context,
    ).formatShortDate(_pakistanTime(claim.submittedAt));
    final color = switch (claim.status) {
      ExpenseClaimStatus.approved => const Color(0xFF63C98B),
      ExpenseClaimStatus.pending => const Color(0xFFE9B85C),
      ExpenseClaimStatus.rejected => const Color(0xFFE47777),
    };
    return ListTile(
      contentPadding: EdgeInsets.zero,
      dense: true,
      leading: Container(
        width: 34,
        height: 34,
        decoration: BoxDecoration(
          color: AppColors.primaryPurple.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(10),
        ),
        child: const Icon(
          Icons.receipt_long_outlined,
          size: 17,
          color: AppColors.primaryPurple,
        ),
      ),
      title: Text(
        claim.title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
          color: AppColors.white,
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
      ),
      subtitle: Text(
        [
          if (claim.category != null) claim.category!,
          date,
          if (claim.advanceApplied > 0)
            'Advance PKR ${claim.advanceApplied.toStringAsFixed(2)}'
                ' · payable PKR ${claim.payableAmount.toStringAsFixed(2)}',
        ].join(' · '),
        style: TextStyle(
          color: AppColors.white.withValues(alpha: 0.54),
          fontSize: 10,
        ),
      ),
      trailing: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(
            _formatCurrency(claim.amount),
            style: const TextStyle(
              color: AppColors.white,
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
          ),
          Text(claim.status.label, style: TextStyle(color: color, fontSize: 9)),
        ],
      ),
    );
  }
}

class _UnavailableDataState extends StatelessWidget {
  const _UnavailableDataState({
    required this.icon,
    required this.message,
    this.action,
  });

  final IconData icon;
  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 20, color: AppColors.primaryPurple),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                message,
                style: TextStyle(
                  color: AppColors.white.withValues(alpha: 0.68),
                  fontSize: 12,
                  height: 1.45,
                ),
              ),
            ),
          ],
        ),
        if (action != null) ...[const SizedBox(height: 12), action!],
      ],
    );
  }
}

class _EmptyChartState extends StatelessWidget {
  const _EmptyChartState({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Center(
        child: Text(
          message,
          textAlign: TextAlign.center,
          style: TextStyle(
            color: AppColors.white.withValues(alpha: 0.56),
            fontSize: 11,
          ),
        ),
      ),
    );
  }
}

class _InlineLoadingState extends StatelessWidget {
  const _InlineLoadingState();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.symmetric(vertical: 18),
      child: Center(
        child: SizedBox(
          height: 20,
          width: 20,
          child: CircularProgressIndicator(
            strokeWidth: 2,
            color: AppColors.primaryPurple,
          ),
        ),
      ),
    );
  }
}

class _DataErrorCard extends StatelessWidget {
  const _DataErrorCard({required this.error});

  final Object? error;

  @override
  Widget build(BuildContext context) {
    return _DashboardSectionCard(
      child: Text(
        'Could not load employee activity data: $error',
        style: const TextStyle(color: Color(0xFFE47777), fontSize: 12),
      ),
    );
  }
}

class _HomeIconItem {
  const _HomeIconItem({
    required this.id,
    required this.icon,
    required this.label,
  });

  final String id;
  final IconData icon;
  final String label;
}

class _HomeIconGrid extends StatelessWidget {
  const _HomeIconGrid({
    required this.items,
    required this.selectedId,
    required this.onSelected,
  });

  final List<_HomeIconItem> items;
  final String? selectedId;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: items.length,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        mainAxisSpacing: 10,
        crossAxisSpacing: 8,
        childAspectRatio: 0.82,
      ),
      itemBuilder: (context, index) {
        final item = items[index];
        final selected = item.id == selectedId;
        return InkWell(
          onTap: () => onSelected(item.id),
          borderRadius: BorderRadius.circular(16),
          child: Column(
            children: [
              Container(
                width: 58,
                height: 58,
                decoration: BoxDecoration(
                  color: AppColors.primaryPurple.withValues(
                    alpha: selected ? 0.34 : 0.18,
                  ),
                  borderRadius: BorderRadius.circular(18),
                  border: selected
                      ? Border.all(color: AppColors.primaryPurple)
                      : null,
                ),
                child: Icon(item.icon, color: AppColors.primaryPurple, size: 28),
              ),
              const SizedBox(height: 8),
              Expanded(
                child: Text(
                  item.label,
                  textAlign: TextAlign.center,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: AppColors.white,
                    fontSize: 12,
                    height: 1.2,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

String _formatCurrency(double amount) => 'PKR ${amount.toStringAsFixed(0)}';
