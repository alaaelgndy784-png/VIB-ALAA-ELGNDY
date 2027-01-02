part of 'main.dart';

void openInventoryPrices(BuildContext context) => Navigator.push(context, MaterialPageRoute(builder: (_) =>
  const Directionality(textDirection: TextDirection.rtl, child: InventoryPriceAdjustment())));

class InventoryPriceAdjustment extends StatefulWidget {
  const InventoryPriceAdjustment({super.key});
  @override State<InventoryPriceAdjustment> createState() => _InventoryPriceAdjustmentState();
}

class _InventoryPriceAdjustmentState extends State<InventoryPriceAdjustment> {
  final percent = TextEditingController(), search = TextEditingController();
  List<QueryDocumentSnapshot<Map<String, dynamic>>> products = [];
  final selected = <String>{};
  List<Map<String, dynamic>>? preview;
  String field = 'price', category = 'الكل', error = '', operation = '';
  bool increase = true, loading = true, saving = false, attempted = false;
  int completed = 0;
  @override void initState() { super.initState(); load(); }
  @override void dispose() { percent.dispose(); search.dispose(); super.dispose(); }
  Future<void> load() async {
    try {
      final data = await db.collection('products').get(const GetOptions(source: Source.server));
      final pending = (await db.collection('settings').doc('priceChangePending_${FirebaseAuth.instance.currentUser!.uid}').get(const GetOptions(source: Source.server))).data();
      if (!mounted) return;
      setState(() { products = data.docs.where((d) => d.data()['active'] == true).toList()
        ..sort((a,b) => '${a.data()['name']}'.compareTo('${b.data()['name']}')); loading = false;
        if(pending?['status']=='pending') {
          preview=(pending!['rows'] as List).map((r)=>Map<String,dynamic>.from(r as Map)).toList();
          operation=pending['operationId'] as String; field=pending['field'] as String;
          increase=pending['increase'] as bool; percent.text='${pending['percent']}'; attempted=true;
          error='يوجد تعديل أسعار لم يكتمل؛ اضغط استكمال التعديل. الأصناف المكتملة لن تُعدّل مرتين.';
        }
      });
    } catch (e) { if (mounted) setState(() { loading = false; error = 'تعذر تحميل الأصناف: $e'; }); }
  }
  List<QueryDocumentSnapshot<Map<String, dynamic>>> get filtered => products.where((p) =>
    (category == 'الكل' || '${p.data()['category'] ?? 'غير مصنف'}' == category) &&
    '${p.data()['name']}'.toLowerCase().contains(search.text.trim().toLowerCase())).toList();
  String get label => field == 'price' ? 'سعر البيع' : field == 'purchasePrice' ? 'سعر الشراء' : 'الشراء والبيع';
  void prepare() {
    try {
      final text = percent.text.trim().replaceAll('٫', '.').replaceAllMapped(RegExp('[٠-٩]'), (m) => '${'٠١٢٣٤٥٦٧٨٩'.indexOf(m[0]!)}');
      final rate = double.tryParse(text);
      if (rate == null || selected.isEmpty) throw StateError('اختار الأصناف واكتب النسبة');
      final fields = field == 'both' ? ['purchasePrice','price'] : [field];
      final plan = <Map<String, dynamic>>[];
      for (final p in products.where((p) => selected.contains(p.id))) {
        final before = <String, num>{}, after = <String, num>{};
        for (final key in fields) {
          final value = p.data()[key];
          if (value is! num) throw StateError('السعر غير مسجل للصنف: ${p.data()['name']}');
          before[key] = value; after[key] = adjustedInventoryPrice(value, rate, increase: increase);
        }
        if (fields.any((k) => before[k] != after[k])) plan.add({'id':p.id,'name':p.data()['name'],'before':before,'after':after});
      }
      if (plan.isEmpty) throw StateError('النسبة لا تغيّر الأسعار المختارة بعد التقريب');
      if (utf8.encode(jsonEncode(plan)).length > 800000) throw StateError('اختار عددًا أقل من الأصناف في العملية الواحدة');
      setState(() { preview = plan; error = ''; completed = 0; operation = db.collection('settings').doc().id; });
    } catch (e) { setState(() => error = '$e'); }
  }
  Future<void> apply() async {
    if (saving || preview == null) return;
    setState(() {saving = true; attempted = true; error = '';});
    try {
      final actor = FirebaseAuth.instance.currentUser!.uid;
      final pendingRef=db.collection('settings').doc('priceChangePending_$actor');
      await db.runTransaction((tx) async {
        final owner=await tx.get(db.collection('users').doc(actor));
        final pending=await tx.get(pendingRef);
        if(owner.data()?['role']!='owner'||owner.data()?['active']!=true)throw StateError('تعديل الأسعار للمدير فقط');
        if(pending.data()?['status']=='pending'&&pending.data()?['operationId']!=operation)throw StateError('يوجد تعديل آخر؛ أعد فتح الشاشة لاستكماله');
        tx.set(pendingRef,{'kind':'inventoryPriceOperation','status':'pending','operationId':operation,'rows':preview,
          'field':field,'increase':increase,'percent':percent.text,'actorId':actor,'updatedAt':FieldValue.serverTimestamp()});
      });
      for (int start = 0; start < preview!.length; start += 20) {
        final chunk = preview!.skip(start).take(20).toList();
        await db.runTransaction((tx) async {
          final owner = await tx.get(db.collection('users').doc(actor));
          final pending=await tx.get(pendingRef);
          if (owner.data()?['role'] != 'owner' || owner.data()?['active'] != true) throw StateError('تعديل الأسعار للمدير فقط');
          if(pending.data()?['operationId']!=operation||pending.data()?['status']!='pending')throw StateError('عملية التعديل تغيّرت؛ أعد فتح الشاشة');
          final live = <String, DocumentSnapshot<Map<String,dynamic>>>{};
          final markers = <String, DocumentSnapshot<Map<String,dynamic>>>{};
          for (final row in chunk) {
            final id = row['id'] as String;
            markers[id] = await tx.get(db.collection('settings').doc('priceChange_${operation}_$id'));
            live[id] = await tx.get(db.collection('products').doc(id));
          }
          for (final row in chunk) {
            final id = row['id'] as String;
            if (markers[id]!.exists) continue;
            final before = Map<String,num>.from(row['before'] as Map);
            final data = live[id]!.data();
            if (data == null || data['active'] != true || before.keys.any((k) => data[k] != before[k])) {
              throw StateError('سعر الصنف تغيّر؛ راجع الأسعار الجديدة: ${row['name']}');
            }
          }
          for (final row in chunk) {
            final id = row['id'] as String;
            if (markers[id]!.exists) continue;
            tx.update(live[id]!.reference, {...Map<String,num>.from(row['after'] as Map), 'updatedAt':FieldValue.serverTimestamp()});
            tx.set(markers[id]!.reference, {'kind':'inventoryPriceChange','operationId':operation,'productId':id,
              'productName':row['name'],'before':row['before'],'after':row['after'],'actorId':actor,'createdAt':FieldValue.serverTimestamp()});
          }
        });
        if (mounted) setState(() => completed = start + chunk.length);
      }
      await db.runTransaction((tx)async{
        final pending=await tx.get(pendingRef);
        if(pending.data()?['operationId']==operation)tx.update(pendingRef,{'status':'completed','updatedAt':FieldValue.serverTimestamp()});
      });
      if (!mounted) return;
      await showDialog<void>(context: context, builder: (c) => AlertDialog(title: const Text('تم تعديل الأسعار'),
        content: Text('تم تحديث أسعار ${preview!.length} صنفًا بنجاح.'),
        actions:[FilledButton(onPressed:()=>Navigator.pop(c),child:const Text('تمام'))]));
      if (mounted) Navigator.pop(context);
    } catch (e) { if (mounted) setState(() => error = 'تم تنفيذ $completed من ${preview!.length}. $e\nإعادة المحاولة لا تكرر التعديل على الأصناف المكتملة.'); }
    finally { if (mounted) setState(() => saving = false); }
  }
  Future<void> cancelRemaining() async {
    final yes=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(title:const Text('إلغاء بقية التعديل'),
      content:const Text('الأسعار التي تم حفظها ستظل كما هي. سيتم إلغاء الأصناف التي لم تُعدّل فقط.'),
      actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('رجوع')),FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('إلغاء البقية'))]))??false;
    if(!yes||!mounted)return;
    setState(()=>saving=true);
    try{
      final ref=db.collection('settings').doc('priceChangePending_${FirebaseAuth.instance.currentUser!.uid}');
      await db.runTransaction((tx)async{final snap=await tx.get(ref);if(snap.data()?['operationId']==operation)tx.update(ref,{'status':'cancelled','updatedAt':FieldValue.serverTimestamp()});});
      if(mounted)Navigator.pop(context);
    }catch(e){if(mounted)setState(()=>error='تعذر إلغاء البقية: $e');}
    finally{if(mounted)setState(()=>saving=false);}
  }
  @override Widget build(BuildContext context) => PopScope(canPop: !saving, child: Scaffold(
    appBar: AppBar(title: const Text('زيادة / تخفيض أسعار الأصناف')),
    body: loading ? const Center(child:CircularProgressIndicator()) : Column(children:[
      if (error.isNotEmpty) Padding(padding:const EdgeInsets.all(12),child:Text(error,style:const TextStyle(color:homeGold,fontWeight:FontWeight.w700))),
      if (preview == null) ...[
        Flexible(child:SingleChildScrollView(child:Padding(padding:const EdgeInsets.all(12),child:Column(children:[
          DropdownButtonFormField<String>(value:field,decoration:const InputDecoration(labelText:'الأسعار المطلوب تعديلها'),items:const[
            DropdownMenuItem(value:'price',child:Text('سعر البيع')),DropdownMenuItem(value:'purchasePrice',child:Text('سعر الشراء')),
            DropdownMenuItem(value:'both',child:Text('سعر الشراء والبيع'))],onChanged:(v)=>setState(()=>field=v!)),
          Row(children:[Expanded(child:TextField(controller:percent,keyboardType:const TextInputType.numberWithOptions(decimal:true),decoration:const InputDecoration(labelText:'النسبة ٪'))),
            const SizedBox(width:12),DropdownButton<bool>(value:increase,items:const[DropdownMenuItem(value:true,child:Text('زيادة +')),DropdownMenuItem(value:false,child:Text('نقصان −'))],onChanged:(v)=>setState(()=>increase=v!))]),
          DropdownButtonFormField<String>(value:category,decoration:const InputDecoration(labelText:'تصفية بالفئة'),items:{'الكل',...products.map((p)=>'${p.data()['category'] ?? 'غير مصنف'}')}.map((v)=>DropdownMenuItem(value:v,child:Text(v))).toList(),onChanged:(v)=>setState(()=>category=v!)),
          TextField(controller:search,decoration:const InputDecoration(labelText:'بحث عن صنف',prefixIcon:Icon(Icons.search)),onChanged:(_)=>setState((){})),
          Wrap(spacing:12,children:[TextButton(onPressed:()=>setState(()=>selected.addAll(filtered.map((p)=>p.id))),child:const Text('تحديد كل النتائج')),
            TextButton(onPressed:()=>setState(()=>selected.clear()),child:const Text('إلغاء التحديد')),Text('المختار: ${selected.length}')]),
        ])))),
        Expanded(child:ListView.builder(itemCount:filtered.length,itemBuilder:(c,i){final p=filtered[i];return CheckboxListTile(value:selected.contains(p.id),title:Text('${p.data()['name']}'),subtitle:Text('شراء: ${p.data()['purchasePrice'] ?? 'غير مسجل'} • بيع: ${p.data()['price'] ?? 'غير مسجل'}'),onChanged:(v)=>setState(()=>v==true?selected.add(p.id):selected.remove(p.id)));})),
        Padding(padding:const EdgeInsets.all(12),child:FilledButton.icon(onPressed:prepare,icon:const Icon(Icons.visibility),label:const Text('معاينة الأسعار الجديدة'))),
      ] else ...[
        Padding(padding:const EdgeInsets.all(12),child:Text('$label • ${increase ? 'زيادة' : 'نقصان'} ${percent.text}٪ • ${preview!.length} صنفًا\nالتعديل يطبق على السعر الحالي. الفواتير المحفوظة تحتفظ بأسعارها.')),
        Expanded(child:ListView(children:preview!.map((r)=>ListTile(title:Text('${r['name']}'),subtitle:Text((r['before'] as Map).keys.map((k)=>'${k=='price'?'بيع':'شراء'}: ${(r['before'][k] as num).toStringAsFixed(2)} ← ${(r['after'][k] as num).toStringAsFixed(2)}').join('\n')))).toList())),
        if(saving) Padding(padding:const EdgeInsets.all(12),child:Text('جارٍ الحفظ: $completed / ${preview!.length}')),
        SafeArea(child:Padding(padding:const EdgeInsets.all(12),child:Wrap(spacing:12,children:[
          if(!attempted) TextButton(onPressed:saving?null:()=>setState(()=>preview=null),child:const Text('رجوع للاختيار')),
          if(attempted) TextButton(onPressed:saving?null:cancelRemaining,child:const Text('إلغاء بقية التعديل')),
          FilledButton(onPressed:saving?null:apply,child:Text(saving?'جارٍ الحفظ…':attempted?'استكمال التعديل':'تأكيد تعديل الأسعار')),
        ]))),
      ],
    ]),
  ));
}

class InvoiceReturnPage extends StatefulWidget {
  final String type;
  const InvoiceReturnPage({super.key,required this.type});
  @override State<InvoiceReturnPage> createState()=>_InvoiceReturnPageState();
}
class _InvoiceReturnPageState extends State<InvoiceReturnPage> {
  final number=TextEditingController();
  List<QueryDocumentSnapshot<Map<String,dynamic>>> invoices=[];
  String error='';bool loading=false;
  late DateTime fromDate,toDate;
  bool get sales=>widget.type=='sales';
  @override void initState(){super.initState();final today=DateTime.now();fromDate=DateTime(today.year,today.month,today.day);toDate=fromDate;}
  @override void dispose(){number.dispose();super.dispose();}
  Future<void> chooseDate(bool start) async {
    final current=start?fromDate:toDate;
    final value=await showDatePicker(context:context,initialDate:current,firstDate:DateTime(2000),lastDate:DateTime(2100));
    if(value==null||!mounted)return;
    setState(()=>start?fromDate=DateTime(value.year,value.month,value.day):toDate=DateTime(value.year,value.month,value.day));
  }
  Future<void> find() async {
    setState((){loading=true;error='';invoices=[];});
    try {
      if(toDate.isBefore(fromDate))throw StateError('تاريخ النهاية لازم يكون بعد تاريخ البداية أو نفس اليوم');
      final key=number.text.trim();
      final query=db.collection(widget.type);
      final endExclusive=DateTime(toDate.year,toDate.month,toDate.day+1);
      final result=await query.where('createdAt',isGreaterThanOrEqualTo:Timestamp.fromDate(fromDate))
        .where('createdAt',isLessThan:Timestamp.fromDate(endExclusive)).orderBy('createdAt',descending:true)
        .limit(1000).get(const GetOptions(source:Source.server));
      var rows=result.docs.where((d)=>visibleAfterReset(d.data())).toList();
      if(key.isNotEmpty){
        final resolved=await resolveInvoiceNumber(widget.type,key);
        rows=rows.where((d)=>d.id==key||d.id==resolved||'${d.data()['invoiceNumber']??''}'==key||'${d.data()['internalNumber']??''}'==key).toList();
      }
      if(mounted)setState((){invoices=rows;if(result.docs.length==1000)error='تم عرض 1000 فاتورة كحد أقصى؛ ضيّق الفترة إذا لم تظهر الفاتورة المطلوبة.';});
    }catch(e){if(mounted)setState(()=>error='تعذر تحميل الفواتير: $e');}
    finally{if(mounted)setState(()=>loading=false);}
  }
  Future<void> openReturnOptions(String id,Map<String,dynamic> data) async {
    final returned=data['status']=='returned';
    await showModalBottomSheet<void>(context:context,builder:(sheetContext)=>SafeArea(child:Wrap(children:[
      ListTile(leading:const Icon(Icons.assignment_return_outlined),title:const Text('إرجاع صنف من الفاتورة'),
        enabled:!returned,onTap:(){Navigator.pop(sheetContext);if(!returned){if(sales){confirmPartialSalesReturn(context,id);}else{confirmPartialPurchaseReturn(context,id);}}}),
      ListTile(leading:const Icon(Icons.undo),title:const Text('إرجاع الفاتورة كاملة'),
        enabled:!returned,onTap:(){Navigator.pop(sheetContext);if(!returned)confirmReturn(context,widget.type,id,data);}),
    ])));
  }
  @override Widget build(BuildContext context)=>Column(children:[
    Padding(padding:const EdgeInsets.fromLTRB(10,4,10,4),child:Column(children:[
      Row(children:[
        Expanded(child:OutlinedButton(onPressed:loading?null:()=>chooseDate(true),
          style:OutlinedButton.styleFrom(padding:const EdgeInsets.symmetric(horizontal:4),visualDensity:VisualDensity.compact),
          child:FittedBox(fit:BoxFit.scaleDown,child:Text('من: ${DateFormat('dd/MM/yyyy').format(fromDate)}',
            style:const TextStyle(fontSize:12,fontWeight:FontWeight.w800))))),
        const SizedBox(width:6),
        Expanded(child:OutlinedButton(onPressed:loading?null:()=>chooseDate(false),
          style:OutlinedButton.styleFrom(padding:const EdgeInsets.symmetric(horizontal:4),visualDensity:VisualDensity.compact),
          child:FittedBox(fit:BoxFit.scaleDown,child:Text('إلى: ${DateFormat('dd/MM/yyyy').format(toDate)}',
            style:const TextStyle(fontSize:12,fontWeight:FontWeight.w800))))),
      ]),
      Row(children:[
        Expanded(child:TextField(controller:number,
          style:const TextStyle(color:Colors.white,fontSize:13,fontWeight:FontWeight.w800),
          decoration:const InputDecoration(isDense:true,hintText:'رقم الفاتورة (اختياري)'),
          onChanged:(_)=>setState((){}),onSubmitted:(_)=>find())),
        TextButton(onPressed:loading?null:find,style:TextButton.styleFrom(padding:const EdgeInsets.symmetric(horizontal:6),visualDensity:VisualDensity.compact),child:const Text('بحث في الفترة',style:TextStyle(fontSize:12,fontWeight:FontWeight.w800,color:homeGold))),
        Tooltip(message:sales?'مرتجع المبيعات يضيف الكميات إلى مخزون الفاتورة.':'مرتجع المشتريات يخصم الكميات من المخزون الرئيسي.',
          child:const Icon(Icons.info_outline,color:homeGold,size:20)),
      ]),
    ])),
    if(error.isNotEmpty)Text(error,style:const TextStyle(color:homeGold,fontWeight:FontWeight.w700)),
    if(loading)const CircularProgressIndicator(),
    Expanded(child:ListView(children:invoices.map((d){
      final data=d.data(),partial=(data['partialReturnTotal'] as num?)?.toDouble()??0;
      final state=data['status']=='returned'?'تم إرجاعها بالكامل':partial>0?'تم تسجيل مرتجع أصناف بقيمة ${partial.toStringAsFixed(2)}':'اضغط لاختيار الفاتورة ونوع المرتجع';
      return Card(child:ListTile(
        title:Text('فاتورة ${invoiceDisplayNumber(widget.type,d.id,data)}'),
        subtitle:Text('${data[sales?'customerName':'supplierName'] ?? ''}\n${formatDate(data['createdAt'])} • الإجمالي: ${data['total']}\n$state'),
        trailing:const Icon(Icons.chevron_left),
        onTap:()=>openReturnOptions(d.id,data),
      ));
    }).toList())),
  ]);
}

