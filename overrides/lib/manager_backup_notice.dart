part of 'main.dart';

bool vibBackupWarningDue(DateTime now, DateTime since) =>
    now.difference(since) >= const Duration(days: 2);

/// One unobtrusive footer; no automatic export, share sheet or login modal.
class VibBackupNotice extends StatefulWidget {
  final String uid;
  const VibBackupNotice({super.key,required this.uid});
  static final changed = ValueNotifier<int>(0);
  static String _key(String uid) => 'vib.backup.confirmed.$uid';
  static String _startKey(String uid) => 'vib.backup.notice.start.$uid';
  static Future<void> recordConfirmed(String uid) async {
    final prefs=await SharedPreferences.getInstance();
    if (!await prefs.setInt(_key(uid),DateTime.now().millisecondsSinceEpoch)) {
      throw StateError('تعذر تسجيل تاريخ النسخ الاحتياطي');
    }
    changed.value++;
  }
  @override State<VibBackupNotice> createState()=>_VibBackupNoticeState();
}
class _VibBackupNoticeState extends State<VibBackupNotice> with WidgetsBindingObserver {
  Timer? timer;
  bool show=false;
  @override void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    VibBackupNotice.changed.addListener(refresh);
    timer=Timer.periodic(const Duration(minutes:1),(_)=>refresh());
    refresh();
  }
  @override void didChangeAppLifecycleState(AppLifecycleState state) {
    if(state==AppLifecycleState.resumed) refresh();
  }
  @override void didUpdateWidget(covariant VibBackupNotice oldWidget) {
    super.didUpdateWidget(oldWidget);
    if(oldWidget.uid!=widget.uid) {show=false; refresh();}
  }
  Future<void> refresh() async {
    final uid=widget.uid;
    try {
      final prefs=await SharedPreferences.getInstance();
      final now=DateTime.now();
      var start=prefs.getInt(VibBackupNotice._startKey(uid));
      if(start==null) {
        start=now.millisecondsSinceEpoch;
        await prefs.setInt(VibBackupNotice._startKey(uid),start);
      }
      final last=prefs.getInt(VibBackupNotice._key(uid))??start;
      final next=vibBackupWarningDue(now,DateTime.fromMillisecondsSinceEpoch(last));
      if(mounted && widget.uid==uid && show!=next) setState(()=>show=next);
    } catch(e) {debugPrint('Backup notice preference unavailable');}
  }
  @override void dispose() {
    timer?.cancel();
    VibBackupNotice.changed.removeListener(refresh);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }
  @override Widget build(BuildContext context) => !show ? const SizedBox.shrink() :
    Material(color:const Color(0xFF35270D),child:InkWell(
      onTap:()=>backupToDrive(context),
      child:Padding(padding:const EdgeInsets.symmetric(horizontal:12,vertical:8),
        child:Row(children:[
          const Icon(Icons.warning_amber_rounded,color:homeGold,size:21),
          const SizedBox(width:7),
          const Expanded(child:Text('تحذير: لم يتم عمل نسخة احتياطية منذ يومين',
            style:TextStyle(color:homeGold,fontWeight:FontWeight.w900,fontSize:12))),
          const Icon(Icons.cloud_upload_outlined,color:homeGold,size:20),
        ]))));
}
