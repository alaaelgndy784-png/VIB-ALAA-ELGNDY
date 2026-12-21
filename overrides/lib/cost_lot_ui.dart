part of 'main.dart';

// Only a recorded purchase for the exact product id and name is eligible.
// The operator confirms actual remaining amounts, not an inferred old FIFO quantity.
CostLot? _recordedCostLot(String id,Map<String,dynamic> invoice,String productId,String productName) {
  if(const ['cancelled','canceled','void','deleted','returned','pending','rejected'].contains(invoice['status'])) return null;
  final raw=invoice['items'];
  final rows=raw is List && raw.isNotEmpty ? raw : [invoice];
  final expected=normalizeSaleCostProductName(productName);
  if(expected.isEmpty) return null;
  var count=0;
  double? cost;
  for(var i=0;i<rows.length;i++) {
    final item=rows[i];
    if(item is! Map || item['productId']!=productId ||
       normalizeSaleCostProductName('${item['productName'] ?? ''}')!=expected) continue;
    final q=item['quantity'],c=item['unitCost'];
    if(q is! num || !q.isFinite || q<=0 || q!=q.roundToDouble() ||
       c is! num || !c.isFinite || c<0 || (cost!=null && cost!=c)) return null;
    final returnedRaw=invoice['partialReturnQuantities'];
    final returned=returnedRaw is Map ? returnedRaw['$i'] : null;
    if(returned!=null && (returned is! num || !returned.isFinite || returned<0 || returned>q || returned!=returned.roundToDouble())) return null;
    count+=q.toInt()-(returned is num ? returned.toInt() : 0);
    cost=c.toDouble();
  }
  if(count<=0 || cost==null) return null;
  return CostLot(id,invoiceDisplayNumber('purchases',id,invoice),cost,count,count);
}

const _costLotServer = GetOptions(source:Source.server);

Future<CostLotState?> _confirmCostLots(BuildContext context,String productId,
    Map<String,dynamic> product,Map<String,dynamic> stock) async {
  final q=stock['quantity'];
  if(q is! int || q<=0) throw StateError('لا توجد كمية موجبة بالمخزون لتوزيعها على الدفعات');
  final purchases=await db.collection('purchases').get(_costLotServer);
  if(purchases.metadata.isFromCache || purchases.metadata.hasPendingWrites) throw StateError('انتظر تأكيد المشتريات من السيرفر');
  final candidates=<CostLot>[];
  final ordered=purchases.docs.toList()..sort((a,b)=>
    (_purchaseCostTimestamp(b.data()['createdAt']) ?? 0).compareTo(_purchaseCostTimestamp(a.data()['createdAt']) ?? 0));
  for(final doc in ordered) {
    final lot=_recordedCostLot(doc.id,doc.data(),productId,'${product['name'] ?? ''}');
    if(lot!=null) candidates.add(lot);
  }
  if(candidates.isEmpty) throw StateError('لا توجد فاتورة شراء موثقة لهذا الصنف. لا يمكن تخمين تكلفة الدفعات.');
  if(!context.mounted) return null;
  final assigned=<String,int>{};
  final valid= <String,bool>{};
  final accepted=await showDialog<bool>(context:context,barrierDismissible:false,builder:(c)=>StatefulBuilder(builder:(c,update){
    final sum=assigned.values.fold<int>(0,(a,b)=>a+b);
    return AlertDialog(scrollable:true,title:const Text('تأكيد رصيد دفعات الشراء'),
      content:SizedBox(width:440,child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Text('${product['name'] ?? ''}',style:const TextStyle(color:gold,fontWeight:FontWeight.bold)),
        Text('المخزون الفعلي في البرنامج: $q — مجموع الدفعات: $sum',
          style:TextStyle(color:sum==q?vibNeon:Colors.orangeAccent)),
        const Text('أدخل المتبقي الفعلي من كل دفعة بعد مراجعة البضاعة. لا تفترض أن الأقدم خرج أو أن الأحدث موجود. اترك الدفعات غير الموجودة فارغة.'),
        const SizedBox(height:8),
        for(final lot in candidates) Padding(padding:const EdgeInsets.symmetric(vertical:4),child:TextFormField(
          key:ValueKey('lot-count-${lot.purchaseId}'),keyboardType:TextInputType.number,
          decoration:InputDecoration(labelText:'شراء رقم ${lot.label} | ${vibVoucherMoney(lot.unitCost)} ج',
            helperText:'الكمية المسجلة بالشراء: ${lot.originalQuantity}',
            errorText:valid[lot.purchaseId]==false?'العدد غير صحيح':null),
          onChanged:(raw)=>update((){
            final n=raw.trim().isEmpty?0:int.tryParse(normalizeCatalogSearch(raw));
            final ok=n!=null && n>=0 && n<=lot.originalQuantity;
            valid[lot.purchaseId]=ok; assigned[lot.purchaseId]=ok?n!:0;
          }))),
      ])),actions:[
        TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('إلغاء')),
        FilledButton(onPressed:sum==q && !valid.values.contains(false) && assigned.values.where((v)=>v>0).length<=150
          ? ()=>Navigator.pop(c,true):null,child:const Text('تأكيد الجرد')),
      ]);
  }));
  if(accepted!=true || !context.mounted)return null;
  final chosen=[for(final lot in candidates) if((assigned[lot.purchaseId]??0)>0)lot.withRemaining(assigned[lot.purchaseId]!)];
  final productRef=db.collection('products').doc(productId),stockRef=db.collection('stock').doc('main_$productId');
  final revision=db.collection('products').doc().id;
  return db.runTransaction<CostLotState>((tx)async{
    final profile=(await tx.get(db.collection('users').doc(FirebaseAuth.instance.currentUser!.uid))).data();
    if(profile?['role']!='owner'||profile?['active']!=true) throw StateError('تأكيد الدفعات للمدير فقط');
    final liveProduct=(await tx.get(productRef)).data(),liveStock=(await tx.get(stockRef)).data();
    if(liveProduct==null||liveProduct['active']!=true||liveStock==null||
      '${liveProduct['name']}'!='${product['name']}' || !sameCostLotStock(stock,liveStock) ||
      costLotMarker(product,'lastPurchaseId')!=costLotMarker(liveProduct,'lastPurchaseId') ||
      costLotStateRevision(product)!=costLotStateRevision(liveProduct)) throw StateError('تغير المخزون أو الصنف؛ أعد الجرد');
    for(final lot in chosen) {
      final invoice=(await tx.get(db.collection('purchases').doc(lot.purchaseId))).data();
      final current=invoice==null?null:_recordedCostLot(lot.purchaseId,invoice,productId,'${liveProduct['name']}');
      if(current==null||current.unitCost!=lot.unitCost||current.originalQuantity!=lot.originalQuantity)
        throw StateError('تغيرت إحدى فواتير الشراء؛ أعد الجرد');
    }
    final state=CostLotState.confirmed(revision,liveStock,liveProduct,chosen);
    tx.update(productRef,{'costLotState':state.toMap()});
    return state;
  });
}

Future<CostLotChoice?> chooseSaleCostLot(BuildContext context,String productId,int quantity) async {
  try {
    if(quantity<=0) throw StateError('أدخل كمية البيع أولًا');
    final snaps=await Future.wait([
      db.collection('products').doc(productId).get(_costLotServer),
      db.collection('stock').doc('main_$productId').get(_costLotServer),
    ]);
    final product=snaps[0].data(),stock=snaps[1].data();
    if(product==null||product['active']!=true||stock==null||snaps.any((s)=>s.metadata.isFromCache||s.metadata.hasPendingWrites))
      throw StateError('تعذر تأكيد الصنف أو المخزون من السيرفر');
    if(!context.mounted) return null;
    var state=CostLotState.parse(product['costLotState']);
    if(state==null || !state.matches(stock,product)){
      state=await _confirmCostLots(context,productId,product,stock);
    }
    if(state==null||!context.mounted)return null;
    final current=state;
    var recount=false;
    final result=await showDialog<CostLotChoice>(context:context,builder:(c)=>AlertDialog(scrollable:true,
      title:const Text('اختر دفعة الشراء الفعلية'),
      content:SizedBox(width:420,child:Column(mainAxisSize:MainAxisSize.min,children:[
        Text('الكمية المطلوبة: $quantity'),
        const Text('اختر دفعة واحدة تكفي الكمية. عند البيع من دفعتين، افصل الكمية في فاتورتين حتى يثبت سعر كل دفعة.'),
        for(final lot in current.lots) if(lot.remaining>0) ListTile(
          enabled:lot.remaining>=quantity,title:Text('فاتورة شراء ${lot.label}'),
          subtitle:Text('متبقي: ${lot.remaining} | التكلفة: ${vibVoucherMoney(lot.unitCost)} ج'),
          trailing:const Icon(Icons.chevron_left),onTap:lot.remaining>=quantity?
            ()=>Navigator.pop(c,CostLotChoice(current.revision,lot)):null),
        if(!current.lots.any((lot)=>lot.remaining>=quantity)) const Text('لا توجد دفعة واحدة تكفي الكمية المطلوبة',style:TextStyle(color:Colors.orangeAccent)),
      ])),actions:[TextButton(onPressed:()=>Navigator.pop(c),child:const Text('رجوع')),
        TextButton(onPressed:(){recount=true;Navigator.pop(c);},child:const Text('إعادة تأكيد الجرد'))]));
    if(recount && context.mounted) {
      final recalculated=await _confirmCostLots(context,productId,product,stock);
      if(recalculated!=null && context.mounted)return chooseSaleCostLot(context,productId,quantity);
    }
    return result;
  } catch(e) {
    if(context.mounted) await showInvoiceSaveProblem(context,'${e}',title:'تعذر تحديد الدفعة');
    return null;
  }
}

// Maintain an already-confirmed manager ledger only when the preceding stock is
// exactly the expected stock. Otherwise keep it stale for physical recount.
Map<String,dynamic> _costLotAfterPurchase(Map<String,dynamic> product, Map<String,dynamic>? stock,
    String purchaseId,String label,int quantity,double cost) {
  if(!hasCostLotState(product)) return {};
  final state=CostLotState.parse(product['costLotState']);
  final next=state!=null && state.matches(stock,product)
    ? state.purchased(CostLot(purchaseId,label,cost,quantity,quantity),purchaseId):null;
  return next==null?{'costLotState.invalidated':true}:{'costLotState':next.toMap()};
}

Map<String,dynamic> _costLotAfterSaleReturn(Map<String,dynamic>? product,Map<String,dynamic>? stock,
    Map<String,dynamic> item,int quantity,String returnId) {
  if(!hasCostLotState(product))return {};
  final state=CostLotState.parse(product?['costLotState']);
  final id=item['costLotPurchaseId'],cost=item['purchasePriceAtSale'];
  final next=state!=null && state.matches(stock,product) && id is String && cost is num
    ? state.restored(id,cost.toDouble(),quantity,returnId):null;
  return next==null?{'costLotState.invalidated':true}:{'costLotState':next.toMap()};
}
