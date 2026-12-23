import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/widgets/app_screen_header.dart';
import '../../../core/database/database_provider.dart';
import '../../analytics/data/store_analytics_providers.dart';
import '../../analytics/data/store_analytics_repository.dart';

enum _ReportPeriod { week, month, year }

class ReportsScreen extends ConsumerStatefulWidget {
  const ReportsScreen({super.key});

  @override
  ConsumerState<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends ConsumerState<ReportsScreen> {
  _ReportPeriod _period = _ReportPeriod.week;
  int _selectedBucket = 6;

  int get _days => switch (_period) {
    _ReportPeriod.week => 7,
    _ReportPeriod.month => 30,
    _ReportPeriod.year => 365,
  };

  @override
  Widget build(BuildContext context) {
    final storeId = ref.watch(storeBootstrapProvider).asData?.value;
    if (storeId == null) {
      return const Center(child: CircularProgressIndicator());
    }
    final report = ref.watch(
      storeAnalyticsProvider((storeId: storeId, days: _days)),
    );
    return report.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, _) =>
          Center(child: Text('Could not load reports: $error')),
      data: (data) => _ReportContent(
        data: data,
        period: _period,
        selectedBucket: _selectedBucket.clamp(0, data.trend.length - 1).toInt(),
        onPeriodChanged: (period) => setState(() {
          _period = period;
          _selectedBucket = 0;
        }),
        onBucketSelected: (index) => setState(() => _selectedBucket = index),
      ),
    );
  }
}

class _ReportContent extends StatelessWidget {
  const _ReportContent({
    required this.data,
    required this.period,
    required this.selectedBucket,
    required this.onPeriodChanged,
    required this.onBucketSelected,
  });
  final StoreAnalyticsSnapshot data;
  final _ReportPeriod period;
  final int selectedBucket;
  final ValueChanged<_ReportPeriod> onPeriodChanged;
  final ValueChanged<int> onBucketSelected;
  static final _money = NumberFormat.currency(locale: 'en_IN', symbol: '₹');

  @override
  Widget build(BuildContext context) {
    final selected = data.trend[selectedBucket];
    return SingleChildScrollView(
      padding: const EdgeInsets.all(28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AppScreenHeader(
            title: 'Reports',
            subtitle: 'Sales and product performance from your local records.',
            icon: Icons.bar_chart_outlined,
          ),
          const SizedBox(height: 22),
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Sales performance',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                ),
              ),
              SegmentedButton<_ReportPeriod>(
                segments: const [
                  ButtonSegment(
                    value: _ReportPeriod.week,
                    label: Text('7 days'),
                  ),
                  ButtonSegment(
                    value: _ReportPeriod.month,
                    label: Text('30 days'),
                  ),
                  ButtonSegment(
                    value: _ReportPeriod.year,
                    label: Text('12 months'),
                  ),
                ],
                selected: {period},
                onSelectionChanged: (values) => onPeriodChanged(values.first),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 14,
            runSpacing: 14,
            children: [
              _KpiCard(
                label: 'Sales',
                value: _money.format(data.periodSalesPaise / 100),
                icon: Icons.currency_rupee_outlined,
                tone: const Color(0xFF137C5A),
              ),
              _KpiCard(
                label: 'Bills',
                value: NumberFormat.decimalPattern('en_IN')
                    .format(data.periodBillCount),
                icon: Icons.receipt_long_outlined,
                tone: const Color(0xFF356AC3),
              ),
              _KpiCard(
                label: 'Average bill',
                value: _money.format(data.averageBillPaise / 100),
                icon: Icons.shopping_bag_outlined,
                tone: const Color(0xFF8655B4),
              ),
              _KpiCard(
                label: 'Products sold',
                value: '${data.topProducts.length}',
                icon: Icons.inventory_2_outlined,
                tone: const Color(0xFFB26A18),
              ),
            ],
          ),
          const SizedBox(height: 16),
          LayoutBuilder(
            builder: (context, constraints) {
              final chart = _ReportSalesChart(
                buckets: data.trend,
                selectedIndex: selectedBucket,
                onSelected: onBucketSelected,
                selectedAmount: selected.amountPaise,
                selectedLabel: selected.label,
              );
              final payment = _PaymentBreakdown(
                cashPaise: data.cashPaise,
                upiPaise: data.upiPaise,
              );
              return constraints.maxWidth < 980
                  ? Column(
                      children: [chart, const SizedBox(height: 16), payment],
                    )
                  : Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(flex: 7, child: chart),
                        const SizedBox(width: 16),
                        Expanded(flex: 4, child: payment),
                      ],
                    );
            },
          ),
          const SizedBox(height: 16),
          _ProductPerformance(items: data.topProducts),
          const SizedBox(height: 14),
          Text(
            'Reports are calculated from completed sales stored on this device.',
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(color: Colors.black54),
          ),
        ],
      ),
    );
  }
}

class _KpiCard extends StatelessWidget {
  const _KpiCard({
    required this.label,
    required this.value,
    required this.icon,
    required this.tone,
  });
  final String label, value;
  final IconData icon;
  final Color tone;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 230,
    child: Card(
      child: Padding(
        padding: const EdgeInsets.all(17),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: tone.withValues(alpha: .10),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icon, color: tone, size: 21),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: const TextStyle(fontSize: 12, color: Colors.black54),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _ReportSalesChart extends StatelessWidget {
  const _ReportSalesChart({
    required this.buckets,
    required this.selectedIndex,
    required this.onSelected,
    required this.selectedAmount,
    required this.selectedLabel,
  });
  final List<AnalyticsBucket> buckets;
  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final int selectedAmount;
  final String selectedLabel;
  static final _money = NumberFormat.currency(locale: 'en_IN', symbol: '₹');

  @override
  Widget build(BuildContext context) {
    final maxValue = buckets.fold<int>(
      0,
      (max, item) => item.amountPaise > max ? item.amountPaise : max,
    );
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Sales over time',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                Text(
                  selectedLabel,
                  style: const TextStyle(color: Colors.black54, fontSize: 12),
                ),
              ],
            ),
            const SizedBox(height: 5),
            Text(
              _money.format(selectedAmount / 100),
              style: Theme.of(context).textTheme.headlineSmall
                  ?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 18),
            if (maxValue == 0)
              const SizedBox(
                height: 190,
                child: Center(
                  child: Text('No completed sales in this period.'),
                ),
              )
            else
              SizedBox(
                height: 190,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    for (var index = 0; index < buckets.length; index++)
                      Expanded(
                        child: InkWell(
                          onTap: () => onSelected(index),
                          borderRadius: BorderRadius.circular(8),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 3),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.end,
                              children: [
                                Expanded(
                                  child: Align(
                                    alignment: Alignment.bottomCenter,
                                    child: TweenAnimationBuilder<double>(
                                      key: ValueKey(
                                        '${buckets[index].label}-${buckets[index].amountPaise}-$selectedIndex',
                                      ),
                                      tween: Tween(
                                        begin: .02,
                                        end:
                                            (buckets[index].amountPaise /
                                                    maxValue)
                                                .clamp(.04, 1),
                                      ),
                                      duration: const Duration(
                                        milliseconds: 340,
                                      ),
                                      curve: Curves.easeOutCubic,
                                      builder: (context, value, _) =>
                                          FractionallySizedBox(
                                            heightFactor: value,
                                            widthFactor: .68,
                                            child: DecoratedBox(
                                              decoration: BoxDecoration(
                                                color: index == selectedIndex
                                                    ? const Color(0xFF3B82F6)
                                                    : const Color(0xFFDCE8FC),
                                                borderRadius:
                                                    const BorderRadius.vertical(
                                                      top: Radius.circular(6),
                                                    ),
                                              ),
                                            ),
                                          ),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 9),
                                Text(
                                  buckets[index].label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 10,
                                    color: index == selectedIndex
                                        ? const Color(0xFF3B82F6)
                                        : Colors.black54,
                                    fontWeight: index == selectedIndex
                                        ? FontWeight.w700
                                        : FontWeight.normal,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _PaymentBreakdown extends StatelessWidget {
  const _PaymentBreakdown({required this.cashPaise, required this.upiPaise});
  final int cashPaise, upiPaise;

  @override
  Widget build(BuildContext context) {
    final total = cashPaise + upiPaise;
    final cashShare = total == 0 ? 0.0 : cashPaise / total;
    final upiShare = total == 0 ? 0.0 : upiPaise / total;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Payment methods',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            const Text(
              'Sales value by tender type',
              style: TextStyle(fontSize: 12, color: Colors.black54),
            ),
            const SizedBox(height: 22),
            if (total == 0)
              const SizedBox(
                height: 100,
                child: Center(
                  child: Text('No recorded payments in this period.'),
                ),
              )
            else ...[
              ClipRRect(
                borderRadius: BorderRadius.circular(99),
                child: SizedBox(
                  height: 13,
                  child: Row(
                    children: [
                      if (cashPaise > 0)
                        Expanded(
                          flex: (cashShare * 1000).round(),
                          child: const ColoredBox(color: Color(0xFF9EB8EE)),
                        ),
                      if (upiPaise > 0)
                        Expanded(
                          flex: (upiShare * 1000).round(),
                          child: const ColoredBox(color: Color(0xFF3B82F6)),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 22),
              _PaymentLine(
                label: 'Cash',
                amount: cashPaise,
                share: cashShare,
                color: const Color(0xFF9EB8EE),
              ),
              const SizedBox(height: 16),
              _PaymentLine(
                label: 'UPI',
                amount: upiPaise,
                share: upiShare,
                color: const Color(0xFF3B82F6),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _PaymentLine extends StatelessWidget {
  const _PaymentLine({
    required this.label,
    required this.amount,
    required this.share,
    required this.color,
  });
  final String label;
  final int amount;
  final double share;
  final Color color;
  static final _money = NumberFormat.currency(locale: 'en_IN', symbol: '₹');

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Container(
        width: 10,
        height: 10,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      ),
      const SizedBox(width: 8),
      Expanded(child: Text(label, style: const TextStyle(fontSize: 13))),
      Text(
        '${(share * 100).round()}%',
        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
      ),
      const SizedBox(width: 10),
      Text(
        _money.format(amount / 100),
        style: const TextStyle(fontSize: 12, color: Colors.black54),
      ),
    ],
  );
}

class _ProductPerformance extends StatelessWidget {
  const _ProductPerformance({required this.items});
  final List<AnalyticsProduct> items;
  static final _money = NumberFormat.currency(locale: 'en_IN', symbol: '₹');

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Top products', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 15),
          if (items.isEmpty)
            const Text('Product performance will appear after completed sales.')
          else
            for (var index = 0; index < items.length; index++) ...[
              if (index > 0) const Divider(height: 20),
              Row(
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: const Color(0xFFF2F5FA),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      '${index + 1}',
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 12,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          items[index].name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(height: 7),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(99),
                          child: LinearProgressIndicator(
                            value: items.first.quantityBaseUnits == 0
                                ? 0
                                : (items[index].quantityBaseUnits /
                                          items.first.quantityBaseUnits)
                                      .clamp(0, 1),
                            minHeight: 5,
                            backgroundColor: const Color(0xFFEEF1F5),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 14),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        '${items[index].quantity.toStringAsFixed(items[index].unitScale == 1 ? 0 : 2)} ${items[index].unit}',
                        style: const TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 12,
                        ),
                      ),
                      Text(
                        _money.format(items[index].revenuePaise / 100),
                        style: const TextStyle(
                          color: Colors.black54,
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ],
        ],
      ),
    ),
  );
}
