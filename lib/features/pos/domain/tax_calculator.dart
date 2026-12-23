class SaleLineCalculation {
  const SaleLineCalculation({
    required this.subtotalPaise,
    required this.taxablePaise,
    required this.cgstPaise,
    required this.sgstPaise,
    required this.igstPaise,
    required this.totalPaise,
  });

  final int subtotalPaise;
  final int taxablePaise;
  final int cgstPaise;
  final int sgstPaise;
  final int igstPaise;
  final int totalPaise;
}

class TaxCalculator {
  const TaxCalculator();

  SaleLineCalculation calculateLine({
    required int sellingPricePaise,
    required int quantityBaseUnits,
    required int quantityScale,
    int? gstRateBps,
    required bool gstEnabled,
    required bool priceIncludesGst,
  }) {
    if (sellingPricePaise < 0 || quantityBaseUnits < 0 || quantityScale <= 0) {
      throw ArgumentError(
        'Price and quantity must be non-negative and scale must be positive.',
      );
    }
    final priceAmount = _roundDivide(
      sellingPricePaise * quantityBaseUnits,
      quantityScale,
    );
    final rate = gstEnabled ? (gstRateBps ?? 0) : 0;
    if (rate <= 0) {
      return SaleLineCalculation(
        subtotalPaise: priceAmount,
        taxablePaise: priceAmount,
        cgstPaise: 0,
        sgstPaise: 0,
        igstPaise: 0,
        totalPaise: priceAmount,
      );
    }

    late final int taxable;
    late final int tax;
    late final int total;
    if (priceIncludesGst) {
      taxable = _roundDivide(priceAmount * 10000, 10000 + rate);
      tax = priceAmount - taxable;
      total = priceAmount;
    } else {
      taxable = priceAmount;
      tax = _roundDivide(taxable * rate, 10000);
      total = taxable + tax;
    }
    final cgst = tax ~/ 2;
    final sgst = tax - cgst;
    return SaleLineCalculation(
      subtotalPaise: priceAmount,
      taxablePaise: taxable,
      cgstPaise: cgst,
      sgstPaise: sgst,
      igstPaise: 0,
      totalPaise: total,
    );
  }

  int _roundDivide(int numerator, int denominator) =>
      (numerator + denominator ~/ 2) ~/ denominator;
}
