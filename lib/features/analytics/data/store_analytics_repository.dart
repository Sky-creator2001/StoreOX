import 'package:drift/drift.dart';

import '../../../core/database/storeox_database.dart';

class AnalyticsBucket {
  const AnalyticsBucket(this.label, this.amountPaise);
  final String label;
  final int amountPaise;
}

class AnalyticsProduct {
  const AnalyticsProduct({
    required this.name,
    required this.unit,
    required this.quantityBaseUnits,
    required this.revenuePaise,
  });
  final String name;
  final String unit;
  final int quantityBaseUnits;
  final int revenuePaise;

  int get unitScale => unit == 'kg' || unit == 'litre' ? 1000 : 1;
  double get quantity => quantityBaseUnits / unitScale;
}

class AnalyticsSale {
  const AnalyticsSale({
    required this.invoice,
    required this.timestamp,
    required this.itemCount,
    required this.totalPaise,
    required this.paymentMethod,
  });
  final String invoice;
  final int timestamp;
  final int itemCount;
  final int totalPaise;
  final String paymentMethod;
}

class StoreAnalyticsSnapshot {
  const StoreAnalyticsSnapshot({
    required this.periodStart,
    required this.periodEnd,
    required this.periodSalesPaise,
    required this.periodBillCount,
    required this.cashPaise,
    required this.upiPaise,
    required this.todaySalesPaise,
    required this.todayBillCount,
    required this.activeProductCount,
    required this.outOfStockCount,
    required this.trend,
    required this.topProducts,
    required this.recentSales,
  });

  final DateTime periodStart;
  final DateTime periodEnd;
  final int periodSalesPaise;
  final int periodBillCount;
  final int cashPaise;
  final int upiPaise;
  final int todaySalesPaise;
  final int todayBillCount;
  final int activeProductCount;
  final int outOfStockCount;
  final List<AnalyticsBucket> trend;
  final List<AnalyticsProduct> topProducts;
  final List<AnalyticsSale> recentSales;

  int get averageBillPaise =>
      periodBillCount == 0 ? 0 : periodSalesPaise ~/ periodBillCount;
}

class StoreAnalyticsRepository {
  StoreAnalyticsRepository(this._database);
  final StoreOxDatabase _database;

  Future<StoreAnalyticsSnapshot> load(
    String storeId, {
    required int days,
  }) async {
    final now = DateTime.now();
    final periodStart = days >= 365
        ? DateTime(now.year, now.month - 11, 1)
        : DateTime(
            now.year,
            now.month,
            now.day,
          ).subtract(Duration(days: days - 1));
    final periodStartUtc = periodStart.toUtc().millisecondsSinceEpoch;
    final endUtc = DateTime(
      now.year,
      now.month,
      now.day,
    ).add(const Duration(days: 1)).toUtc().millisecondsSinceEpoch;
    final todayStartUtc = DateTime(
      now.year,
      now.month,
      now.day,
    ).toUtc().millisecondsSinceEpoch;

    final period = await _database
        .customSelect(
          "SELECT COALESCE(SUM(total_paise), 0) AS amount, COUNT(*) AS bills FROM sales WHERE store_id = ? AND status = 'completed' AND COALESCE(finalized_at, created_at) >= ? AND COALESCE(finalized_at, created_at) < ?",
          variables: [
            Variable<String>(storeId),
            Variable<int>(periodStartUtc),
            Variable<int>(endUtc),
          ],
          readsFrom: {_database.sales},
        )
        .getSingle();
    final today = await _database
        .customSelect(
          "SELECT COALESCE(SUM(total_paise), 0) AS amount, COUNT(*) AS bills FROM sales WHERE store_id = ? AND status = 'completed' AND COALESCE(finalized_at, created_at) >= ? AND COALESCE(finalized_at, created_at) < ?",
          variables: [
            Variable<String>(storeId),
            Variable<int>(todayStartUtc),
            Variable<int>(endUtc),
          ],
          readsFrom: {_database.sales},
        )
        .getSingle();
    final payment = await _database
        .customSelect(
          "SELECT COALESCE(SUM(CASE WHEN p.method = 'cash' THEN p.amount_paise ELSE 0 END), 0) AS cash, COALESCE(SUM(CASE WHEN p.method = 'upi' THEN p.amount_paise ELSE 0 END), 0) AS upi FROM sale_payments p JOIN sales s ON s.id = p.sale_id AND s.store_id = p.store_id WHERE s.store_id = ? AND s.status = 'completed' AND COALESCE(s.finalized_at, s.created_at) >= ? AND COALESCE(s.finalized_at, s.created_at) < ?",
          variables: [
            Variable<String>(storeId),
            Variable<int>(periodStartUtc),
            Variable<int>(endUtc),
          ],
          readsFrom: {_database.sales, _database.salePayments},
        )
        .getSingle();
    final productCounts = await _database
        .customSelect(
          'SELECT COUNT(*) AS products, COALESCE(SUM(CASE WHEN p.track_stock = 1 AND COALESCE(b.quantity_base_units, 0) <= 0 THEN 1 ELSE 0 END), 0) AS out_of_stock FROM products p LEFT JOIN stock_balances b ON b.product_id = p.id AND b.store_id = p.store_id WHERE p.store_id = ? AND p.is_active = 1',
          variables: [Variable<String>(storeId)],
          readsFrom: {_database.products, _database.stockBalances},
        )
        .getSingle();
    final trendRows = await _database
        .customSelect(
          "SELECT strftime('%Y-%m-%d', COALESCE(finalized_at, created_at) / 1000, 'unixepoch', 'localtime') AS day_key, SUM(total_paise) AS amount FROM sales WHERE store_id = ? AND status = 'completed' AND COALESCE(finalized_at, created_at) >= ? AND COALESCE(finalized_at, created_at) < ? GROUP BY day_key ORDER BY day_key",
          variables: [
            Variable<String>(storeId),
            Variable<int>(periodStartUtc),
            Variable<int>(endUtc),
          ],
          readsFrom: {_database.sales},
        )
        .get();
    final topRows = await _database
        .customSelect(
          'SELECT si.product_name_snapshot AS name, si.unit_code_snapshot AS unit, SUM(si.quantity_base_units) AS quantity, SUM(si.line_total_paise) AS revenue FROM sale_items si JOIN sales s ON s.id = si.sale_id AND s.store_id = si.store_id WHERE s.store_id = ? AND s.status = \'completed\' AND COALESCE(s.finalized_at, s.created_at) >= ? AND COALESCE(s.finalized_at, s.created_at) < ? GROUP BY si.product_name_snapshot, si.unit_code_snapshot ORDER BY revenue DESC LIMIT 6',
          variables: [
            Variable<String>(storeId),
            Variable<int>(periodStartUtc),
            Variable<int>(endUtc),
          ],
          readsFrom: {_database.sales, _database.saleItems},
        )
        .get();
    final recentRows = await _database
        .customSelect(
          "SELECT s.invoice_number AS invoice, s.created_at AS created_at, s.total_paise AS total, (SELECT COUNT(*) FROM sale_items si WHERE si.sale_id = s.id AND si.store_id = s.store_id) AS item_count, COALESCE((SELECT p.method FROM sale_payments p WHERE p.sale_id = s.id AND p.store_id = s.store_id LIMIT 1), '') AS payment_method FROM sales s WHERE s.store_id = ? ORDER BY s.created_at DESC LIMIT 6",
          variables: [Variable<String>(storeId)],
          readsFrom: {
            _database.sales,
            _database.saleItems,
            _database.salePayments,
          },
        )
        .get();

    final daily = <String, int>{};
    for (final row in trendRows) {
      final key = row.read<String>('day_key');
      daily[key] = row.read<int>('amount');
    }
    final trend = _makeTrend(periodStart, now, days, daily);
    return StoreAnalyticsSnapshot(
      periodStart: periodStart,
      periodEnd: now,
      periodSalesPaise: period.read<int>('amount'),
      periodBillCount: period.read<int>('bills'),
      cashPaise: payment.read<int>('cash'),
      upiPaise: payment.read<int>('upi'),
      todaySalesPaise: today.read<int>('amount'),
      todayBillCount: today.read<int>('bills'),
      activeProductCount: productCounts.read<int>('products'),
      outOfStockCount: productCounts.read<int>('out_of_stock'),
      trend: trend,
      topProducts: topRows
          .map(
            (row) => AnalyticsProduct(
              name: row.read<String>('name'),
              unit: row.read<String>('unit'),
              quantityBaseUnits: row.read<int>('quantity'),
              revenuePaise: row.read<int>('revenue'),
            ),
          )
          .toList(growable: false),
      recentSales: recentRows
          .map(
            (row) => AnalyticsSale(
              invoice: row.read<String>('invoice'),
              timestamp: row.read<int>('created_at'),
              itemCount: row.read<int>('item_count'),
              totalPaise: row.read<int>('total'),
              paymentMethod: row.read<String>('payment_method'),
            ),
          )
          .toList(growable: false),
    );
  }

  List<AnalyticsBucket> _makeTrend(
    DateTime start,
    DateTime now,
    int days,
    Map<String, int> daily,
  ) {
    if (days <= 7) {
      return List.generate(7, (index) {
        final day = start.add(Duration(days: index));
        return AnalyticsBucket(
          _weekday(day.weekday),
          daily[_dateKey(day)] ?? 0,
        );
      });
    }
    if (days < 365) {
      return List.generate(6, (index) {
        var amount = 0;
        for (var offset = 0; offset < 5; offset++) {
          final day = start.add(Duration(days: index * 5 + offset));
          amount += daily[_dateKey(day)] ?? 0;
        }
        final first = start.add(Duration(days: index * 5)).day;
        final last = start.add(Duration(days: index * 5 + 4)).day;
        return AnalyticsBucket('$first–$last', amount);
      });
    }
    final firstMonth = DateTime(now.year, now.month - 11, 1);
    return List.generate(12, (index) {
      final month = DateTime(firstMonth.year, firstMonth.month + index, 1);
      var amount = 0;
      for (final entry in daily.entries) {
        if (entry.key.startsWith(
          '${month.year}-${month.month.toString().padLeft(2, '0')}',
        )) {
          amount += entry.value;
        }
      }
      return AnalyticsBucket(_month(month.month), amount);
    });
  }

  String _weekday(int weekday) =>
      const ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'][weekday - 1];
  String _month(int month) => const [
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
  String _dateKey(DateTime day) =>
      '${day.year}-${day.month.toString().padLeft(2, '0')}-${day.day.toString().padLeft(2, '0')}';
}
