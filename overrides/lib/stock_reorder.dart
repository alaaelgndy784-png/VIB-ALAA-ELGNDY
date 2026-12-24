part of 'main.dart';

class _ReorderRow {
  final String id, name;
  final int sold, stock;
  const _ReorderRow(this.id, this.name, this.sold, this.stock);
  int get suggested => reorderSuggestion(sold, stock);
}

class StockReorderPage extends StatefulWidget {
  const StockReorderPage({super.key});
  @override State<StockReorderPage> createState() => _StockReorderPageState();
}

class _StockReorderPageState extends State<StockReorderPage> {
  int days = 30;
  String filter = 'need', search = '', supplier = '';
  bool busy = false;
  final selected = <String,int>{};
  List<String> suppliers = [];
  late Future<List<_ReorderRow>> report;

  @override void initState() {
    super.initState();
    report = load();
  }

  Future<List<_ReorderRow>> load() async {
    final now = DateTime.now();
    final from = DateTime(now.year, now.month, now.day).subtract(Duration(days: days - 1));
    final end = DateTime(now.year, now.month, now.day + 1);
    final opts = const GetOptions(source: Source.server);
    Query<Map<String,dynamic>> range(String collection) => db.collection(collection)
        .where('createdAt', isGreaterThanOrEqualTo: Timestamp.fromDate(from))
        .where('createdAt', isLessThan: Timestamp.fromDate(end));
    final shots = await Future.wait<QuerySnapshot<Map<String,dynamic>>>([
      db.collection('products').get(opts),
      db.collection('stock').where('branchId', isEqualTo: 'main').get(opts),
      range('sales').get(opts),
      range('salesReturns').get(opts),
      db.collection('suppliers').get(opts),
    ]);
    final qty = <String,int>{};
    for (final d in shots[1].docs) {
      final row = d.data();
      final q = row['quantity'];
      final id = '${row['productId'] ?? ''}';
      if (id.isEmpty || q is! num || !q.isFinite || q != q.roundToDouble()) {
        throw StateError('كمية مخزون غير صحيحة — راجع الجرد');
      }
      if (qty.containsKey(id)) throw StateError('رصيد مكرر للصنف — راجع الجرد');
      qty[id] = q.toInt();
    }
    final sold = reorderNetQuantities(
      shots[2].docs.map((d) => d.data()).where(visibleAfterReset),
      shots[3].docs.map((d) => d.data()).where(visibleAfterReset),
    );
    final rows = <_ReorderRow>[];
    for (final d in shots[0].docs) {
      final p = d.data();
      if (p['active'] == false) continue;
      // No stock document is an unrecorded balance, not a verified zero.
      if (!qty.containsKey(d.id)) continue;
      rows.add(_ReorderRow(d.id, '${p['name'] ?? d.id}', sold[d.id] ?? 0, qty[d.id]!));
    }
    suppliers = shots[4].docs.where((d) => d.data()['active'] != false)
        .map((d) => '${d.data()['name'] ?? ''}').where((n) => n.trim().isNotEmpty).toSet().toList()..sort();
    if (supplier.isNotEmpty && !suppliers.contains(supplier)) supplier = '';
    rows.sort((a,b) => b.sold.compareTo(a.sold) != 0 ? b.sold.compareTo(a.sold) : a.name.compareTo(b.name));
    return rows;
  }

  void reload([int? period]) => setState(() {
    if (period != null) days = period;
    selected.clear();
    report = load();
  });

  bool matches(_ReorderRow r) {
    if (!r.name.toLowerCase().contains(search.toLowerCase())) return false;
    return switch(filter) {
      'need' => r.suggested > 0,
      'zero' => r.stock == 0,
      'low' => r.stock > 0 && (r.stock <= 5 || r.suggested > 0),
      'slow' => r.stock > 0 && r.sold <= 0,
      'negative' => r.stock < 0,
      'best' => r.sold > 0,
      _ => true,
    };
  }

  Future<void> edit(_ReorderRow row) async {
    final input = TextEditingController(text: '${selected[row.id] ?? row.suggested}');
    final value = await showDialog<int>(context:context,builder:(ctx)=>AlertDialog(
      title:Text(row.name), content:TextField(controller:input,keyboardType:TextInputType.number,
        decoration:const InputDecoration(labelText:'كمية طلب الشراء')),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('رجوع')),
        FilledButton(onPressed:(){ final q=int.tryParse(input.text.trim()); if(q!=null && q>=0) Navigator.pop(ctx,q); },
          child:const Text('حفظ'))]));
    input.dispose();
    if (!mounted || value == null) return;
    setState(() { if(value == 0) {selected.remove(row.id);} else {selected[row.id]=value;} });
  }

  Future<void> share(List<_ReorderRow> rows) async {
    if (busy || selected.isEmpty) return;
    final chosen = rows.where((r) => selected.containsKey(r.id)).toList();
    final quantities = Map<String,int>.from(selected);
    final supplierName = supplier.isEmpty ? 'غير محدد' : supplier;
    setState(() => busy = true);
    try {
      final font = pw.Font.ttf(await rootBundle.load('assets/fonts/DejaVuSans.ttf'));
      final pdf = pw.Document();
      pdf.addPage(pw.MultiPage(pageFormat:PdfPageFormat.a4,
        theme:pw.ThemeData.withFont(base:font,bold:font),
        textDirection:pw.TextDirection.rtl,
        build:(ctx)=>[
          pw.Text('VIB ALAA ELGNDY - طلب شراء',style:pw.TextStyle(fontSize:20)),
          pw.Text('المورد: $supplierName'),
          pw.Text(DateFormat('dd/MM/yyyy HH:mm').format(DateTime.now())),
          pw.Text('طلب شراء مقترح فقط — لا يرحل أي حركة مالية أو مخزنية'),
          pw.SizedBox(height:12),
          pw.TableHelper.fromTextArray(headers:['الصنف','الكمية المطلوبة'],
            data:chosen.map((r)=>[r.name,'${quantities[r.id]}']).toList()),
        ]));
      await Printing.sharePdf(bytes:await pdf.save(),filename:'VIB-PURCHASE-REQUEST.pdf');
    } catch(e) {
      if(mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('تعذر إرسال الطلب: $e')));
    } finally { if(mounted) setState(()=>busy=false); }
  }

  @override Widget build(BuildContext context) => FutureBuilder<List<_ReorderRow>>(
    future:report,builder:(context,snapshot) {
      if(snapshot.connectionState != ConnectionState.done) return const Center(child:CircularProgressIndicator());
      if(snapshot.hasError) return Center(child:Column(mainAxisSize:MainAxisSize.min,children:[
        Text('تعذر تحميل تقرير حديث: ${snapshot.error}'),
        FilledButton(onPressed:()=>reload(),child:const Text('إعادة المحاولة'))]));
      final all=snapshot.data ?? const <_ReorderRow>[];
      final rows=all.where(matches).toList();
      return Column(children:[
        Padding(padding:const EdgeInsets.all(8),child:Column(children:[
          Row(children:[
            Expanded(child:DropdownButton<int>(isExpanded:true,value:days,items:const [
              DropdownMenuItem(value:7,child:Text('آخر 7 أيام')),
              DropdownMenuItem(value:30,child:Text('آخر 30 يوم')),
              DropdownMenuItem(value:90,child:Text('آخر 90 يوم')),
            ],onChanged:(v){if(v!=null)reload(v);})),
            IconButton(onPressed:()=>reload(),icon:const Icon(Icons.refresh),tooltip:'تحديث من الخادم'),
          ]),
          DropdownButton<String>(isExpanded:true,value:filter,items:const [
            DropdownMenuItem(value:'need',child:Text('مقترح الشراء')),
            DropdownMenuItem(value:'best',child:Text('الأكثر مبيعًا')),
            DropdownMenuItem(value:'zero',child:Text('رصيد صفر')),
            DropdownMenuItem(value:'low',child:Text('قرب ينفد')),
            DropdownMenuItem(value:'slow',child:Text('بدون صافي مبيعات في الفترة')),
            DropdownMenuItem(value:'negative',child:Text('رصيد سالب — مراجعة الجرد')),
            DropdownMenuItem(value:'all',child:Text('كل الأصناف')),
          ],onChanged:(v){if(v!=null)setState(()=>filter=v);}),
          TextField(decoration:const InputDecoration(labelText:'بحث عن صنف'),onChanged:(v)=>setState(()=>search=v)),
          DropdownButton<String>(isExpanded:true,value:supplier,items:[
            const DropdownMenuItem(value:'',child:Text('اختر المورد (اختياري)')),
            ...suppliers.map((n)=>DropdownMenuItem(value:n,child:Text(n,overflow:TextOverflow.ellipsis))),
          ],onChanged:(v)=>setState(()=>supplier=v??'')),
          Text('النتائج: ${rows.length} | المحدد: ${selected.length} | المقترح يغطي فترة مماثلة بناء على صافي المبيعات'),
          const Text('الأرصدة السالبة تحتاج جردًا؛ الأصناف بلا سجل رصيد مستبعدة. اختيار الأصناف يدوي لكل مورد.',style:TextStyle(fontSize:12,fontWeight:FontWeight.w700)),
          Row(children:[
            Expanded(child:OutlinedButton(onPressed:()=>setState((){for(final r in rows){if(r.suggested>0)selected[r.id]=r.suggested;}}),child:const Text('تحديد المقترح'))),
            const SizedBox(width:8),
            Expanded(child:OutlinedButton(onPressed:()=>setState(()=>selected.clear()),child:const Text('مسح التحديد'))),
          ]),
        ])),
        Expanded(child:ListView.builder(itemCount:rows.length,itemBuilder:(ctx,i){
          final r=rows[i];
          return ListTile(
            leading:Checkbox(value:selected.containsKey(r.id),onChanged:r.stock<0?null:(v){if(v==true){edit(r);}else{setState(()=>selected.remove(r.id));}}),
            title:Text(r.name),
            subtitle:Text('صافي المباع: ${r.sold} | شراء مقترح: ${r.suggested}'),
            trailing:Column(mainAxisAlignment:MainAxisAlignment.center,children:[
              Text('رصيد: ${r.stock}',style:TextStyle(color:r.stock<=0?homeGold:r.stock<=5?homeGold:homeGold,fontWeight:FontWeight.w700)),
              if(selected.containsKey(r.id)) Text('طلب: ${selected[r.id]}'),
            ]),
            onTap:r.stock<0?null:()=>edit(r),
          );
        })),
        SafeArea(child:Padding(padding:const EdgeInsets.all(8),child:FilledButton(
          onPressed:busy||selected.isEmpty?null:()=>share(all),child:const Text('مشاركة طلب الشراء PDF / واتساب')))),
      ]);
    });
}
