// Per-product manually confirmed purchase lots. Pure code; no IO or stock mutation.
class CostLot {
  final String purchaseId, label;
  final double unitCost;
  final int originalQuantity, remaining;
  const CostLot(this.purchaseId,this.label,this.unitCost,this.originalQuantity,this.remaining);
  Map<String,dynamic> toMap()=>{'purchaseId':purchaseId,'label':label,'unitCost':unitCost,
    'originalQuantity':originalQuantity,'remaining':remaining};
  CostLot withRemaining(int value)=>CostLot(purchaseId,label,unitCost,originalQuantity,value);
  static CostLot? parse(Object? raw) {
    if(raw is! Map) return null;
    final id=raw['purchaseId'],label=raw['label'],cost=raw['unitCost'],original=raw['originalQuantity'],remaining=raw['remaining'];
    if(id is! String || id.isEmpty || label is! String || cost is! num || !cost.isFinite || cost<0 ||
       original is! int || original<=0 || remaining is! int || remaining<0 || remaining>original) return null;
    return CostLot(id,label,cost.toDouble(),original,remaining);
  }
}
class CostLotChoice {
  final String revision;
  final CostLot lot;
  const CostLotChoice(this.revision,this.lot);
}
class CostLotState {
  final String revision, lastSale, lastStockPurchase, lastProductPurchase;
  final int stockQuantity;
  final List<CostLot> lots;
  final bool invalidated;
  const CostLotState(this.revision,this.lastSale,this.lastStockPurchase,this.lastProductPurchase,
    this.stockQuantity,this.lots,{this.invalidated=false});
  int get total=>lots.fold<int>(0,(sum,lot)=>sum+lot.remaining);
  bool matches(Map<String,dynamic>? stock, Map<String,dynamic>? product) =>
    !invalidated && stockQuantity>=0 && total==stockQuantity &&
    stock?['quantity']==stockQuantity && lastSale==costLotMarker(stock,'lastSaleId') &&
    lastStockPurchase==costLotMarker(stock,'lastPurchaseId') &&
    lastProductPurchase==costLotMarker(product,'lastPurchaseId');
  Map<String,dynamic> toMap()=>{'revision':revision,'lastSale':lastSale,'lastStockPurchase':lastStockPurchase,
    'lastProductPurchase':lastProductPurchase,'stockQuantity':stockQuantity,'invalidated':invalidated,
    'lots':lots.map((lot)=>lot.toMap()).toList()};
  static CostLotState? parse(Object? raw) {
    if(raw is! Map || raw['revision'] is! String || (raw['revision'] as String).isEmpty ||
      raw['stockQuantity'] is! int || raw['lots'] is! List || (raw['lots'] as List).length>150) return null;
    final lots=<CostLot>[];
    final ids=<String>{};
    for(final value in raw['lots'] as List) {
      final lot=CostLot.parse(value);
      if(lot==null || !ids.add(lot.purchaseId)) return null;
      lots.add(lot);
    }
    return CostLotState(raw['revision'] as String,'${raw['lastSale'] ?? ''}',
      '${raw['lastStockPurchase'] ?? ''}','${raw['lastProductPurchase'] ?? ''}',
      raw['stockQuantity'] as int,lots,invalidated:raw['invalidated']==true);
  }
  static CostLotState confirmed(String revision,Map<String,dynamic> stock,
      Map<String,dynamic> product,List<CostLot> lots) {
    final q=stock['quantity'];
    if(q is! int || q<0 || lots.isEmpty || lots.length>150 ||
      lots.map((x)=>x.purchaseId).toSet().length!=lots.length ||
      lots.any((x)=>CostLot.parse(x.toMap())==null) ||
      lots.fold<int>(0,(sum,lot)=>sum+lot.remaining)!=q) throw StateError('كميات الدفعات لا تطابق المخزون');
    return CostLotState(revision,costLotMarker(stock,'lastSaleId'),costLotMarker(stock,'lastPurchaseId'),
      costLotMarker(product,'lastPurchaseId'),q,List.unmodifiable(lots));
  }
  CostLot? byId(String id) {
    for(final lot in lots) { if(lot.purchaseId==id) return lot; }
    return null;
  }
  CostLotState? sold(CostLotChoice choice,int quantity,String saleId) {
    final lot=byId(choice.lot.purchaseId);
    if(invalidated || revision!=choice.revision || lot==null || lot.unitCost!=choice.lot.unitCost ||
       quantity<=0 || quantity>lot.remaining || quantity>stockQuantity) return null;
    return CostLotState(saleId,saleId,lastStockPurchase,lastProductPurchase,
      stockQuantity-quantity,[for(final item in lots) if(item.purchaseId==lot.purchaseId)
        item.withRemaining(item.remaining-quantity) else item]);
  }
  CostLotState? purchased(CostLot lot,String purchaseId) {
    if(invalidated || lots.length>=150 || byId(lot.purchaseId)!=null ||
        CostLot.parse(lot.toMap())==null || lot.remaining!=lot.originalQuantity) return null;
    return CostLotState(purchaseId,lastSale,purchaseId,purchaseId,
      stockQuantity+lot.remaining,[...lots,lot]);
  }
  CostLotState? restored(String purchaseId,double unitCost,int quantity,String revision) {
    final lot=byId(purchaseId);
    if(invalidated || lot==null || lot.unitCost!=unitCost || quantity<=0 ||
      lot.remaining+quantity>lot.originalQuantity) return null;
    return CostLotState(revision,lastSale,lastStockPurchase,lastProductPurchase,
      stockQuantity+quantity,[for(final item in lots) if(item.purchaseId==lot.purchaseId)
        item.withRemaining(item.remaining+quantity) else item]);
  }
}
String costLotMarker(Map<String,dynamic>? map,String key)=>(map?[key] ?? '').toString();
bool hasCostLotState(Map<String,dynamic>? product)=>product?['costLotState'] is Map;
String costLotStateRevision(Map<String,dynamic>? product) =>
    CostLotState.parse(product?['costLotState'])?.revision ?? '';
bool sameCostLotStock(Map<String,dynamic>? a,Map<String,dynamic>? b) =>
    a?['quantity']==b?['quantity'] &&
    costLotMarker(a,'lastSaleId')==costLotMarker(b,'lastSaleId') &&
    costLotMarker(a,'lastPurchaseId')==costLotMarker(b,'lastPurchaseId');
