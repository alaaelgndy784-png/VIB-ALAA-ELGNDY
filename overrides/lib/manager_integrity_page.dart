part of 'main.dart';

class ManagerIntegrityPage extends StatefulWidget {
  const ManagerIntegrityPage({super.key});
  @override State<ManagerIntegrityPage> createState()=>_ManagerIntegrityPageState();
}
class _ManagerIntegrityPageState extends State<ManagerIntegrityPage> {
  IntegrityResult? result;
  bool loading=false;
  String error='',section='الكل';
  Future<void> audit() async {
    if(loading)return;
    setState((){loading=true;error='';result=null;section='الكل';});
    try {
      const names=['products','stock','sales','purchases','salesReturns','purchaseReturns','receipts','customers','suppliers','accountMovements','stockMovements'];
      final views=await Future.wait(names.map((name)=>db.collection(name).get(const GetOptions(source:Source.server))));
      final cash=await db.collection('settings').doc('cash').get(const GetOptions(source:Source.server));
      if(views.any((v)=>v.metadata.isFromCache || v.metadata.hasPendingWrites) || cash.metadata.isFromCache || cash.metadata.hasPendingWrites) {
        throw StateError('تعذر تأكيد أحدث بيانات السيرفر؛ أعد المحاولة بعد المزامنة');
      }
      final data=<String,Map<String,Map<String,dynamic>>>{};
      final temporal={'sales','purchases','salesReturns','purchaseReturns','receipts','accountMovements','stockMovements'};
      for(var i=0;i<names.length;i++) {
        data[names[i]]={for(final doc in views[i].docs)
          if(!temporal.contains(names[i]) || visibleAfterReset(doc.data()))
            doc.id:{...doc.data(),if(doc.data()['createdAt'] is Timestamp)
              '_auditTime':(doc.data()['createdAt'] as Timestamp).millisecondsSinceEpoch}};
      }
      data['settings']={if(cash.data()!=null)'cash':cash.data()!};
      final checked=auditManagerIntegrity(data);
      if(mounted)setState(()=>result=checked);
    }catch(e){if(mounted)setState(()=>error='تعذر إكمال المراجعة: $e');}
    finally{if(mounted)setState(()=>loading=false);}
  }
  @override Widget build(BuildContext context) {
    final report=result;
    final groups=<String,int>{};
    for(final i in report?.issues??<IntegrityIssue>[])groups[i.section]=(groups[i.section]??0)+1;
    final filtered=report?.issues.where((i)=>section=='الكل' || i.section==section).toList()??<IntegrityIssue>[];
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        const Text('مراجعة للقراءة فقط: لا تُعدّل الفواتير أو الأرصدة. الفحص يقارن السجلات المتاحة وقت تشغيله؛ الاختلافات تحتاج مراجعة وليست دليلًا وحدها على خطأ.'),
        const SizedBox(height:8),
        FilledButton.icon(onPressed:loading?null:audit,icon:const Icon(Icons.fact_check_outlined),
          label:Text(loading?'جارٍ مراجعة البيانات…':report==null?'ابدأ المراجعة':'إعادة المراجعة')),
        if(error.isNotEmpty)Text(error,style:const TextStyle(color:Colors.redAccent)),
        if(loading)const LinearProgressIndicator(),
        if(report!=null)...[
          Text('سجلات تمت مراجعتها: ${report.checked.values.fold<int>(0,(a,b)=>a+b)}'),
          Text('ملاحظات للمراجعة: ${report.issues.length}',style:TextStyle(fontWeight:FontWeight.bold,color:report.issues.isEmpty?Colors.greenAccent:Colors.orangeAccent)),
          DropdownButton<String>(isExpanded:true,value:section,items:[
            const DropdownMenuItem(value:'الكل',child:Text('كل الملاحظات')),
            for(final e in groups.entries) DropdownMenuItem(value:e.key,child:Text('${e.key} (${e.value})')),
          ],onChanged:(value){if(value!=null)setState(()=>section=value);}),
        ],
      ])),
      if(report!=null)Expanded(child:filtered.isEmpty?const Center(child:Text('لم تظهر ملاحظات في هذا القسم')):
        ListView.builder(itemCount:filtered.length,itemBuilder:(context,index){
          final i=filtered[index];
          return Card(child:ListTile(title:Text(i.title),subtitle:Text('${i.section}\n${i.detail}'),leading:const Icon(Icons.info_outline,color:Colors.orangeAccent)));
        })),
    ]);
  }
}
