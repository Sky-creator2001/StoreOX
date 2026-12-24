import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../core/database/storeox_database.dart';
import '../../products/data/product_repository.dart';
import '../domain/tax_calculator.dart';

class CheckoutResult {
  const CheckoutResult({
    required this.saleId,
    required this.invoiceNumber,
    required this.totalPaise,
    required this.changePaise,
  });

  final String saleId;
  final String invoiceNumber;
  final int totalPaise;
  final int changePaise;
}

class CheckoutRepository {
  CheckoutRepository(this._database);

  final StoreOxDatabase _database;
  static const _uuid = Uuid();
  static const _taxCalculator = TaxCalculator();
  static const _logoDataKey = 'receipt.icon_data';

  Future<ProductCatalogEntry?> findByBarcode(
    String storeId,
    String barcode,
  ) async {
    final query =
        _database.select(_database.products).join([
          leftOuterJoin(
            _database.productBarcodes,
            _database.productBarcodes.productId.equalsExp(
                  _database.products.id,
                ) &
                _database.productBarcodes.storeId.equals(storeId),
          ),
          leftOuterJoin(
            _database.stockBalances,
            _database.stockBalances.productId.equalsExp(_database.products.id) &
                _database.stockBalances.storeId.equals(storeId),
          ),
        ])..where(
          _database.products.storeId.equals(storeId) &
              _database.products.isActive.equals(true) &
              (_database.productBarcodes.barcode.equals(barcode.trim()) |
                  _database.products.sku.equals(barcode.trim())),
        );
    final row = await query.getSingleOrNull();
    if (row == null) return null;
    return ProductCatalogEntry(
      row.readTable(_database.products),
      row.readTableOrNull(_database.productBarcodes)?.barcode,
      row.readTableOrNull(_database.stockBalances)?.quantityBaseUnits ?? 0,
    );
  }

  Future<CheckoutResult> completeSale({
    required String storeId,
    required List<ProductCatalogEntry> products,
    required Map<String, int> quantitiesBaseUnits,
    required String paymentMethod,
    String? upiReference,
    int? cashTenderedPaise,
  }) async {
    if (products.isEmpty) throw StateError('The cart is empty.');
    if (paymentMethod != 'cash' && paymentMethod != 'upi') {
      throw ArgumentError.value(paymentMethod, 'paymentMethod');
    }
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;
    return _database.transaction(() async {
      final store = await (_database.select(
        _database.stores,
      )..where((row) => row.id.equals(storeId))).getSingleOrNull();
      if (store == null || !store.isActive) {
        throw StateError('The active store was not found.');
      }
      // Every setting except the shop logo, which is stored as a large base64
      // value and is not needed to complete a sale.
      final settings =
          await (_database.select(_database.storeSettings)..where(
                (row) =>
                    row.storeId.equals(storeId) &
                    row.key.equals(_logoDataKey).not(),
              ))
              .get();
      final settingValues = <String, String>{
        for (final row in settings) row.key: row.valueJson,
      };
      String settingText(String key, String fallback) {
        final raw = settingValues[key];
        if (raw == null) return fallback;
        try {
          final decoded = jsonDecode(raw);
          return decoded is String ? decoded : fallback;
        } on FormatException {
          return fallback;
        }
      }

      int settingInt(String key, int fallback) {
        final raw = settingValues[key];
        if (raw == null) return fallback;
        try {
          final decoded = jsonDecode(raw);
          return decoded is int ? decoded : fallback;
        } on FormatException {
          return fallback;
        }
      }

      final invoicePrefix = settingText('invoice.prefix', 'SO');
      final nextInvoice = settingInt('invoice.next_sequence', 1);
      final invoiceNumber =
          '$invoicePrefix-${nextInvoice.toString().padLeft(6, '0')}';
      final includesGst =
          settingText('tax.price_mode', 'inclusive') == 'inclusive';
      var subtotalPaise = 0;
      var mrpDiscountPaise = 0;
      var taxablePaise = 0;
      var cgstPaise = 0;
      var sgstPaise = 0;
      var totalPaise = 0;
      final lineCalculations = <ProductCatalogEntry, SaleLineCalculation>{};

      for (final product in products) {
        final quantity = quantitiesBaseUnits[product.product.id] ?? 0;
        if (quantity <= 0) throw StateError('Cart quantity must be positive.');
        final calculation = _taxCalculator.calculateLine(
          sellingPricePaise: product.product.sellingPricePaise,
          quantityBaseUnits: quantity,
          quantityScale: product.packQuantityBaseUnits,
          gstRateBps: product.product.gstRateBps,
          gstEnabled: store.gstMode == 'gst',
          priceIncludesGst: includesGst,
        );
        lineCalculations[product] = calculation;
        subtotalPaise += calculation.subtotalPaise;
        mrpDiscountPaise += _mrpDiscount(
          product,
          quantity,
          calculation.subtotalPaise,
        );
        taxablePaise += calculation.taxablePaise;
        cgstPaise += calculation.cgstPaise;
        sgstPaise += calculation.sgstPaise;
        totalPaise += calculation.totalPaise;
      }
      if (paymentMethod == 'cash' && (cashTenderedPaise ?? 0) < totalPaise) {
        throw StateError('Cash received must cover the bill total.');
      }

      final saleId = _uuid.v4();
      final shopSnapshot = jsonEncode({
        'name': store.name,
        'gst_mode': store.gstMode,
        'gstin': store.gstin,
        'currency_code': store.currencyCode,
        'receipt_paper_width_mm': settingInt('receipt.paper_width_mm', 80),
        'receipt_footer_text': settingText(
          'receipt.footer_text',
          'Thank you for shopping with us!',
        ),
        'invoice_prefix': invoicePrefix,
      });
      await _database
          .into(_database.sales)
          .insert(
            SalesCompanion.insert(
              id: saleId,
              storeId: storeId,
              invoiceNumber: invoiceNumber,
              subtotalPaise: subtotalPaise,
              discountPaise: Value(mrpDiscountPaise),
              taxablePaise: Value(taxablePaise),
              cgstPaise: Value(cgstPaise),
              sgstPaise: Value(sgstPaise),
              totalPaise: totalPaise,
              shopSnapshotJson: shopSnapshot,
              createdAt: now,
              finalizedAt: Value(now),
            ),
          );

      for (final product in products) {
        final quantity = quantitiesBaseUnits[product.product.id]!;
        final calculation = lineCalculations[product]!;
        await _database
            .into(_database.saleItems)
            .insert(
              SaleItemsCompanion.insert(
                id: _uuid.v4(),
                storeId: storeId,
                saleId: saleId,
                productId: Value(product.product.id),
                productNameSnapshot: product.product.name,
                skuSnapshot: Value(product.product.sku),
                unitCodeSnapshot: product.product.unitCode,
                packQuantityBaseUnitsSnapshot: Value(
                  product.packQuantityBaseUnits,
                ),
                quantityBaseUnits: quantity,
                unitPricePaise: product.product.sellingPricePaise,
                mrpPaiseSnapshot: Value(product.mrpPaise),
                discountPaise: Value(
                  _mrpDiscount(product, quantity, calculation.subtotalPaise),
                ),
                gstRateBps: Value(
                  store.gstMode == 'gst' ? product.product.gstRateBps : null,
                ),
                taxablePaise: calculation.taxablePaise,
                cgstPaise: Value(calculation.cgstPaise),
                sgstPaise: Value(calculation.sgstPaise),
                lineTotalPaise: calculation.totalPaise,
              ),
            );

        if (product.product.trackStock) {
          final balance =
              await (_database.select(_database.stockBalances)..where(
                    (row) =>
                        row.storeId.equals(storeId) &
                        row.productId.equals(product.product.id),
                  ))
                  .getSingleOrNull();
          final newQuantity = (balance?.quantityBaseUnits ?? 0) - quantity;
          await _database
              .into(_database.stockBalances)
              .insertOnConflictUpdate(
                StockBalancesCompanion.insert(
                  storeId: storeId,
                  productId: product.product.id,
                  quantityBaseUnits: Value(newQuantity),
                  updatedAt: now,
                ),
              );
          await _database
              .into(_database.stockMovements)
              .insert(
                StockMovementsCompanion.insert(
                  id: _uuid.v4(),
                  storeId: storeId,
                  productId: product.product.id,
                  kind: 'sale',
                  quantityDelta: -quantity,
                  sourceType: 'sale',
                  sourceId: Value(saleId),
                  reason: const Value('POS checkout'),
                  createdAt: now,
                ),
              );
        }
      }

      await _database
          .into(_database.salePayments)
          .insert(
            SalePaymentsCompanion.insert(
              id: _uuid.v4(),
              storeId: storeId,
              saleId: saleId,
              method: paymentMethod,
              amountPaise: totalPaise,
              upiReference: Value(
                paymentMethod == 'upi' ? _clean(upiReference) : null,
              ),
              recordedAt: now,
            ),
          );
      await _database
          .into(_database.storeSettings)
          .insertOnConflictUpdate(
            StoreSettingsCompanion.insert(
              storeId: storeId,
              key: 'invoice.next_sequence',
              valueJson: jsonEncode(nextInvoice + 1),
              updatedAt: now,
            ),
          );
      await _database
          .into(_database.auditLog)
          .insert(
            AuditLogCompanion.insert(
              id: _uuid.v4(),
              storeId: storeId,
              actionCode: 'sale.completed',
              entityType: 'sale',
              entityId: saleId,
              afterJson: Value(
                jsonEncode({
                  'invoice_number': invoiceNumber,
                  'total_paise': totalPaise,
                  'payment_method': paymentMethod,
                }),
              ),
              reason: const Value('POS checkout'),
              createdAt: now,
            ),
          );
      return CheckoutResult(
        saleId: saleId,
        invoiceNumber: invoiceNumber,
        totalPaise: totalPaise,
        changePaise: paymentMethod == 'cash'
            ? (cashTenderedPaise! - totalPaise)
            : 0,
      );
    });
  }

  /// MRP − SP for [quantity] base units, which can be a fraction of a pack
  /// for loose items. [sellingAmountPaise] is the line's selling amount.
  static int _mrpDiscount(
    ProductCatalogEntry product,
    int quantity,
    int sellingAmountPaise,
  ) {
    final pack = product.packQuantityBaseUnits;
    final mrpAmount = (product.mrpPaise * quantity + pack ~/ 2) ~/ pack;
    return mrpAmount > sellingAmountPaise ? mrpAmount - sellingAmountPaise : 0;
  }

  static String? _clean(String? value) {
    final text = value?.trim();
    return text == null || text.isEmpty ? null : text;
  }
}
