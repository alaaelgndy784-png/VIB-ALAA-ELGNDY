// One cent-based operating profit/loss statement shared by the dashboard,
// screen and PDF. A refund reverses both the recorded revenue and cost.
// Purchases, debt collection and cashbox movements are not profit expenses.
class ProfitLossLine {
  final bool isReturn, hasCost;
  final int revenueCents, knownCostCents; // signed as stored in _ProfitEntry
  const ProfitLossLine({required this.isReturn, required this.hasCost,
    required this.revenueCents, required this.knownCostCents});
}

class ProfitLossTotals {
  final int salesCents, salesReturnsCents, soldCostCents, returnedCostCents,
      expensesCents, missingCostCount;
  const ProfitLossTotals({required this.salesCents, required this.salesReturnsCents,
    required this.soldCostCents, required this.returnedCostCents,
    required this.expensesCents, required this.missingCostCount});
  int get netSalesCents => salesCents - salesReturnsCents;
  int get knownNetCostCents => soldCostCents - returnedCostCents;
  int? get grossProfitCents => missingCostCount == 0 ? netSalesCents - knownNetCostCents : null;
  int? get netProfitCents => grossProfitCents == null ? null : grossProfitCents! - expensesCents;
  String get resultLabel {
    final result = netProfitCents;
    return result == null ? 'صافي الربح / الخسارة' : result < 0 ? 'صافي الخسارة' : 'صافي الربح';
  }
  static ProfitLossTotals calculate(Iterable<ProfitLossLine> lines, int expensesCents) {
    var sales = 0, returns = 0, soldCost = 0, returnedCost = 0, missing = 0;
    for (final line in lines) {
      if (!line.hasCost) missing++;
      if (line.isReturn) {
        returns -= line.revenueCents;
        if (line.hasCost) returnedCost -= line.knownCostCents;
      } else {
        sales += line.revenueCents;
        if (line.hasCost) soldCost += line.knownCostCents;
      }
    }
    return ProfitLossTotals(salesCents: sales, salesReturnsCents: returns,
      soldCostCents: soldCost, returnedCostCents: returnedCost,
      expensesCents: expensesCents, missingCostCount: missing);
  }
}

DateTime profitFullDayLastMinute(DateTime day) => DateTime(day.year, day.month, day.day, 23, 59);

typedef ProfitLossStatementRow = ({String label, int? cents, bool strong});
List<ProfitLossStatementRow> profitLossStatementRows(ProfitLossTotals t) {
  final complete = t.missingCostCount == 0;
  return [
    (label: 'إجمالي المبيعات', cents: t.salesCents, strong: false),
    (label: 'مرتجعات المبيعات (−)', cents: -t.salesReturnsCents, strong: false),
    (label: 'صافي المبيعات', cents: t.netSalesCents, strong: true),
    (label: 'تكلفة البضاعة المباعة', cents: complete ? t.soldCostCents : null, strong: false),
    (label: 'تكلفة البضاعة المرتجعة (−)', cents: complete ? -t.returnedCostCents : null, strong: false),
    (label: 'صافي تكلفة البضاعة', cents: complete ? t.knownNetCostCents : null, strong: true),
    if (!complete) (label: 'التكلفة المسجلة فقط', cents: t.knownNetCostCents, strong: false),
    (label: 'مجمل الربح / الخسارة قبل المصروفات', cents: t.grossProfitCents, strong: true),
    (label: 'المصروفات (−)', cents: -t.expensesCents, strong: false),
    (label: t.resultLabel, cents: t.netProfitCents, strong: true),
  ];
}

