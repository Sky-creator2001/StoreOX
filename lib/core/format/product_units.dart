/// The units a product can be sold in, and the scale each one implies.
///
/// A scale is how many stored base units make up one of the unit the
/// shopkeeper sees: `kg` and `litre` are held in thousandths so half a kilo
/// can be sold, while `piece`, `g` and `ml` are held whole.
library;

const productUnitScales = <String, int>{
  'piece': 1,
  'kg': 1000,
  'g': 1,
  'litre': 1000,
  'ml': 1,
};

/// The scale for [unitCode], or null when StoreOX does not know the unit.
int? scaleForUnit(String unitCode) => productUnitScales[unitCode.trim()];

/// The scale for [unitCode], falling back to 1 for anything unrecognised.
///
/// For places that must not fail on odd data, such as printing a bill that
/// was saved by an older version. Code that validates input should use
/// [scaleForUnit] and reject the unknown unit instead.
int scaleForUnitOrDefault(String unitCode) => scaleForUnit(unitCode) ?? 1;
