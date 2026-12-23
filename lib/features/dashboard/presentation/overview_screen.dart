import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme.dart';
import '../../../app/widgets/app_screen_header.dart';
import '../../../core/database/database_provider.dart';
import '../../analytics/data/store_analytics_providers.dart';
import '../../analytics/data/store_analytics_repository.dart';

class OverviewScreen extends ConsumerWidget {
  const OverviewScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final storeId = ref.watch(storeBootstrapProvider).asData?.value;
    if (storeId == null) {
      return const Center(child: CircularProgressIndicator());
    }
    final snapshot = ref.watch(
      storeAnalyticsProvider((storeId: storeId, days: 7)),
    );
    return snapshot.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, _) =>
          Center(child: Text('Could not load overview: $error')),
      data: (data) => _OverviewContent(data: data),
    );
  }
}

class _OverviewContent extends StatelessWidget {
  const _OverviewContent({required this.data});
  final StoreAnalyticsSnapshot data;

  static final _money = NumberFormat.currency(locale: 'en_IN', symbol: '₹');

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: const EdgeInsets.all(28),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppScreenHeader(
          title: 'Overview',
          subtitle: 'A quick look at your store activity.',
          icon: Icons.space_dashboard_outlined,
        ),
        const SizedBox(height: 24),
        Wrap(
          spacing: 14,
          runSpacing: 14,
          children: [
            _MetricCard(
              label: 'Sales today',
              value: _money.format(data.todaySalesPaise / 100),
              detail: '${data.todayBillCount} bills',
              icon: Icons.currency_rupee,
              color: const Color(0xFF137C5A),
            ),
            _MetricCard(
              label: 'Average bill',
              value: _money.format(
                (data.todayBillCount == 0
                        ? 0
                        : data.todaySalesPaise ~/ data.todayBillCount) /
                    100,
              ),
              detail: 'Today',
              icon: Icons.receipt_long_outlined,
              color: StoreOxTheme.accent,
            ),
            _MetricCard(
              label: 'Products',
              value: NumberFormat.decimalPattern('en_IN')
                  .format(data.activeProductCount),
              detail: 'Active catalogue',
              icon: Icons.inventory_2_outlined,
              color: const Color(0xFF8655B4),
            ),
            _MetricCard(
              label: 'Out of stock',
              value: '${data.outOfStockCount}',
              detail: 'Tracked products',
              icon: Icons.inventory_outlined,
              color: const Color(0xFFB26A18),
            ),
          ],
        ),
        const SizedBox(height: 18),
        LayoutBuilder(
          builder: (context, constraints) {
            final chart = _SalesTrendCard(
              buckets: data.trend,
              totalPaise: data.trend.fold(
                0,
                (sum, item) => sum + item.amountPaise,
              ),
            );
            final quick = const _QuickActions();
            return constraints.maxWidth < 980
                ? Column(children: [chart, const SizedBox(height: 16), quick])
                : Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(flex: 7, child: chart),
                      const SizedBox(width: 16),
                      Expanded(flex: 4, child: quick),
                    ],
                  );
          },
        ),
        const SizedBox(height: 18),
        LayoutBuilder(
          builder: (context, constraints) {
            final products = _TopProductsCard(items: data.topProducts);
            final recent = _RecentSalesCard(items: data.recentSales);
            return constraints.maxWidth < 980
                ? Column(
                    children: [products, const SizedBox(height: 16), recent],
                  )
                : Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: products),
                      const SizedBox(width: 16),
                      Expanded(child: recent),
                    ],
                  );
          },
        ),
      ],
    ),
  );
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({
    required this.label,
    required this.value,
    required this.detail,
    required this.icon,
    required this.color,
  });
  final String label, value, detail;
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 230,
    child: Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    label,
                    style: const TextStyle(color: Colors.black54),
                  ),
                ),
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: .10),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(icon, size: 19, color: color),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Text(
              value,
              style: Theme.of(context).textTheme.headlineSmall
                  ?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 5),
            Text(
              detail,
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: color),
            ),
          ],
        ),
      ),
    ),
  );
}

class _SalesTrendCard extends StatelessWidget {
  const _SalesTrendCard({required this.buckets, required this.totalPaise});
  final List<AnalyticsBucket> buckets;
  final int totalPaise;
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
                    'Sales trend',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                const Text(
                  'Last 7 days',
                  style: TextStyle(color: Colors.black54, fontSize: 12),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              _money.format(totalPaise / 100),
              style: Theme.of(context).textTheme.headlineSmall
                  ?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 12),
            if (totalPaise == 0)
              const SizedBox(
                height: 160,
                child: Center(child: Text('Completed sales will appear here.')),
              )
            else
              SizedBox(
                height: 166,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    for (var i = 0; i < buckets.length; i++)
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 7),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              Text(
                                '₹${(buckets[i].amountPaise / 100000).toStringAsFixed(1)}k',
                                style: const TextStyle(
                                  fontSize: 10,
                                  color: Colors.black54,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Expanded(
                                child: Align(
                                  alignment: Alignment.bottomCenter,
                                  child: TweenAnimationBuilder<double>(
                                    tween: Tween(
                                      begin: 0,
                                      end: maxValue == 0
                                          ? 0
                                          : buckets[i].amountPaise / maxValue,
                                    ),
                                    duration: Duration(
                                      milliseconds: 350 + i * 35,
                                    ),
                                    curve: Curves.easeOutCubic,
                                    builder: (context, value, _) =>
                                        FractionallySizedBox(
                                          heightFactor: value.clamp(.04, 1),
                                          widthFactor: .72,
                                          child: DecoratedBox(
                                            decoration: BoxDecoration(
                                              color: i == buckets.length - 1
                                                  ? StoreOxTheme.accent
                                                  : const Color(0xFFDCE8FC),
                                              borderRadius:
                                                  const BorderRadius.vertical(
                                                    top: Radius.circular(7),
                                                  ),
                                            ),
                                          ),
                                        ),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                buckets[i].label,
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: Colors.black54,
                                ),
                              ),
                            ],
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

class _QuickActions extends StatelessWidget {
  const _QuickActions();

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Quick actions', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 18),
          _ActionTile(
            icon: Icons.point_of_sale_outlined,
            title: 'Start a sale',
            subtitle: 'Open the checkout counter',
            color: StoreOxTheme.accent,
            onTap: () => context.go('/pos'),
          ),
          const Divider(height: 28),
          _ActionTile(
            icon: Icons.add_box_outlined,
            title: 'Add a product',
            subtitle: 'Update your catalogue',
            color: const Color(0xFF137C5A),
            onTap: () => context.go('/products'),
          ),
          const Divider(height: 28),
          _ActionTile(
            icon: Icons.assessment_outlined,
            title: 'View reports',
            subtitle: 'Review sales performance',
            color: const Color(0xFF8655B4),
            onTap: () => context.go('/reports'),
          ),
        ],
      ),
    ),
  );
}

class _ActionTile extends StatelessWidget {
  const _ActionTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.color,
    required this.onTap,
  });
  final IconData icon;
  final String title, subtitle;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(12),
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: color.withValues(alpha: .10),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: color, size: 21),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 3),
                Text(
                  subtitle,
                  style: const TextStyle(fontSize: 12, color: Colors.black54),
                ),
              ],
            ),
          ),
          const Icon(Icons.arrow_forward_ios, size: 13, color: Colors.black45),
        ],
      ),
    ),
  );
}

class _TopProductsCard extends StatelessWidget {
  const _TopProductsCard({required this.items});
  final List<AnalyticsProduct> items;
  static final _money = NumberFormat.currency(locale: 'en_IN', symbol: '₹');

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Top products · 7 days',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 14),
          if (items.isEmpty)
            const Text('Product sales will appear here after checkout.')
          else
            for (var index = 0; index < items.length; index++) ...[
              if (index > 0) const Divider(height: 18),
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
                        Text(
                          '${_quantity(items[index])} ${items[index].unit} sold',
                          style: const TextStyle(
                            fontSize: 11,
                            color: Colors.black54,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Text(
                    _money.format(items[index].revenuePaise / 100),
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ],
        ],
      ),
    ),
  );

  static String _quantity(AnalyticsProduct item) => item.quantity
      .toStringAsFixed(item.unitScale == 1 ? 0 : 3)
      .replaceFirst(RegExp(r'\.?0+$'), '');
}

class _RecentSalesCard extends StatelessWidget {
  const _RecentSalesCard({required this.items});
  final List<AnalyticsSale> items;
  static final _money = NumberFormat.currency(locale: 'en_IN', symbol: '₹');

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Recent sales', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 14),
          if (items.isEmpty)
            const Text('No bills yet. Completed sales will appear here.')
          else
            for (var index = 0; index < items.length; index++) ...[
              if (index > 0) const Divider(height: 18),
              Row(
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: const Color(0xFFF2F5FA),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(
                      items[index].paymentMethod == 'upi'
                          ? Icons.qr_code_2
                          : Icons.payments_outlined,
                      size: 18,
                      color: StoreOxTheme.accent,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          items[index].invoice,
                          style: const TextStyle(
                            fontWeight: FontWeight.w600,
                            fontSize: 12,
                          ),
                        ),
                        Text(
                          '${DateFormat('d MMM · h:mm a').format(DateTime.fromMillisecondsSinceEpoch(items[index].timestamp).toLocal())} · ${items[index].itemCount} items',
                          style: const TextStyle(
                            fontSize: 10,
                            color: Colors.black54,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        _money.format(items[index].totalPaise / 100),
                        style: const TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 12,
                        ),
                      ),
                      Text(
                        items[index].paymentMethod.toUpperCase(),
                        style: const TextStyle(
                          fontSize: 10,
                          color: Colors.black54,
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
