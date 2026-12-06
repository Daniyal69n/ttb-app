import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';

class DashboardBarSeries {
  const DashboardBarSeries({required this.label, required this.color});

  final String label;
  final Color color;
}

class DashboardBarGroup {
  const DashboardBarGroup({required this.label, required this.values});

  final String label;
  final List<double?> values;
}

class DashboardGroupedBarChart extends StatelessWidget {
  const DashboardGroupedBarChart({
    super.key,
    required this.groups,
    required this.series,
    this.height = 210,
    this.formatAxisValue,
  });

  final List<DashboardBarGroup> groups;
  final List<DashboardBarSeries> series;
  final double height;
  final String Function(double value)? formatAxisValue;

  @override
  Widget build(BuildContext context) {
    final values = [
      for (final group in groups)
        for (final value in group.values)
          if (value != null && value > 0) value,
    ];
    final largestValue = values.fold<double>(
      0,
      (largest, value) => math.max(largest, value),
    );
    final maxY = largestValue == 0 ? 1.0 : largestValue * 1.15;
    final interval = maxY / 3;

    return SizedBox(
      height: height,
      child: BarChart(
        BarChartData(
          minY: 0,
          maxY: maxY,
          alignment: BarChartAlignment.spaceAround,
          groupsSpace: 8,
          barGroups: [
            for (var index = 0; index < groups.length; index++)
              BarChartGroupData(
                x: index,
                barsSpace: 3,
                barRods: [
                  for (
                    var seriesIndex = 0;
                    seriesIndex < series.length;
                    seriesIndex++
                  )
                    if (seriesIndex < groups[index].values.length)
                      BarChartRodData(
                        toY: math.max(
                          0,
                          groups[index].values[seriesIndex] ?? 0,
                        ),
                        color: series[seriesIndex].color,
                        width: series.length > 1 ? 7 : 12,
                        borderRadius: const BorderRadius.vertical(
                          top: Radius.circular(4),
                        ),
                      ),
                ],
              ),
          ],
          titlesData: FlTitlesData(
            topTitles: const AxisTitles(
              sideTitles: SideTitles(showTitles: false),
            ),
            rightTitles: const AxisTitles(
              sideTitles: SideTitles(showTitles: false),
            ),
            leftTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 36,
                interval: interval,
                getTitlesWidget: (value, meta) {
                  final text =
                      formatAxisValue?.call(value) ?? value.toStringAsFixed(0);
                  return SideTitleWidget(
                    meta: meta,
                    space: 6,
                    child: Text(
                      text,
                      style: TextStyle(
                        color: AppColors.white.withValues(alpha: 0.54),
                        fontSize: 9,
                      ),
                    ),
                  );
                },
              ),
            ),
            bottomTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 26,
                interval: 1,
                getTitlesWidget: (value, meta) {
                  final index = value.round();
                  if (index < 0 ||
                      index >= groups.length ||
                      (value - index).abs() > 0.01) {
                    return const SizedBox.shrink();
                  }
                  return SideTitleWidget(
                    meta: meta,
                    space: 5,
                    child: Text(
                      groups[index].label,
                      style: TextStyle(
                        color: AppColors.white.withValues(alpha: 0.62),
                        fontSize: 9,
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
          gridData: FlGridData(
            show: true,
            drawVerticalLine: false,
            horizontalInterval: interval,
            getDrawingHorizontalLine: (_) => FlLine(
              color: AppColors.white.withValues(alpha: 0.08),
              strokeWidth: 0.8,
            ),
          ),
          borderData: FlBorderData(show: false),
          barTouchData: BarTouchData(enabled: true),
        ),
        duration: const Duration(milliseconds: 350),
        curve: Curves.easeOutCubic,
      ),
    );
  }
}

class DashboardDonutSegment {
  const DashboardDonutSegment({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final double value;
  final Color color;
}

class DashboardDonutChart extends StatelessWidget {
  const DashboardDonutChart({
    super.key,
    required this.segments,
    required this.centerLabel,
    required this.centerValue,
    this.emptyMessage = 'No chart data is available.',
  });

  final List<DashboardDonutSegment> segments;
  final String centerLabel;
  final String centerValue;
  final String emptyMessage;

  @override
  Widget build(BuildContext context) {
    final visibleSegments = segments
        .where((segment) => segment.value > 0)
        .toList();
    final total = visibleSegments.fold<double>(
      0,
      (sum, segment) => sum + segment.value,
    );

    if (total <= 0) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 18),
        child: Center(
          child: Text(
            emptyMessage,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: AppColors.white.withValues(alpha: 0.58),
              fontSize: 11,
            ),
          ),
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final chart = SizedBox(
          height: 150,
          width: 150,
          child: Stack(
            alignment: Alignment.center,
            children: [
              PieChart(
                PieChartData(
                  sections: [
                    for (final segment in visibleSegments)
                      PieChartSectionData(
                        value: segment.value,
                        color: segment.color,
                        radius: 54,
                        showTitle: false,
                        borderSide: BorderSide(
                          color: AppColors.darkSurface,
                          width: 2,
                        ),
                      ),
                  ],
                  centerSpaceRadius: 39,
                  centerSpaceColor: AppColors.darkSurface,
                  sectionsSpace: 1,
                  startDegreeOffset: -90,
                  borderData: FlBorderData(show: false),
                ),
                duration: const Duration(milliseconds: 400),
                curve: Curves.easeOutCubic,
              ),
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    centerValue,
                    style: const TextStyle(
                      color: AppColors.white,
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    centerLabel,
                    style: TextStyle(
                      color: AppColors.white.withValues(alpha: 0.58),
                      fontSize: 9,
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
        final legend = Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final segment in visibleSegments)
              _DonutLegendRow(
                segment: segment,
                percent: segment.value * 100 / total,
              ),
          ],
        );

        if (constraints.maxWidth < 390) {
          return Column(children: [chart, const SizedBox(height: 8), legend]);
        }

        return Row(
          children: [
            chart,
            const SizedBox(width: 14),
            Expanded(child: legend),
          ],
        );
      },
    );
  }
}

class _DonutLegendRow extends StatelessWidget {
  const _DonutLegendRow({required this.segment, required this.percent});

  final DashboardDonutSegment segment;
  final double percent;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(
              color: segment.color,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              segment.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: AppColors.white.withValues(alpha: 0.76),
                fontSize: 10,
              ),
            ),
          ),
          const SizedBox(width: 6),
          Text(
            '${segment.value.toStringAsFixed(0)} · '
            '${percent.toStringAsFixed(0)}%',
            style: TextStyle(
              color: AppColors.white.withValues(alpha: 0.66),
              fontSize: 9,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}
