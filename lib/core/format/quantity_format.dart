/// Formatting for product quantities.
///
/// Quantities are stored as integer base units together with a scale: the
/// number of base units that make up one display unit (1 for `piece`, `g` and
/// `ml`, 1000 for `kg` and `litre`). These helpers turn that pair back into
/// the text a shopkeeper typed.
library;

/// Formats [amount] with up to three decimal places.
///
/// Trailing zeros *after* the decimal point are dropped, so `2.500` reads as
/// `2.5` and `2.000` as `2`. Zeros that belong to the whole number are kept:
/// `500` stays `500` and never collapses to `5`.
String formatQuantityAmount(num amount) {
  final value = amount.toDouble();
  if (value == value.truncateToDouble()) return value.toStringAsFixed(0);
  final text = value.toStringAsFixed(3);
  // toStringAsFixed(3) always writes a decimal point, so stripping zeros from
  // the end can only ever touch the fractional part.
  final trimmed = text.replaceFirst(RegExp(r'0+$'), '');
  return trimmed.endsWith('.')
      ? trimmed.substring(0, trimmed.length - 1)
      : trimmed;
}

/// Formats [baseUnits] for display, given the product's [scale].
String formatQuantity(int baseUnits, int scale) =>
    formatQuantityAmount(baseUnits / (scale == 0 ? 1 : scale));

/// Formats [baseUnits] followed by [unitCode], e.g. `500 g`.
String formatQuantityWithUnit(int baseUnits, int scale, String unitCode) =>
    '${formatQuantity(baseUnits, scale)} $unitCode';
