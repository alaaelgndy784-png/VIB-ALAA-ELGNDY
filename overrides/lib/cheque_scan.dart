part of 'main.dart';

/// Conservative, local Arabic/English cheque OCR. Only explicitly labelled
/// fields or an unambiguous date/bank match are returned. Never use MICR
/// account/routing numbers as a cheque number.
class ChequeScanFields {
  final String? number,party,bank,amount;
  final DateTime? due;
  const ChequeScanFields({this.number,this.party,this.bank,this.amount,this.due});
}
String _chequeScanDigits(String text) => _ocrNumber(text).replaceAllMapped(
  RegExp(r'[۰-۹]'),(m)=>'${m.group(0)!.runes.first-0x6f0}');
ChequeScanFields parseChequeScan(String raw) {
  final text=_chequeScanDigits(raw).replaceAll(RegExp(r'[\u200e\u200f\u202a-\u202e]'),'');
  String? one(RegExp pattern) {
    final matches=pattern.allMatches(text).map((m)=>m.group(1)!.trim()).where((s)=>s.isNotEmpty).toSet();
    return matches.length==1?matches.single:null;
  }
  final number=one(RegExp(r'(?:رقم\s*(?:الشيك|شيك)|(?:cheque|check)\s*(?:no\.?|number|#))\s*[:：#.-]?\s*([0-9]{3,24})(?![0-9])',caseSensitive:false));
  var party=one(RegExp(r'(?:اسم\s+المستفيد|المستفيد|ادفعوا?\s+(?:لأمر|لامر)|pay\s+to\s+the\s+order\s+of|payee)\s*[:：]?\s*([^\r\n]{2,120})',caseSensitive:false));
  if(party!=null && (RegExp(r'\d').hasMatch(party)||RegExp(r'المبلغ|جنيه|EGP|amount',caseSensitive:false).hasMatch(party))) party=null;
  var bank=one(RegExp(r'(?:اسم\s+البنك|bank\s+name)\s*[:：]\s*([^\r\n]{2,120})',caseSensitive:false));
  if(bank==null) {
    const banks=['بنك مصر','البنك الأهلي المصري','البنك الاهلي المصري','البنك التجاري الدولي','بنك القاهرة','بنك الإسكندرية','بنك الاسكندرية','بنك قطر الوطني','Banque Misr','National Bank of Egypt','CIB','QNB','Banque du Caire','AlexBank'];
    final matches=banks.where((b)=>text.toLowerCase().contains(b.toLowerCase())).toList();
    if(matches.length==1)bank=matches.single;
  }
  final amountRaw=one(RegExp(r'(?:المبلغ|القيمة|amount|value|EGP|ج\.\s*م)\s*[:：]?\s*([0-9][0-9,.]{0,18})',caseSensitive:false));
  String? amount;
  if(amountRaw!=null) {
    final clean=amountRaw.replaceAll(RegExp(r'[,](?=\d{3}(?:[,.]|$))'),'').replaceAll(',','.');
    final value=double.tryParse(clean);
    if(value!=null&&value.isFinite&&value>0&&value<=1000000000000)amount=value.toStringAsFixed(2);
  }
  final dateMatches=<DateTime>{};
  final labelled=RegExp(r'(?:تاريخ\s+(?:الاستحقاق|الشيك)|الاستحقاق|due\s+date|date)\s*[:：]?\s*([0-9]{1,4}[/.-][0-9]{1,2}[/.-][0-9]{2,4})',caseSensitive:false).allMatches(text).map((m)=>m.group(1)!);
  final candidates=labelled.isNotEmpty?labelled:RegExp(r'\b[0-9]{1,4}[/.-][0-9]{1,2}[/.-][0-9]{4}\b').allMatches(text).map((m)=>m.group(0)!);
  for(final token in candidates) {
    final pieces=token.split(RegExp(r'[/.-]'));
    final nums=pieces.map(int.parse).toList();
    final year=pieces.first.length==4?nums[0]:nums[2];
    final month=nums[1],day=pieces.first.length==4?nums[2]:nums[0];
    if(year<2000||year>2100||month<1||month>12||day<1||day>31)continue;
    final date=DateTime(year,month,day);
    if(date.month==month&&date.day==day)dateMatches.add(date);
  }
  return ChequeScanFields(number:number,party:party,bank:bank,amount:amount,
    due:dateMatches.length==1?dateMatches.single:null);
}
Future<File> _chequePhotoFile(String uid,String id) async {
  final root=await getApplicationSupportDirectory();
  final key=base64Url.encode(utf8.encode('$uid:$id')).replaceAll('=','');
  return File('${root.path}/cheque_photos/$key.jpg');
}
Future<File?> _existingChequePhoto(String uid,String id) async {
  final f=await _chequePhotoFile(uid,id);
  return await f.exists()?f:null;
}
Future<void> _saveChequePhoto(String uid,String id,XFile photo) async {
  final target=await _chequePhotoFile(uid,id);
  await target.parent.create(recursive:true);
  final temp=File('${target.path}.new');
  await temp.writeAsBytes(await photo.readAsBytes(),flush:true);
  await temp.rename(target.path);
}
Future<void> _viewChequePhoto(BuildContext context,File file) async {
  await showDialog<void>(context:context,builder:(c)=>AlertDialog(
    title:const Text('صورة الشيك'),
    content:SizedBox(width:600,child:InteractiveViewer(child:Image.file(file,fit:BoxFit.contain))),
    actions:[TextButton(onPressed:()=>Navigator.pop(c),child:const Text('إغلاق'))]));
}
class ChequePhotoButton extends StatelessWidget {
  final String uid,id;
  const ChequePhotoButton({super.key,required this.uid,required this.id});
  @override Widget build(BuildContext context)=>FutureBuilder<File?>(future:_existingChequePhoto(uid,id),
    builder:(context,snapshot)=>snapshot.data==null?const SizedBox.shrink():
      IconButton(tooltip:'صورة الشيك المحفوظة على الجهاز',icon:homeGoldIcon(Icons.image_outlined,size:20),
        onPressed:()=>_viewChequePhoto(context,snapshot.data!)));
}
