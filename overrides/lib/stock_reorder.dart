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
    rows.sort((a,b) => a.name.compareTo(b.name) != 0 ? a.name.compareTo(b.name) : a.id.compareTo(b.id));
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
      final layout=await _VibGoldReportLayout.load(font);
      pdf.addPage(pw.MultiPage(pageTheme:layout.pageTheme,maxPages:1000,
        header:(_)=>layout.heading('طلب شراء',subtitle:'المورد: $supplierName',
          period:DateFormat('dd/MM/yyyy HH:mm').format(DateTime.now())),
        footer:layout.footer,build:(_)=>[
          layout.text('طلب شراء مقترح فقط — لا يرحل أي حركة مالية أو مخزنية',size:10),
          pw.SizedBox(height:12),
          layout.table(['الكمية المطلوبة','الصنف'],[1,4],
            chosen.map((r)=>['${quantities[r.id]}',r.name]).toList(),numeric:{0},amounts:{0}),
        ]));
      await Printing.sharePdf(bytes:await pdf.save(),filename:'VIB-PURCHASE-REQUEST.pdf');
    } catch(e) {
      if(mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('تعذر إرسال الطلب: $e')));
    } finally { if(mounted) setState(()=>busy=false); }
  }

  static const _labelStyle=TextStyle(color:homeGold,fontSize:13,fontWeight:FontWeight.w800,height:1.15);
  static const _bodyStyle=TextStyle(color:Colors.white,fontSize:12,fontWeight:FontWeight.w700,height:1.2);

  Widget _filters(List<_ReorderRow> rows) {
    final buttonStyle=OutlinedButton.styleFrom(
      minimumSize:const Size(0,36),padding:const EdgeInsets.symmetric(horizontal:6),
      visualDensity:VisualDensity.compact,textStyle:_labelStyle,
    );
    return Padding(padding:const EdgeInsets.fromLTRB(10,4,10,4),
      child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Row(children:[
          Expanded(child:DropdownButton<int>(isExpanded:true,isDense:true,style:_labelStyle,value:days,
            items:const [
              DropdownMenuItem(value:7,child:Text('آخر 7 أيام')),
              DropdownMenuItem(value:30,child:Text('آخر 30 يوم')),
              DropdownMenuItem(value:90,child:Text('آخر 90 يوم')),
            ],onChanged:(v){if(v!=null)reload(v);})),
          IconButton(onPressed:()=>reload(),icon:const Icon(Icons.refresh,size:20,color:homeGold),
            tooltip:'تحديث من الخادم',visualDensity:VisualDensity.compact),
        ]),
        const SizedBox(height:4),
        DropdownButton<String>(isExpanded:true,isDense:true,style:_labelStyle,value:filter,
          items:const [
            DropdownMenuItem(value:'need',child:Text('مقترح الشراء')),
            DropdownMenuItem(value:'best',child:Text('الأكثر مبيعًا')),
            DropdownMenuItem(value:'zero',child:Text('رصيد صفر')),
            DropdownMenuItem(value:'low',child:Text('قرب ينفد')),
            DropdownMenuItem(value:'slow',child:Text('بدون صافي مبيعات في الفترة',overflow:TextOverflow.ellipsis)),
            DropdownMenuItem(value:'negative',child:Text('رصيد سالب — مراجعة الجرد',overflow:TextOverflow.ellipsis)),
            DropdownMenuItem(value:'all',child:Text('كل الأصناف')),
          ],onChanged:(v){if(v!=null)setState(()=>filter=v);}),
        const SizedBox(height:5),
        TextField(style:_bodyStyle,decoration:const InputDecoration(
          isDense:true,hintText:'بحث عن صنف',hintStyle:_labelStyle,
          prefixIcon:Icon(Icons.search,size:18,color:homeGold),
          prefixIconConstraints:BoxConstraints(minWidth:34,minHeight:36),
          contentPadding:EdgeInsets.symmetric(vertical:9,horizontal:8),
          border:OutlineInputBorder()),onChanged:(v)=>setState(()=>search=v)),
        const SizedBox(height:6),
        DropdownButton<String>(isExpanded:true,isDense:true,style:_labelStyle,value:supplier,items:[
          const DropdownMenuItem(value:'',child:Text('اختر المورد (اختياري)')),
          ...suppliers.map((n)=>DropdownMenuItem(value:n,child:Text(n,maxLines:1,overflow:TextOverflow.ellipsis))),
        ],onChanged:(v)=>setState(()=>supplier=v??'')),
        const SizedBox(height:5),
        Text('النتائج: ${rows.length} | المحدد: ${selected.length}',style:_bodyStyle),
        const SizedBox(height:3),
        const Text('المقترح حسب صافي المبيعات لنفس الفترة. السالب يحتاج جردًا؛ الأصناف بلا رصيد مسجل مستبعدة. اختيار المورد يدوي.',style:TextStyle(
          color:Colors.white,fontSize:11,fontWeight:FontWeight.w700,height:1.2)),
        const SizedBox(height:4),
        Row(children:[
          Expanded(child:OutlinedButton(style:buttonStyle,onPressed:()=>setState((){
            for(final r in rows){if(r.suggested>0)selected[r.id]=r.suggested;}
          }),child:const Text('تحديد المقترح',style:_labelStyle))),
          const SizedBox(width:6),
          Expanded(child:OutlinedButton(style:buttonStyle,onPressed:()=>setState(()=>selected.clear()),
            child:const Text('مسح التحديد',style:_labelStyle))),
        ]),
      ]),
    );
  }

  @override Widget build(BuildContext context) => FutureBuilder<List<_ReorderRow>>(
    future:report,builder:(context,snapshot) {
      if(snapshot.connectionState != ConnectionState.done) return const Center(child:CircularProgressIndicator());
      if(snapshot.hasError) return Center(child:Column(mainAxisSize:MainAxisSize.min,children:[
        Text('تعذر تحميل تقرير حديث: ${snapshot.error}'),
        FilledButton(onPressed:()=>reload(),child:const Text('إعادة المحاولة'))]));
      final all=snapshot.data ?? const <_ReorderRow>[];
      final rows=all.where(matches).toList();
      if(filter=='best') {
        rows.sort((a,b) => b.sold.compareTo(a.sold) != 0
          ? b.sold.compareTo(a.sold) : a.name.compareTo(b.name));
      }
      return MediaQuery(
        data:MediaQuery.of(context).copyWith(textScaler:MediaQuery.textScalerOf(context).clamp(maxScaleFactor:1.25)),
        child:Column(children:[
          Expanded(child:ListView.builder(
            padding:EdgeInsets.zero,
            keyboardDismissBehavior:ScrollViewKeyboardDismissBehavior.onDrag,
            itemCount:rows.length+1,itemBuilder:(ctx,i){
              if(i==0)return _filters(rows);
              final r=rows[i-1];
              return VibStockReorderCompactRow(
                key:ValueKey(r.id),number:i,name:r.name,sold:r.sold,
                stock:r.stock,suggested:r.suggested,requested:selected[r.id],
                onChanged:r.stock<0?null:(v){if(v==true){edit(r);}else{setState(()=>selected.remove(r.id));}},
                onTap:r.stock<0?null:()=>edit(r),
              );
            },
          )),
          SafeArea(top:false,child:Padding(padding:const EdgeInsets.fromLTRB(10,4,10,6),
            child:SizedBox(width:double.infinity,child:FilledButton(
              style:FilledButton.styleFrom(minimumSize:const Size(0,38),
                padding:const EdgeInsets.symmetric(horizontal:8,vertical:8),
                visualDensity:VisualDensity.compact),
              onPressed:busy||selected.isEmpty?null:()=>share(all),
              child:const Text('مشاركة طلب الشراء PDF / واتساب',
                style:TextStyle(fontSize:13,fontWeight:FontWeight.w800)),
            )),
          )),
        ]),
      );
    });
}

/// Compact presentation only; no stock or posting logic.
class VibStockReorderCompactRow extends StatelessWidget {
  final int number, sold, stock, suggested;
  final String name;
  final int? requested;
  final ValueChanged<bool?>? onChanged;
  final VoidCallback? onTap;
  const VibStockReorderCompactRow({super.key,required this.number,required this.name,
    required this.sold,required this.stock,required this.suggested,this.requested,
    this.onChanged,this.onTap});

  @override Widget build(BuildContext context) => Column(children:[
    InkWell(onTap:onTap,child:Padding(padding:const EdgeInsets.symmetric(horizontal:8,vertical:3),
      child:Row(children:[
        Checkbox(value:requested!=null,onChanged:onChanged,visualDensity:VisualDensity.compact),
        Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Tooltip(message:name,child:Text('$number. $name',
            maxLines:2,overflow:TextOverflow.ellipsis,style:const TextStyle(
              color:Colors.white,fontSize:13,fontWeight:FontWeight.w800,height:1.08))),
          const SizedBox(height:2),
          Wrap(spacing:8,runSpacing:1,children:[
            Text('رصيد: $stock',style:const TextStyle(color:homeGold,
              fontSize:11,fontWeight:FontWeight.w800,height:1.1)),
            Text('المباع: $sold',style:const TextStyle(color:Colors.white,
              fontSize:11,fontWeight:FontWeight.w700,height:1.1)),
            Text('مقترح: $suggested',style:const TextStyle(color:Colors.white,
              fontSize:11,fontWeight:FontWeight.w700,height:1.1)),
            if(requested!=null)Text('طلب: $requested',style:const TextStyle(
              color:homeGold,fontSize:11,fontWeight:FontWeight.w800,height:1.1)),
          ]),
        ])),
      ]),
    )),
    const Divider(height:1,thickness:1,color:Color(0xFF362B18)),
  ]);
}
