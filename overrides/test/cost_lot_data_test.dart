import 'package:flutter_test/flutter_test.dart';
import 'package:vib_sales/cost_lot_data.dart';
void main() {
  const old=CostLot('old','10',1700,5,5),recent=CostLot('new','11',1200,5,5);
  final stock={'quantity':10,'lastSaleId':'prior','lastPurchaseId':'new'};
  final product={'lastPurchaseId':'new'};
  test('confirmed quantities must equal actual stock',(){
    expect(()=>CostLotState.confirmed('a',stock,product,[old]),throwsStateError);
    final state=CostLotState.confirmed('a',stock,product,[old,recent]);
    expect(state.matches(stock,product),isTrue);
    expect(CostLotState.parse(state.toMap())!.matches(stock,product),isTrue);
    expect(state.matches({...stock,'lastSaleId':'changed'},product),isFalse);
    expect(state.matches({...stock,'quantity':9},product),isFalse);
  });
  test('specific batch depletes and stale selections are rejected',(){
    final start=CostLotState.confirmed('a',stock,product,[old,recent]);
    final selection=CostLotChoice('a',recent);
    final next=start.sold(selection,5,'sale')!;
    expect(next.byId('new')!.remaining,0);
    expect(next.byId('old')!.remaining,5);
    expect(next.matches({'quantity':5,'lastSaleId':'sale','lastPurchaseId':'new'},product),isTrue);
    expect(next.sold(selection,1,'bad'),isNull);
    expect(start.sold(selection,6,'bad'),isNull);
    final restored=next.restored('new',1200,2,'return')!;
    expect(restored.byId('new')!.remaining,2);
    expect(restored.stockQuantity,7);
    expect(next.restored('new',1700,1,'return'),isNull);
  });
  test('new purchase remains distinct from old batch',(){
    final start=CostLotState.confirmed('a',stock,product,[old,recent]);
    final next=start.purchased(const CostLot('third','12',1000,2,2),'third')!;
    expect(next.stockQuantity,12);
    expect(next.byId('old')!.unitCost,1700);
    expect(next.byId('third')!.unitCost,1000);
  });
}
