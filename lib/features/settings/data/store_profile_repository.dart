import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../core/database/storeox_database.dart';

class StoreProfile {
  const StoreProfile({
    required this.id,
    required this.name,
    required this.gstMode,
    required this.gstin,
    required this.paperWidthMm,
    required this.receiptFooter,
    required this.invoicePrefix,
    required this.taxPriceMode,
    required this.printerUrl,
    required this.autoPrint,
    required this.receiptCopies,
  });

  final String id;
  final String name;
  final String gstMode;
  final String? gstin;
  final int paperWidthMm;
  final String receiptFooter;
  final String invoicePrefix;
  final String taxPriceMode;
  final String printerUrl;
  final bool autoPrint;
  final int receiptCopies;
}

class StoreProfileDraft {
  const StoreProfileDraft({
    required this.name,
    required this.gstMode,
    this.gstin,
    required this.paperWidthMm,
    required this.receiptFooter,
    required this.invoicePrefix,
    required this.taxPriceMode,
    required this.printerUrl,
    required this.autoPrint,
    required this.receiptCopies,
  });

  final String name;
  final String gstMode;
  final String? gstin;
  final int paperWidthMm;
  final String receiptFooter;
  final String invoicePrefix;
  final String taxPriceMode;
  final String printerUrl;
  final bool autoPrint;
  final int receiptCopies;
}

class StoreProfileRepository {
  StoreProfileRepository(this._database);

  final StoreOxDatabase _database;
  static const _uuid = Uuid();

  Future<StoreProfile?> load(String storeId) async {
    final store = await (_database.select(
      _database.stores,
    )..where((row) => row.id.equals(storeId))).getSingleOrNull();
    if (store == null) return null;

    final settingRows = await (_database.select(
      _database.storeSettings,
    )..where((row) => row.storeId.equals(storeId))).get();
    final settings = <String, String>{
      for (final row in settingRows) row.key: row.valueJson,
    };
    String readText(String key, String fallback) {
      final raw = settings[key];
      if (raw == null) return fallback;
      try {
        final value = jsonDecode(raw);
        return value is String ? value : fallback;
      } on FormatException {
        return fallback;
      }
    }

    int readInt(String key, int fallback) {
      final raw = settings[key];
      if (raw == null) return fallback;
      try {
        final value = jsonDecode(raw);
        return value is int ? value : fallback;
      } on FormatException {
        return fallback;
      }
    }

    bool readBool(String key, bool fallback) {
      final raw = settings[key];
      if (raw == null) return fallback;
      try {
        final value = jsonDecode(raw);
        return value is bool ? value : fallback;
      } on FormatException {
        return fallback;
      }
    }

    return StoreProfile(
      id: store.id,
      name: store.name,
      gstMode: store.gstMode,
      gstin: store.gstin,
      paperWidthMm: readInt('receipt.paper_width_mm', 80),
      receiptFooter: readText(
        'receipt.footer_text',
        'Thank you for shopping with us!',
      ),
      invoicePrefix: readText('invoice.prefix', 'SO'),
      taxPriceMode: readText('tax.price_mode', 'inclusive'),
      printerUrl: readText('printer.usb_id', readText('printer.usb_name', '')),
      autoPrint: readBool('printer.auto_print', false),
      receiptCopies: readInt('printer.receipt_copies', 1),
    );
  }

  Future<void> save(String storeId, StoreProfileDraft draft) async {
    final current = await load(storeId);
    if (current == null) throw StateError('Store profile not found.');
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;
    final cleanGstin = _clean(draft.gstin);
    await _database.transaction(() async {
      await (_database.update(
        _database.stores,
      )..where((row) => row.id.equals(storeId))).write(
        StoresCompanion(
          name: Value(draft.name.trim()),
          gstMode: Value(draft.gstMode),
          gstin: Value(cleanGstin),
          updatedAt: Value(now),
        ),
      );

      final settings = <String, Object>{
        'receipt.paper_width_mm': draft.paperWidthMm,
        'receipt.footer_text': draft.receiptFooter.trim(),
        'invoice.prefix': draft.invoicePrefix.trim(),
        'tax.price_mode': draft.taxPriceMode,
        'printer.usb_id': draft.printerUrl.trim(),
        'printer.auto_print': draft.autoPrint,
        'printer.receipt_copies': draft.receiptCopies,
      };
      for (final entry in settings.entries) {
        await _database
            .into(_database.storeSettings)
            .insertOnConflictUpdate(
              StoreSettingsCompanion.insert(
                storeId: storeId,
                key: entry.key,
                valueJson: jsonEncode(entry.value),
                updatedAt: now,
              ),
            );
      }

      await _database
          .into(_database.auditLog)
          .insert(
            AuditLogCompanion.insert(
              id: _uuid.v4(),
              storeId: storeId,
              actionCode: 'store.profile_updated',
              entityType: 'store',
              entityId: storeId,
              beforeJson: Value(
                jsonEncode({
                  'name': current.name,
                  'gst_mode': current.gstMode,
                  'gstin': current.gstin,
                  'paper_width_mm': current.paperWidthMm,
                  'printer_id': current.printerUrl,
                  'auto_print': current.autoPrint,
                  'receipt_copies': current.receiptCopies,
                }),
              ),
              afterJson: Value(
                jsonEncode({
                  'name': draft.name.trim(),
                  'gst_mode': draft.gstMode,
                  'gstin': cleanGstin,
                  'paper_width_mm': draft.paperWidthMm,
                  'invoice_prefix': draft.invoicePrefix.trim(),
                  'tax_price_mode': draft.taxPriceMode,
                  'printer_id': draft.printerUrl.trim(),
                  'auto_print': draft.autoPrint,
                  'receipt_copies': draft.receiptCopies,
                }),
              ),
              reason: const Value('Store settings updated'),
              createdAt: now,
            ),
          );
    });
  }

  static String? _clean(String? value) {
    final text = value?.trim();
    return text == null || text.isEmpty ? null : text.toUpperCase();
  }
}
