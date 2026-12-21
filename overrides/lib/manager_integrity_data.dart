import 'moving_weighted_average.dart';

class IntegrityIssue {
  final String section, title, detail;
  const IntegrityIssue(this.section,this.title,this.detail);
}
class IntegrityResult {
  final Map<String,int> checked;
  final List<IntegrityIssue> issues;
  const IntegrityResult(this.checked,this.issues);
}

num? _number(Object? v) => v is num && v.isFinite ? v : null;
int? _cents(Object? v) { final n=_number(v);return n==null ? null : (n*100).round(); }
String _name(Map<String,dynamic> d,String fallback) => (d['name']??d['productName']??fallback).toString();
String _invoiceId(Map<String,dynamic> d,String id) => (d['internalNumber']??d['invoiceNumber']??id).toString();
List<Map<String,dynamic>> _lines(Map<String,dynamic> d) {
  final raw=d['items'];
  if(raw is List && raw.isNotEmpty) return raw.whereType<Map>().map((x)=>Map<String,dynamic>.from(x)).toList();
  return [d];
}
typedef IntegrityCollections=Map<String,Map<String,Map<String,dynamic>>>;

class _Last {
  final int time;
  final num value;
  final bool ambiguous;
  const _Last(this.time,this.value,[this.ambiguous=false]);
}
Map<String,_Last> _latest(Iterable<Map<String,dynamic>> rows,
    String Function(Map<String,dynamic>) key) {
  final out=<String,_Last>{};
  for(final row in rows) {
    final time=row['_auditTime'],value=_number(row['balanceAfter']);
    if(time is! int || value==null) continue;
    final k=key(row), old=out[k];
    if(old==null || time>old.time) out[k]=_Last(time,value);
    else if(time==old.time && (old.ambiguous || (old.value-value).abs()>0.01))
      out[k]=_Last(time,value,true);
  }
  return out;
}

/// A read-only audit, not a balance rebuild. Comparing the last recorded
/// movement cannot establish the cause of a discrepancy or opening balances.
IntegrityResult auditManagerIntegrity(IntegrityCollections collections) {
  Map<String,Map<String,dynamic>> rows(String k)=>collections[k]??{};
  final issues=<IntegrityIssue>[],checked=<String,int>{};
  void add(String section,String title,String detail)=>issues.add(IntegrityIssue(section,title,detail));
  final products=rows('products');
  checked['الأصناف']=products.length;
  for(final e in products.entries) {
    final p=e.value;
    if(p['active']==false)continue;
    if(weightedCostNeedsReview(p)) add('المخزون والتكلفة',_name(p,e.key),'متوسط التكلفة يحتاج مراجعة: تعديل قديم أو شراء من نسخة مختلفة');
    final cost=validRecordedCost(p['purchasePrice']),price=validRecordedCost(p['price']);
    if(cost!=null && price!=null && price+0.0000001<cost)
      add('المخزون والتكلفة',_name(p,e.key),'سعر البيع الحالي أقل من تكلفة الوحدة');
  }
  final stockLast=_latest(rows('stockMovements').values,(m)=>'${m['branchId']}_${m['productId']}');
  checked['أرصدة المخزون']=rows('stock').length;
  checked['حركات المخزون']=rows('stockMovements').length;
  for(final e in rows('stock').entries) {
    final d=e.value, p=products[d['productId']],q=_number(d['quantity']);
    final name=p==null ? (d['productName']??e.key).toString() : _name(p,e.key);
    if(q==null || q!=q.toInt()) add('المخزون والتكلفة',name,'كمية المخزون غير صالحة');
    else if(q<0) add('المخزون والتكلفة',name,'رصيد مخزون بالسالب: $q');
    else if(q>0 && p!=null && validRecordedCost(p['purchasePrice'])==null)
      add('المخزون والتكلفة',name,'رصيد موجود بدون تكلفة صالحة');
    if(p==null) add('المخزون والتكلفة',name,'سجل مخزون يشير إلى صنف غير موجود');
    final last=stockLast['${d['branchId']}_${d['productId']}'];
    if(q!=null && last!=null && !last.ambiguous && q!=last.value)
      add('المخزون والتكلفة',name,'الرصيد الحالي $q يختلف عن آخر حركة مسجلة ${last.value}؛ يلزم مراجعة سبب التسوية');
  }
  for(final type in ['sales','purchases']) {
    final sale=type=='sales',section=sale?'المبيعات والأرباح':'المشتريات';
    var count=0;
    for(final e in rows(type).entries) {
      final d=e.value;
      if(d['status']!='completed' && d['status']!='returned')continue;
      count++;
      final title='فاتورة ${_invoiceId(d,e.key)}';
      final total=_cents(d['total']),paid=_cents(d['paid']),due=_cents(d['due']);
      if(total==null || paid==null || due==null) {
        add(section,title,'إجمالي أو مدفوع أو متبقي غير مسجل');
      } else if((total-paid-due).abs()>1) add(section,title,'المدفوع والمتبقي لا يطابقان إجمالي الفاتورة');
      var lineTotal=0, allTotals=true;
      for(final line in _lines(d)) {
        final item=(line['productName']??line['productId']??'صنف قديم').toString();
        final quantity=_number(line['quantity']);
        final rawPrice=validRecordedCost(line[sale?'unitPrice':'unitCost']);
        final amount=_cents(line['lineTotal']??line['total']);
        if(quantity==null || quantity<=0 || rawPrice==null)
          add(section,title,'بند غير مكتمل: $item');
        if(amount==null) {allTotals=false;add(section,title,'إجمالي بند غير مسجل: $item');}
        else {lineTotal+=amount;
          if(quantity!=null && rawPrice!=null && (amount-(quantity*rawPrice*100).round()).abs()>1)
            add(section,title,'فرق بين السعر × الكمية وإجمالي البند: $item');
        }
        if(!products.containsKey(line['productId']))add(section,title,'مرجع صنف غير موجود حاليًا (قد يكون صنفًا قديمًا محذوفًا): $item');
        if(sale) {
          final historical=validRecordedCost(line['purchasePriceAtSale']);
          if(historical==null)add(section,title,'تكلفة البيع التاريخية غير مسجلة: $item');
          else if(rawPrice!=null && rawPrice+0.0000001<historical)
            add(section,title,'بيع أقل من التكلفة التاريخية: $item');
        }
      }
      if(total!=null && allTotals && (total-lineTotal).abs()>1)
        add(section,title,'مجموع البنود لا يطابق إجمالي الفاتورة');
    }
    checked[section]=count;
  }
  for(final type in ['salesReturns','purchaseReturns']) {
    final sale=type=='salesReturns',section=sale?'مرتجعات المبيعات':'مرتجعات المشتريات';
    final source=rows(sale?'sales':'purchases');
    checked[section]=rows(type).length;
    for(final e in rows(type).entries) {
      final d=e.value, title='مرتجع ${_invoiceId(d,e.key)}';
      final original=d['sourceInvoiceId'];
      if(original is! String || !source.containsKey(original))
        add(section,title,'الفاتورة الأصلية غير موجودة بين السجلات المقروءة');
      final total=_cents(d['total']),cash=_cents(d['cashRefund']),debt=_cents(d['debtReduction']);
      if(total==null || total<0)add(section,title,'قيمة المرتجع غير صالحة');
      if(total!=null && cash!=null && debt!=null && (total-cash-debt).abs()>1)
        add(section,title,'تسوية نقدية وآجلة لا تطابق قيمة المرتجع');
    }
  }
  final receipts=rows('receipts');checked['سندات القبض']=receipts.length;
  for(final e in receipts.entries) {
    final d=e.value, value=_number(d['amount']);
    if(value==null || value<=0)add('السداد والصندوق','سند ${d['receiptNumber']??e.key}','قيمة السند غير صالحة');
  }
  final movements=rows('accountMovements');
  checked['حركات الحسابات']=movements.length;
  final accountLast=_latest(movements.values,(m)=>m['accountType']=='cash'?'cash':'${m['accountType']}_${m['accountId']}');
  for(final type in ['customers','suppliers']) {
    final section=type=='customers'?'العملاء':'الموردون';
    checked[section]=rows(type).length;
    for(final e in rows(type).entries) {
      final d=e.value,balance=_number(d['balance']),last=accountLast['${type}_${e.key}'];
      if(balance==null)add(section,_name(d,e.key),'رصيد غير صالح');
      else if(last!=null && !last.ambiguous && (balance-last.value).abs()>0.01)
        add(section,_name(d,e.key),'الرصيد ${balance.toStringAsFixed(2)} يختلف عن آخر حركة ${last.value.toStringAsFixed(2)}؛ يلزم مراجعة');
    }
  }
  final cash=_number(rows('settings')['cash']?['balance']), lastCash=accountLast['cash'];
  if(cash==null)add('السداد والصندوق','الصندوق','رصيد الصندوق غير متاح أو غير صالح');
  else if(lastCash!=null && !lastCash.ambiguous && (cash-lastCash.value).abs()>0.01)
    add('السداد والصندوق','الصندوق','الرصيد الحالي يختلف عن آخر حركة مسجلة؛ يلزم مراجعة');
  for(final e in movements.entries) {
    final d=e.value;
    if(d['accountType']=='expenses' && _number(d['amount'])==null)
      add('السداد والصندوق','مصروف ${e.key}','قيمة المصروف غير مسجلة');
  }
  return IntegrityResult(checked,issues);
}
