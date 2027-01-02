part of 'main.dart';

// Original customer-approved artwork. Every visible tile is an independent,
// accessible hit target; each opens the existing section, never a flat demo.
const vibSectionTitles=<String,String>{
  'sales':'المبيعات','purchases':'المشتريات','stock':'المخزون',
  'customers':'العملاء','suppliers':'الموردين','cash':'الصندوق',
  'expenses':'المصروفات','reports':'التقارير الشخصية','staff':'الزيارات والمحادثة',
  'settings':'الإعدادات الشخصية',
};
// Extra keys refine the existing section grants. Missing keys inherit the
// section for existing staff accounts; explicit false revokes that service.
const vibStaffServiceTitles=<String,String>{
  'sales.invoices':'إنشاء وعرض فواتير المبيعات',
  'sales.pending':'متابعة اعتماد فواتير المبيعات',
  'cash.receipts':'إنشاء وعرض سندات القبض',
  'cash.report':'حركة سداد العملاء الخاصة بالموظف',
  'staff.visits':'تسجيل الزيارات',
  'staff.chat':'المحادثة مع المدير',
  'settings.font':'تغيير حجم الخط',
  'settings.profile':'الحساب الشخصي',
};
Map<String,bool> vibSectionPermissions(Map<String,dynamic>? profile) {
  final raw=profile?['sectionPermissions'];
  final permissions=<String,bool>{for(final key in vibSectionTitles.keys)
    key:raw is Map && raw[key]==true};
  for(final key in vibStaffServiceTitles.keys){
    final parent=key.split('.').first;
    permissions[key]=permissions[parent]==true &&
      (raw is Map && raw.containsKey(key) ? raw[key]==true : true);
  }
  return permissions;
}
void vibSetStaffSection(Map<String,bool> permissions,String section,bool enabled){
  permissions[section]=enabled;
  for(final key in vibStaffServiceTitles.keys.where((key)=>key.startsWith('$section.'))){
    permissions[key]=enabled;
  }
}
void vibSetStaffService(Map<String,bool> permissions,String key,bool enabled){
  permissions[key]=enabled;
  final parent=key.split('.').first;
  permissions[parent]=vibStaffServiceTitles.keys
    .where((service)=>service.startsWith('$parent.'))
    .any((service)=>permissions[service]==true);
}
bool vibHasSectionAccess(Map<String,dynamic>? profile,String section) =>
  profile?['active']==true && profile?['role']=='employee' &&
  vibSectionPermissions(profile)[section]==true;
void vibDenied(BuildContext context) {
  ScaffoldMessenger.of(context).showSnackBar(
    const SnackBar(content:Text('ليس لديك صلاحية')));
}
class VibPermissionDenied extends StatelessWidget {
  const VibPermissionDenied({super.key});
  @override Widget build(BuildContext context)=>const Center(
    child:Column(mainAxisSize:MainAxisSize.min,children:[
      Icon(Icons.lock_outline,color:gold,size:42),
      SizedBox(height:12),Text('ليس لديك صلاحية',style:TextStyle(fontSize:20,fontWeight:FontWeight.w700)),
    ]));
}
class VibStaffAccessGate extends StatelessWidget {
  final String uid,section;
  final Widget child;
  const VibStaffAccessGate({super.key,required this.uid,required this.section,required this.child});
  @override Widget build(BuildContext context)=>StreamBuilder<DocumentSnapshot<Map<String,dynamic>>>(
    stream:db.collection('users').doc(uid).snapshots(includeMetadataChanges:true),
    builder:(context,snapshot) {
      if(snapshot.hasError) return const VibPermissionDenied();
      if(!snapshot.hasData) return const Center(child:CircularProgressIndicator());
      final doc=snapshot.data!;
      if(doc.metadata.isFromCache || doc.metadata.hasPendingWrites ||
          !vibHasSectionAccess(doc.data(),section)) return const VibPermissionDenied();
      return child;
    });
}

// Reuse the approved artwork at its exact aspect ratio; replace only the
// misspelled name with live text and keep the original metallic title.
class VibGoldManagerName extends StatelessWidget {
  final double scale;
  final bool showBusinessDetails;
  const VibGoldManagerName({super.key,required this.scale,this.showBusinessDetails=false});
  @override Widget build(BuildContext context)=>ColoredBox(color:Colors.black,
    child:Center(child:Column(mainAxisSize:MainAxisSize.min,children:[
      ShaderMask(
        shaderCallback:(rect)=>const LinearGradient(
          begin:Alignment.topCenter,end:Alignment.bottomCenter,
          colors:[Color(0xFFFFF7C7),Color(0xFFFFD755),Color(0xFFA36300),Color(0xFFFFE990)]
        ).createShader(rect),
        child:Text('ALAA ELGNDY',textAlign:TextAlign.center,
          textDirection:TextDirection.ltr,textScaler:TextScaler.noScaling,
          style:TextStyle(color:Colors.white,fontSize:54*scale,fontWeight:FontWeight.w900,
            letterSpacing:1.2*scale,height:1.1)),
      ),
      if(showBusinessDetails)...[
        SizedBox(height:8*scale),
        _registrationLine('سجل تجاري','132-148'),
        SizedBox(height:4*scale),
        _registrationLine('بطاقة ضريبية','482-117-702'),
      ],
    ])));
  Widget _registrationLine(String label,String value)=>Row(
    mainAxisSize:MainAxisSize.min,textDirection:TextDirection.rtl,children:[
      Text('$label:',textDirection:TextDirection.rtl,textScaler:TextScaler.noScaling,
        style:TextStyle(color:homeGold,fontSize:32*scale,fontWeight:FontWeight.w900,height:1.15)),
      SizedBox(width:12*scale),
      Text(value,textDirection:TextDirection.ltr,textScaler:TextScaler.noScaling,
        style:TextStyle(color:homeGold,fontSize:32*scale,fontWeight:FontWeight.w900,height:1.15)),
    ]);

}

class VibGoldHeader extends StatelessWidget {
  const VibGoldHeader({super.key});
  @override Widget build(BuildContext context)=>ColoredBox(color:Colors.black,
    child:Align(alignment:Alignment.topCenter,child:ConstrainedBox(
      constraints:const BoxConstraints(maxWidth:620),
      child:LayoutBuilder(builder:(context,box){
        final scale=box.maxWidth/940;
        return SizedBox(width:box.maxWidth,height:382*scale,
          child:Stack(clipBehavior:Clip.hardEdge,children:[
            Positioned(left:0,right:0,top:0,height:1672*scale,
              child:Image.asset('assets/vib-gold-dashboard.webp',fit:BoxFit.fill,
                excludeFromSemantics:true,filterQuality:FilterQuality.high)),
            Positioned(left:0,right:0,top:215*scale,height:167*scale,
              child:VibGoldManagerName(scale:scale,showBusinessDetails:true)),
          ]));
      }),
    )));
}

// Compact date selectors keep the same callbacks and full date values.
class VibCompactDashboardDateRange extends StatelessWidget {
  final DateTime from,to;
  final VoidCallback onFrom,onTo;
  const VibCompactDashboardDateRange({super.key,required this.from,required this.to,
    required this.onFrom,required this.onTo});
  Widget _date(String label,DateTime date,IconData icon,VoidCallback onTap,String key)=>
    Expanded(child:OutlinedButton(
      key:ValueKey(key),
      style:OutlinedButton.styleFrom(
        foregroundColor:homeGold,backgroundColor:const Color(0xFF100E08),
        side:const BorderSide(color:homeGold,width:2.2),
        shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(13)),
        minimumSize:const Size(0,38),
        padding:const EdgeInsets.symmetric(horizontal:5,vertical:4),
        visualDensity:VisualDensity.compact,
        tapTargetSize:MaterialTapTargetSize.shrinkWrap),
      onPressed:onTap,
      child:FittedBox(fit:BoxFit.scaleDown,child:Row(mainAxisSize:MainAxisSize.min,
        textDirection:TextDirection.rtl,children:[
          Icon(icon,size:14),
          const SizedBox(width:4),
          Text(label,style:const TextStyle(fontSize:13,fontWeight:FontWeight.w900)),
          const SizedBox(width:4),
          Text(DateFormat('dd/MM/yyyy').format(date),textDirection:TextDirection.ltr,
            style:const TextStyle(fontSize:14,fontWeight:FontWeight.w900)),
        ]))));
  @override Widget build(BuildContext context)=>Row(children:[
    _date('من',from,Icons.event,onFrom,'dashboard-from-date'),
    const SizedBox(width:6),
    _date('إلى',to,Icons.event_available,onTo,'dashboard-to-date'),
  ]);
}

// The layout is independent of Firestore so its order is widget-testable.
class VibGoldManagerHomeLayout extends StatelessWidget {
  final Widget summary, approvals, tiles;
  const VibGoldManagerHomeLayout({super.key,required this.summary,required this.approvals,required this.tiles});
  @override Widget build(BuildContext context)=>ColoredBox(color:Colors.black,
    child:ListView(padding:const EdgeInsets.only(bottom:16),children:[
      const VibGoldHeader(key:ValueKey('vib-gold-manager-header')),
      summary,
      approvals,
      tiles,
    ]));
}

class VibGoldDashboard extends StatelessWidget {
  final bool staff, showHeader;
  final List<VibManagerSection> sections;
  final void Function(VibManagerSection) onOpen;
  const VibGoldDashboard({super.key,this.staff=false,this.showHeader=true,required this.sections,required this.onOpen});
  static const _artWidth=940.0, _artHeight=1672.0;
  static const _left=<double>[481,14];
  static const _tops=<double>[346,599,856,1112,1367];
  @override Widget build(BuildContext context) => Container(
    color:Colors.black,
    alignment:Alignment.topCenter,
    child:ConstrainedBox(
      constraints:const BoxConstraints(maxWidth:620),
      child:LayoutBuilder(builder:(context,box){
        final scale=box.maxWidth/_artWidth;
        final offset=showHeader?0.0:330.0;
        return SizedBox(width:box.maxWidth,height:(_artHeight-offset)*scale,child:Stack(
          clipBehavior:Clip.hardEdge,textDirection:TextDirection.ltr,
          children:[
            Positioned(left:0,right:0,top:-offset*scale,height:_artHeight*scale,child:Image.asset('assets/vib-gold-dashboard.webp',
              fit:BoxFit.fill,excludeFromSemantics:true,filterQuality:FilterQuality.high)),
            if(showHeader && !staff) Positioned(left:0,right:0,top:215*scale,height:115*scale,
              child:VibGoldManagerName(scale:scale)),
            if(showHeader && staff) Positioned(left:0,right:0,top:0,height:330*scale,child:ColoredBox(
              color:Colors.black,child:Column(mainAxisAlignment:MainAxisAlignment.center,children:[
                ShaderMask(
                  shaderCallback:(rect)=>const LinearGradient(
                    begin:Alignment.topCenter,end:Alignment.bottomCenter,
                    colors:[Color(0xFFFFF7C7),Color(0xFFFFD755),Color(0xFFA36300),Color(0xFFFFE990)]
                  ).createShader(rect),
                  child:Text('VIB Staff',textScaler:TextScaler.noScaling,style:TextStyle(color:Colors.white,fontSize:95*scale,
                    fontWeight:FontWeight.w800,fontFamily:'serif',height:1.1)),
                ),
                Container(width:660*scale,height:4*scale,decoration:const BoxDecoration(
                  gradient:LinearGradient(colors:[Colors.black,Color(0xFFFFD94C),Colors.black]))),
                SizedBox(height:15*scale),
                Text('علاء الجندي',textScaler:TextScaler.noScaling,style:TextStyle(color:homeGold,fontSize:54*scale,fontWeight:FontWeight.bold)),
              ]),
            )),
            for(var i=0;i<sections.length && i<10;i++)
              Positioned(left:_left[i%2]*scale,top:(_tops[i~/2]-offset)*scale,
                width:445*scale,height:226*scale,
                child:Semantics(label:sections[i].title,button:true,
                  child:Material(color:Colors.transparent,child:InkWell(
                    key:ValueKey('vib-section-${sections[i].id}'),
                    borderRadius:BorderRadius.circular(20*scale),
                    splashColor:gold.withValues(alpha:.16),
                    highlightColor:gold.withValues(alpha:.12),
                    onTap:()=>onOpen(sections[i]),
                  ))),
              ),
          ],
        ));
      }),
    ),
  );
}

// Explicitly read-only, not the owner's supplier/account-management screens.
class VibStaffReadOnlyList extends StatelessWidget {
  final bool expenses;
  const VibStaffReadOnlyList({super.key,required this.expenses});
  @override Widget build(BuildContext context) {
    final Query<Map<String,dynamic>> query=expenses
        ?db.collection('accountMovements').where('accountType',isEqualTo:'expenses')
        :db.collection('suppliers');
    return StreamBuilder<QuerySnapshot<Map<String,dynamic>>>(
      stream:query.snapshots(),
      builder:(context,snapshot){
        if(snapshot.hasError)return const VibPermissionDenied();
        if(!snapshot.hasData)return const Center(child:CircularProgressIndicator());
        final docs=snapshot.data!.docs;
        if(docs.isEmpty)return const Center(child:Text('لا توجد بيانات'));
        return ListView.builder(itemCount:docs.length,itemBuilder:(context,i){
          final data=docs[i].data();
          return ListTile(
            leading:Icon(expenses?Icons.receipt_long:Icons.local_shipping,color:gold),
            title:Text(expenses?'${data['reason'] ?? data['accountName'] ?? 'مصروف'}':'${data['name'] ?? ''}'),
            subtitle:expenses?Text('${data['createdAt'] is Timestamp ? DateFormat('dd/MM/yyyy').format((data['createdAt'] as Timestamp).toDate()) : ''}'):null,
            trailing:expenses?Text(vibVoucherMoney(data['amount']),style:const TextStyle(color:homeGold,fontWeight:FontWeight.w700)):null,
          );
        });
      },
    );
  }
}

class VibStaffPersonalReport extends StatelessWidget {
  final String uid,branchId;
  const VibStaffPersonalReport({super.key,required this.uid,required this.branchId});
  Widget _total(String title,Query<Map<String,dynamic>> query,String field) =>
    StreamBuilder<QuerySnapshot<Map<String,dynamic>>>(
      stream:query.snapshots(),builder:(context,snapshot){
        if(snapshot.hasError)return const VibPermissionDenied();
        if(!snapshot.hasData)return const Center(child:CircularProgressIndicator());
        final docs=snapshot.data!.docs.where((d)=>d.data()['status']!='returned' && d.data()['status']!='cancelled');
        final value=docs.fold<double>(0,(a,d)=>a+((d.data()[field] as num?)?.toDouble()??0));
        return Card(child:ListTile(title:Text(title),subtitle:Text('عدد السجلات: ${docs.length}'),
          trailing:Text(vibVoucherMoney(value),style:const TextStyle(color:homeGold,fontWeight:FontWeight.bold))));
      });
  @override Widget build(BuildContext context)=>ListView(padding:const EdgeInsets.all(12),children:[
    const Text('تقرير الحركات المسجلة باسمك فقط',style:TextStyle(fontWeight:FontWeight.bold)),
    _total('إجمالي مبيعاتك',db.collection('sales').where('branchId',isEqualTo:branchId)
      .where('employeeId',isEqualTo:uid),'total'),
    _total('إجمالي تحصيلاتك',db.collection('receipts').where('actorId',isEqualTo:uid),'amount'),
  ]);
}
