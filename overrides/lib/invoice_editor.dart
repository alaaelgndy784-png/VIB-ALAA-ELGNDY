part of 'main.dart';

class VibGoldDocumentHeading extends StatelessWidget {
  final String title;
  final IconData icon;
  const VibGoldDocumentHeading({super.key,required this.title,required this.icon});
  @override Widget build(BuildContext context) => Column(mainAxisSize:MainAxisSize.min,children:[
    const Text('VIB  •  ALAA ELGNDY',textAlign:TextAlign.center,
      style:TextStyle(color:homeGold,fontSize:13,fontWeight:FontWeight.w800,letterSpacing:.8)),
    const SizedBox(height:4),
    Container(width:double.infinity,padding:const EdgeInsets.symmetric(vertical:7,horizontal:8),
      decoration:BoxDecoration(
        gradient:const LinearGradient(colors:[Color(0xFF211A0D),Color(0xFF080808),Color(0xFF211A0D)]),
        border:Border.all(color:gold),borderRadius:BorderRadius.circular(12)),
      child:Row(mainAxisAlignment:MainAxisAlignment.center,children:[
        Icon(icon,color:gold,size:21),const SizedBox(width:8),
        Flexible(child:Text(title,textAlign:TextAlign.center,style:const TextStyle(color:homeGold,fontWeight:FontWeight.bold,fontSize:18))),
      ])),
  ]);
}

class InvoiceEditorFrame extends StatelessWidget {
  final String title;
  final bool checkout;
  final double total;
  final bool tableMode;
  final bool luxury;
  final bool purchaseSellingPriceColumn;
  final int itemCount, quantityCount;
  final String invoiceNumber;
  final Widget body;
  final Widget? toolbar;
  final Widget? headerAction;
  final Widget? entryStatus;
  final List<Widget> actions;
  const InvoiceEditorFrame({super.key,required this.title,required this.checkout,required this.total,
    required this.body,required this.actions,this.toolbar,this.headerAction,this.entryStatus,this.tableMode=false,this.purchaseSellingPriceColumn=false,this.luxury=false,
    this.itemCount=0,this.quantityCount=0,this.invoiceNumber='يُخصص عند الحفظ'});
  @override Widget build(BuildContext context) => tableMode ? _tableFrame(context) : Dialog(
    backgroundColor:const Color(0xFF080808),insetPadding:const EdgeInsets.symmetric(horizontal:6,vertical:10),
    shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(16),side:const BorderSide(color:gold)),
    child:SizedBox(width:650,height:double.infinity,child:Padding(padding:const EdgeInsets.all(10),child:Column(children:[
      Padding(padding:const EdgeInsets.only(bottom:10),child:Row(children:[
        if(headerAction != null) headerAction!,
        Expanded(child:Text(title,textAlign:TextAlign.center,style:const TextStyle(fontSize:19,fontWeight:FontWeight.bold))),
        if(headerAction != null) const SizedBox(width:48),
      ])),
      if(!checkout && toolbar != null) Padding(padding:const EdgeInsets.only(bottom:10),child:toolbar!),
      Expanded(child:body),
      if(!checkout) Padding(padding:const EdgeInsets.symmetric(vertical:8),child:Row(children:[
        const Expanded(child:Text('الإجمالي',style:TextStyle(fontSize:15,fontWeight:FontWeight.w700))),
        Flexible(child:FittedBox(fit:BoxFit.scaleDown,child:Text('${total.toStringAsFixed(2)} ج.م',
          style:const TextStyle(color:homeGold,fontSize:22,fontWeight:FontWeight.bold)))),
      ])),
      const SizedBox(height:4),
      Wrap(alignment:WrapAlignment.end,spacing:8,runSpacing:4,children:actions),
    ]))),
  );
  Widget _tableFrame(BuildContext context) => Dialog(
    backgroundColor: const Color(0xFF080808),
    insetPadding: const EdgeInsets.symmetric(horizontal: 6, vertical: 12),
    shape: luxury ? RoundedRectangleBorder(borderRadius:BorderRadius.circular(16),side:const BorderSide(color:gold)) : null,
    child: SizedBox(width: 650,
      height: checkout ? (MediaQuery.sizeOf(context).height - MediaQuery.viewInsetsOf(context).bottom - 48).clamp(180.0, 640.0).toDouble() : double.infinity,
      child: Padding(padding: const EdgeInsets.all(8), child: Column(children: [
        Row(children: [if(headerAction != null) headerAction!,
          Expanded(child: luxury && MediaQuery.viewInsetsOf(context).bottom==0 ? VibGoldDocumentHeading(title:title,icon:Icons.receipt_long) : Text(title, textAlign: TextAlign.center, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: homeGold))),
        ]),
        if(!checkout) ...[
          if(MediaQuery.viewInsetsOf(context).bottom==0) Container(padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 8), color: const Color(0xFF282215),
            child: Row(children: [Expanded(child: Text('رقم الفاتورة: $invoiceNumber', style: const TextStyle(fontSize: 11, color: homeGold,fontWeight:FontWeight.w700))),
              Text(DateFormat('yyyy-MM-dd').format(DateTime.now()), textDirection: TextDirection.ltr, style: const TextStyle(fontSize: 12,fontWeight:FontWeight.w700)),
            ])),
          if(toolbar != null) Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: toolbar!),
          if (entryStatus != null) entryStatus!,
          InvoiceCompactTableHeader(showSellingPrice:purchaseSellingPriceColumn || (!staffApp && title.contains('مشتريات'))),
        ],
        Expanded(child: checkout ? body : Container(color:const Color(0xFF141414),
          child:DefaultTextStyle.merge(style:const TextStyle(color:Colors.white,fontWeight:FontWeight.w700),child:body))),
        if(!checkout) Container(color: const Color(0xFF282215), padding: const EdgeInsets.all(8),
          child: Row(children: [Text('الأصناف: $itemCount • العدد: $quantityCount', style: const TextStyle(fontSize: 11, color: Colors.white,fontWeight:FontWeight.w700)),
            const SizedBox(width: 8), Expanded(child: Align(alignment: Alignment.centerLeft, child: FittedBox(fit: BoxFit.scaleDown,
              child:Container(padding:const EdgeInsets.symmetric(horizontal:8,vertical:6),decoration:BoxDecoration(color:const Color(0xFF201A10),borderRadius:BorderRadius.circular(6)),child:Text('الإجمالي: ${total.toStringAsFixed(2)} ج.م',style:const TextStyle(color:homeGold,fontSize:18,fontWeight:FontWeight.bold)))))),
          ])),
        const SizedBox(height: 6),
        Wrap(alignment: WrapAlignment.end, spacing: 6, runSpacing: 4, children: actions),
      ])),
    ),
  );

}


// Kept at the top of the staff entry screen: before pressing Save/Review.
class EmployeeSaleEntryBalanceStrip extends StatelessWidget {
  final String customerName;
  final double? previousBalance;
  final double invoiceTotal;
  final int itemCount;
  final VoidCallback onChooseCustomer;
  const EmployeeSaleEntryBalanceStrip({super.key,required this.customerName,
    required this.previousBalance,required this.invoiceTotal,
    required this.itemCount,required this.onChooseCustomer});
  @override Widget build(BuildContext context) {
    final name=customerName.trim();
    return Container(
      key:const ValueKey('staff-sale-entry-balances'),
      padding:const EdgeInsets.symmetric(horizontal:8,vertical:5),
      decoration:const BoxDecoration(color:Color(0xFF142235)),
      child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Row(children:[
          Expanded(child:Text(name.isEmpty ? 'العميل: لم يتم اختياره' : 'العميل: $name',
            maxLines:1,overflow:TextOverflow.ellipsis,
            style:const TextStyle(color:Colors.white,fontSize:12,fontWeight:FontWeight.w700))),
          TextButton.icon(
            onPressed:onChooseCustomer,
            icon:const Icon(Icons.person_search,size:17),
            label:const Text('اختيار عميل'),
            style:TextButton.styleFrom(visualDensity:VisualDensity.compact),
          ),
        ]),
        Text('عدد البنود: $itemCount    إجمالي البنود: ${invoiceTotal.toStringAsFixed(2)} ج.م',
          style:const TextStyle(color:homeGold,fontWeight:FontWeight.bold,fontSize:12)),
        Text('الرصيد السابق للعميل: ${previousBalance == null ? 'اختر العميل لعرض الرصيد' : '${previousBalance!.toStringAsFixed(2)} ج.م'}',
          style:const TextStyle(color:Colors.white,fontSize:12,fontWeight:FontWeight.w700)),
      ]),
    );
  }
}

class EmployeeSaleCheckoutSummary extends StatelessWidget {
  final List<({String name, int quantity, double unitPrice})> items;
  final double previousBalance, total, paid;
  final String customerName;
  const EmployeeSaleCheckoutSummary({super.key, required this.items, required this.previousBalance,
    required this.total, required this.paid, required this.customerName});
  @override Widget build(BuildContext context) {
    final due = (total-paid).clamp(0.0, double.infinity).toDouble();
    Widget moneyRow(String label,double amount,{bool emph=false}) => Padding(
      padding:const EdgeInsets.symmetric(vertical:3),
      child:Row(children:[
        Expanded(child:Text(label,maxLines:2,style:TextStyle(fontSize:12,color:emph?homeGold:Colors.white,fontWeight:FontWeight.w700))),
        Text('${amount.toStringAsFixed(2)} ج.م',style:TextStyle(fontSize:emph?15:12,color:emph?homeGold:Colors.white,
          fontWeight:emph?FontWeight.bold:FontWeight.w700)),
      ]));
    return Card(
      key:const ValueKey('employee-sale-checkout-review'),
      color:const Color(0xFF17212C),
      margin:const EdgeInsets.fromLTRB(6,6,6,10),
      child:Padding(padding:const EdgeInsets.all(10),
        child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          const Text('مراجعة بنود فاتورة الموظف وأرصدة العميل',
            style:TextStyle(color:homeGold,fontWeight:FontWeight.bold,fontSize:15)),
          Text('العميل: ${customerName.trim().isEmpty ? 'اختر العميل من أسفل' : customerName}',
            style:const TextStyle(fontSize:13,fontWeight:FontWeight.w700)),
          const Divider(),
          for (var i=0;i<items.length;i++)
            Padding(padding:const EdgeInsets.symmetric(vertical:3),child:Column(
              crossAxisAlignment:CrossAxisAlignment.stretch,children:[
                Text('${i+1}. ${items[i].name}',style:const TextStyle(fontWeight:FontWeight.w700,fontSize:13)),
                Text('${items[i].quantity} × ${items[i].unitPrice.toStringAsFixed(2)} = ${(items[i].quantity*items[i].unitPrice).toStringAsFixed(2)} ج.م',
                  style:const TextStyle(color:Colors.white,fontSize:12,fontWeight:FontWeight.w700)),
              ])),
          const Divider(),
          moneyRow('إجمالي البنود',total,emph:true),
          moneyRow('المدفوع لهذه الفاتورة',paid),
          moneyRow('باقي الفاتورة',due,emph:true),
          moneyRow('رصيد العميل السابق',previousBalance),
          moneyRow('الرصيد بعد الفاتورة',previousBalance+due,emph:true),
        ])),
    );
  }
}

class InvoiceProductsBar extends StatefulWidget {
  final List<({String id,String name})> products;
  final bool enabled;
  final bool inlineSearch,saleScreen;
  final Map<String,String> productCodes;
  final Map<String,num?> unitCosts;
  final Stream<int?> Function(String)? stockStreamFor;
  final VoidCallback onSearch;
  final ValueChanged<String> onSelect;
  const InvoiceProductsBar({super.key,required this.products,required this.enabled,required this.onSearch,required this.onSelect,this.unitCosts=const {},this.productCodes=const {},this.stockStreamFor,this.inlineSearch=false,this.saleScreen=false});
  @override State<InvoiceProductsBar> createState() => _InvoiceProductsBarState();
}

class _InvoiceProductsBarState extends State<InvoiceProductsBar> {
  final search = TextEditingController();
  @override void dispose() { search.dispose(); super.dispose(); }
  @override Widget build(BuildContext context) {
    final products=widget.products, enabled=widget.enabled, onSearch=widget.onSearch;
    final onSelect=widget.onSelect, unitCosts=widget.unitCosts, stockStreamFor=widget.stockStreamFor;
    if(widget.inlineSearch) {
      final query=search.text.trim().toLowerCase();
      final rows=products.where((p)=>catalogProductMatches(p.name,p.id,widget.productCodes[p.id] ?? '',query)).toList()
        ..sort((a,b)=>a.name.compareTo(b.name));
      return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        TextField(key:const ValueKey('invoice-inline-search'),controller:search,enabled:enabled,
          decoration:_vibInvoiceInput('بحث بالاسم أو الكود أو الباركود',icon:Icons.search).copyWith(suffixIcon:IconButton(
            tooltip:'عرض كل الأصناف',onPressed:enabled ? onSearch : null,icon:const Icon(Icons.list_alt,color:gold))),
          onChanged:(_)=>setState(() {})),
        if(query.isNotEmpty) SizedBox(height:(MediaQuery.sizeOf(context).height - MediaQuery.viewInsetsOf(context).bottom - 330).clamp(60.0,160.0).toDouble(),
          child: rows.isEmpty ? const Center(child:Text('لا توجد أصناف مطابقة')) : ListView.separated(
            itemCount:rows.length,separatorBuilder:(_,__)=>const Divider(height:1),itemBuilder:(context,index) {
              final product=rows[index];
              return InkWell(key:ValueKey('inline-product-${product.id}'),onTap:enabled ? () {
                FocusScope.of(context).unfocus(); search.clear();setState(() {});onSelect(product.id);
              } : null,child:Padding(padding:const EdgeInsets.symmetric(vertical:8,horizontal:4),
                child:InvoiceProductOptionRow(saleScreen:widget.saleScreen,name:product.name,codes:widget.productCodes[product.id] ?? '',unitCost:unitCosts[product.id],quantityStream:stockStreamFor?.call(product.id))));
            })),
      ]);
    }
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    OutlinedButton.icon(onPressed:enabled ? onSearch : null,icon:const Icon(Icons.search,color:gold),label:const Text('بحث')),
    const SizedBox(height:6),
    DropdownButtonFormField<String>(
      key:ValueKey(products.map((p)=>p.id).join('|')),isExpanded:true,itemHeight:null,
      menuMaxHeight:MediaQuery.sizeOf(context).height*.7,dropdownColor:const Color(0xFF111015),
      decoration:_vibInvoiceInput('اختيار الصنف'),hint:const Text('اختيار الصنف'),
      selectedItemBuilder:(context)=>products.map((p)=>Align(alignment:AlignmentDirectional.centerStart,
        child:Text(p.name,maxLines:1,overflow:TextOverflow.ellipsis))).toList(),
      items:products.map((p)=>DropdownMenuItem(value:p.id,child:Padding(padding:const EdgeInsets.symmetric(vertical:8),
        child:InvoiceProductOptionRow(saleScreen:widget.saleScreen,name:p.name,codes:widget.productCodes[p.id] ?? '',unitCost:unitCosts[p.id],quantityStream:stockStreamFor?.call(p.id))))).toList(),
      onChanged:enabled ? (id) {if(id != null) onSelect(id);} : null,
    ),
  ]);
  }
}


Stream<int?> invoiceMainStock(String productId) => db.collection('stock').doc('main_$productId').snapshots()
    .map((snapshot) => snapshot.exists ? (snapshot.data()?['quantity'] as num?)?.toInt() : 0);

class InvoiceProductOptionRow extends StatelessWidget {
  final String name;
  final String codes;
  final bool saleScreen;
  final num? unitCost;
  final Stream<int?>? quantityStream;
  const InvoiceProductOptionRow({super.key,required this.name,this.codes='',this.unitCost,this.quantityStream,this.saleScreen=false});
  @override Widget build(BuildContext context) => Row(crossAxisAlignment:CrossAxisAlignment.center,children:[
    Expanded(flex:5,child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
      Text(name,softWrap:true,style:TextStyle(fontSize:14,color:homeGold,fontWeight:FontWeight.w700)),
      if(codes.trim().isNotEmpty) Text(codes.trim(),maxLines:2,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:11,color:Colors.white,fontWeight:FontWeight.w700)),
    ])),
    const SizedBox(width:8),
    Expanded(flex:4,child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
      StreamBuilder<int?>(stream:quantityStream,builder:(context,snapshot)=>Text(
        'المتاح: ${snapshot.hasError ? 'تعذر التحميل' : snapshot.connectionState == ConnectionState.waiting ? 'جارٍ التحميل' : snapshot.data == null ? 'غير متاح' : snapshot.data}',
        softWrap:true,style:TextStyle(fontSize:12,color:homeGold,fontWeight:FontWeight.w700))),
      ValueListenableBuilder<bool>(valueListenable:saleCostVisible,builder:(context,visible,_)=>!saleScreen || visible ? Text('تكلفة الوحدة: ${unitCost == null ? 'غير مسجلة' : '${unitCost!.toStringAsFixed(2)} ج.م'}',
        softWrap:true,style:TextStyle(fontSize:12,color:homeGold,fontWeight:FontWeight.w700)) : const SizedBox.shrink()),
    ])),
  ]);
}


Future<String?> showInvoiceProductChoices(BuildContext context, {
  required List<({String id,String name})> products,
  required Set<String> excluded,
  Map<String,num?> unitCosts = const {},
  Map<String,String> productCodes = const {},
  bool saleScreen=false,
  Stream<int?> Function(String)? stockStreamFor,
}) => showModalBottomSheet<String>(
  context:context,isScrollControlled:true,useSafeArea:true,
  constraints:const BoxConstraints(maxWidth:650),backgroundColor:const Color(0xFF111015),
  shape:const RoundedRectangleBorder(borderRadius:BorderRadius.vertical(top:Radius.circular(16))),
  builder:(sheet)=>Directionality(textDirection:TextDirection.rtl,child:InvoiceProductSearchList(
    products:products,excluded:excluded,unitCosts:unitCosts,productCodes:productCodes,stockStreamFor:stockStreamFor,saleScreen:saleScreen,
    onSelect:(id)=>Navigator.pop(sheet,id),onClose:()=>Navigator.pop(sheet),
  )),
);

class InvoiceProductSearchList extends StatefulWidget {
  final List<({String id,String name})> products;
  final Set<String> excluded;
  final Map<String,String> productCodes;
  final bool saleScreen;
  final Map<String,num?> unitCosts;
  final Stream<int?> Function(String)? stockStreamFor;
  final ValueChanged<String> onSelect;
  final VoidCallback onClose;
  const InvoiceProductSearchList({super.key,required this.products,required this.excluded,
    required this.onSelect,required this.onClose,this.unitCosts=const {},this.productCodes=const {},this.stockStreamFor,this.saleScreen=false});
  @override State<InvoiceProductSearchList> createState()=>_InvoiceProductSearchListState();
}

class _InvoiceProductSearchListState extends State<InvoiceProductSearchList> {
  String _query='';
  @override Widget build(BuildContext context) {
    final rows=widget.products.where((p)=>!widget.excluded.contains(p.id) && catalogProductMatches(p.name,p.id,widget.productCodes[p.id] ?? '',_query)).toList()
      ..sort((a,b)=>a.name.compareTo(b.name));
    return SizedBox(width:double.infinity,height:MediaQuery.sizeOf(context).height*.90,
      child:Padding(padding:EdgeInsets.fromLTRB(10,8,10,MediaQuery.viewInsetsOf(context).bottom+8),child:Column(children:[
        Row(children:[const Expanded(child:Text('اختيار الصنف',style:TextStyle(fontSize:18,color:homeGold,fontWeight:FontWeight.w700))),
          IconButton(tooltip:'إغلاق البحث',onPressed:widget.onClose,icon:const Icon(Icons.close,color:gold))]),
        TextField(autofocus:false,decoration:_vibInvoiceInput('بحث بالاسم أو الكود أو الباركود',icon:Icons.search),
          onChanged:(value)=>setState(()=>_query=value.trim().toLowerCase())),
        const SizedBox(height:8),
        Expanded(child:rows.isEmpty ? const Center(child:Text('لا توجد أصناف مطابقة')) : ListView.separated(
          itemCount:rows.length,separatorBuilder:(_,__)=>const SizedBox(height:4),
          itemBuilder:(context,index) {
            final product=rows[index];
            return InkWell(key:ValueKey('product-choice-${product.id}'),onTap:()=>widget.onSelect(product.id),
              borderRadius:BorderRadius.circular(10),
              child:Container(padding:const EdgeInsets.symmetric(vertical:8,horizontal:8),
                decoration:BoxDecoration(color:const Color(0xFF102A43),borderRadius:BorderRadius.circular(10)),
                child:Row(textDirection:TextDirection.rtl,children:[
                  Container(width:28,height:28,alignment:Alignment.center,
                    decoration:BoxDecoration(color:const Color(0xFF174A7E),borderRadius:BorderRadius.circular(8)),
                    child:Text('${index+1}'.replaceAllMapped(RegExp(r'\d'),(match)=>String.fromCharCode(0x0660+int.parse(match[0]!))),
                      style:const TextStyle(color:Colors.white,fontSize:13,fontWeight:FontWeight.bold))),
                  const SizedBox(width:8),
                  Expanded(child:InvoiceProductOptionRow(
                    saleScreen:widget.saleScreen,name:product.name,codes:widget.productCodes[product.id] ?? '',unitCost:widget.unitCosts[product.id],quantityStream:widget.stockStreamFor?.call(product.id),
                  )),
                ])));
          },
        )),
      ])));
  }
}


class InvoiceCompactTableHeader extends StatelessWidget {
  final bool showSellingPrice;
  const InvoiceCompactTableHeader({super.key, this.showSellingPrice=false});
  @override Widget build(BuildContext context) => Container(
    color: gold, padding: const EdgeInsets.symmetric(vertical:8,horizontal:4),
    child: Row(textDirection:TextDirection.rtl,children:[
      const SizedBox(width:22,child:Text('م',textAlign:TextAlign.center,
        style:TextStyle(color:Colors.black,fontSize:11,fontWeight:FontWeight.w700))),
      const Expanded(flex:5,child:Text('المنتج',textAlign:TextAlign.center,
        style:TextStyle(color:Colors.black,fontSize:12,fontWeight:FontWeight.bold))),
      Expanded(flex:3,child:Text(showSellingPrice ? 'سعر الشراء' : 'السعر',
        textAlign:TextAlign.center,style:const TextStyle(color:Colors.black,fontSize:11,fontWeight:FontWeight.bold))),
      Expanded(flex:2,child:Text(showSellingPrice ? 'الكمية' : 'العدد',textAlign:TextAlign.center,
        style:const TextStyle(color:Colors.black,fontSize:11,fontWeight:FontWeight.bold))),
      const Expanded(flex:3,child:Text('الإجمالي',textAlign:TextAlign.center,
        style:TextStyle(color:Colors.black,fontSize:11,fontWeight:FontWeight.bold))),
      if(showSellingPrice) const Expanded(flex:3,child:Text('سعر البيع',textAlign:TextAlign.center,
        style:TextStyle(color:Colors.black,fontSize:11,fontWeight:FontWeight.bold))),
      const SizedBox(width:44,child:Text('مسح',textAlign:TextAlign.center,
        style:TextStyle(color:Colors.black,fontSize:10,fontWeight:FontWeight.bold))),
    ]));
}

class InvoiceCompactTableLine extends StatelessWidget {
  final int number;
  final String name;
  final TextEditingController price, quantity;
  final TextEditingController? sellingPrice;
  final bool sellingPriceEditable;
  final bool luxury;
  final VoidCallback? onSellingPriceChanged;
  final VoidCallback? onEdit, onDelete;
  const InvoiceCompactTableLine({super.key,required this.number,required this.name,
    required this.price,required this.quantity,this.sellingPrice,
    this.sellingPriceEditable=true,this.onSellingPriceChanged,this.onEdit,this.onDelete,this.luxury=false});
  @override Widget build(BuildContext context) {
    final p=double.tryParse(price.text.trim().replaceAll(',', '.')) ?? 0;
    final q=int.tryParse(quantity.text.trim()) ?? 0;
    if(sellingPrice == null) {
      return InvoiceCompactReadOnlyLine(number:number,name:name,price:p,quantity:q,
        onTap:onEdit,onDelete:onDelete,luxury:luxury);
    }
    Widget value(String content, Color background) => Container(
      margin:const EdgeInsets.all(2),padding:const EdgeInsets.symmetric(vertical:7,horizontal:2),
      decoration:BoxDecoration(color:const Color(0xFF202020),border:Border.all(color:const Color(0xFF70592B))),
      child:FittedBox(fit:BoxFit.scaleDown,child:Text(content,
        style:const TextStyle(color:Colors.white,fontSize:12,fontWeight:FontWeight.w700))));
    final sale=double.tryParse(sellingPrice!.text.trim().replaceAll(',', '.'));
    final belowCost=sale != null && sale < p;
    return Material(color:number.isOdd?const Color(0xFF141414):const Color(0xFF1D1D1D),
      child:Container(padding:const EdgeInsets.symmetric(vertical:8,horizontal:4),
        decoration:const BoxDecoration(border:Border(bottom:BorderSide(color:Color(0xFF70592B)))),
        child:Row(textDirection:TextDirection.rtl,children:[
          SizedBox(width:22,child:Text('$number',textAlign:TextAlign.center,
            style:const TextStyle(color:homeGold,fontSize:11,fontWeight:FontWeight.w700))),
          Expanded(flex:5,child:InkWell(onTap:onEdit,child:Text(name,
            textDirection:TextDirection.rtl,style:const TextStyle(color:homeGold,fontSize:12,fontWeight:FontWeight.w700)))),
          Expanded(flex:3,child:InkWell(onTap:onEdit,
            child:value(p.toStringAsFixed(2),const Color(0xFFB9F6CA)))),
          Expanded(flex:2,child:InkWell(onTap:onEdit,
            child:value('$q',const Color(0xFFFFF59D)))),
          Expanded(flex:3,child:InkWell(onTap:onEdit,
            child:value((p*q).toStringAsFixed(2),const Color(0xFF90CAF9)))),
          Expanded(flex:3,child:Padding(padding:const EdgeInsets.symmetric(horizontal:2),
            child:TextField(key:ValueKey('purchase-sale-price-$number'),controller:sellingPrice,
              enabled:sellingPriceEditable,textAlign:TextAlign.center,
              style:const TextStyle(color:Colors.white,fontSize:12,fontWeight:FontWeight.bold),
              keyboardType:const TextInputType.numberWithOptions(decimal:true),
              onTap:()=>selectInvoiceNumberText(sellingPrice!),
              onChanged:(_)=>onSellingPriceChanged?.call(),
              decoration:InputDecoration(isDense:true,filled:true,
                fillColor:belowCost?const Color(0xFF491E20):const Color(0xFF292312),
                contentPadding:const EdgeInsets.symmetric(horizontal:2,vertical:8),
                border:const OutlineInputBorder())))),
          SizedBox(width:44,child:onDelete == null ? const SizedBox.shrink() : TextButton(
            key:ValueKey('remove-draft-invoice-line-$number'),
            style:TextButton.styleFrom(foregroundColor:homeGold,
              padding:EdgeInsets.zero, visualDensity:VisualDensity.compact),
            onPressed:onDelete,
            child:const Text('مسح',style:TextStyle(fontSize:11,fontWeight:FontWeight.bold)))),
        ])));
  }
}

class InvoiceCompactReadOnlyLine extends StatelessWidget {
  final int number, quantity;
  final String name;
  final double price;
  final bool luxury;
  final VoidCallback? onTap, onDelete;
  const InvoiceCompactReadOnlyLine({super.key,required this.number,required this.name,
    required this.price,required this.quantity,this.onTap,this.onDelete,this.luxury=false});
  @override Widget build(BuildContext context) {
    Widget value(String text,{Color? background})=>Container(margin:const EdgeInsets.all(2),padding:const EdgeInsets.symmetric(vertical:7,horizontal:2),
      decoration:BoxDecoration(color:const Color(0xFF202020),border:Border.all(color:const Color(0xFF70592B)),borderRadius:BorderRadius.circular(4)),
      child:FittedBox(fit:BoxFit.scaleDown,child:Text(text,style:TextStyle(color:Colors.white,fontSize:12,fontWeight:FontWeight.w700))));
    return Material(color:number.isOdd?const Color(0xFF141414):const Color(0xFF1D1D1D),child:InkWell(onTap:onTap,
      child:Container(padding:const EdgeInsets.symmetric(vertical:8,horizontal:4),
        decoration:BoxDecoration(border:Border(bottom:BorderSide(color:const Color(0xFF70592B)))),
        child:Row(textDirection:TextDirection.rtl,children:[
          SizedBox(width:22,child:Text('$number',textAlign:TextAlign.center,style:TextStyle(color:homeGold,fontSize:11,fontWeight:FontWeight.w700))),
          Expanded(flex:5,child:Text(name,textDirection:TextDirection.rtl,style:TextStyle(color:Colors.white,fontSize:12,fontWeight:FontWeight.w700))),
          Expanded(flex:3,child:value(price.toStringAsFixed(2),background:const Color(0xFFB9F6CA))),
          Expanded(flex:2,child:value('$quantity',background:const Color(0xFFFFF59D))),
          Expanded(flex:3,child:value((price*quantity).toStringAsFixed(2),background:const Color(0xFF90CAF9))),
          SizedBox(width:44,child:onDelete == null ? const SizedBox.shrink() : TextButton(
            key:ValueKey('remove-draft-invoice-line-$number'),
            style:TextButton.styleFrom(foregroundColor:homeGold,
              padding:EdgeInsets.zero, visualDensity:VisualDensity.compact),
            onPressed:onDelete,
            child:const Text('مسح',style:TextStyle(fontSize:11,fontWeight:FontWeight.bold)))),
        ]))));
  }
}

enum InvoiceLineEditAction { apply, delete }
class _InvoiceLineEditorResult {
  final InvoiceLineEditAction action;
  final String price,quantity;
  final String? sellingPrice;
  final bool sellingPriceChanged;
  final double? baseCost;
  final double percent;
  _InvoiceLineEditorResult(this.action,this.price,this.quantity,this.baseCost,this.percent,
    [this.sellingPrice,this.sellingPriceChanged=false]);
}

Future<InvoiceLineEditAction?> showInvoiceLineEditor(BuildContext context, {
  required String name,required TextEditingController price,required TextEditingController quantity,
  required PurchaseDiscountDraft discount, bool priceEditable=true,bool allowDelete=false,
  num? unitCost,Stream<int?>? stockStream,bool saleScreen=false,
  TextEditingController? sellingPrice, VoidCallback? onSellingPriceChanged,
  List<double?> salePriceLevels = const [],
}) async {
  final result=await showDialog<_InvoiceLineEditorResult>(context:context,barrierDismissible:false,
    builder:(_)=>_InvoiceLineEditorDialog(name:name,initialPrice:price.text,initialQuantity:quantity.text,
      baseCost:discount.baseCost,percent:discount.percent,priceEditable:priceEditable,
      allowDelete:allowDelete,unitCost:unitCost,stockStream:stockStream,saleScreen:saleScreen,
      salePriceLevels:salePriceLevels,initialSellingPrice:sellingPrice?.text));
  if(result?.action==InvoiceLineEditAction.apply) {
    quantity.text=result!.quantity;price.text=result.price;
    discount.baseCost=result.baseCost;discount.percent=result.percent;
    if (sellingPrice != null && result.sellingPriceChanged && result.sellingPrice != null) {
      sellingPrice.text = result.sellingPrice!;
      onSellingPriceChanged?.call();
    }
  }
  return result?.action;
}

class _InvoiceLineEditorDialog extends StatefulWidget {
  final String name,initialPrice,initialQuantity;
  final String? initialSellingPrice;
  final double? baseCost;
  final double percent;
  final bool priceEditable,allowDelete,saleScreen;
  final List<double?> salePriceLevels;
  final num? unitCost;
  final Stream<int?>? stockStream;
  const _InvoiceLineEditorDialog({required this.name,required this.initialPrice,required this.initialQuantity,
    required this.baseCost,required this.percent,required this.priceEditable,required this.allowDelete,this.unitCost,this.stockStream,
    this.saleScreen=false,this.initialSellingPrice,this.salePriceLevels=const []});
  @override State<_InvoiceLineEditorDialog> createState()=>_InvoiceLineEditorDialogState();
}

class _InvoiceLineEditorDialogState extends State<_InvoiceLineEditorDialog> {
  late final TextEditingController draftPrice,draftQuantity;
  TextEditingController? draftSellingPrice;
  late final PurchaseDiscountDraft draftDiscount;
  @override void initState() {
    super.initState();draftPrice=TextEditingController(text:widget.initialPrice);draftQuantity=TextEditingController(text:widget.initialQuantity);
    if (widget.initialSellingPrice != null) {
      draftSellingPrice = TextEditingController(text:widget.initialSellingPrice);
    }
    draftDiscount=PurchaseDiscountDraft()..baseCost=widget.baseCost..percent=widget.percent;
  }
  @override void dispose() {draftPrice.dispose();draftQuantity.dispose();draftSellingPrice?.dispose();super.dispose();}
  bool get sellingPriceChanged => draftSellingPrice != null &&
    draftSellingPrice!.text.trim() != widget.initialSellingPrice!.trim();
  void finish(InvoiceLineEditAction action)=>Navigator.pop(context,_InvoiceLineEditorResult(
    action,draftPrice.text,draftQuantity.text,draftDiscount.baseCost,draftDiscount.percent,
    draftSellingPrice?.text,sellingPriceChanged));
  @override Widget build(BuildContext context)=>Directionality(textDirection:TextDirection.rtl,child:AlertDialog(
    insetPadding:const EdgeInsets.symmetric(horizontal:12,vertical:16),contentPadding:const EdgeInsets.all(10),
    title: Column(mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Text('بيانات الصنف'),
      if (!widget.saleScreen && !staffApp)
        const Text('مشتريات المدير • 0.2.90',
          style: TextStyle(fontSize: 11, color: homeGold,fontWeight:FontWeight.w700)),
    ]),
    content:SizedBox(width:450,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
      if(widget.saleScreen && widget.priceEditable && widget.salePriceLevels.isNotEmpty) ...[
        const Align(alignment:AlignmentDirectional.centerStart,child:Text('أسعار البيع المسجلة',style:TextStyle(color:homeGold,fontWeight:FontWeight.bold))),
        Wrap(spacing:6,runSpacing:4,children:[
          for(var i=0;i<widget.salePriceLevels.length;i++)
            if(widget.salePriceLevels[i]!=null) OutlinedButton(
              onPressed:catalogTierIsUsable(widget.salePriceLevels[i],widget.unitCost) ? () => setState(() {
                draftPrice.text=widget.salePriceLevels[i]!.toStringAsFixed(2);
                draftDiscount.baseCost=double.tryParse(draftPrice.text);draftDiscount.percent=0;
              }) : null,
              child:Text('سعر ${i+1}: ${widget.salePriceLevels[i]!.toStringAsFixed(2)}')),
        ]),
        const SizedBox(height:8),
      ],
      PurchaseInvoiceLine(number:1,name:widget.name,cost:draftPrice,quantity:draftQuantity,enabled:true,
        sellingPrice:draftSellingPrice,
        priceEditable:widget.priceEditable,totalEditable:widget.priceEditable,discountEditable:widget.saleScreen,discountDraft:draftDiscount,showProductActions:false,
        onChoose:() {},onDelete:() {},onChanged:()=>setState(() {})),
      if(widget.stockStream!=null) StreamBuilder<int?>(stream:widget.stockStream,builder:(context,snapshot){
        final oldQuantity=snapshot.data;
        final average = !widget.saleScreen && !staffApp && oldQuantity!=null && !snapshot.hasError
          ? movingWeightedAverage(oldQuantity:oldQuantity,oldCost:widget.unitCost,
              newQuantity:int.tryParse(draftQuantity.text.trim()) ?? 0,
              newCost:catalogPriceValue(draftPrice.text)) : null;
        return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          Text('الكمية المتوفرة: ${snapshot.hasError ? 'تعذر التحميل' : oldQuantity ?? 'جارٍ التحميل'}',style:TextStyle(color:homeGold,fontWeight:FontWeight.w700)),
          if(average!=null) Text('متوسط التكلفة بعد الشراء: ${average.toStringAsFixed(2)} ج.م (تقديري قبل الحفظ)',style:const TextStyle(color:homeGold,fontWeight:FontWeight.w700)),
        ]);
      }),
      if(widget.unitCost!=null) ValueListenableBuilder<bool>(valueListenable:saleCostVisible,builder:(context,visible,_)=>!widget.saleScreen || visible ? Text('سعر التكلفة: ${widget.unitCost!.toStringAsFixed(2)} ج.م',style:TextStyle(color:homeGold,fontWeight:FontWeight.w700)) : const SizedBox.shrink()),
    ]))),
    actions:[
      if(widget.allowDelete) TextButton.icon(icon:const Icon(Icons.delete_outline,color:Colors.redAccent),label:const Text('حذف الصنف'),
        onPressed:()=>finish(InvoiceLineEditAction.delete)),
      TextButton(onPressed:()=>Navigator.pop(context),child:const Text('تراجع')),
      FilledButton(onPressed:() async {
        final q=int.tryParse(draftQuantity.text.trim()),p=double.tryParse(draftPrice.text.trim().replaceAll(',', '.'));
        if(q==null || q<=0 || p==null || !p.isFinite || p<0) {
          await showInvoiceSaveProblem(context,'أدخل عددًا أكبر من صفر وسعرًا صحيحًا',title:'بيانات الصنف',button:'رجوع للصنف');return;
        }
        if (sellingPriceChanged) {
          final sale = double.tryParse(draftSellingPrice!.text.trim().replaceAll(',', '.'));
          if (sale == null || !sale.isFinite || sale < p) {
            await showInvoiceSaveProblem(context,
              'سعر البيع الجديد لازم يكون رقم صحيح ومش أقل من سعر الشراء',
              title:'سعر البيع',button:'رجوع للصنف');
            return;
          }
        }
        finish(InvoiceLineEditAction.apply);
      },child:const Text('متابعة')),
    ],
  ));
}

Future<String> invoiceDraftNumberPreview(String type) async {
  try {
    // Use the last locally known serial; do not wait on the network to open a bill.
    final data=(await db.collection('settings').doc('invoiceCounter_$type')
      .get(const GetOptions(source: Source.cache))).data();
    if (data == null) return 'يُخصص عند الحفظ';
    return '${((data['lastNumber'] as num?)?.toInt() ?? 0)+1}'.padLeft(6,'0')+' (مبدئي)';
  } catch(_) { return 'يُخصص عند الحفظ'; }
}
