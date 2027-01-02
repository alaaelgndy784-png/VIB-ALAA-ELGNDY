import 'invoice_serial_core.dart';
import 'pending_sale_data.dart';
import 'dart:typed_data';
import 'dart:async';
import 'package:record/record.dart';
import 'package:audioplayers/audioplayers.dart' show AssetSource, AudioPlayer, DeviceFileSource, UrlSource;
import 'dart:convert';
import 'dart:io';
import 'package:tesseract_ocr/tesseract_ocr.dart';
import 'package:tesseract_ocr/ocr_engine_config.dart';
import 'package:image_picker/image_picker.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle, MethodChannel, TextInputFormatter;
import 'package:geolocator/geolocator.dart';
import 'package:intl/intl.dart' show DateFormat, NumberFormat;
import 'package:local_auth/local_auth.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:print_bluetooth_thermal/print_bluetooth_thermal.dart';
import 'package:permission_handler/permission_handler.dart';
import 'thermal_raster.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:image/image.dart' as img;
import 'package:printing/printing.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:file_picker/file_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:timezone/data/latest.dart' as tzdata;

import 'product_import_data.dart';
import 'inventory_price_data.dart';
import 'inventory_rows.dart';
import 'sales_invoice_exit_guard.dart';
import 'purchase_invoice_exit_guard.dart';
import 'purchase_draft.dart';
import 'sale_price_floor.dart';
import 'manager_invoice_discount.dart';
import 'stock_reorder_data.dart';
import 'catalog_invoice_details.dart';
import 'recorded_profit_cost.dart';
import 'profit_loss_totals.dart';
import 'moving_weighted_average.dart';
import 'manager_integrity_data.dart';
part 'manager_integrity_page.dart';
part 'manager_sections.dart';
part 'gold_dashboard.dart';

part 'cheques.dart';
part 'cheque_scan.dart';
part 'manager_backup_notice.dart';
part 'chat_alerts.dart';
part 'approval_alerts.dart';
part 'manager_visit_push.dart';

part 'invoice_editor.dart';
part 'sale_cost_reconciliation.dart';
part 'sale_fifo_costs.dart';
part 'customer_payment_sources.dart';
part 'pending_sales.dart';
part 'pending_receipts.dart';
part 'product_import.dart';
part 'inventory_tools.dart';
part 'data_maintenance.dart';
part 'manager_ringtone.dart';
part 'online_payments.dart';
part 'invoice_history.dart';
part 'legacy_purchase_groups.dart';
part 'invoice_serials.dart';
part 'invoice_a4.dart';
part 'invoice_parties.dart';
part 'business_reports.dart';
part 'profit_reports.dart';
part 'stock_reorder.dart';
part 'customer_sales_report.dart';
part 'product_invoice_movement.dart';
part 'product_invoice_pdf.dart';
part 'receipt_payment_detail_pdf.dart';
part 'movement_product_picker.dart';
part 'invoice_lookup.dart';
part 'account_statements.dart';
part 'staff_purchases.dart';
part 'voucher_cancellations.dart';
part 'supplier_payment_legacy_serials.dart';
part 'sales_invoice_cancellations.dart';
part 'purchase_invoice_cancellations.dart';
part 'employee_visits.dart';
part 'employee_collections.dart';
part 'return_invoices.dart';

// Report filters use the existing invoice and movement records.

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  initializeChequeTimeZones();
  runApp(const VibBootstrap());
}

const _vibApiKey = 'AIzaSyBDjNjPOhmTt0SbYUfCTQM8IteDCBxGfWk';
const _vibProjectId = 'vib-sales';
const _vibSenderId = '200962643703';
const _vibStorageBucket = 'vib-sales.firebasestorage.app';
const _managerFirebaseAppId = '1:200962643703:android:04784682cd1d95b22c65f2';
const _staffFirebaseAppId = '1:200962643703:android:fd5ac8ff4a1fae7c2c65f2';

bool staffApp = false;
// Set only after a local biometric success, consumed by OwnerSecurity once.
bool _managerBiometricVerifiedForSignIn = false;

/** Format money at piastre precision without changing stored balances. */
String vibVoucherMoney(Object? value, {String missing = '0.00'}) {
  if (value == null) return missing;
  final raw = value is num ? value.toDouble() : double.tryParse('$value');
  if (raw == null || !raw.isFinite) return missing;
  final piastres = (raw * 100).round();
  return NumberFormat('#,##0.00', 'en_US').format(piastres / 100);
}


// One money-rendering entry point for receipt cards, confirmation dialogs,
// staff collections and printed vouchers. Formatting does NOT write to Firestore.
String vibReceiptCurrency(Object? value, {String missing = '0.00'}) =>
    '${vibVoucherMoney(value, missing: missing)} ج.م';

int nextSupplierPaymentVoucherNumber(Object? previous) {
  if (previous == null) return 1;
  if (previous is! int || previous < 0 || previous >= 999999999) {
    throw StateError('عداد سندات الصرف غير صحيح');
  }
  return previous + 1;
}

String supplierPaymentVoucherDisplayNumber(Map<String,dynamic> row) {
  final raw = row['paymentNumber'];
  if (raw is int && raw > 0) return '$raw';
  if (raw is String && RegExp(r'^[0-9]+$').hasMatch(raw) &&
      int.tryParse(raw) != null && int.parse(raw) > 0) return raw;
  return 'سابق بدون ترقيم';
}

final saleCostVisible = ValueNotifier<bool>(false);
final salePriceEditable = ValueNotifier<bool>(false);
// Avoid duplicate server work every time the user stream emits an update.
final Set<String> _vibPreparedInvoiceSeriesUids = <String>{};
Future<FirebaseOptions> _firebaseOptionsForThisApp() async {
  final packageName = (await PackageInfo.fromPlatform()).packageName;
  staffApp = packageName == 'com.alaa.vibsales.staffscan';
  final appId = packageName == 'com.alaa.vibsales.staffscan'
      ? _staffFirebaseAppId
      : _managerFirebaseAppId;
  return FirebaseOptions(
    apiKey: _vibApiKey,
    appId: appId,
    messagingSenderId: _vibSenderId,
    projectId: _vibProjectId,
    storageBucket: _vibStorageBucket,
  );
}

Future<FirebaseApp> _initializeVibFirebase() async {
  await vibFontSizeController.restore();
  final options = await _firebaseOptionsForThisApp();
  final app = await Firebase.initializeApp(options: options);
  // Keep Firestore's Android cache enabled so previously loaded business data
  // remains available for browsing while the device is offline.
  FirebaseFirestore.instance.settings = const Settings(persistenceEnabled: true);
  return app;
}

class VibBootstrap extends StatefulWidget {
  const VibBootstrap({super.key});
  @override State<VibBootstrap> createState() => _VibBootstrapState();
}

class _VibBootstrapState extends State<VibBootstrap> {
  late Future<FirebaseApp> initialization;
  @override void initState() { super.initState(); initialization = _initializeVibFirebase(); }
  @override Widget build(BuildContext context) => FutureBuilder<FirebaseApp>(future: initialization, builder: (context, snapshot) {
    if (snapshot.hasError) return MaterialApp(debugShowCheckedModeBanner: false, home: Directionality(textDirection: TextDirection.rtl, child: Scaffold(backgroundColor: const Color(0xFF111111), body: Center(child: Padding(padding: const EdgeInsets.all(24), child: Column(mainAxisSize: MainAxisSize.min, children: [
      const Icon(Icons.cloud_off, color: Color(0xFFD6AC55), size: 64), const SizedBox(height: 16), const Text('تعذر الاتصال بخدمة VIB', style: TextStyle(color: Colors.white, fontSize: 22,fontWeight:FontWeight.w700)), const SizedBox(height: 12), FilledButton(onPressed: () => setState(() => initialization = _initializeVibFirebase()), child: const Text('إعادة المحاولة')),
    ]))))));
    if (snapshot.connectionState == ConnectionState.done) return const VibApp();
    return const MaterialApp(debugShowCheckedModeBanner: false, home: Scaffold(backgroundColor: Color(0xFF111111), body: Center(child: CircularProgressIndicator(color: Color(0xFFD6AC55)))));
  });
}

const gold = Color(0xFFD6AC55);
// Legacy color names retained for old widgets; both now use VIB gold.
const vibBlue = Color(0xFFFFD66E);
const vibNeonBlue = Color(0xFFFFD66E);
const vibNeon = Color(0xFFFFD66E);
const vibRed = Color(0xFFFF6B6B);
final db = FirebaseFirestore.instance;
Timestamp? activeResetAt;
// Archived history is preserved in Firestore. These per-manager cutoffs
// only hide older invoice/expense rows, not their accounting entries.
Timestamp? managerArchivedSalesBefore;
Timestamp? managerArchivedPurchasesBefore;
Timestamp? managerArchivedExpensesBefore;

// Archive markers hide history only; returns remain permitted for open periods.
bool invoiceAllowedForReturn(Map<String, dynamic> data) {
  final cutoff = activeResetAt;
  final stamp = data['createdAt'];
  return cutoff == null || (stamp is Timestamp && stamp.compareTo(cutoff) >= 0);
}

bool visibleAfterReset(Map<String, dynamic> data) {
  final createdAt = data['createdAt'];
  final resetAt = activeResetAt;
  if (resetAt != null) {
    if (createdAt is! Timestamp || createdAt.compareTo(resetAt) < 0) return false;
  }

  // Invoice content can be either grouped "items" or a legacy single item.
  // Reconciliation/receipt ledger entries have accountType/amount, not total/items.
  Timestamp? archiveAt;
  final invoiceShape = data['total'] is num &&
    (data['items'] is List || data.containsKey('productId'));
  if (data['accountType'] == 'expenses') {
    archiveAt = managerArchivedExpensesBefore;
  } else if (invoiceShape && data['supplierId'] is String) {
    archiveAt = managerArchivedPurchasesBefore;
  } else if (invoiceShape && data['customerId'] is String) {
    archiveAt = managerArchivedSalesBefore;
  }

  // Old invoice/audit docs stay intact; only the manager's history view changes.
  if (archiveAt != null) {
    if (createdAt is! Timestamp || createdAt.compareTo(archiveAt) < 0) return false;
  }
  return true;
}

bool isTemporaryFirestoreOffline(Object error) => error is TimeoutException || (error is FirebaseException &&
    (error.code=='unavailable'||error.code=='deadline-exceeded'||error.code=='network-request-failed'));

// A full Firestore quota is not an internet problem and cannot be solved by
// retrying every second. Keep the draft pending until the project's capacity
// is restored. It is important NOT to report this as a completed sale.
bool isFirestoreQuotaExhausted(Object error) => error is FirebaseException &&
    error.code=='resource-exhausted';

// Store failed employee invoices locally even when Firestore is out of quota.
// A local invoice must NEVER be presented as posted/paid until server confirmation.
bool shouldQueueEmployeeSaleFailure(Object error) =>
    isTemporaryFirestoreOffline(error) || isFirestoreQuotaExhausted(error);

Future<QuerySnapshot<Map<String,dynamic>>> _getInvoiceDataWithCacheFallback(
    Query<Map<String,dynamic>> query) async {
  // Always ask the server first: a nonempty local Firestore cache is not proof
  // that the employee catalogue contains every item in manager inventory.
  // Only fall back to cache on an actual network/quota failure. Keep pending
  // employee invoices safely on the device if the network is unavailable.
  try {
    return await query.get(const GetOptions(source: Source.server))
      .timeout(const Duration(seconds: 12));
  } catch (error) {
    if (!isTemporaryFirestoreOffline(error) && !isFirestoreQuotaExhausted(error)) rethrow;
    return query.get(const GetOptions(source: Source.cache));
  }
}

class EmployeeOfflineSaleSync {
  EmployeeOfflineSaleSync._();
  static final instance=EmployeeOfflineSaleSync._();
  final ValueNotifier<int> pendingCount=ValueNotifier<int>(0);
  bool _running=false;
  DateTime? _quotaPausedUntil;
  String _key(String uid)=>'vib_employee_offline_sales_v1_$uid';

  Future<List<OfflineEmployeeSaleData>> _read(String uid) async {
    final prefs=await SharedPreferences.getInstance();
    final raw=prefs.getString(_key(uid));
    if(raw==null||raw.isEmpty)return <OfflineEmployeeSaleData>[];
    final decoded=jsonDecode(raw);
    if(decoded is! List)throw const FormatException('قائمة الفواتير المحلية غير صحيحة');
    return decoded.map((item) {
      if(item is! Map)throw const FormatException('بيانات الفاتورة المحلية غير صحيحة');
      return OfflineEmployeeSaleData.parse(Map<String,dynamic>.from(item));
    }).toList();
  }

  Future<void> _write(String uid,List<OfflineEmployeeSaleData> sales) async {
    final prefs=await SharedPreferences.getInstance();
    final ok=await prefs.setString(_key(uid),jsonEncode(sales.map((sale)=>sale.toJson()).toList()));
    if(!ok)throw StateError('تعذر حفظ الفاتورة على الجهاز');
    pendingCount.value=sales.length;
  }

  Future<void> enqueue({required String id,required String branchId,required List<SaleEntry> entries,
      required String customerId,required bool credit,required double paid,required double total,
      Map<String,double>? paymentBreakdown}) async {
    final uid=FirebaseAuth.instance.currentUser?.uid;
    if(uid==null)throw StateError('سجّل الدخول مرة أخرى قبل حفظ الفاتورة');
    final sale=OfflineEmployeeSaleData.parse({
      'id':id,'branchId':branchId,'customerId':customerId,'credit':credit,'paid':paid,'total':total,
      'paymentBreakdown':paymentBreakdown ?? {'cash':paid},
      'createdAt':DateTime.now().toIso8601String(),
      'items':entries.map((entry)=>{'productId':entry.id,'productName':entry.name,'quantity':entry.qty,
        'unitPrice':entry.price,'basePrice':entry.basePrice,'discountPercent':entry.discount}).toList(),
    });
    final queue=await _read(uid);
    final index=queue.indexWhere((existing)=>existing.id==id);
    if(index>=0) {
      if(jsonEncode(queue[index].identityJson())!=jsonEncode(sale.identityJson()))
        throw StateError('رقم الفاتورة موجود ببيانات مختلفة');
      pendingCount.value=queue.length;
      return;
    }
    if(queue.length>=250)throw StateError('قائمة فواتير المزامنة ممتلئة؛ اتصل بالإنترنت لمزامنتها أولًا');
    await _write(uid,[...queue,sale]);
  }

  Future<void> syncPending({bool retryBlocked=false}) async {
    final user=FirebaseAuth.instance.currentUser;
    if(user==null||_running)return;
    // A refused quota must not be hammered every time the home timer fires.
    if(!retryBlocked && _quotaPausedUntil!=null &&
        DateTime.now().isBefore(_quotaPausedUntil!)) return;
    _running=true;
    try {
      final uid=user.uid;
      final queued=await _read(uid);
      pendingCount.value=queued.length;
      final work=retryBlocked?queued.map((sale)=>sale.copyWith(lastError:'')).toList():queued;
      final remaining=<OfflineEmployeeSaleData>[];
      for(var index=0;index<work.length;index++) {
        final sale=work[index];
        if(sale.lastError.isNotEmpty) {remaining.add(sale);continue;}
        try {
          final entries=sale.items.map((item)=>(id:'${item['productId']}',name:'${item['productName']}',
            qty:item['quantity'] as int,price:(item['unitPrice'] as num).toDouble(),cost:null,
            discount:(item['discountPercent'] as num).toDouble(),basePrice:(item['basePrice'] as num).toDouble())).toList();
          if(entries.length>4) {
            await submitPendingSale(sale.id,entries,sale.customerId,sale.credit,sale.paid,sale.total,
              paymentBreakdown:sale.paymentBreakdown)
                .timeout(const Duration(seconds:8));
          } else {
            await commitGroupedSale(owner:false,branchId:sale.branchId,entries:entries,total:sale.total,
              payment:sale.paid,paymentBreakdown:sale.paymentBreakdown,credit:sale.credit,customerId:sale.customerId,
              saleRef:db.collection('sales').doc(sale.id)).timeout(const Duration(seconds:8));
          }
        } catch (error) {
          if(isTemporaryFirestoreOffline(error) || isFirestoreQuotaExhausted(error)) {
            remaining.add(sale);
            remaining.addAll(work.skip(index+1));
            if(isFirestoreQuotaExhausted(error)) {
              _quotaPausedUntil=DateTime.now().add(const Duration(hours:1));
            }
            break;
          }
          remaining.add(sale.copyWith(lastError:'تعذرت المزامنة؛ اضغط إعادة المحاولة أو راجع المدير.'));
        }
      }
      await _write(uid,remaining);
      if(remaining.isEmpty) _quotaPausedUntil=null;
    } catch(error) {
      debugPrint('VIB employee offline sale queue error: $error');
    } finally {
      _running=false;
    }
  }
}

class EmployeeOfflineSaleNotice extends StatelessWidget {
  const EmployeeOfflineSaleNotice({super.key});
  @override Widget build(BuildContext context)=>ValueListenableBuilder<int>(
    valueListenable:EmployeeOfflineSaleSync.instance.pendingCount,
    builder:(context,count,_) {
      if(count==0)return const SizedBox.shrink();
      return Padding(padding:const EdgeInsets.fromLTRB(10,2,10,6),child:Container(
        padding:const EdgeInsets.symmetric(horizontal:10,vertical:5),
        decoration:BoxDecoration(color:const Color(0xFF5A3B12),borderRadius:BorderRadius.circular(12)),
        child:Row(children:[
          Expanded(child:Text('$count فاتورة محفوظة على الجهاز فقط. لم تتسجل عند المدير ولم تخصم المخزون. جرب المزامنة بعد عودة Firebase.',
            textAlign:TextAlign.center,style:const TextStyle(color:Colors.white,fontSize:12,fontWeight:FontWeight.w700))),
          IconButton(visualDensity:VisualDensity.compact,tooltip:'إعادة محاولة المزامنة',
            onPressed:()=>unawaited(EmployeeOfflineSaleSync.instance.syncPending(retryBlocked:true)),
            icon:const Icon(Icons.sync,color:gold,size:18)),
        ]),
      ));
    },
  );
}

// Use strong weights throughout the app without globally increasing font sizes.
TextTheme vibReadableTextTheme(TextTheme source) {
  TextStyle? strong(TextStyle? value,{FontWeight weight=FontWeight.w700,Color ink=Colors.white}) {
    if(value==null)return null;
    final effective = !staffApp && weight.index < FontWeight.w800.index ? FontWeight.w800 : weight;
    return value.copyWith(color:ink,fontWeight:(value.fontWeight?.index??0)>effective.index?value.fontWeight:effective);
  }
  return source.copyWith(
    displayLarge:strong(source.displayLarge,weight:FontWeight.w800,ink:homeGold),
    displayMedium:strong(source.displayMedium,weight:FontWeight.w800,ink:homeGold),
    displaySmall:strong(source.displaySmall,weight:FontWeight.w800,ink:homeGold),
    headlineLarge:strong(source.headlineLarge,weight:FontWeight.w800,ink:homeGold),
    headlineMedium:strong(source.headlineMedium,weight:FontWeight.w800,ink:homeGold),
    headlineSmall:strong(source.headlineSmall,weight:FontWeight.w800,ink:homeGold),
    titleLarge:strong(source.titleLarge,weight:FontWeight.w800,ink:homeGold),
    titleMedium:strong(source.titleMedium,weight:FontWeight.w800,ink:homeGold),
    titleSmall:strong(source.titleSmall,ink:homeGold),
    bodyLarge:strong(source.bodyLarge),bodyMedium:strong(source.bodyMedium),bodySmall:strong(source.bodySmall),
    labelLarge:strong(source.labelLarge),labelMedium:strong(source.labelMedium),labelSmall:strong(source.labelSmall),
  );
}

// Font size is a local preference, not a business setting or a permission.
class VibFontSizeController extends ValueNotifier<int> {
  static const storageKey='vib.ui.font.percent';
  static const minimum=80,maximum=125,defaultPercent=100,step=5;
  VibFontSizeController():super(defaultPercent);
  Future<void> restore() async {
    try {
      final prefs=await SharedPreferences.getInstance();
      select(prefs.getInt(storageKey)??defaultPercent);
    } catch (_) {
      // A missing/unavailable preference must never block sign-in.
      select(defaultPercent);
    }
  }
  void select(int percent) {
    value=percent.clamp(minimum,maximum).toInt();
  }
  Future<void> persist() async {
    final prefs=await SharedPreferences.getInstance();
    if(!await prefs.setInt(storageKey,value))throw StateError('تعذر حفظ حجم الخط');
  }
}
final vibFontSizeController=VibFontSizeController();

// Retain the device's accessibility text scaler at 100%. At other settings,
// compose the app preference with each size the device would have rendered.
class VibRelativeTextScaler extends TextScaler {
  final TextScaler base;
  final double factor;
  const VibRelativeTextScaler(this.base,this.factor);
  @override double scale(double fontSize)=>base.scale(fontSize)*factor;
  @override double get textScaleFactor=>scale(14)/14;
  @override bool operator ==(Object other)=>other is VibRelativeTextScaler &&
    other.base==base && other.factor==factor;
  @override int get hashCode=>Object.hash(base,factor);
}
class VibFontSizeScope extends StatelessWidget {
  final VibFontSizeController controller;
  final Widget child;
  const VibFontSizeScope({super.key,required this.controller,required this.child});
  @override Widget build(BuildContext context)=>ValueListenableBuilder<int>(
    valueListenable:controller,child:child,
    builder:(context,percent,child){
      final media=MediaQuery.of(context);
      final scaler=percent==VibFontSizeController.defaultPercent?media.textScaler:
        VibRelativeTextScaler(media.textScaler,percent/100);
      return MediaQuery(data:media.copyWith(textScaler:staffApp?scaler:scaler.clamp(maxScaleFactor:1.25)),child:child!);
    },
  );
}
class VibFontSizePage extends StatelessWidget {
  final VibFontSizeController? controller;
  const VibFontSizePage({super.key,this.controller});
  Future<void> _save(BuildContext context,VibFontSizeController settings) async {
    try { await settings.persist(); }
    catch (_) {
      if(context.mounted)ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content:Text('تم تغيير الحجم مؤقتًا، لكن تعذر حفظه على الجهاز. حاول مرة أخرى.')));
    }
  }
  @override Widget build(BuildContext context) {
    final settings=controller??vibFontSizeController;
    return ColoredBox(color:Colors.black,child:ValueListenableBuilder<int>(
      valueListenable:settings,builder:(context,percent,_){
        void change(int next){settings.select(next);unawaited(_save(context,settings));}
        return ListView(padding:const EdgeInsets.all(16),children:[
          VibGoldPanel(radius:22,thickness:3,
            child:Padding(padding:const EdgeInsets.all(16),child:Column(
              crossAxisAlignment:CrossAxisAlignment.stretch,children:[
                const Icon(Icons.format_size_rounded,color:homeGold,size:38),
                const SizedBox(height:12),
                const Text('حجم الخط',textAlign:TextAlign.center,
                  style:TextStyle(color:homeGold,fontSize:22,fontWeight:FontWeight.w900)),
                const SizedBox(height:8),
                const Text('غيّر حجم الكتابة على هذا الجهاز. يظهر التغيير فورًا ويُحفظ تلقائيًا.',
                  textAlign:TextAlign.center,style:TextStyle(color:homeGold,fontWeight:FontWeight.w700)),
                const SizedBox(height:14),
                Text('$percent%',textAlign:TextAlign.center,style:const TextStyle(
                  color:homeGold,fontSize:30,fontWeight:FontWeight.w900)),
                Row(children:[
                  IconButton(tooltip:'تصغير الخط',icon:const Icon(Icons.remove_circle_outline,color:homeGold,size:28),
                    onPressed:percent>VibFontSizeController.minimum?()=>change(percent-VibFontSizeController.step):null),
                  Expanded(child:Slider(
                    key:const ValueKey('vib-font-size-slider'),
                    value:percent.toDouble(),min:VibFontSizeController.minimum.toDouble(),
                    max:VibFontSizeController.maximum.toDouble(),
                    divisions:9,label:'$percent%',activeColor:homeGold,
                    onChanged:(next)=>settings.select(next.round()),
                    onChangeEnd:(_)=>unawaited(_save(context,settings)),
                  )),
                  IconButton(tooltip:'تكبير الخط',icon:const Icon(Icons.add_circle_outline,color:homeGold,size:28),
                    onPressed:percent<VibFontSizeController.maximum?()=>change(percent+VibFontSizeController.step):null),
                ]),
                FilledButton.icon(onPressed:()=>change(VibFontSizeController.defaultPercent),
                  style:FilledButton.styleFrom(backgroundColor:homeGold,foregroundColor:Colors.black),
                  icon:const Icon(Icons.restart_alt),label:const Text('الحجم الافتراضي')),
              ],
            )),
          ),
          const SizedBox(height:16),
          VibGoldPanel(radius:18,child:Padding(padding:const EdgeInsets.all(16),child:Column(
            crossAxisAlignment:CrossAxisAlignment.start,children:[
              const Text('معاينة الخط',style:TextStyle(color:homeGold,fontSize:20,fontWeight:FontWeight.w800)),
              const SizedBox(height:8),
              const Text('المبيعات والمشتريات',style:TextStyle(color:Colors.white,fontSize:16,fontWeight:FontWeight.w700)),
              const SizedBox(height:8),
              const FittedBox(fit:BoxFit.scaleDown,child:Text('12,345.67 ج.م',
                style:TextStyle(color:homeGold,fontSize:24,fontWeight:FontWeight.w900))),
            ],
          ))),
        ]);
      },
    ));
  }
}
class VibApp extends StatelessWidget {
  const VibApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    title: 'VIB المبيعات',
    theme: ThemeData.dark(useMaterial3: true).copyWith(
      scaffoldBackgroundColor: Colors.black,
      colorScheme: ColorScheme.fromSeed(seedColor:homeGold,brightness:Brightness.dark).copyWith(
        primary:homeGold,onPrimary:Colors.black,secondary:homeGold,onSecondary:Colors.black,
        onSurface:Colors.white,onSurfaceVariant:Colors.white,error:homeGold,onError:Colors.black),
      appBarTheme: const AppBarTheme(backgroundColor:Color(0xFF171717),foregroundColor:homeGold,
        titleTextStyle:TextStyle(color:homeGold,fontSize:21,fontWeight:FontWeight.w900)),
      dividerColor: const Color(0xFF8E682B),
      textTheme: vibReadableTextTheme(ThemeData.dark().textTheme),
      primaryTextTheme:vibReadableTextTheme(ThemeData.dark().primaryTextTheme),
      textButtonTheme:TextButtonThemeData(style:TextButton.styleFrom(textStyle:const TextStyle(fontWeight:FontWeight.w700))),
      outlinedButtonTheme:OutlinedButtonThemeData(style:OutlinedButton.styleFrom(textStyle:const TextStyle(fontWeight:FontWeight.w700))),
      filledButtonTheme:FilledButtonThemeData(style:FilledButton.styleFrom(textStyle:const TextStyle(fontWeight:FontWeight.w700))),
      elevatedButtonTheme:ElevatedButtonThemeData(style:ElevatedButton.styleFrom(textStyle:const TextStyle(fontWeight:FontWeight.w700))),
      iconTheme: const IconThemeData(color: gold),
      inputDecorationTheme: const InputDecorationTheme(labelStyle: TextStyle(color:homeGold,fontWeight:FontWeight.w700),hintStyle:TextStyle(color:Colors.white,fontWeight:FontWeight.w700),errorStyle:TextStyle(color:homeGold,fontWeight:FontWeight.w700)),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: const Color(0xFF080808),
        indicatorColor: const Color(0xFF3B2A10),
        indicatorShape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: Color(0xFFD6AC55), width: 1),
        ),
        iconTheme: WidgetStateProperty.resolveWith((states) => IconThemeData(
          color: states.contains(WidgetState.selected) ? const Color(0xFFFFD66E) : const Color(0xFFD6AC55),
        )),
        labelTextStyle: WidgetStateProperty.resolveWith((states) => TextStyle(
          color: states.contains(WidgetState.selected) ? homeGold : Colors.white,
          fontSize: 9,
          fontWeight: states.contains(WidgetState.selected) ? FontWeight.w700 : FontWeight.w700,
        )),
      ),
    ),
    builder:(context,child)=>VibFontSizeScope(controller:vibFontSizeController,child:child!),
    home: const Directionality(textDirection: TextDirection.rtl, child: Gate()),
  );
}

class Gate extends StatelessWidget {
  const Gate({super.key});
  @override
  Widget build(BuildContext context) => StreamBuilder<User?>(
    stream: FirebaseAuth.instance.authStateChanges(),
    builder: (context, auth) {
      if (!auth.hasData) return const LoginPage();
      return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        stream: db.collection('users').doc(auth.data!.uid).snapshots(includeMetadataChanges: true),
        builder: (context, user) {
          if (user.hasError && !user.hasData) return const Center(child: Padding(
            padding: EdgeInsets.all(24), child: Text(
              'تعذر تحميل صلاحيات الحساب من Firebase. قد تكون الحصة انتهت أو الاتصال ضعيفًا.\n'
              'راجع حصة مشروع vib-sales، ولا تمسح بيانات التطبيق.',
              textAlign: TextAlign.center)));
          if (!user.hasData) return const Center(child: Column(
            mainAxisSize: MainAxisSize.min, children: [
              CircularProgressIndicator(), SizedBox(height: 14),
              Padding(padding: EdgeInsets.symmetric(horizontal: 20), child: Text(
                'جاري فتح بيانات الحساب. لو استمر الانتظار، راجع اتصال Firebase أو حصة قاعدة البيانات.',
                textAlign: TextAlign.center))]));
          final data = user.data!.data();
          if (data == null || data['active'] != true || !['owner', 'employee'].contains(data['role'])) {
            return Scaffold(body: Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Text('الحساب غير مفعّل. المدير يحدد فرعك ويفعّل دخولك.'),
              if (data == null) FilledButton(
                onPressed: () async {
                  final person = FirebaseAuth.instance.currentUser;
                  final email = person?.email ?? '';
                  final rawPhone = email.split('@').first;
                  if (person == null || rawPhone.isEmpty) return;
                  final accountPhone = '+$rawPhone';
                  try {
                    await db.collection('users').doc(person.uid).set({
                      'role': 'pending', 'active': false, 'name': accountPhone,
                      'phone': accountPhone, 'createdAt': FieldValue.serverTimestamp(),
                    });
                  } catch (_) {
                    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('تعذر إرسال طلب التفعيل')));
                  }
                },
                child: const Text('طلب تفعيل الحساب'),
              ),
              TextButton(onPressed: () => FirebaseAuth.instance.signOut(), child: const Text('خروج')),
            ])));
          }
          activeResetAt = data['resetAt'] as Timestamp?;
          if (data['role'] == 'owner') {
            managerArchivedSalesBefore = data['managerArchivedSalesBefore'] as Timestamp?;
            managerArchivedPurchasesBefore = data['managerArchivedPurchasesBefore'] as Timestamp?;
            managerArchivedExpensesBefore = data['managerArchivedExpensesBefore'] as Timestamp?;
          } else {
            managerArchivedSalesBefore = null;
            managerArchivedPurchasesBefore = null;
            managerArchivedExpensesBefore = null;
          }
          final showCost = data['role']=='owner' || data['showSaleCost']==true;
          if(saleCostVisible.value!=showCost)WidgetsBinding.instance.addPostFrameCallback((_)=>saleCostVisible.value=showCost);
          final editPrice=data['role']=='owner' || data['canEditSalePrice']==true;
          if(salePriceEditable.value!=editPrice)WidgetsBinding.instance.addPostFrameCallback((_)=>salePriceEditable.value=editPrice);
          final home = Home(canPurchase:data['allowStaffPurchases']==true,
            sectionPermissions:vibSectionPermissions(data),
            permissionsConfirmed:!user.data!.metadata.isFromCache && !user.data!.metadata.hasPendingWrites,
            canViewCustomerBalance:data['canViewCustomerBalance']==true,
            canViewCustomerStatement:data['canViewCustomerStatement']==true,
            canAddCustomer:data['canAddCustomer']==true,
            key:ValueKey('${auth.data!.uid}:${data['role']}'), uid: auth.data!.uid,
            role: data['role'] as String, branchId: (data['branchId'] ?? '') as String,
            name: (data['name'] ?? '') as String);
          if (data['role'] == 'owner') {
            // Use the cached profile to open immediately offline. Prepare legacy invoice
            // numbering only after Firestore confirms it is online, without blocking UI.
            if (!user.data!.metadata.isFromCache &&
                _vibPreparedInvoiceSeriesUids.add(auth.data!.uid)) {
              unawaited(initializeRequestedInvoiceSeries().catchError((Object error) {
                if (!isTemporaryFirestoreOffline(error)) {
                  debugPrint('تعذر تجهيز تسلسل الفواتير في الخلفية: $error');
                }
              }));
            }
            return OwnerSecurity(child: home);
          }
          return home;
        },
      );
    },
  );
}

class OwnerSecurity extends StatefulWidget {
  final Widget child;
  const OwnerSecurity({super.key, required this.child});
  @override State<OwnerSecurity> createState() => _OwnerSecurityState();
}

class _OwnerSecurityState extends State<OwnerSecurity> {
  final auth = LocalAuthentication();
  final password = TextEditingController();
  final AudioPlayer _chime = AudioPlayer();
  bool unlocked = false, checking = true, busy = false, showFallback = false;
  String message = '';
  @override void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_managerBiometricVerifiedForSignIn) {
        _managerBiometricVerifiedForSignIn = false;
        unawaited(_unlockManager());
      } else {
        unawaited(biometric());
      }
    });
  }
  @override void dispose() {
    password.dispose();
    unawaited(_chime.dispose());
    super.dispose();
  }
  Future<void> _unlockManager() async {
    if (!mounted) return;
    setState(() { unlocked = true; checking = false; message = ''; });
    try {
      await const FlutterSecureStorage().write(key: 'vib_owner_biometric_ready', value: 'yes');
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool('vib_login_chime') ?? true) {
        await vibPlayManagerRingtone(_chime);
      }
    } catch (e) {
      debugPrint('VIB manager chime or biometric preference failed: $e');
    }
  }
  Future<void> biometric() async {
    if (!mounted) return;
    setState(() { checking = true; message = ''; });
    try {
      final available = await auth.canCheckBiometrics && await auth.isDeviceSupported();
      if (!available) throw StateError('البصمة غير متاحة على الجهاز');
      final ok = await auth.authenticate(localizedReason: 'استخدم بصمتك لفتح VIB MANAGER',
        options: const AuthenticationOptions(biometricOnly: true, stickyAuth: true));
      if (!mounted) return;
      if (ok) { await _unlockManager(); }
      else { setState(() { checking = false; showFallback = true; message = 'لم يتم التحقق من البصمة'; }); }
    } catch (_) {
      if (mounted) setState(() {
        checking = false; showFallback = true; message = 'يمكنك استخدام الرقم السري كبديل';
      });
    }
  }
  Future<void> verifyPassword() async {
    if (password.text.length < 6 || busy) return;
    setState(() { busy = true; message = ''; });
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user?.email == null) throw StateError('لا يوجد حساب مدير');
      await user!.reauthenticateWithCredential(EmailAuthProvider.credential(email: user.email!, password: password.text))
        .timeout(const Duration(seconds: 28));
      if (mounted) await _unlockManager();
    } catch (e) { if (mounted) setState(() => message =
      e is TimeoutException || (e is FirebaseAuthException &&
        (e.code == 'network-request-failed' || e.code == 'too-many-requests'))
      ? 'خدمة التأكد من الرقم السري غير متاحة حاليًا. ده مش معناه إن الرقم السري غلط؛ افتح بالبصمة لو متاحة.'
      : 'تعذر فتح الحساب بالرقم السري؛ راجع الرقم أو استخدم البصمة'); }
    finally { if (mounted) setState(() => busy = false); }
  }
  @override Widget build(BuildContext context) {
    if (unlocked) return widget.child;
    return Scaffold(body: Center(child: SingleChildScrollView(child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 420),
      child: Padding(padding: const EdgeInsets.all(22), child: Column(
        mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.fingerprint, size: 86, color: gold),
          const Text('حماية VIB MANAGER', style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
          const SizedBox(height: 16),
          if (checking) const CircularProgressIndicator() else
            FilledButton.icon(onPressed: biometric, icon: const Icon(Icons.fingerprint),
              label: const Text('فتح بالبصمة')),
          if (!showFallback && !checking) TextButton(
            onPressed: () => setState(() => showFallback = true),
            child: const Text('استخدام الرقم السري بدل البصمة')),
          if (showFallback) ...[
            const SizedBox(height: 10),
            TextField(controller: password, obscureText: true, keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'الرقم السري البديل')),
            const SizedBox(height: 8),
            FilledButton(onPressed: busy ? null : verifyPassword,
              child: const Text('فتح بالرقم السري')),
          ],
          if (message.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 10),
            child: Text(message, style: const TextStyle(color: homeGold,fontWeight:FontWeight.w700))),
          TextButton(onPressed: () => FirebaseAuth.instance.signOut(), child: const Text('تسجيل الخروج')),
        ]))))));
  }
}

class LoginPage extends StatefulWidget {
  const LoginPage({super.key});
  @override
  State<LoginPage> createState() => _LoginPageState();
}
class _LoginPageState extends State<LoginPage> {
  final phone = TextEditingController(), pin = TextEditingController();
  static const _secure = FlutterSecureStorage();
  String? error;
  bool busy = false;
  bool playLoginChime = true;
  bool showManualLogin = staffApp, biometricBusy = false;
  final AudioPlayer _loginPlayer = AudioPlayer();

  @override
  void initState() {
    super.initState();
    unawaited(_loadLoginPreferences());
    if (!staffApp) WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_loginByBiometric());
    });
  }

  Future<void> _loginByBiometric() async {
    if (busy || biometricBusy || staffApp || !mounted) return;
    setState(() { biometricBusy = true; error = null; });
    try {
      final enabled = await _secure.read(key: 'vib_owner_biometric_ready');
      final savedPhone = await _secure.read(key: 'vib_saved_phone');
      final savedPin = await _secure.read(key: 'vib_saved_pin');
      if (enabled != 'yes' || savedPhone == null || savedPin == null) {
        if (mounted) setState(() => showManualLogin = true);
        return;
      }
      final localAuth = LocalAuthentication();
      if (!await localAuth.canCheckBiometrics || !await localAuth.isDeviceSupported())
        throw StateError('البصمة غير متاحة');
      final verified = await localAuth.authenticate(
        localizedReason: 'استخدم بصمتك للدخول إلى VIB Manager',
        options: const AuthenticationOptions(biometricOnly: true, stickyAuth: true));
      if (!verified) throw StateError('لم يتم التحقق من البصمة');
      _managerBiometricVerifiedForSignIn = true;
      try {
        await FirebaseAuth.instance.signInWithEmailAndPassword(
          email: emailFor(savedPhone), password: savedPin)
          .timeout(const Duration(seconds: 28));
      } catch (_) { _managerBiometricVerifiedForSignIn = false; rethrow; }
    } catch (e) {
      _managerBiometricVerifiedForSignIn = false;
      if (mounted) setState(() { showManualLogin = true;
        error = e is TimeoutException
          ? 'خدمة الدخول اتأخرت في الرد. افتح البرنامج تاني أو استخدم رقم الهاتف؛ ده مش معناه إن الرقم السري غلط.'
          : (e is FirebaseAuthException && (e.code == 'network-request-failed' || e.code == 'too-many-requests'))
            ? 'خدمة تسجيل الدخول غير متاحة حاليًا. جرّب بعد تحسن الاتصال ولا تمسح بيانات التطبيق.'
            : 'تعذر الدخول بالبصمة؛ استخدم رقم الهاتف والرقم السري'; });
    } finally { if (mounted) setState(() => biometricBusy = false); }
  }

  Future<void> _loadLoginPreferences() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      playLoginChime = prefs.getBool('vib_login_chime') ?? true;
    });
  }

  Future<void> _setLoginPreference(String key, bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(key, value);
  }

  @override
  void dispose() {
    phone.dispose();
    pin.dispose();
    unawaited(_loginPlayer.dispose());
    super.dispose();
  }

  String? normalizedPhone() {
    var value = phone.text.replaceAll(RegExp(r'\D'), '');
    if (value.startsWith('00')) value = value.substring(2);
    if (value.startsWith('0')) value = '20${value.substring(1)}';
    if (!value.startsWith('20') || value.length != 12) return null;
    return '+$value';
  }

  String emailFor(String value) => '${value.replaceAll('+', '')}@vib.local';

  Future<void> login({required bool create}) async {
    setState(() { busy = true; error = null; });
    try {
      final number = normalizedPhone();
      final password = pin.text.trim();
      if (number == null) throw Exception('اكتب رقم مصري صحيح مثل 01012345678');
      if (!RegExp(r'^\d{6,}$').hasMatch(password)) throw Exception('الرقم السري لازم يكون 6 أرقام على الأقل');
      if (create) {
        final credential = await FirebaseAuth.instance.createUserWithEmailAndPassword(
          email: emailFor(number), password: password);
        await db.collection('users').doc(credential.user!.uid).set({
          'role': 'pending', 'active': false, 'name': number, 'phone': number,
          'createdAt': FieldValue.serverTimestamp(),
        });
      } else {
        await FirebaseAuth.instance.signInWithEmailAndPassword(
          email: emailFor(number), password: password)
          .timeout(const Duration(seconds: 28));
      }
      await _secure.write(key: 'vib_saved_phone', value: number);
      await _secure.write(key: 'vib_saved_pin', value: password);
      if (!create && staffApp && playLoginChime) {
        try {
          await _loginPlayer.play(AssetSource('login-chime.wav'), volume: .58);
        } catch (soundError) {
          debugPrint('VIB login chime failed: $soundError');
        }
      }
    } on TimeoutException catch (_) {
      if (mounted) setState(() => error =
        'مهلة اتصال بخدمة تسجيل الدخول بعد 28 ثانية. ده مش معناه إن الرقم السري غلط. راجع اتصال Firebase ثم افتح التطبيق تاني، وماتمسحش بياناته.');
    } on FirebaseAuthException catch (e) {
      final message = switch (e.code) {
        'user-not-found' || 'invalid-credential' => 'الرقم أو الرقم السري غير صحيح',
        'email-already-in-use' => 'الرقم مسجل بالفعل؛ اضغط دخول',
        'weak-password' => 'اختر رقمًا سريًا أقوى',
        'network-request-failed' => 'تعذر الاتصال بخدمة الدخول. راجع الإنترنت وحالة Firebase.',
        'too-many-requests' => 'تم إيقاف المحاولات مؤقتًا بسبب كثرة الطلبات. حاول لاحقًا، ولا تغيّر كلمة السر.',
        _ => e.message ?? 'تعذر تسجيل الدخول',
      };
      if (mounted) setState(() => error = message);
    } catch (e) {
      if (mounted) setState(() => error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }
  Future<void> recoverPasswordByBiometric() async {
    if (busy) return;
    setState(() { busy = true; error = null; });
    FirebaseAuth? recoveryAuth;
    try {
      final savedPhone = (await _secure.read(key: 'vib_saved_phone') ?? '').trim();
      final savedPin = (await _secure.read(key: 'vib_saved_pin') ?? '').trim();
      if (savedPhone.isEmpty || savedPin.isEmpty) {
        throw Exception('الاسترجاع بالبصمة يعمل بعد تسجيل دخول ناجح مرة واحدة على نفس الموبايل.');
      }

      final entered = normalizedPhone();
      if (phone.text.trim().isNotEmpty && entered == null) {
        throw Exception('اكتب رقم الموبايل بصورة صحيحة');
      }
      if (entered != null && entered != savedPhone) {
        throw Exception('هذا الرقم ليس الحساب المحفوظ على هذا الموبايل.');
      }

      final localAuth = LocalAuthentication();
      final available = await localAuth.canCheckBiometrics && await localAuth.isDeviceSupported();
      if (!available) throw Exception('البصمة غير متاحة أو غير مفعلة على هذا الموبايل.');

      final verified = await localAuth.authenticate(
        localizedReason: 'استخدم بصمتك لاسترجاع الرقم السري في VIB',
        options: const AuthenticationOptions(
          biometricOnly: true,
          stickyAuth: true,
          useErrorDialogs: true,
        ),
      );
      if (!verified) throw Exception('لم يتم التحقق من البصمة.');

      FirebaseApp recoveryApp;
      try {
        recoveryApp = Firebase.app('vibLocalRecovery');
      } catch (_) {
        recoveryApp = await Firebase.initializeApp(
          name: 'vibLocalRecovery',
          options: await _firebaseOptionsForThisApp(),
        );
      }
      recoveryAuth = FirebaseAuth.instanceFor(app: recoveryApp);
      await recoveryAuth.signOut();

      final credential = await recoveryAuth.signInWithEmailAndPassword(
        email: emailFor(savedPhone),
        password: savedPin,
      );

      if (!mounted) return;
      final newPin = TextEditingController();
      final confirmPin = TextEditingController();
      String? localError;

      final replacement = await showDialog<String>(
        context: context,
        barrierDismissible: false,
        builder: (dialog) => StatefulBuilder(
          builder: (dialog, update) => AlertDialog(
            title: const Text('إنشاء رقم سري جديد'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('تم التحقق من البصمة بنجاح. اكتب الرقم السري الجديد.'),
                const SizedBox(height: 12),
                TextField(
                  controller: newPin,
                  obscureText: true,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'الرقم السري الجديد'),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: confirmPin,
                  obscureText: true,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: 'تأكيد الرقم السري',
                    errorText: localError,
                  ),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialog),
                child: const Text('إلغاء'),
              ),
              FilledButton(
                onPressed: () {
                  final a = newPin.text.trim();
                  final b = confirmPin.text.trim();
                  if (a.length < 6 || int.tryParse(a) == null) {
                    update(() => localError = 'الرقم السري لازم يكون 6 أرقام على الأقل');
                    return;
                  }
                  if (a != b) {
                    update(() => localError = 'الرقمان غير متطابقين');
                    return;
                  }
                  Navigator.pop(dialog, a);
                },
                child: const Text('حفظ الرقم السري الجديد'),
              ),
            ],
          ),
        ),
      );

      newPin.dispose();
      confirmPin.dispose();

      if (replacement == null) {
        await recoveryAuth.signOut();
        return;
      }

      await credential.user!.updatePassword(replacement);
      await _secure.write(key: 'vib_saved_phone', value: savedPhone);
      await _secure.write(key: 'vib_saved_pin', value: replacement);
      await recoveryAuth.signOut();

      phone.text = savedPhone;
      pin.text = replacement;

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تم تغيير الرقم السري بالبصمة بنجاح. اضغط دخول.')),
        );
      }
    } on FirebaseAuthException catch (e) {
      if (recoveryAuth != null) {
        try { await recoveryAuth.signOut(); } catch (_) {}
      }
      final message = switch (e.code) {
        'invalid-credential' || 'wrong-password' =>
          'بيانات الاسترجاع المحفوظة قديمة. سجّل دخولك بالطريقة العادية مرة واحدة لتحديثها.',
        _ => e.message ?? 'تعذر تغيير الرقم السري',
      };
      if (mounted) setState(() => error = message);
    } catch (e) {
      if (recoveryAuth != null) {
        try { await recoveryAuth.signOut(); } catch (_) {}
      }
      if (mounted) {
        setState(() => error = e.toString().replaceFirst('Exception: ', ''));
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }
  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: const Color(0xFF080808),
    body: SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Container(
              padding: const EdgeInsets.fromLTRB(20, 26, 20, 18),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(0xFF17130C), Color(0xFF080808)],
                ),
                borderRadius: BorderRadius.circular(26),
                border: Border.all(color: const Color(0xFF9B741E), width: 1.1),
                boxShadow: const [BoxShadow(color: Color(0x33D6AC55), blurRadius: 24)],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 72,
                    height: 72,
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFFFFD46B), Color(0xFFD6AC55)],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      borderRadius: BorderRadius.circular(21),
                      boxShadow: const [BoxShadow(color: Color(0x33FFD46B), blurRadius: 14)],
                    ),
                    alignment: Alignment.center,
                    child: const Text('VIB', style: TextStyle(color: Colors.black, fontSize: 27, fontWeight: FontWeight.w900)),
                  ),
                  const SizedBox(height: 12),
                  const Text('VIB Manager', style: TextStyle(color: homeGold, fontWeight: FontWeight.w900, fontSize: 25)),
                  const SizedBox(height: 3),
                  const Text('إدارة متجرك بسهولة', style: TextStyle(color: Colors.white, fontSize: 15,fontWeight:FontWeight.w700)),
                  const SizedBox(height: 12),
                  if (!staffApp) ...[
                    SizedBox(width: double.infinity, height: 50,
                      child: FilledButton.icon(
                        onPressed: biometricBusy || busy ? null : _loginByBiometric,
                        icon: const Icon(Icons.fingerprint, size: 24),
                        label: Text(biometricBusy ? 'جاري التحقق من البصمة' : 'الدخول بالبصمة'),
                      )),
                    TextButton(
                      onPressed: () => setState(() => showManualLogin = !showManualLogin),
                      child: Text(showManualLogin ? 'إخفاء كلمة السر' : 'الدخول برقم الهاتف وكلمة السر'),
                    ),
                  ],
                  if (showManualLogin || staffApp) ...[
                  const SizedBox(height: 6),
                  TextField(
                    controller: phone,
                    keyboardType: TextInputType.phone,
                    textDirection: TextDirection.ltr,
                    decoration: InputDecoration(
                      labelText: 'رقم الهاتف المصري',
                      prefixIcon: const Icon(Icons.phone_android_rounded, color: Color(0xFFFFD66E)),
                      filled: true,
                      fillColor: const Color(0xFF15120C),
                      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16),
                        borderSide: const BorderSide(color: Color(0xFF76500D))),
                      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16),
                        borderSide: const BorderSide(color: Color(0xFFD6AC55), width: 1.4)),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: pin,
                    obscureText: true,
                    keyboardType: TextInputType.number,
                    textDirection: TextDirection.ltr,
                    decoration: InputDecoration(
                      labelText: 'الرقم السري',
                      prefixIcon: const Icon(Icons.lock_outline, color: Color(0xFFFFD66E)),
                      filled: true,
                      fillColor: const Color(0xFF15120C),
                      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16),
                        borderSide: const BorderSide(color: Color(0xFF76500D))),
                      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16),
                        borderSide: const BorderSide(color: Color(0xFFD6AC55), width: 1.4)),
                    ),
                  ),
                  if (error != null) ...[
                    const SizedBox(height: 10),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(color: const Color(0xFF361D24), borderRadius: BorderRadius.circular(12)),
                      child: Text(error!, textAlign: TextAlign.center, style: const TextStyle(color: homeGold, fontSize: 13,fontWeight:FontWeight.w700)),
                    ),
                  ],
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    height: 54,
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: gold,
                        foregroundColor: const Color(0xFF151515),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                        textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                      ),
                      onPressed: busy ? null : () => login(create: false),
                      child: busy
                          ? const SizedBox(width: 23, height: 23, child: CircularProgressIndicator(strokeWidth: 2.2, color: Color(0xFF151515)))
                          : const Text('تسجيل الدخول'),
                    ),
                  ),
                  ],
                  const SizedBox(height: 8),
                  SwitchListTile(
                    value: playLoginChime,
                    onChanged: (value) {
                      setState(() => playLoginChime = value);
                      unawaited(_setLoginPreference('vib_login_chime', value));
                    },
                    contentPadding: const EdgeInsets.symmetric(horizontal: 3),
                    dense: true,
                    activeThumbColor: const Color(0xFFFFD66E),
                    title: const Text('رنة الدخول', style: TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w700)),
                    secondary: const Icon(Icons.music_note_rounded, color: gold, size: 21),
                  ),
                  if (!staffApp) ListTile(
                    dense: true,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 3),
                    leading: const Icon(Icons.library_music_outlined, color: gold, size: 21),
                    title: const Text('اختيار نغمة من نغمات الرسائل', style: TextStyle(color: Colors.white, fontSize: 13,fontWeight:FontWeight.w700)),
                    subtitle: const Text('اختار نغمة رسالة قصيرة؛ تشتغل مرة واحدة بعد فتح المدير.'),
                    onTap: () => vibChooseManagerRingtone(context),
                  ),
                  const Divider(color: Color(0x3376500D), height: 15),
                  TextButton.icon(
                    onPressed: busy ? null : recoverPasswordByBiometric,
                    icon: const Icon(Icons.fingerprint, size: 20),
                    label: const Text('نسيت كلمة السر؟ استرجاع بالبصمة'),
                  ),
                  TextButton(
                    onPressed: busy ? null : () => login(create: true),
                    child: const Text('إنشاء حساب جديد'),
                  ),
                  const Text(
                    'استرجاع كلمة السر بالبصمة يعمل مجانًا على نفس الموبايل بعد أول تسجيل دخول ناجح. المدير يفعّل حساب الموظف ويحدد فرعه.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.white, fontSize: 11, height: 1.4,fontWeight:FontWeight.w700),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

const homeGold = Color(0xFFFFD66E);
const homeGoldLabel = homeGold;
const homeGoldSurface = LinearGradient(
  begin:Alignment.topLeft,end:Alignment.bottomRight,
  colors:[Color(0xFF242015),Colors.black,Color(0xFF100E08)],
);
const homeGoldMetal = LinearGradient(
  begin:Alignment.topCenter,end:Alignment.bottomCenter,
  colors:[Color(0xFFFFF5C3),Color(0xFFFFD45A),Color(0xFFAE7418),Color(0xFFFFE69A)],
);
Widget vibMetalTitle(String title)=>ShaderMask(
  blendMode:BlendMode.srcIn,shaderCallback:(rect)=>homeGoldMetal.createShader(rect),
  child:Text(title,maxLines:1,overflow:TextOverflow.ellipsis,
    style:const TextStyle(color:Colors.white,fontSize:21,fontWeight:FontWeight.w900)));
Widget homeGoldIcon(IconData icon,{double size=24})=>ShaderMask(
  shaderCallback:(rect)=>homeGoldMetal.createShader(rect),
  child:Icon(icon,color:Colors.white,size:size));
// The outer bevel recreates the metallic highlights of the original gold artwork.
const homeGoldBevel=LinearGradient(
  begin:Alignment.topLeft,end:Alignment.bottomRight,
  colors:[Color(0xFFFFF3B8),Color(0xFFB67A17),Color(0xFFFFDD78),Color(0xFF76500D),Color(0xFFFFDE7C)],
  stops:[0,.26,.49,.73,1],
);
class VibGoldPanel extends StatelessWidget {
  final Widget child;
  final double radius, thickness;
  const VibGoldPanel({super.key,required this.child,this.radius=20,this.thickness=3});
  @override Widget build(BuildContext context)=>Container(
    padding:EdgeInsets.all(thickness),
    decoration:BoxDecoration(
      gradient:homeGoldBevel,borderRadius:BorderRadius.circular(radius),
      boxShadow:const [BoxShadow(color:Color(0x555E4008),blurRadius:10,offset:Offset(0,3))],
    ),
    child:Container(
      decoration:BoxDecoration(
        gradient:homeGoldSurface,borderRadius:BorderRadius.circular(radius-thickness),
        border:Border.all(color:const Color(0xFF573C12),width:.7),
      ),
      child:child,
    ),
  );
}
final homeGoldButtonStyle=OutlinedButton.styleFrom(
  foregroundColor:homeGold,side:const BorderSide(color:homeGold,width:2),
  backgroundColor:const Color(0xFF100E08),
  minimumSize:const Size(0,48),padding:const EdgeInsets.symmetric(horizontal:6,vertical:8),
  textStyle:const TextStyle(fontWeight:FontWeight.w800,fontSize:15));
const managerNavy = Color(0xFF080808);
const managerSurface = Color(0xFF15120C);
const managerBorder = Color(0xFF76500D);
ThemeData managerTheme(BuildContext context) => Theme.of(context).copyWith(
  scaffoldBackgroundColor:Colors.black,
  textTheme:vibReadableTextTheme(Theme.of(context).textTheme),
  primaryTextTheme:vibReadableTextTheme(Theme.of(context).primaryTextTheme),
  textButtonTheme:TextButtonThemeData(style:TextButton.styleFrom(foregroundColor:homeGold,textStyle:const TextStyle(fontWeight:FontWeight.w800))),
  outlinedButtonTheme:OutlinedButtonThemeData(style:OutlinedButton.styleFrom(foregroundColor:homeGold,
    side:const BorderSide(color:Color(0xFFD6AC55)),textStyle:const TextStyle(fontWeight:FontWeight.w800))),
  filledButtonTheme:FilledButtonThemeData(style:FilledButton.styleFrom(backgroundColor:homeGold,foregroundColor:Colors.black,textStyle:const TextStyle(fontWeight:FontWeight.w800))),
  colorScheme:Theme.of(context).colorScheme.copyWith(surface:const Color(0xFF151515),primary:homeGold,secondary:homeGold,
    onSurface:Colors.white,onSurfaceVariant:Colors.white),
  appBarTheme:const AppBarTheme(backgroundColor:Colors.black,foregroundColor:homeGold,centerTitle:true,elevation:0,
    titleTextStyle:TextStyle(color:homeGold,fontSize:22,fontWeight:FontWeight.w900)),
  cardTheme:const CardThemeData(color:Color(0xFF151515),elevation:0),
  iconTheme:const IconThemeData(color:homeGold),
  listTileTheme:const ListTileThemeData(iconColor:homeGold,textColor:Colors.white,
    titleTextStyle:TextStyle(color:Colors.white,fontSize:17,fontWeight:FontWeight.w900),
    subtitleTextStyle:TextStyle(color:Colors.white,fontWeight:FontWeight.w700)),
);

class OfflineCacheNotice extends StatelessWidget {
  const OfflineCacheNotice({super.key});
  @override Widget build(BuildContext context)=>ValueListenableBuilder<int>(
    valueListenable: ManagerOfflineDraftStore.instance.pendingCount,
    builder:(context,localCount,_)=>StreamBuilder<DocumentSnapshot<Map<String,dynamic>>>(
      stream:db.collection('settings').doc('cash').snapshots(includeMetadataChanges:true),
      builder:(context,snapshot){
        final offline=snapshot.data?.metadata.isFromCache??false;
        if(!offline && localCount==0) return SizedBox(height:48,
          child: Center(child: Text(
            snapshot.hasError ? 'تعذر التأكد من حالة المزامنة'
              : !snapshot.hasData ? 'جاري التحقق من المزامنة'
              : 'المزامنة متصلة',
            style: const TextStyle(color: homeGold, fontSize: 11,fontWeight:FontWeight.w900))));
        final pending=snapshot.data?.metadata.hasPendingWrites??false;
        return StreamBuilder<QuerySnapshot<Map<String,dynamic>>>(
          stream:pendingSalesQuery(true).where('status',isEqualTo:'pending').snapshots(includeMetadataChanges:true),
          builder:(context,queue){
            final queuedSales=queue.data?.docs.where((d)=>
              d.data()['managerOffline']==true&&d.data()['status']=='pending').length??0;
            return StreamBuilder<QuerySnapshot<Map<String,dynamic>>>(
              stream:db.collection('managerOfflineVoucherCancellations').snapshots(includeMetadataChanges:true),
              builder:(context,vouchers){
                final queuedVouchers=vouchers.data?.docs.where((d)=>d.data()['status']=='pending').length??0;
                final queued=(queuedSales>localCount?queuedSales:localCount)+queuedVouchers;
                final message=localCount>0
                  ? '$localCount فاتورة مدير لها نسخة أمان على الجهاز • تنتظر تأكيد السيرفر'
                  : queued>0?'$queued عملية تنتظر المزامنة'
                  : pending?'تغييرات تنتظر المزامنة'
                  : 'غير متصل • بيانات محلية';
                return Container(width:double.infinity, height:48,
                  color:(pending||queued>0)?const Color(0xFF5A3B12):const Color(0xFF3B321C),
                  padding:const EdgeInsets.symmetric(horizontal:12,vertical:3),
                  child:Row(children:[
                    Expanded(child:Text(message,textAlign:TextAlign.center,maxLines:1,
                      overflow:TextOverflow.ellipsis,
                      style:const TextStyle(color:Colors.white,fontSize:12,fontWeight:FontWeight.w700))),
                    if(localCount>0) IconButton(
                      constraints:const BoxConstraints.tightFor(width:34,height:34),
                      padding:EdgeInsets.zero,
                      tooltip:'إعادة محاولة مزامنة فواتير المدير (بعد توفر حصة Firebase)',
                      onPressed:()=>unawaited(retryManagerOfflineInvoices()),
                      icon:const Icon(Icons.sync,color:Colors.white,size:20)),
                  ]));
              });
          });
      }),
  );
}

/// Manager-only footer: one equal-width tap target per destination, with
/// identical icon and two-line label slots so longer Arabic titles cannot shift
/// their icons vertically. The shared label size adapts to available width.
class VibManagerBottomNav extends StatelessWidget {
  final ValueChanged<int> onDestinationSelected;
  const VibManagerBottomNav({super.key, required this.onDestinationSelected});

  static const labels = [
    'الرئيسية', 'التقارير', 'اعتماد\nالموظفين', 'الإعدادات', 'حسابي',
  ];
  static const icons = [
    Icons.home_rounded, Icons.bar_chart_rounded, Icons.groups_rounded,
    Icons.settings_rounded, Icons.person_rounded,
  ];

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.black,
    child: SafeArea(
      top: false,
      child: LayoutBuilder(builder: (context, constraints) {
        final cellWidth = constraints.maxWidth / labels.length;
        final preferredSize = MediaQuery.textScalerOf(context).scale(16)
            .clamp(14.0, 24.0).toDouble();
        final baseStyle = (Theme.of(context).textTheme.labelLarge ?? const TextStyle())
            .copyWith(color: homeGold, fontWeight: FontWeight.w900,
              fontSize: preferredSize, height: 1.15, letterSpacing: 0);
        // Measure every line at the same size, then shrink the entire set
        // together only if necessary on a narrow screen.
        double longest = 0;
        for (final label in labels) {
          for (final line in label.split('\n')) {
            final painter = TextPainter(
              text: TextSpan(text: line, style: baseStyle),
              textDirection: TextDirection.rtl,
              textScaler: TextScaler.noScaling,
              maxLines: 1,
            )..layout();
            if (painter.width > longest) longest = painter.width;
            painter.dispose();
          }
        }
        final available = (cellWidth - 6).clamp(1.0, double.infinity).toDouble();
        final fitFactor = longest > available ? available / longest : 1.0;
        final labelSize = preferredSize * fitFactor;
        final labelStyle = baseStyle.copyWith(fontSize: labelSize);
        final labelHeight = labelSize * 2.7;
        final iconSize = (cellWidth - 12).clamp(24.0, 34.0).toDouble();
        return Row(
          children: [
            for (var index = 0; index < labels.length; index++)
              Expanded(
                child: Semantics(
                  label: labels[index].replaceAll('\n', ' '),
                  button: true,
                  selected: index == 0,
                  child: InkWell(
                    key: ValueKey('vib-manager-nav-$index'),
                    onTap: () => onDestinationSelected(index),
                    child: ExcludeSemantics(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 3),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            SizedBox(
                              height: 46,
                              width: double.infinity,
                              child: Center(
                                child: Container(
                                  width: 54,
                                  height: 44,
                                  decoration: index == 0 ? BoxDecoration(
                                    color: const Color(0xFF544100),
                                    borderRadius: BorderRadius.circular(22),
                                  ) : null,
                                  alignment: Alignment.center,
                                  child: Icon(icons[index],
                                    key: ValueKey('vib-manager-nav-icon-$index'),
                                    size: iconSize, color: homeGold),
                                ),
                              ),
                            ),
                            const SizedBox(height: 5),
                            SizedBox(
                              height: labelHeight,
                              width: double.infinity,
                              child: Align(
                                alignment: Alignment.topCenter,
                                child: Text(labels[index],
                                  key: ValueKey('vib-manager-nav-label-$index'),
                                  textAlign: TextAlign.center,
                                  textDirection: TextDirection.rtl,
                                  textScaler: TextScaler.noScaling,
                                  maxLines: 2,
                                  softWrap: false,
                                  style: labelStyle),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      }),
    ),
  );
}

class Home extends StatefulWidget {
  final String uid, role, branchId, name;
  final bool canPurchase,canViewCustomerBalance,canViewCustomerStatement,canAddCustomer;
  final Map<String,bool> sectionPermissions;
  final bool permissionsConfirmed;
  const Home({super.key, required this.uid, required this.role, required this.branchId, required this.name,
    this.canPurchase=false,this.canViewCustomerBalance=false,this.canViewCustomerStatement=false,this.canAddCustomer=false,
    this.sectionPermissions=const {},this.permissionsConfirmed=false});
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> with WidgetsBindingObserver {
  int page = 0;
  Timer? _presenceTimer;
  bool _presenceWriteInFlight = false;
  @override void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if(widget.role=='owner') {
      ChequeReminders.instance.watch(widget.uid);
      unawaited(ManagerApprovalAlerts.instance.watch());
      unawaited(ManagerVisitPushNotifications.instance.watch(widget.uid));
      ManagerOfflineSaleSync.instance.start();
      ManagerOfflineVoucherSync.instance.start();
      unawaited(ManagerOfflineDraftStore.instance.syncPending());
      unawaited(ManagerSaleEditQueue.instance.syncPending());
    } else {
      _writePresence(true);
      if (_staffAllowed('sales')) unawaited(EmployeeOfflineSaleSync.instance.syncPending());
      _presenceTimer=Timer.periodic(const Duration(minutes:3),(_){
        _writePresence(true);
        if (_staffAllowed('sales')) unawaited(EmployeeOfflineSaleSync.instance.syncPending());
      });
    }
    if (widget.role=='owner' || _staffAllowed('staff.chat')) ChatAlerts.instance.watch(widget.uid,widget.role=='owner');
  }
  bool _staffAllowed(String section) => widget.permissionsConfirmed && widget.sectionPermissions[section]==true;
  @override void didUpdateWidget(covariant Home oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.role!='employee') return;
    final prev=oldWidget.permissionsConfirmed && oldWidget.sectionPermissions['staff.chat']==true;
    if (prev != _staffAllowed('staff.chat')) {
      ChatAlerts.instance.stop();
      if (_staffAllowed('staff.chat')) ChatAlerts.instance.watch(widget.uid,false);
    }
    if (_staffAllowed('sales') && !(oldWidget.permissionsConfirmed && oldWidget.sectionPermissions['sales']==true)) {
      unawaited(EmployeeOfflineSaleSync.instance.syncPending());
    }
  }
  void _openStaff(String section,String title,Widget child) {
    if (!_staffAllowed(section)) { vibDenied(context); return; }
    final gated=VibStaffAccessGate(uid:widget.uid, section:section, child:child);
    if(child is CustomerPaymentReport){
      Navigator.push(context,MaterialPageRoute(builder:(_)=>Directionality(
        textDirection:TextDirection.rtl,child:gated)));
      return;
    }
    openPage(title,gated);
  }
  Future<void> _writePresence(bool online) async {
    if(widget.role!='employee' || _presenceWriteInFlight) return;
    _presenceWriteInFlight=true;
    try { await db.collection('presence').doc(widget.uid).set({'online':online,'lastSeen':FieldValue.serverTimestamp()},SetOptions(merge:true)); }
    catch (_) { /* A missed heartbeat expires automatically in the manager view. */ }
    finally { _presenceWriteInFlight=false; }
  }
  @override void didChangeAppLifecycleState(AppLifecycleState state) {
    _writePresence(state==AppLifecycleState.resumed);
    if(state==AppLifecycleState.resumed) {
      if(widget.role=='employee' && _staffAllowed('sales'))unawaited(EmployeeOfflineSaleSync.instance.syncPending());
      if(widget.role=='owner') {
        unawaited(retryManagerOfflineInvoices());
        unawaited(ManagerSaleEditQueue.instance.syncPending());
      }
    }
  }
  Future<void> _signOut() async {
    await _writePresence(false);
    if (widget.role == 'owner') await ManagerVisitPushNotifications.instance.unregister(widget.uid);
    await FirebaseAuth.instance.signOut();
  }
  @override void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    ChatAlerts.instance.stop();
    if(widget.role=='owner') {
      ChequeReminders.instance.stop();
      unawaited(ManagerApprovalAlerts.instance.stop());
      unawaited(ManagerVisitPushNotifications.instance.stop());
      ManagerOfflineSaleSync.instance.stop();
      ManagerOfflineVoucherSync.instance.stop();
    } else {
      _presenceTimer?.cancel();
      _writePresence(false);
    }
    super.dispose();
  }

  void openPage(String title, Widget child) {
    Navigator.push(context, MaterialPageRoute(builder: (_) => Directionality(
      textDirection: TextDirection.rtl,
      child: Theme(data: widget.role == 'owner' ? managerTheme(context) : Theme.of(context),
        child: child is CustomerPaymentReport ? child : Scaffold(appBar: AppBar(title: widget.role == 'owner' ? vibMetalTitle(title) : Text(title)), body: SafeArea(top:false,child:child))),
    )));
  }

  @override
  Widget build(BuildContext context) {
    final owner = widget.role == 'owner';
    if (owner) {
      return Theme(
        data: managerTheme(context).copyWith(colorScheme:managerTheme(context).colorScheme.copyWith(
          primary:homeGold,secondary:homeGold,surface:Colors.black)),
        child: Scaffold(
          backgroundColor:Colors.black,
          body: SafeArea(bottom:false,child: Column(children: [
            const OfflineCacheNotice(),
            const ManagerSaleEditQueueNotice(),
            Expanded(child: OwnerDashboard(
              uid: widget.uid,
              branchId: widget.branchId,
              managerName: widget.name,
              openPage: openPage,
            )),
            VibBackupNotice(uid: widget.uid),
          ])),
          bottomNavigationBar: VibManagerBottomNav(
            onDestinationSelected: (index) {
              if (index == 1) openPage('الأرباح والخسائر', const ProfitBreakdownReport());
              if (index == 2) openPage('اعتماد الموظفين', const Staff());
              if (index == 3) openPage('الضبط', const Management());
              if (index == 4) openPage('حسابي', ManagerProfilePage(name: widget.name, onSignOut: _signOut));
            },
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(bottom:false, child: StaffDashboard(
        uid:widget.uid, branchId:widget.branchId, employeeName:widget.name,
        canViewBalance:widget.canViewCustomerBalance, canViewStatement:widget.canViewCustomerStatement,
        canAddCustomer:widget.canAddCustomer, canPurchase:widget.canPurchase,
        openSection:_openStaff, onSignOut:_signOut,
      )),
      bottomNavigationBar: NavigationBar(
        backgroundColor: Colors.black,
        indicatorColor: const Color(0xFF544100),
        selectedIndex:0,
        onDestinationSelected:(index) {
          if(index==1) _openStaff('sales.invoices','فواتير المبيعات',Sales(owner:false,branchId:widget.branchId));
          if(index==2) _openStaff('staff.chat','محادثة المدير',StaffChatPage(employeeId:widget.uid,owner:false,title:'محادثة المدير'));
          if(index==3) openPage('حسابي',ManagerProfilePage(name:widget.name,onSignOut:_signOut,showFont:false));
        },
        destinations:const [
          NavigationDestination(icon:Icon(Icons.home_outlined,color:gold),label:'الرئيسية'),
          NavigationDestination(icon:Icon(Icons.receipt_long_outlined,color:gold),label:'فواتيري'),
          NavigationDestination(icon:Icon(Icons.forum_outlined,color:gold),label:'المحادثة'),
          NavigationDestination(icon:Icon(Icons.person_outline,color:gold),label:'حسابي'),
        ],
      ),
    );
  }
}

class DashboardActionTile extends StatelessWidget {
  final String title;
  final IconData icon;
  final Color accent;
  final VoidCallback onTap;
  const DashboardActionTile({super.key, required this.title, required this.icon, required this.accent, required this.onTap});
  @override
  Widget build(BuildContext context) {
    final shortTitle=title=='اعتماد فواتير المبيعات'?'اعتماد\nالفواتير':
      title=='اعتماد سندات القبض'?'اعتماد\nالسندات':title;
    return RepaintBoundary(child:Semantics(label:title,button:true,
      child:Tooltip(message:title,child:VibGoldPanel(
        radius:18,thickness:3,
        child:Material(type:MaterialType.transparency,child:InkWell(
          borderRadius:BorderRadius.circular(15),onTap:onTap,
          child:Padding(padding:const EdgeInsets.symmetric(horizontal:7,vertical:9),
            child:Row(children:[
              Container(width:46,height:50,
                decoration:BoxDecoration(
                  gradient: const LinearGradient(begin:Alignment.topLeft,end:Alignment.bottomRight,
                    colors:[Color(0xFF54380A),Color(0xFF0B0803)]),
                  borderRadius:BorderRadius.circular(12),
                  border:Border.all(color:homeGold,width:2),
                  boxShadow:const [BoxShadow(color:Color(0x55785311),blurRadius:6)],
                ),
                child:homeGoldIcon(icon,size:34),
              ),
              const SizedBox(width:7),
              Expanded(child:Center(child:FittedBox(fit:BoxFit.scaleDown,
                child:Text(shortTitle,textAlign:TextAlign.center,
                  maxLines:2,style:const TextStyle(color:Colors.white,fontSize:21,
                    height:1.15,fontWeight:FontWeight.w900,
                    shadows:[Shadow(color:Color(0xFF9B741E),blurRadius:2,offset:Offset(0,1))])),
              ))),
            ])),
        )),
      )),
    ));
  }
}

// Badges show requests awaiting review; approved, rejected and hidden
// invoices do not produce notifications.
int pendingHomeApprovalCount(Iterable<Map<String, dynamic>> requests,
    {required bool sales}) =>
    requests.where((data) => data['status'] == 'pending' &&
      (!sales || pendingSaleIsVisible(data))).length;

// Keep each approval stream alive as long as its home tile stays mounted.
// Only the badge rebuilds after a status change; the tile's layout is fixed.
class PendingApprovalDashboardTile extends StatefulWidget {
  final bool sales;
  final VoidCallback onTap;
  const PendingApprovalDashboardTile({super.key, required this.sales,
    required this.onTap});
  @override State<PendingApprovalDashboardTile> createState() => _PendingApprovalDashboardTileState();
}

class _PendingApprovalDashboardTileState extends State<PendingApprovalDashboardTile> {
  late Stream<QuerySnapshot<Map<String, dynamic>>> requests;
  @override void initState() {
    super.initState();
    _listen();
  }
  void _listen() {
    requests = (widget.sales ? pendingSalesQuery(true) : pendingReceiptQuery(true))
      .snapshots();
  }
  @override void didUpdateWidget(covariant PendingApprovalDashboardTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.sales != oldWidget.sales) _listen();
  }
  @override Widget build(BuildContext context) =>
    StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: requests,
      builder: (context, snapshot) {
        final count = snapshot.hasData ? pendingHomeApprovalCount(
          snapshot.data!.docs.map((d) => d.data()), sales: widget.sales) : 0;
        return Stack(clipBehavior: Clip.none, children: [
          Positioned.fill(child: DashboardActionTile(
            title: widget.sales ? 'اعتماد فواتير المبيعات' : 'اعتماد سندات القبض',
            icon: widget.sales ? Icons.fact_check_outlined : Icons.approval_outlined,
            accent: homeGold,
            onTap: widget.onTap)),
          if (count > 0) Positioned(
            top: -5, right: -2,
            child: IgnorePointer(child: Container(
              constraints: const BoxConstraints(minWidth: 25, minHeight: 25),
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(color: const Color(0xFFDD4141),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: Colors.black, width: 2)),
              child: Text(count > 99 ? '99+' : '$count',
                style: const TextStyle(color: Colors.white, fontSize: 12,
                  fontWeight: FontWeight.bold))))),
        ]);
      },
    );
}

DateTime _dashboardStartOfDay([DateTime? day]) {
  final value = day ?? DateTime.now();
  return DateTime(value.year, value.month, value.day);
}

// Distinct, high-contrast dashboard symbols, matching their financial meaning.
// UI-only changes: they never alter invoice totals or the Firestore data model.
const dashboardSalesIcon = Icons.point_of_sale_rounded;
const dashboardPurchasesIcon = Icons.shopping_cart_rounded;
const dashboardPaymentsIcon = Icons.payments_rounded;
const dashboardProfitsIcon = Icons.trending_up_rounded;

Widget vibDashboardMetricIcon(IconData symbol, Color accent) => SizedBox(
  width:32,height:32,
  child:VibGoldPanel(radius:9,thickness:1.6,
    child:Center(child:homeGoldIcon(symbol,size:21))),
);

// Shared readout style: every metric gets the same icon, label and value rows.
Widget vibDashboardMetricLabel(String label,{Color color=homeGoldLabel})=>SizedBox(
  height:28,width:double.infinity,child:FittedBox(fit:BoxFit.scaleDown,
    alignment:Alignment.center,
    child:Text(label,textAlign:TextAlign.center,maxLines:1,
      style:TextStyle(color:homeGold,fontWeight:FontWeight.w900,fontSize:17))),
);
Widget vibDashboardMetricAmount(String value,Color color)=>SizedBox(
  height:32,width:double.infinity,child:FittedBox(fit:BoxFit.scaleDown,
    alignment:Alignment.bottomCenter,
    child:Text(value,maxLines:1,textAlign:TextAlign.center,
      textDirection:RegExp(r'^-?\d').hasMatch(value)?TextDirection.ltr:null,
      style:TextStyle(color:homeGold,fontSize:25,fontWeight:FontWeight.w900))),
);

// All financial streams share a fixed row structure. A warning never moves
// the payments or profits above the other figures while data is syncing.
class VibDashboardMetricReadout extends StatelessWidget {
  final String label, value;
  final IconData icon;
  final Color accent;
  final String? warning, amountTooltip;
  const VibDashboardMetricReadout({super.key,required this.label,required this.value,
    required this.icon,required this.accent,this.warning,this.amountTooltip});
  @override Widget build(BuildContext context) {
    final amount = vibDashboardMetricAmount(value,accent);
    return Padding(padding:const EdgeInsets.symmetric(horizontal:1.5,vertical:5),
      child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Center(child:vibDashboardMetricIcon(icon,accent)),
        const SizedBox(height:6),
        vibDashboardMetricLabel(label),
        amountTooltip == null ? amount : Tooltip(message:amountTooltip!,child:amount),
        SizedBox(height:14,child:warning == null ? const SizedBox.shrink() :
          Center(child:Tooltip(message:warning!,
            child:const Icon(Icons.info_outline,size:12,color:Colors.orangeAccent)))),
      ]));
  }
}

class DashboardMetric extends StatefulWidget {
  final String label, collection, valueField;
  final String? actorId;
  final DateTime selectedDay;
  final DateTime? fromDate, toDate;
  final bool count;
  final Color accent;
  final IconData icon;
  const DashboardMetric({super.key, required this.label, required this.collection, required this.valueField,
    required this.accent, required this.icon, required this.selectedDay, this.fromDate, this.toDate,
    this.actorId, this.count = false});

  @override State<DashboardMetric> createState() => _DashboardMetricState();
}

class _DashboardMetricState extends State<DashboardMetric> {
  late Stream<QuerySnapshot<Map<String, dynamic>>> _metricStream;

  @override void initState() {
    super.initState();
    _subscribe();
  }

  @override void didUpdateWidget(covariant DashboardMetric oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.collection != widget.collection || oldWidget.actorId != widget.actorId ||
        oldWidget.selectedDay != widget.selectedDay ||
        oldWidget.fromDate != widget.fromDate || oldWidget.toDate != widget.toDate) {
      _subscribe();
    }
  }

  void _subscribe() {
    final start = _dashboardStartOfDay(widget.fromDate ?? widget.selectedDay);
    final lastDay = _dashboardStartOfDay(widget.toDate ?? widget.selectedDay);
    final end = DateTime(lastDay.year, lastDay.month, lastDay.day + 1);
    Query<Map<String, dynamic>> query = db.collection(widget.collection);
    if (widget.actorId != null) {
      query = query.where('actorId', isEqualTo: widget.actorId);
    } else {
      query = query.where('createdAt', isGreaterThanOrEqualTo: Timestamp.fromDate(start))
          .where('createdAt', isLessThan: Timestamp.fromDate(end));
    }
    // Keep this listener stable when the parent account snapshot refreshes;
    // restarting it on every build made the dashboard numbers flash.
    _metricStream = query.snapshots();
  }

  @override Widget build(BuildContext context) {
    final start = _dashboardStartOfDay(widget.fromDate ?? widget.selectedDay);
    final lastDay = _dashboardStartOfDay(widget.toDate ?? widget.selectedDay);
    final end = DateTime(lastDay.year, lastDay.month, lastDay.day + 1);
    final label=widget.label, count=widget.count, valueField=widget.valueField;
    final accent=widget.accent, icon=widget.icon;
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _metricStream,
      builder: (context, snapshot) {
        final from = Timestamp.fromDate(start), until = Timestamp.fromDate(end);
        final docs = (snapshot.data?.docs ?? const []).where((doc) {
          final created = doc.data()['createdAt'];
          return created is Timestamp && created.compareTo(from) >= 0 && created.compareTo(until) < 0;
        }).toList();
        final amount = count ? docs.length.toDouble() : docs.fold<double>(0, (sum, doc) {
          final value = doc.data()[valueField];
          return sum + (value is num ? value.toDouble() : 0);
        });
        // Do not show a fake zero while the actual account numbers are loading.
        final value = snapshot.hasError || !snapshot.hasData
          ? '—' : count ? amount.toInt().toString() : amount.toStringAsFixed(2);
        return Expanded(child:VibDashboardMetricReadout(
          label:label,value:value,icon:icon,accent:accent));
      },
    );
  }
}

// The dashboard must use the *same* effective receipt date, cancellation
// exclusions, and Cairo date boundaries as CustomerPaymentReport.  Never
// sum receipts by createdAt: old backdated vouchers can be entered today.
ReceiptDayReport summarizeActiveCustomerReceipts(
    List<Map<String, dynamic>> rows, Set<String> cancelledIds,
    DateTime from, DateTime to) {
  return summarizeReceiptPeriod(
    rows.where((row) => visibleAfterReset(row) &&
      !cancelledIds.contains('${row['id'] ?? ''}')).toList(),
    from, to,
  );
}

class DashboardCustomerPaymentsMetric extends StatefulWidget {
  final DateTime from, to;
  const DashboardCustomerPaymentsMetric({super.key, required this.from, required this.to});
  @override State<DashboardCustomerPaymentsMetric> createState() => _DashboardCustomerPaymentsMetricState();
}

class _DashboardCustomerPaymentsMetricState extends State<DashboardCustomerPaymentsMetric> {
  late final Stream<QuerySnapshot<Map<String,dynamic>>> _cancelStream =
    db.collection('voucherCancellations').where('type',isEqualTo:'receipt').snapshots(includeMetadataChanges:true);
  late final Stream<QuerySnapshot<Map<String,dynamic>>> _receiptStream =
    db.collection('receipts').snapshots(includeMetadataChanges:true);
  late final Stream<QuerySnapshot<Map<String,dynamic>>> _saleStream =
    db.collection('sales').snapshots(includeMetadataChanges:true);

  @override Widget build(BuildContext context) => Expanded(
    child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _cancelStream,
      builder: (context, cancellations) =>
        StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: _receiptStream,
          builder: (context, receipts) => StreamBuilder<QuerySnapshot<Map<String,dynamic>>>(
            stream: _saleStream,
            builder: (context, sales) {
            String amount = '—';
            String? warning;
            if(cancellations.hasData && receipts.hasData && sales.hasData) {
              try {
                final cancelledIds = cancellations.data!.docs
                  .map((d) => '${d.data()['originalId'] ?? ''}').toSet();
                final receiptRows = receipts.data!.docs.map((d) =>
                  <String, dynamic>{...d.data(), 'id': d.id}).toList();
                final saleRows = sales.data!.docs.map((d) =>
                  <String, dynamic>{...d.data(), 'id': d.id}).toList();
                final rows = vibCustomerPaymentReportRows(
                  receipts:receiptRows,sales:saleRows,cancelledReceiptIds:cancelledIds);
                final report = summarizeActiveCustomerReceipts(rows, {}, widget.from, widget.to);
                amount = (report.totalCents / 100).toStringAsFixed(2);
                if(cancellations.data!.metadata.isFromCache ||
                   receipts.data!.metadata.isFromCache ||
                   sales.data!.metadata.isFromCache ||
                   cancellations.data!.metadata.hasPendingWrites ||
                   receipts.data!.metadata.hasPendingWrites ||
                   sales.data!.metadata.hasPendingWrites) {
                  warning = 'بيانات السداد من الذاكرة أو تنتظر المزامنة';
                }
              } catch (e) {
                warning = 'تعذر مراجعة بيانات السداد: $e';
              }
            } else if(cancellations.hasError || receipts.hasError || sales.hasError) {
              warning = 'تعذر تحميل السداد أو الإلغاءات';
            }
            return VibDashboardMetricReadout(label:'السداد',value:amount,
              icon:dashboardPaymentsIcon,accent:homeGold,warning:warning);
          },
        ),
        ),
    ),
  );
}

// Gross profit uses original item cost snapshots, not current catalog prices.
// Negative salesReturns adjust both revenue and original cost.
class DashboardGrossProfitMetric extends StatefulWidget {
  final DateTime from, to;
  const DashboardGrossProfitMetric({super.key, required this.from, required this.to});
  @override State<DashboardGrossProfitMetric> createState() => _DashboardGrossProfitMetricState();
}

class _DashboardGrossProfitMetricState extends State<DashboardGrossProfitMetric> {
  late Stream<QuerySnapshot<Map<String,dynamic>>> _salesStream, _returnsStream, _expensesStream;
  @override void initState() { super.initState(); _subscribe(); }
  @override void didUpdateWidget(covariant DashboardGrossProfitMetric oldWidget) {
    super.didUpdateWidget(oldWidget);
    if(oldWidget.from!=widget.from || oldWidget.to!=widget.to) _subscribe();
  }
  void _subscribe() {
    final start = _dashboardStartOfDay(widget.from);
    final endDay = _dashboardStartOfDay(widget.to);
    final end = DateTime(endDay.year, endDay.month, endDay.day + 1);
    final startStamp = Timestamp.fromDate(start), endStamp=Timestamp.fromDate(end);
    _salesStream = db.collection('sales')
      .where('createdAt',isGreaterThanOrEqualTo:startStamp)
      .where('createdAt',isLessThan:endStamp).snapshots();
    _returnsStream = db.collection('salesReturns')
      .where('createdAt',isGreaterThanOrEqualTo:startStamp)
      .where('createdAt',isLessThan:endStamp).snapshots();
    _expensesStream = db.collection('accountMovements').where('accountType', isEqualTo: 'expenses').snapshots();
  }
  @override Widget build(BuildContext context) {
    return Expanded(child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _salesStream,
      builder: (context, salesSnap) => StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: _returnsStream,
        builder: (context, returnsSnap) => StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: _expensesStream,
          builder: (context, expensesSnap) {
          String value = '—';
          var hasMissingCost = false;
          var isLoss = false;
          if (salesSnap.hasData && returnsSnap.hasData && expensesSnap.hasData &&
              !salesSnap.hasError && !returnsSnap.hasError && !expensesSnap.hasError) {
            try {
              final firstDay = _dashboardStartOfDay(widget.from);
              final endDay = _dashboardStartOfDay(widget.to);
              final until = DateTime(endDay.year, endDay.month, endDay.day + 1);
              // Use the exact same cent-based calculation as all profit views and PDFs.
              final result = _buildProfitData(salesSnap.data!.docs,
                returnsSnap.data!.docs, expensesSnap.data!.docs, firstDay, until);
              hasMissingCost = result.missingCost > 0;
              final net = result.net;
              isLoss = net != null && net < 0;
              value = net == null ? 'غير مكتمل' : (net / 100).toStringAsFixed(2);
            } catch (error) {
              hasMissingCost = true;
              value = 'غير مكتمل';
            }
          }
          return VibDashboardMetricReadout(
            label:isLoss?'صافي الخسارة':'صافي الربح',value:value,
            icon:dashboardProfitsIcon,accent:homeGold,
            amountTooltip:hasMissingCost ? 'بعض الفواتير لا تحتوي على تكلفة الشراء وقت البيع' :
              'صافي الربح حسب التكلفة المثبتة في فاتورة البيع، بعد المرتجعات والمصروفات',
            warning:salesSnap.hasError || returnsSnap.hasError || expensesSnap.hasError ?
              'تعذر تحميل بيانات الأرباح' : null,
          );
          },
        ),
      ),
    ));
  }
}

class DashboardSummaryCard extends StatefulWidget {
  final bool owner;
  final String? actorId;
  final VoidCallback? onOpenNotice;
  final void Function(DateTime from, DateTime to)? onOpenProfit;
  const DashboardSummaryCard({super.key, required this.owner, this.actorId, this.onOpenProfit,this.onOpenNotice});

  @override
  State<DashboardSummaryCard> createState() => _DashboardSummaryCardState();
}

class _DashboardSummaryCardState extends State<DashboardSummaryCard> {
  late DateTime selectedFrom, selectedTo;

  @override
  void initState() {
    super.initState();
    selectedFrom = selectedTo = _dashboardStartOfDay();
  }

  Future<void> _selectDate({required bool from}) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: from ? selectedFrom : selectedTo,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
      helpText: from ? 'اختر تاريخ بداية ملخص الفواتير' : 'اختر تاريخ نهاية ملخص الفواتير',
    );
    if (picked == null || !mounted) return;
    setState(() {
      if (from) {
        selectedFrom = _dashboardStartOfDay(picked);
        if (selectedFrom.isAfter(selectedTo)) selectedTo = selectedFrom;
      } else {
        selectedTo = _dashboardStartOfDay(picked);
        if (selectedTo.isBefore(selectedFrom)) selectedFrom = selectedTo;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final owner = widget.owner;
    final metricDay = owner ? selectedTo : _dashboardStartOfDay();
    final metrics = owner
        ? <Widget>[
            DashboardMetric(label: 'المبيعات', collection: 'sales', valueField: 'total', selectedDay: metricDay,
              fromDate: selectedFrom, toDate: selectedTo,
              accent: homeGold, icon: dashboardSalesIcon),
            DashboardMetric(label: 'المشتريات', collection: 'purchases', valueField: 'total', selectedDay: metricDay,
              fromDate: selectedFrom, toDate: selectedTo,
              accent: homeGold, icon: dashboardPurchasesIcon),
            DashboardCustomerPaymentsMetric(from: selectedFrom, to: selectedTo),
            DashboardGrossProfitMetric(from: selectedFrom, to: selectedTo),
          ]
        : <Widget>[
            DashboardMetric(label: 'إجمالي المبيعات', collection: 'sales', valueField: 'total', actorId: widget.actorId, selectedDay: metricDay,
              accent: gold, icon: Icons.monetization_on_outlined),
            DashboardMetric(label: 'عدد الفواتير', collection: 'sales', valueField: 'total', actorId: widget.actorId, selectedDay: metricDay,
              accent: const Color(0xFFFFD66E), icon: Icons.description_outlined, count: true),
            DashboardMetric(label: 'المحصل اليوم', collection: 'receipts', valueField: 'amount', actorId: widget.actorId, selectedDay: metricDay,
              accent: const Color(0xFFD6AC55), icon: Icons.volunteer_activism_outlined),
          ];
    final title = owner ? 'ملخص الفواتير' : 'ملخص اليوم';
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      child:VibGoldPanel(radius:21,thickness:3.6,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(padding: const EdgeInsetsDirectional.fromSTEB(14, 10, 14, 0),
          child: Row(children: [
            Container(width:23,height:23,
              decoration:BoxDecoration(gradient:homeGoldSurface,borderRadius:BorderRadius.circular(7),
                border:Border.all(color:homeGold)),
              child:homeGoldIcon(Icons.calendar_month_outlined,size:14)),
            const SizedBox(width: 8),
            Expanded(child:Align(alignment:AlignmentDirectional.centerStart,
              child:FittedBox(fit:BoxFit.scaleDown,child:Text(title,style:TextStyle(
                color:owner?homeGold:Colors.white,fontWeight:FontWeight.w900,fontSize:21,
                shadows:const [Shadow(color:Color(0xFF9C6A17),blurRadius:2,offset:Offset(0,1))]))))),
            if (owner) TextButton(style:TextButton.styleFrom(foregroundColor:homeGold,textStyle:const TextStyle(fontWeight:FontWeight.w900,fontSize:15),padding:const EdgeInsets.symmetric(horizontal:4)),onPressed: () => setState(() {
              selectedFrom = selectedTo = _dashboardStartOfDay();
            }), child: const Text('اليوم')),
            if(widget.onOpenNotice!=null) DashboardNoticeButton(onTap:widget.onOpenNotice!),
          ])),
        if (owner) Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(12, 2, 12, 2),
          child: VibCompactDashboardDateRange(
            from:selectedFrom,to:selectedTo,
            onFrom:()=>_selectDate(from:true),onTo:()=>_selectDate(from:false)),
        ),
        // Use the full inner width and top-align identical slots. Each stream
        // retains its own subscription and the same financial calculation.
        Padding(padding:const EdgeInsets.symmetric(horizontal:4),child:Row(
          crossAxisAlignment:CrossAxisAlignment.start,
          children:metrics,
        )),
        if (owner && widget.onOpenProfit != null) Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
          child: OutlinedButton.icon(
            key: const ValueKey('dashboard-open-profit-loss'),
            style:homeGoldButtonStyle,
            onPressed: () => widget.onOpenProfit!(selectedFrom, selectedTo),
            icon: const Icon(Icons.analytics_outlined,color:homeGold,size:17),
            label: const FittedBox(fit:BoxFit.scaleDown,child:Text('قائمة الأرباح والخسائر بالتفصيل',style:TextStyle(fontSize:16,fontWeight:FontWeight.w900))),
          ),
        ),
      ])),
    );
  }
}

class DashboardNoticeButton extends StatelessWidget {
  final VoidCallback onTap;
  const DashboardNoticeButton({super.key, required this.onTap});
  @override
  Widget build(BuildContext context) => SizedBox(
    width: 42, height: 42,
    child: Stack(clipBehavior: Clip.none, children: [
      Container(
        decoration: BoxDecoration(
          gradient:homeGoldSurface, shape: BoxShape.circle,
          border: Border.all(color:homeGold),
        ),
        child: IconButton(
          tooltip: 'الإشعارات',
          onPressed: onTap,
          icon: homeGoldIcon(Icons.notifications_none_rounded,size:24),
        ),
      ),
      Positioned(right: 6, top: 5, child: Container(
        width: 9, height: 9,
        decoration: BoxDecoration(color: const Color(0xFFFFD477), shape: BoxShape.circle,
          border: Border.all(color: Colors.black, width: 1)),
      )),
    ]),
  );
}

class DashboardWelcome extends StatelessWidget {
  final String name;
  final bool owner;
  final Widget? actions;
  const DashboardWelcome({super.key, required this.name, required this.owner, this.actions});
  @override
  Widget build(BuildContext context) {
    if (owner) return VibManagerBrandBanner(actions: actions);
    return Padding(
    padding: const EdgeInsetsDirectional.fromSTEB(16, 6, 14, 6),
    child: Row(
      textDirection: TextDirection.ltr,
      children: [
        Container(
          width: 62, height: 62, alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(17),
            gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight,
              colors: [Color(0xFF242015), Color(0xFF080808)]),
            border: Border.all(color: gold.withValues(alpha: .35), width: 1),
          ),
          child: Stack(alignment: Alignment.center, children: [
            Positioned(top: 3, child: Icon(Icons.home_outlined, color: gold, size: 17)),
            Padding(padding: const EdgeInsets.only(top: 8),
              child: Text('VIB', style: const TextStyle(color: homeGold, fontWeight: FontWeight.w900,
                fontSize: 22, letterSpacing: -.8))),
            const Positioned(bottom: -4, child: Text('⌄', style: TextStyle(color: homeGold, fontSize: 19, height: 1,fontWeight:FontWeight.w700))),
          ]),
        ),
        const SizedBox(width: 11),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(owner ? 'VIB Manager' : 'VIB Employee', maxLines: 1, overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.left,
                style: const TextStyle(color: homeGold, fontWeight: FontWeight.w900, fontSize: 20)),
              if (!owner)
                Text('أهلاً، ${name.isEmpty ? 'الموظف' : name}', maxLines: 1, overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.left,
                  style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w700)),
              const Row(children: [
                Icon(Icons.circle, size: 8, color: Color(0xFFD6AC55)),
                SizedBox(width: 6),
                Text('متصل', style: TextStyle(color: Colors.white, fontSize: 12,fontWeight:FontWeight.w700)),
              ]),
            ],
          ),
        ),
        if (actions != null) actions!,
      ],
    ),
  );
  }
}

// Owner-only, responsive black and gold identity. No network or data reads.
class VibManagerBrandBanner extends StatelessWidget {
  final Widget? actions;
  const VibManagerBrandBanner({super.key, this.actions});
  @override Widget build(BuildContext context) {
    const warmGold = Color(0xFFFFD477);
    final brand = Text('VIB Manager', key: const ValueKey('vib-manager-brand'),
      textDirection: TextDirection.ltr, textAlign: TextAlign.left,
      style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 24,
        color: homeGold, letterSpacing: .1));
    final ownerName = Text('على الجندى', key: const ValueKey('vib-manager-owner-name'),
      textDirection: TextDirection.rtl, textAlign: TextAlign.left,
      style: const TextStyle(color: Colors.white, fontSize: 23, fontWeight: FontWeight.w900));
    return Container(
      key: const ValueKey('vib-manager-brand-banner'),
      margin: const EdgeInsets.fromLTRB(12, 8, 12, 4),
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight,
          colors: [Color(0xFF2C2112), Color(0xFF111111), Color(0xFF070707)]),
        border: Border.all(color: warmGold.withValues(alpha: .8)),
        boxShadow: [BoxShadow(color: warmGold.withValues(alpha: .1), blurRadius: 16, offset: const Offset(0, 4))],
      ),
      child: Row(textDirection: TextDirection.ltr, crossAxisAlignment: CrossAxisAlignment.center, children: [
        Container(width: 49, height: 58, alignment: Alignment.center,
          decoration: BoxDecoration(color: const Color(0xFF16120C), borderRadius: BorderRadius.circular(12),
            border: Border.all(color: warmGold.withValues(alpha: .65))),
          child: const Text('VIB', textDirection: TextDirection.ltr, style: TextStyle(
            color: homeGold, fontSize: 19, fontWeight: FontWeight.w900, letterSpacing: -.6))),
        const SizedBox(width: 10),
        Expanded(child: LayoutBuilder(builder: (context, limits) {
          Widget fit(Widget child) => FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: child);
          return limits.maxWidth >= 365
            ? Row(textDirection: TextDirection.ltr, children: [
                Expanded(child: fit(brand)), const SizedBox(width: 12),
                Container(height: 30, width: 1, color: warmGold.withValues(alpha: .5)),
                const SizedBox(width: 12), Expanded(child: fit(ownerName)),
              ])
            : Column(textDirection: TextDirection.ltr, mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [fit(brand), const SizedBox(height: 2), fit(ownerName)]);
        })),
        if (actions != null) ...[const SizedBox(width: 8), actions!],
      ]),
    );
  }
}

class DashboardRecentSales extends StatelessWidget {
  final bool owner;
  final String? actorId, branchId;
  const DashboardRecentSales({super.key, required this.owner, this.actorId, this.branchId});

  @override
  Widget build(BuildContext context) {
    Query<Map<String, dynamic>> salesQuery = db.collection('sales').limit(60);
    Query<Map<String, dynamic>> receiptsQuery = db.collection('receipts').limit(60);
    if (!owner && actorId != null) {
      salesQuery = salesQuery.where('actorId', isEqualTo: actorId);
      receiptsQuery = receiptsQuery.where('actorId', isEqualTo: actorId);
    }
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: salesQuery.snapshots(includeMetadataChanges: true),
      builder: (context, salesSnapshot) {
        if (salesSnapshot.hasError) return _error();
        if (!salesSnapshot.hasData) return _loading();
        return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: receiptsQuery.snapshots(includeMetadataChanges: true),
          builder: (context, receiptsSnapshot) {
            if (receiptsSnapshot.hasError) return _error();
            if (!receiptsSnapshot.hasData) return _loading();
            if (!owner) return _card(context, salesSnapshot.data!.docs, receiptsSnapshot.data!.docs, const [], const []);
            return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
              stream: db.collection('purchases').limit(60).snapshots(includeMetadataChanges: true),
              builder: (context, purchasesSnapshot) {
                if (purchasesSnapshot.hasError) return _error();
                if (!purchasesSnapshot.hasData) return _loading();
                return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                  stream: db.collection('accountMovements')
                      .where('accountType', isEqualTo: 'suppliers').limit(100)
                      .snapshots(includeMetadataChanges: true),
                  builder: (context, suppliersSnapshot) {
                    if (suppliersSnapshot.hasError) return _error();
                    if (!suppliersSnapshot.hasData) return _loading();
                    return _card(context, salesSnapshot.data!.docs, receiptsSnapshot.data!.docs,
                      purchasesSnapshot.data!.docs, suppliersSnapshot.data!.docs);
                  },
                );
              },
            );
          },
        );
      },
    );
  }

  Widget _loading() => const Padding(
    padding: EdgeInsets.all(18),
    child: Center(child: CircularProgressIndicator()),
  );
  Widget _error() => const Padding(
    padding: EdgeInsets.all(16),
    child: Text('تعذر تحميل النشاط الأخير', textAlign: TextAlign.center),
  );

  Widget _card(
    BuildContext context,
    List<QueryDocumentSnapshot<Map<String, dynamic>>> sales,
    List<QueryDocumentSnapshot<Map<String, dynamic>>> receipts,
    List<QueryDocumentSnapshot<Map<String, dynamic>>> purchases,
    List<QueryDocumentSnapshot<Map<String, dynamic>>> supplierMovements,
  ) {
    final activities = <DashboardActivity>[];
    void add(String kind, List<QueryDocumentSnapshot<Map<String, dynamic>>> docs) {
      for (final doc in docs) {
        if (visibleAfterReset(doc.data())) activities.add(DashboardActivity(kind, doc.id, doc.data()));
      }
    }
    add('sale', sales);
    add('receipt', receipts);
    if (owner) {
      add('purchase', purchases);
      add('supplierPayment', supplierMovements.where((d) => d.data()['kind'] == 'payment').toList());
    }
    activities.sort((a, b) => b.sortDate.compareTo(a.sortDate));
    final visible = activities.take(owner ? 4 : 3).toList();

    return Container(
      margin: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      decoration: BoxDecoration(
        color: const Color(0xFF15120C),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFF76500D)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(12, 10, 12, 7),
          child: Row(children: [
            Container(width: 31, height: 31,
              decoration: BoxDecoration(color: const Color(0xFF242015), borderRadius: BorderRadius.circular(9),
                border: Border.all(color: const Color(0xFF76500D))),
              child: const Icon(Icons.access_time_rounded, color: gold, size: 19)),
            const SizedBox(width: 8),
            Expanded(child: Text(owner ? 'آخر المعاملات' : 'آخر النشاط',
              textAlign: TextAlign.right,
              style: const TextStyle(color: homeGold, fontWeight: FontWeight.bold, fontSize: 16))),
            InkWell(
              borderRadius: BorderRadius.circular(20),
              onTap: () {
                final page = owner
                    ? const InvoiceHistoryPage(type: 'sales')
                    : Sales(owner: false, branchId: branchId ?? '');
                Navigator.push(context, MaterialPageRoute(builder: (_) => Directionality(
                  textDirection: TextDirection.rtl, child: Scaffold(appBar: AppBar(title: const Text('فواتيري')), body: page))));
              },
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 6),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: const Color(0xFF9B741E)),
                  color: const Color(0xFF242015),
                ),
                child: const Row(mainAxisSize: MainAxisSize.min, children: [
                  Text('عرض الكل', style: TextStyle(color: homeGold, fontSize: 12, fontWeight: FontWeight.w700)),
                  SizedBox(width: 4),
                  Icon(Icons.chevron_left, color: gold, size: 17),
                ]),
              ),
            ),
          ]),
        ),
        if (visible.isEmpty)
          const Padding(padding: EdgeInsets.all(16),
            child: Text('لا توجد معاملات حتى الآن', textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white,fontWeight:FontWeight.w700))),
        for (final activity in visible)
          DashboardActivityRow(activity: activity, owner: owner),
      ]),
    );
  }
}

class DashboardActivity {
  final String kind, id;
  final Map<String, dynamic> data;
  const DashboardActivity(this.kind, this.id, this.data);

  DateTime get sortDate {
    final value = data['createdAt'];
    return value is Timestamp ? value.toDate() : DateTime(1970);
  }

  String get title => switch (kind) {
    'sale' => 'فاتورة مبيعات',
    'receipt' => 'سداد من عميل',
    'purchase' => 'فاتورة مشتريات',
    'supplierPayment' => 'سداد لمورد',
    _ => 'معاملة',
  };

  IconData get icon => switch (kind) {
    'sale' => Icons.shopping_cart_outlined,
    'receipt' => Icons.volunteer_activism_outlined,
    'purchase' => Icons.shopping_cart_outlined,
    'supplierPayment' => Icons.payments_outlined,
    _ => Icons.receipt_long_outlined,
  };

  Color get accent => switch (kind) {
    'sale' || 'purchase' => const Color(0xFFFF922E),
    'receipt' || 'supplierPayment' => const Color(0xFFFFD66E),
    _ => Colors.white,
  };

  String status({required bool owner}) {
    if (owner) return 'تم السداد';
    if (kind == 'receipt') return 'تم التحصيل';
    final raw = '${data['approvalStatus'] ?? data['status'] ?? ''}'.toLowerCase();
    if (['approved', 'accepted', 'complete', 'completed', 'confirmed'].contains(raw)) return 'تمت الفاتورة';
    return 'إرسال للمدير';
  }

  Color statusColor({required bool owner}) {
    final value = status(owner: owner);
    return value == 'إرسال للمدير' ? const Color(0xFFD6AC55) : const Color(0xFFFFD66E);
  }
}

class DashboardActivityRow extends StatelessWidget {
  final DashboardActivity activity;
  final bool owner;
  const DashboardActivityRow({super.key, required this.activity, required this.owner});

  @override
  Widget build(BuildContext context) {
    final date = activity.sortDate.year > 1970
        ? DateFormat('dd/MM/yyyy').format(activity.sortDate)
        : 'اليوم';
    final color = activity.statusColor(owner: owner);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: const BoxDecoration(border: Border(top: BorderSide(color: Color(0x3376500D)))),
      child: Row(children: [
        Icon(activity.icon, color: activity.accent, size: 30),
        const SizedBox(width: 10),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text(activity.title, textAlign: TextAlign.right, maxLines: 1, overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 14)),
          Text(date, textAlign: TextAlign.right,
            style: const TextStyle(color: Colors.white, fontSize: 12,fontWeight:FontWeight.w700)),
        ])),
        const SizedBox(width: 10),
        Container(
          constraints: const BoxConstraints(minWidth: 74),
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
          decoration: BoxDecoration(
            color: color.withValues(alpha: .07),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: color, width: 1),
          ),
          child: Text(activity.status(owner: owner), textAlign: TextAlign.center,
            style: TextStyle(color:homeGold,fontWeight:FontWeight.bold,fontSize:12)),
        ),
        const SizedBox(width: 8),
        const Icon(Icons.chevron_right, color: Color(0xFFFFD477), size: 21),
      ]),
    );
  }
}

class StaffDashboard extends StatelessWidget {
  final String uid, branchId, employeeName;
  final bool canViewBalance, canViewStatement, canAddCustomer, canPurchase;
  final void Function(String, String, Widget) openSection;
  final Future<void> Function() onSignOut;
  const StaffDashboard({super.key,required this.uid,required this.branchId,
    required this.employeeName,required this.canViewBalance,required this.canViewStatement,
    required this.canAddCustomer,required this.canPurchase,required this.openSection,required this.onSignOut});
  @override Widget build(BuildContext context) {
    VibManagerAction action(String section,String title,IconData icon,Widget Function() child) =>
      VibManagerAction(title,icon,(_)=>openSection(section,title,child()));
    final sections = [
      VibManagerSection('sales','المبيعات',Icons.shopping_cart,[
        action('sales.invoices','فواتير المبيعات',Icons.receipt_long,()=>Sales(owner:false,branchId:branchId)),
        action('sales.pending','متابعة اعتماد الفواتير',Icons.pending_actions,()=>const PendingSalesPage(owner:false)),
      ]),
      VibManagerSection('purchases','المشتريات',Icons.shopping_bag,[
        action('purchases','الفواتير والمشتريات',Icons.receipt_long,()=>canPurchase ? const Purchases(owner:false) : const VibPermissionDenied()),
      ]),
      VibManagerSection('stock','المخزون',Icons.inventory,[
        action('stock','الأصناف والمخزون',Icons.inventory,()=>Products(owner:false,uid:uid,branchId:branchId)),
      ]),
      VibManagerSection('customers','العملاء',Icons.groups,[
        action('customers','العملاء',Icons.people,()=>StaffCustomers(canViewBalance:canViewBalance,canViewStatement:canViewStatement,canAddCustomer:canAddCustomer)),
      ]),
      VibManagerSection('suppliers','الموردين',Icons.local_shipping,[
        action('suppliers','عرض الموردين',Icons.local_shipping,()=>const VibStaffReadOnlyList(expenses:false)),
      ]),
      VibManagerSection('cash','الصندوق',Icons.account_balance_wallet,[
        action('cash.receipts','سندات القبض',Icons.receipt_long,()=>ReceiptVouchers(owner:false,branchId:branchId)),
        action('cash.report','حركة سداد العملاء',Icons.assessment_outlined,()=>const CustomerPaymentReport(owner:false)),
      ]),
      VibManagerSection('expenses','المصروفات',Icons.payments,[
        action('expenses','عرض المصروفات فقط',Icons.receipt_long,()=>const VibStaffReadOnlyList(expenses:true)),
      ]),
      VibManagerSection('reports','التقارير',Icons.bar_chart,[
        action('reports','تقرير مبيعاتي وتحصيلاتي',Icons.analytics,()=>VibStaffPersonalReport(uid:uid,branchId:branchId)),
      ]),
      VibManagerSection('staff','الموظفين',Icons.badge,[
        action('staff.visits','تسجيل زيارة',Icons.location_on,()=>EmployeeVisitsPage(uid:uid,employeeName:employeeName,branchId:branchId)),
        action('staff.chat','محادثة المدير',Icons.forum,()=>StaffChatPage(employeeId:uid,owner:false,title:'محادثة المدير')),
      ]),
      VibManagerSection('settings','الإعدادات',Icons.settings,[
        action('settings.font','حجم الخط',Icons.format_size_rounded,()=>const VibFontSizePage()),
        action('settings.profile','حسابي',Icons.person,()=>ManagerProfilePage(name:employeeName,onSignOut:onSignOut,showFont:false)),
      ]),
    ];
    return ListView(padding:EdgeInsets.zero,children:[
      VibGoldDashboard(staff:true,sections:sections,onOpen:(section)=>
        openSection(section.id,section.title,VibManagerSectionPage(section:section))),
    ]);
  }
}

class ManagerProfilePage extends StatelessWidget {
  final String name;
  final Future<void> Function() onSignOut;
  final bool showFont;
  const ManagerProfilePage({super.key, required this.name, required this.onSignOut,this.showFont=true});
  @override
  Widget build(BuildContext context) => Center(child: SingleChildScrollView(padding:const EdgeInsets.all(24),
    child: Column(mainAxisSize: MainAxisSize.min, children: [
      const CircleAvatar(radius: 38, backgroundColor: Color(0xFF242015),
        child: Icon(Icons.person_outline, color: gold, size: 42)),
      const SizedBox(height: 14),
      Text(name.isEmpty ? 'المدير' : name, style: const TextStyle(color: homeGold, fontWeight: FontWeight.bold, fontSize: 20)),
      const SizedBox(height: 20),
      if(showFont) OutlinedButton.icon(icon:const Icon(Icons.format_size_rounded),label:const Text('حجم الخط'),
        onPressed:()=>Navigator.of(context).push(MaterialPageRoute(builder:(_)=>Directionality(
          textDirection:TextDirection.rtl,child:Scaffold(appBar:AppBar(title:const Text('حجم الخط')),body:const VibFontSizePage()))))),
      const SizedBox(height:12),
      FilledButton.icon(onPressed: onSignOut, icon: const Icon(Icons.logout), label: const Text('تسجيل الخروج')),
    ]),
  ));
}

class OwnerDashboard extends StatelessWidget {
  final String uid, branchId, managerName;
  final void Function(String title, Widget child) openPage;
  const OwnerDashboard({super.key, required this.uid, required this.branchId, required this.openPage, this.managerName = ''});
  @override
  Widget build(BuildContext context) => VibGoldManagerHomeLayout(
      summary:DashboardSummaryCard(owner: true,onOpenNotice:()=>openStaffChat(context,owner:true), onOpenProfit: (from, to) =>
        openPage('الأرباح والخسائر', ProfitBreakdownReport(initialFrom: from, initialTo: to))),
      approvals:Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: SizedBox(height: 108, child: Row(children: [
          Expanded(child: PendingApprovalDashboardTile(sales: true, onTap: () =>
            openPage('اعتماد فواتير المبيعات', const PendingSalesPage(owner: true)))),
          const SizedBox(width: 8),
          Expanded(child: PendingApprovalDashboardTile(sales: false, onTap: () =>
            openPage('اعتماد سندات القبض', const PendingReceiptPage(owner: true)))),
        ])),
      ),
      tiles:VibManagerModuleHub(uid:uid,branchId:branchId,openPage:openPage,showHeader:false),
  );
}


// Compares only ACTIVE product ids. Zero stock is still a visible item.
({List<String> newlyAvailable, List<String> noLongerActive})
    compareActiveVibCatalogues(
      Map<String, String> cachedActive, Map<String, String> serverActive) {
  final newlyAvailable = <String>[
    for (final id in serverActive.keys)
      if (!cachedActive.containsKey(id)) serverActive[id]!,
  ]..sort();
  final noLongerActive = <String>[
    for (final id in cachedActive.keys)
      if (!serverActive.containsKey(id)) cachedActive[id]!,
  ]..sort();
  return (newlyAvailable:newlyAvailable,noLongerActive:noLongerActive);
}

class Products extends StatefulWidget {
  final bool owner;
  final String uid, branchId;
  const Products({super.key, required this.owner, required this.uid, required this.branchId});
  @override
  State<Products> createState() => _ProductsState();
}
class _ProductsState extends State<Products> {
  String query = '';
  final searchController = TextEditingController();
  bool catalogRefreshing = false;
  String? catalogRefreshMessage;
  @override void dispose() {searchController.dispose();super.dispose();}
  Future<void> refreshEmployeeCatalogue() async {
    if(catalogRefreshing)return;
    setState(()=>catalogRefreshing=true);
    try {
      final productsRef = db.collection('products');
      final cachedActive=<String,String>{};
      try {
        final cached=await productsRef.get(const GetOptions(source:Source.cache));
        for(final product in cached.docs) {
          if(product.data()['active']==true) {
            cachedActive[product.id]='${product.data()['name'] ?? product.id}';
          }
        }
      } catch(_) {
        // Empty cache is normal on a newly installed employee phone.
      }
      final latest=await productsRef.get(const GetOptions(source:Source.server))
        .timeout(const Duration(seconds:12));
      if(latest.metadata.isFromCache) {
        throw StateError('السيرفر غير متاح؛ لم يتم تأكيد قائمة الأصناف');
      }
      final serverActive=<String,String>{};
      for(final product in latest.docs) {
        if(product.data()['active']==true) {
          serverActive[product.id]='${product.data()['name'] ?? product.id}';
        }
      }
      final delta=compareActiveVibCatalogues(cachedActive,serverActive);
      final newNames=delta.newlyAvailable;
      final retiredNames=delta.noLongerActive;
      // Reset search, otherwise a leftover keyword looks like missing items.
      if(!mounted)return;
      searchController.clear();
      setState(() {
        query='';
        catalogRefreshMessage=
          'تمت مطابقة الأصناف النشطة مع بيانات السيرفر: ${serverActive.length} صنف. '
          'كان بالموبايل ${cachedActive.length} صنف. '
          'الجديد على الجهاز: ${newNames.length}. '
          'لم يعد نشطًا: ${retiredNames.length}.'
          '${newNames.isEmpty ? '' : '\nالأصناف اللي وصلت: ${newNames.take(8).join('، ')}${newNames.length>8 ? '…' : ''}'}'
          '\nافتح فاتورة جديدة بعد المزامنة لظهور القائمة المحدثة.';
      });
    } catch(error) {
      if(!mounted)return;
      setState(()=>catalogRefreshMessage=
        'المزامنة لم تتأكد من السيرفر: $error. تأكد من النت ولا تمسح بيانات التطبيق أو الفواتير المعلقة.');
    } finally {
      if(mounted)setState(()=>catalogRefreshing=false);
    }
  }
  bool get owner => widget.owner;
  String get branchId => widget.branchId;
  Widget _compactProductAction({required String label,required String tooltip,required IconData icon,required VoidCallback onPressed,bool primary=false}) {
    final style=primary
      ? FilledButton.styleFrom(padding:const EdgeInsets.symmetric(horizontal:4,vertical:6),minimumSize:const Size(0,72))
      : OutlinedButton.styleFrom(padding:const EdgeInsets.symmetric(horizontal:4,vertical:6),minimumSize:const Size(0,72));
    final content=Column(mainAxisSize:MainAxisSize.min,mainAxisAlignment:MainAxisAlignment.center,children:[
      Icon(icon,size:20),const SizedBox(height:3),
      Text(label,textAlign:TextAlign.center,maxLines:2,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:12,height:1.1,fontWeight:FontWeight.w700)),
    ]);
    return Tooltip(message:tooltip,child:SizedBox(height:74,child:primary
      ?FilledButton(onPressed:onPressed,style:style,child:content)
      :OutlinedButton(onPressed:onPressed,style:style,child:content)));
  }
  @override
  Widget build(BuildContext context) => StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
    stream: db.collection('products').snapshots(includeMetadataChanges: true),
    builder: (context, snap) {
      if (snap.hasError) return const Center(child: Text('تعذر تحميل المنتجات'));
      if (!snap.hasData) return const Center(child: CircularProgressIndicator());
      final activeProducts = snap.data!.docs.where((d)=>d.data()['active']==true).toList();
      final docs = activeProducts.where((d) => catalogProductMatches('${d.data()['name'] ?? ''}', d.id, catalogProductCodes(d.data()), query)).toList()
        ..sort((a,b) => '${a.data()['name'] ?? ''}'.compareTo('${b.data()['name'] ?? ''}'));
      return Column(children: [
        if(!owner) Padding(padding:const EdgeInsets.fromLTRB(12,5,12,0),child:Column(children:[
          Row(children:[
            Expanded(child:Text('أصناف جرد المدير النشطة: ${activeProducts.length} • المعروض: ${docs.length}',
              style:const TextStyle(color:homeGold,fontWeight:FontWeight.bold,fontSize:12))),
            OutlinedButton.icon(
              onPressed:catalogRefreshing ? null : refreshEmployeeCatalogue,
              icon:catalogRefreshing
                ? const SizedBox(width:14,height:14,child:CircularProgressIndicator(strokeWidth:2))
                : const Icon(Icons.sync,size:17),
              label:const Text('مزامنة الأصناف'),),
          ]),
          if(snap.data!.metadata.isFromCache)
            const Text('البيانات من ذاكرة الجهاز — قد لا تشمل أصناف المدير الجديدة',
              style:TextStyle(color:homeGold,fontSize:12,fontWeight:FontWeight.w700)),
          if(catalogRefreshMessage!=null)
            Text(catalogRefreshMessage!,style:const TextStyle(color:Colors.white,fontSize:11,fontWeight:FontWeight.w700)),
        ])),
        Padding(padding: const EdgeInsets.all(12), child: TextField(controller:searchController,decoration: InputDecoration(labelText: 'بحث بالاسم أو الكود أو الباركود', prefixIcon: const Icon(Icons.search),suffixIcon:query.isNotEmpty ? IconButton(tooltip:'عرض كل الأصناف',icon:const Icon(Icons.close),onPressed:(){searchController.clear();setState(()=>query='');}) : null),onChanged: (value) => setState(() => query = value.trim().toLowerCase()))),
        if (owner) Padding(padding:const EdgeInsets.fromLTRB(12,2,12,8),child:Row(children:[
          Expanded(child:_compactProductAction(label:'إضافة منتج',tooltip:'إضافة منتج',icon:Icons.add,onPressed:()=>productDialog(context),primary:true)),
          const SizedBox(width:8),
          Expanded(child:_compactProductAction(label:'استيراد ملف',tooltip:'إضافة الأصناف من ملف',icon:Icons.upload_file,onPressed:()=>openProductImport(context))),
          const SizedBox(width:8),
          Expanded(child:_compactProductAction(label:'تعديل الأسعار',tooltip:'زيادة أو تخفيض أسعار الأصناف',icon:Icons.price_change,onPressed:()=>openInventoryPrices(context))),
        ])),
        if (!owner) Padding(padding: const EdgeInsets.all(12), child: SizedBox(width: double.infinity, child: FilledButton.icon(onPressed: () => newSaleDialog(context, false, branchId), icon: const Icon(Icons.add_shopping_cart), label: const Text('فاتورة بيع جديدة')))),
        Expanded(child: docs.isEmpty ? const Center(child: Text('لا توجد منتجات بعد'))
          : !owner ? ListView.builder(itemCount: docs.length, itemBuilder: (context, i) {
              // Existing production rules permit staff to GET main_<productId>.
              // A broad stock collection listener is denied for employees.
              // ListView.builder subscribes only to visible product cards.
              final d = docs[i], p = d.data();
              return StreamBuilder<DocumentSnapshot<Map<String,dynamic>>>(
                key: ValueKey('employee-stock-main-${d.id}'),
                stream: db.collection('stock').doc('main_${d.id}').snapshots(includeMetadataChanges:true),
                builder: (context, stock) => InventoryProductCard(
                  employee:true, number:i+1,name:'${p['name'] ?? ''}',
                  quantity: stock.hasError || !stock.hasData ? null
                    : (stock.data!.data()?['quantity'] as num?)?.toInt() ?? 0,
                  quantityMessage:stock.hasError ? 'تعذر قراءة الكمية' : 'جارٍ تحميل رصيد المخزون',
                  unitPrice:p['price'] as num?,
                  onTap:()=>productDetails(context,d.id,employee:true),actions:const []),
              );
            })
          : StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
              stream: db.collection('stock').where('branchId', isEqualTo: 'main').snapshots(includeMetadataChanges: true),
              builder: (context, stock) {
                final quantities = <String, int>{};
                for (final row in stock.data?.docs ?? []) {
                  if (row.id.startsWith('main_')) {
                    quantities[row.id.substring(5)] = (row.data()['quantity'] as num?)?.toInt() ?? 0;
                  }
                }
                return ListView.builder(itemCount: docs.length, itemBuilder: (context, i) {
                  final d = docs[i], p = d.data();
                  final quantity = stock.hasError ? null : stock.hasData ? (quantities[d.id] ?? 0) : null;
                  return InventoryProductCard(employee:false,number: i + 1, name: '${p['name'] ?? ''}', quantity: quantity,
                    quantityMessage: stock.hasError ? 'تعذر التحميل' : 'جارٍ التحميل', unitPrice: p['price'] as num?,
                    onTap: () => productDetails(context, d.id,employee:false), actions: [
                      IconButton(tooltip: 'تعديل', icon: const Icon(Icons.edit), onPressed: () => productDialog(context, id: d.id, data: p)),
                      IconButton(tooltip: 'المخزون الرئيسي', icon: const Icon(Icons.warehouse), onPressed: () => mainStockDialog(context, d.id, '${p['name']}')),
                      IconButton(tooltip: 'حذف المنتج', icon: const Icon(Icons.delete_forever, color: Colors.redAccent), onPressed: () => archiveProduct(context, d.id, '${p['name'] ?? ''}')),
                    ]);
                });
              })),
      ]);
    },
  );
}

Future<void> productDetails(BuildContext context, String productId,{bool employee=false}) async {
  await showDialog<void>(context: context, builder: (c) => AlertDialog(
    title: const Text('تفاصيل الصنف'),
    content: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: db.collection('products').doc(productId).snapshots(),
      builder: (c, product) {
        if (product.hasError) return const Text('تعذر تحميل تفاصيل الصنف');
        if (!product.hasData) return const SizedBox(height: 80, child: Center(child: CircularProgressIndicator()));
        final data = product.data!.data();
        if (data == null || data['active'] == false) return const Text('الصنف غير متاح');
        String price(Object? value) => value is num ? '${value.toStringAsFixed(2)} ج.م' : 'غير مسجل';
        return SingleChildScrollView(child:Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('${data['name'] ?? ''}', style: TextStyle(color:employee ? homeGold : homeGold,fontSize:20,fontWeight:FontWeight.w700)),
          const SizedBox(height: 12),
          Text('الفئة: ${data['category'] ?? 'غير مصنف'}'),
          if ('${data['code'] ?? ''}'.isNotEmpty) Text('كود الصنف: ${data['code']}'),
          if ('${data['barcode'] ?? ''}'.isNotEmpty) Text('الباركود: ${data['barcode']}'),
          if ('${data['description'] ?? ''}'.isNotEmpty) Text('الوصف: ${data['description']}'),
          if (catalogReorderLevel(data['reorderLevel'])!=null) Text('حد إعادة الطلب: ${data['reorderLevel']}'),
          if (catalogExpiryDay(data['expiryDate'])!=null) Text('تاريخ الصلاحية: ${data['expiryDate']}'),
          const SizedBox(height: 8),
          Text('متوسط تكلفة الوحدة: ${price(data['purchasePrice'])}',style:TextStyle(color:employee ? homeGold : null,fontWeight:FontWeight.w700)),
          if (data['lastPurchaseUnitCost'] != null) Text('آخر سعر شراء فعلي: ${price(data['lastPurchaseUnitCost'])}'),
          if (weightedCostNeedsReview(data)) const Text('متوسط التكلفة يحتاج تصحيحًا في المخزون',style:TextStyle(color:homeGold,fontWeight:FontWeight.w700)),
          const SizedBox(height: 8),
          Text('سعر البيع: ${price(data['price'])}',style:TextStyle(color:employee ? homeGold : null,fontWeight:FontWeight.w700)),
          if (!employee && data['price2'] != null) Text('سعر البيع ٢: ${price(data['price2'])}'),
          if (!employee && data['price3'] != null) Text('سعر البيع ٣: ${price(data['price3'])}'),
          const SizedBox(height: 8),
          StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
            stream: db.collection('stock').doc('main_$productId').snapshots(),
            builder: (c, stock) {
              if (stock.hasError) return const Text('تعذر تحميل المخزون الرئيسي', style: TextStyle(color: homeGold,fontWeight:FontWeight.w700));
              if (!stock.hasData) return const Text('جارٍ تحميل الكمية…');
              return Text('المتوفر في المخزون الرئيسي: ${(stock.data!.data()?['quantity'] as num?)?.toInt() ?? 0}',style:TextStyle(color:employee ? homeGold : null,fontWeight:FontWeight.w700));
            },
          ),
        ]));
      },
    ),
    actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('إغلاق'))],
  ));
}

Future<void> productDialog(BuildContext context, {String? id, Map<String, dynamic>? data}) async {
  final name = TextEditingController(text: '${data?['name'] ?? ''}');
  final price = TextEditingController(text: '${data?['price'] ?? ''}');
  final purchasePrice = TextEditingController(text: '${data?['purchasePrice'] ?? ''}');
  final category = TextEditingController(text: '${data?['category'] ?? ''}');
  final code = TextEditingController(text: '${data?['code'] ?? ''}');
  final barcode = TextEditingController(text: '${data?['barcode'] ?? ''}');
  final extraBarcodes = TextEditingController(text: catalogExtraBarcodes(data).join('\n'));
  final description = TextEditingController(text: '${data?['description'] ?? ''}');
  final price2 = TextEditingController(text: '${data?['price2'] ?? ''}');
  final price3 = TextEditingController(text: '${data?['price3'] ?? ''}');
  final reorderLevel = TextEditingController(text: '${data?['reorderLevel'] ?? ''}');
  final expiry = TextEditingController(text: '${data?['expiryDate'] ?? ''}');
  await showDialog<void>(context: context, builder: (dialogContext) => AlertDialog(title: Text(id == null ? 'منتج جديد' : 'تعديل المنتج'), content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
    TextField(controller: name, decoration: const InputDecoration(labelText: 'اسم المنتج')),
    TextField(controller: category, decoration: const InputDecoration(labelText: 'الفئة')),
    TextField(controller: code, decoration: const InputDecoration(labelText: 'كود الصنف')),
    TextField(controller: barcode, decoration: const InputDecoration(labelText: 'الباركود الأساسي')),
    TextField(controller: extraBarcodes, minLines: 1, maxLines: 4,
      decoration: const InputDecoration(labelText: 'باركودات إضافية (اختياري)', hintText: 'كل باركود في سطر مستقل')),
    TextField(controller: description, maxLines: 2, decoration: const InputDecoration(labelText: 'وصف الصنف')),
    TextField(controller: reorderLevel, keyboardType:TextInputType.number,
      decoration: const InputDecoration(labelText: 'حد إعادة الطلب (اختياري)')),
    TextField(controller:expiry, keyboardType:TextInputType.datetime,
      decoration: InputDecoration(labelText:'تاريخ الصلاحية (اختياري)',hintText:'YYYY-MM-DD',
        suffixIcon:IconButton(icon:const Icon(Icons.calendar_month),onPressed:() async {
          final today=DateTime.now();
          final selected=await showDatePicker(context:dialogContext,initialDate:catalogExpiryDay(expiry.text) ?? today,
            firstDate:DateTime(2000),lastDate:DateTime(2100,12,31));
          if(selected!=null && dialogContext.mounted) expiry.text=DateFormat('yyyy-MM-dd').format(selected);
        }))),
    TextField(controller: price, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'سعر البيع ١')),
    TextField(controller: price2, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'سعر البيع ٢ (اختياري)')),
    TextField(controller: price3, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'سعر البيع ٣ (اختياري)')),
    TextField(controller: purchasePrice, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'متوسط تكلفة الوحدة لتقرير الأرباح')),
  ])), actions: [
    TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('إلغاء')),
    FilledButton(onPressed: () async {
      final amount = catalogPriceValue(price.text);
      final unitCost = catalogPriceValue(purchasePrice.text);
      final tier2 = catalogPriceValue(price2.text), tier3 = catalogPriceValue(price3.text);
      final reorder = catalogReorderLevel(reorderLevel.text), expiryDate = catalogExpiryDay(expiry.text);
      if ((reorderLevel.text.trim().isNotEmpty && reorder==null) ||
          (expiry.text.trim().isNotEmpty && expiryDate==null)) {
        await showInvoiceSaveProblem(dialogContext,'راجع حد إعادة الطلب أو تاريخ الصلاحية (YYYY-MM-DD)',title:'بيانات الصنف');
        return;
      }
      if (name.text.trim().isEmpty || amount == null ||
          (purchasePrice.text.trim().isNotEmpty && unitCost == null) ||
          (price2.text.trim().isNotEmpty && tier2 == null) ||
          (price3.text.trim().isNotEmpty && tier3 == null)) {
        await showInvoiceSaveProblem(dialogContext, 'راجع اسم الصنف والأسعار المدخلة', title:'بيانات الصنف');
        return;
      }
      final ref = id == null ? db.collection('products').doc() : db.collection('products').doc(id);
      final newBarcodes = catalogParseBarcodes(extraBarcodes.text, primary: barcode.text);
      final originalBarcodes = catalogExtraBarcodes(data);
      final barcodesChanged = newBarcodes.join('\n') != originalBarcodes.join('\n');
      final originalCost=validRecordedCost(data?['purchasePrice']);
      final changedCost=unitCost!=null && (id==null || originalCost==null || (unitCost-originalCost).abs()>0.0000001);
      try { await db.runTransaction((tx) async {
        final live=id==null ? null : (await tx.get(ref)).data();
        if(id!=null && live==null) throw StateError('الصنف غير متاح');
        if (barcodesChanged && live != null && catalogExtraBarcodes(live).join('\n') != originalBarcodes.join('\n')) {
          throw StateError('الباركودات اتغيرت أثناء التعديل؛ أعد فتح الصنف');
        }
        if(changedCost && live!=null && validRecordedCost(live['purchasePrice'])!=originalCost) {
          throw StateError('التكلفة اتغيرت أثناء التعديل؛ أعد فتح الصنف');
        }
        tx.set(ref,{'name': name.text.trim(), 'category': category.text.trim().isEmpty ? 'غير مصنف' : category.text.trim(), 'price': amount,
        if (changedCost) 'purchasePrice': unitCost,
        if (changedCost && live!=null) 'purchasePriceCorrectedAt':FieldValue.serverTimestamp(),
        if (changedCost && live!=null && usesMovingAverage(live)) 'averageCostPurchaseId':live['lastPurchaseId'],
        if (changedCost && live!=null && usesMovingAverage(live)) 'averageCostNeedsReview':false,
        'code':code.text.trim(), 'barcode':barcode.text.trim(), 'description':description.text.trim(),
        if (barcodesChanged || id == null) 'additionalBarcodes': newBarcodes,
        if(tier2 != null) 'price2':tier2 else if(id != null) 'price2':FieldValue.delete(),
        if(tier3 != null) 'price3':tier3 else if(id != null) 'price3':FieldValue.delete(),
        if(reorder != null) 'reorderLevel':reorder else if(id != null) 'reorderLevel':FieldValue.delete(),
        if(expiryDate != null) 'expiryDate':DateFormat('yyyy-MM-dd').format(expiryDate) else if(id != null) 'expiryDate':FieldValue.delete(),
        'active': true, 'updatedAt': FieldValue.serverTimestamp()}, SetOptions(merge: true));
      });
        if (dialogContext.mounted) Navigator.pop(dialogContext);
      } catch (e) { if (dialogContext.mounted) ScaffoldMessenger.of(dialogContext).showSnackBar(SnackBar(content: Text('فشل حفظ المنتج: $e'))); }
    }, child: const Text('حفظ')),
  ]));
}

// Edit only the catalog display name and selling price. Stock and historical
// invoices must stay unchanged: their Firestore documents are not written here.
Future<void> editInventoryProductNameAndPrice(
  BuildContext context,
  String productId,
  Map<String, dynamic> current,
) async {
  final nameController = TextEditingController(text: '${current['name'] ?? ''}');
  final priceController = TextEditingController(text: '${current['price'] ?? ''}');
  var saving = false;
  await showDialog<void>(
    context: context,
    builder: (dialogContext) => StatefulBuilder(
      builder: (dialogContext, updateDialog) => AlertDialog(
        title: const Text('تعديل اسم الصنف وسعر البيع'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(
              controller: nameController,
              enabled: !saving,
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(labelText: 'اسم الصنف *'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: priceController,
              enabled: !saving,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                labelText: 'سعر البيع الجديد *',
                suffixText: 'ج.م',
              ),
            ),
            const SizedBox(height: 8),
            const Text('تغيير الاسم والسعر لا يغيّر الكمية أو سعر الشراء أو الفواتير السابقة.'),
          ]),
        ),
        actions: [
          TextButton(
            onPressed: saving ? null : () => Navigator.pop(dialogContext),
            child: const Text('إلغاء'),
          ),
          FilledButton.icon(
            onPressed: saving ? null : () async {
              final updatedName = nameController.text.trim();
              final updatedPrice = double.tryParse(
                priceController.text.trim().replaceAll(',', '.'),
              );
              if (updatedName.isEmpty || updatedPrice == null ||
                  !updatedPrice.isFinite || updatedPrice < 0) {
                ScaffoldMessenger.of(dialogContext).showSnackBar(
                  const SnackBar(content: Text('اكتب اسم الصنف وسعر بيع صحيح')),
                );
                return;
              }
              updateDialog(() => saving = true);
              try {
                await db.collection('products').doc(productId).update({
                  'name': updatedName,
                  'price': updatedPrice,
                  'updatedAt': FieldValue.serverTimestamp(),
                });
                if (dialogContext.mounted) Navigator.pop(dialogContext);
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('تم حفظ اسم الصنف وسعر البيع')),
                  );
                }
              } catch (e) {
                if (dialogContext.mounted) {
                  updateDialog(() => saving = false);
                  ScaffoldMessenger.of(dialogContext).showSnackBar(
                    SnackBar(content: Text('تعذر حفظ تعديل الصنف: $e')),
                  );
                }
              }
            },
            icon: const Icon(Icons.save_outlined),
            label: const Text('حفظ التعديل'),
          ),
        ],
      ),
    ),
  );
  nameController.dispose();
  priceController.dispose();
}

// Manager-only, explicit correction of today's product purchasing cost.
// Do not edit historical invoice snapshots, stock quantities or selling prices.
Future<void> correctInventoryPurchaseCost(
  BuildContext context,
  String productId,
  Map<String, dynamic> initial,
) async {
  final oldCost = (initial['purchasePrice'] as num?)?.toDouble();
  final productName = '${initial['name'] ?? ''}';
  final controller = TextEditingController(
    text: oldCost == null ? '' : oldCost.toStringAsFixed(2),
  );
  var saving = false;
  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (dialogContext) => StatefulBuilder(
      builder: (dialogContext, updateDialog) => AlertDialog(
        title: const Text('تصحيح تكلفة شراء الصنف'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(productName, style: const TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 12),
            Text('التكلفة المسجلة حاليًا: ${oldCost == null ? 'غير مسجلة' : '${oldCost.toStringAsFixed(2)} ج.م'}'),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              enabled: !saving,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                labelText: 'تكلفة الشراء الصحيحة للوحدة *',
                suffixText: 'ج.م',
              ),
            ),
            const SizedBox(height: 12),
            const Text(
              'التصحيح لسعر شراء الصنف الحالي فقط، ولن يغيّر سعر البيع أو الكمية أو الفواتير القديمة. فاتورة مشتريات جديدة قد تحدّث التكلفة مرة أخرى.',
              style: TextStyle(fontSize: 12,fontWeight:FontWeight.w700),
            ),
          ]),
        ),
        actions: [
          TextButton(
            onPressed: saving ? null : () => Navigator.pop(dialogContext),
            child: const Text('إلغاء'),
          ),
          FilledButton.icon(
            onPressed: saving ? null : () async {
              final correctedCost = double.tryParse(
                controller.text.trim().replaceAll(',', '.'),
              );
              if (correctedCost == null || !correctedCost.isFinite ||
                  correctedCost < 0 || correctedCost > 1000000000) {
                ScaffoldMessenger.of(dialogContext).showSnackBar(
                  const SnackBar(content: Text('اكتب تكلفة شراء صحيحة للوحدة')),
                );
                return;
              }
              if (oldCost != null && (oldCost - correctedCost).abs() < 0.000001 && !weightedCostNeedsReview(initial)) {
                Navigator.pop(dialogContext);
                return;
              }
              final confirmed = await showDialog<bool>(
                context: dialogContext,
                builder: (confirmContext) => AlertDialog(
                  title: const Text('تأكيد تصحيح التكلفة'),
                  content: Text(
                    'الصنف: $productName\n'
                    'التكلفة السابقة: ${oldCost == null ? 'غير مسجلة' : '${oldCost.toStringAsFixed(2)} ج.م'}\n'
                    'التكلفة الجديدة: ${correctedCost.toStringAsFixed(2)} ج.م\n\n'
                    'سيُحدّث سعر الشراء الحالي فقط دون تغيير أسعار البيع أو الفواتير السابقة.',
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(confirmContext, false),
                      child: const Text('تراجع'),
                    ),
                    FilledButton(
                      onPressed: () => Navigator.pop(confirmContext, true),
                      child: const Text('تأكيد الحفظ'),
                    ),
                  ],
                ),
              );
              if (confirmed != true || !dialogContext.mounted) return;
              updateDialog(() => saving = true);
              try {
                final uid = FirebaseAuth.instance.currentUser?.uid;
                if (uid == null) throw StateError('سجّل الدخول كمدير أولًا');
                final ref = db.collection('products').doc(productId);
                await db.runTransaction((tx) async {
                  final snapshot = await tx.get(ref);
                  final current = snapshot.data();
                  if (current == null || current['active'] == false) {
                    throw StateError('الصنف غير متاح');
                  }
                  final latest = (current['purchasePrice'] as num?)?.toDouble();
                  if ((latest == null) != (oldCost == null) ||
                      (latest != null && oldCost != null &&
                          (latest - oldCost).abs() >= 0.000001)) {
                    throw StateError('تكلفة الصنف اتغيرت أثناء التعديل؛ افتح الصنف من جديد');
                  }
                  tx.update(ref, {
                    'purchasePrice': correctedCost,
                    if(usesMovingAverage(current)) 'averageCostPurchaseId':current['lastPurchaseId'],
                    if(usesMovingAverage(current)) 'averageCostNeedsReview':false,
                    'updatedAt': FieldValue.serverTimestamp(),
                    'purchasePriceCorrectedAt': FieldValue.serverTimestamp(),
                    'purchasePriceCorrectedBy': uid,
                    if (latest != null) 'purchasePriceBeforeCorrection': latest,
                  });
                });
                if (dialogContext.mounted) Navigator.pop(dialogContext);
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('تم تصحيح تكلفة الشراء؛ راجع الصنف قبل البيع')),
                  );
                }
              } catch (e) {
                if (dialogContext.mounted) {
                  updateDialog(() => saving = false);
                  ScaffoldMessenger.of(dialogContext).showSnackBar(
                    SnackBar(content: Text('تعذر تعديل التكلفة: $e')),
                  );
                }
              }
            },
            icon: const Icon(Icons.save_outlined),
            label: const Text('حفظ التكلفة'),
          ),
        ],
      ),
    ),
  );
  controller.dispose();
}

Future<DocumentSnapshot<Map<String, dynamic>>?> _createPurchaseProduct(BuildContext context) async {
  final name = TextEditingController();
  final category = TextEditingController();
  final cost = TextEditingController();
  final price = TextEditingController();
  DocumentSnapshot<Map<String, dynamic>>? created;
  await showDialog<void>(context: context, builder: (dialogContext) => AlertDialog(
    title: const Text('إضافة صنف جديد للفاتورة'),
    content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
      TextField(controller: name, autofocus: true, decoration: const InputDecoration(labelText: 'اسم الصنف *')),
      TextField(controller: category, decoration: const InputDecoration(labelText: 'الفئة (اختياري)')),
      TextField(controller: cost, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'سعر شراء الوحدة *')),
      TextField(controller: price, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'سعر البيع')),
    ])),
    actions: [
      TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('إلغاء')),
      FilledButton(onPressed: () async {
        final buy = double.tryParse(cost.text.trim().replaceAll(',', '.'));
        final sell = price.text.trim().isEmpty ? 0.0 : double.tryParse(price.text.trim().replaceAll(',', '.'));
        if (name.text.trim().isEmpty || buy == null || !buy.isFinite || buy < 0 || sell == null || !sell.isFinite || sell < 0) {
          ScaffoldMessenger.of(dialogContext).showSnackBar(const SnackBar(content: Text('اكتب اسم الصنف وسعر شراء صحيحًا')));
          return;
        }
        final ref = db.collection('products').doc();
        try {
          await ref.set({
            'name': name.text.trim(),
            'category': category.text.trim().isEmpty ? 'غير مصنف' : category.text.trim(),
            'price': sell,
            'purchasePrice': buy,
            'active': true,
            'createdAt': FieldValue.serverTimestamp(),
            'updatedAt': FieldValue.serverTimestamp(),
          });
          final snapshot = await ref.get();
          if (snapshot.exists) created = snapshot;
          if (dialogContext.mounted) Navigator.pop(dialogContext);
        } catch (e) {
          if (dialogContext.mounted) ScaffoldMessenger.of(dialogContext).showSnackBar(SnackBar(content: Text('تعذر إضافة الصنف: $e')));
        }
      }, child: const Text('إضافة')),
    ],
  ));
  name.dispose(); category.dispose(); cost.dispose(); price.dispose();
  return created;
}

Future<void> _editPurchaseSellingPrice(
  BuildContext context,
  List<DocumentSnapshot<Map<String, dynamic>>> productDocs,
  List<ScannedLine> lines,
) async {
  final ids = lines.map((line) => line.productId).whereType<String>().toSet();
  final candidates = productDocs.where((product) => ids.contains(product.id)).toList();
  if (candidates.isEmpty) return;
  var selectedId = candidates.first.id;
  final price = TextEditingController(text: '${candidates.first.data()?['price'] ?? ''}');
  var savingPrice = false;
  await showDialog<void>(context: context, builder: (dialogContext) => StatefulBuilder(builder: (c, setLocal) => AlertDialog(
    title: const Text('تعديل سعر البيع'),
    content: Column(mainAxisSize: MainAxisSize.min, children: [
      DropdownButtonFormField<String>(
        initialValue: selectedId,
        isExpanded: true,
        decoration: const InputDecoration(labelText: 'اختر الصنف من الفاتورة'),
        items: [for (final product in candidates) DropdownMenuItem(value: product.id, child: Text('${product.data()?['name'] ?? ''}', overflow: TextOverflow.ellipsis))],
        onChanged: savingPrice ? null : (id) {
          if (id == null) return;
          setLocal(() {
            selectedId = id;
            price.text = '${productDocs.firstWhere((product) => product.id == id).data()?['price'] ?? ''}';
          });
        },
      ),
      TextField(controller: price, enabled: !savingPrice,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: const InputDecoration(labelText: 'سعر البيع الجديد *', suffixText: 'ج.م')),
    ]),
    actions: [
      TextButton(onPressed: savingPrice ? null : () => Navigator.pop(c), child: const Text('إلغاء')),
      FilledButton.icon(onPressed: savingPrice ? null : () async {
        final value = double.tryParse(price.text.trim().replaceAll(',', '.'));
        if (value == null || !value.isFinite || value < 0) {
          ScaffoldMessenger.of(c).showSnackBar(const SnackBar(content: Text('اكتب سعر بيع صحيحًا')));
          return;
        }
        setLocal(() => savingPrice = true);
        try {
          final ref = db.collection('products').doc(selectedId);
          await ref.update({'price': value, 'updatedAt': FieldValue.serverTimestamp()});
          final updated = await ref.get();
          final index = productDocs.indexWhere((product) => product.id == selectedId);
          if (index >= 0 && updated.exists) productDocs[index] = updated;
          if (c.mounted) Navigator.pop(c);
          if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تم تحديث سعر البيع')));
        } catch (e) {
          if (c.mounted) setLocal(() => savingPrice = false);
          if (c.mounted) ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text('تعذر تحديث سعر البيع: $e')));
        }
      }, icon: const Icon(Icons.save_outlined), label: const Text('حفظ')),
    ],
  )));
  price.dispose();
}

Future<void> archiveProduct(BuildContext context, String id, String name) async {
  final yes = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: const Row(children: [
        Icon(Icons.delete_forever, color: Colors.redAccent),
        SizedBox(width: 8),
        Expanded(child: Text('حذف المنتج فعليًا')),
      ]),
      content: Text(
        'سيتم حذف "$name" من المنتجات وتصفير رصيده في كل المخازن.\n\n'
        'الفواتير والحركات القديمة ستظل محفوظة كسجل.',
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('إلغاء')),
        FilledButton.icon(
          style: FilledButton.styleFrom(backgroundColor: Colors.redAccent, foregroundColor: Colors.white),
          onPressed: () => Navigator.pop(c, true),
          icon: const Icon(Icons.delete_forever),
          label: const Text('حذف فعلي'),
        ),
      ],
    ),
  ) ?? false;

  if (!yes || !context.mounted) return;

  final messenger = ScaffoldMessenger.of(context);
  messenger.hideCurrentSnackBar();
  final notice = messenger.showSnackBar(
    const SnackBar(content: Text('جاري حذف المنتج...'), duration: Duration(minutes: 1)),
  );

  try {
    final stockDocs = await db.collection('stock').where('productId', isEqualTo: id).get();

    // Firestore production rules may forbid deleting stock documents.
    // Zero them first so product deletion still works safely.
    for (var i = 0; i < stockDocs.docs.length; i += 400) {
      final batch = db.batch();
      final chunk = stockDocs.docs.skip(i).take(400);
      for (final doc in chunk) {
        batch.update(doc.reference, {'quantity': 0});
      }
      await batch.commit();
    }

    await db.collection('products').doc(id).delete();

    final productCheck = await db.collection('products').doc(id).get();
    final stockCheck = await db.collection('stock').where('productId', isEqualTo: id).get();
    final stockNotZero = stockCheck.docs.any((d) => ((d.data()['quantity'] as num?)?.toInt() ?? 0) != 0);

    if (productCheck.exists || stockNotZero) {
      throw Exception('الحذف لم يكتمل بالكامل');
    }

    notice.close();
    if (context.mounted) {
      messenger.showSnackBar(const SnackBar(content: Text('تم حذف المنتج وتصفير رصيده فعليًا')));
    }
  } catch (e) {
    notice.close();
    if (context.mounted) {
      await showDialog<void>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('تعذر الحذف'),
          content: SelectableText('السبب: $e'),
          actions: [
            FilledButton(onPressed: () => Navigator.pop(c), child: const Text('إغلاق')),
          ],
        ),
      );
    }
  }
}

class PurchaseDiscountDraft {
  double? baseCost;
  double percent = 0;
}

class SaleLine {
  String? productId;
  final quantity = TextEditingController(text: '1');
  final price = TextEditingController();
  // Purchase editing carries its own sale price; leave sale invoices unaffected.
  final sellingPrice = TextEditingController();
  bool sellingPriceEdited = false;
  final discount = PurchaseDiscountDraft();
  SaleLine({this.productId, double? unitPrice}) {
    if (unitPrice != null) price.text = unitPrice.toStringAsFixed(2);
  }
  // A negotiated customer price is the starting sale price, not a discount.
  void setDirectSalePrice(double value) {
    price.text = value.toStringAsFixed(2);
    discount.baseCost = double.tryParse(price.text);
    discount.percent = 0;
  }
  void dispose() { quantity.dispose(); price.dispose(); sellingPrice.dispose(); }
}

InputDecoration _vibInvoiceInput(String label, {IconData? icon}) => InputDecoration(
  labelText: label,
  isDense: true,
  contentPadding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
  prefixIcon: icon == null ? null : Icon(icon, size: 18, color: gold),
  enabledBorder: OutlineInputBorder(
    borderRadius: BorderRadius.circular(10),
    borderSide: const BorderSide(color: Color(0xFF6F5A2A)),
  ),
  focusedBorder: OutlineInputBorder(
    borderRadius: BorderRadius.circular(10),
    borderSide: const BorderSide(color: gold, width: 1.4),
  ),
);

Widget _vibInvoicePanel({required Widget child, EdgeInsetsGeometry padding = const EdgeInsets.all(8)}) => Container(
  width: double.infinity,
  padding: padding,
  decoration: BoxDecoration(
    color: const Color(0xFF0B0B0B),
    borderRadius: BorderRadius.circular(14),
    border: Border.all(color: const Color(0xFF8C6F2A), width: .8),
  ),
  child: child,
);

Widget _vibMoneyRow(String label, String value, {Color? valueColor, bool bold = false}) => Padding(
  padding: const EdgeInsets.symmetric(vertical: 3),
  child: Row(children: [
    Expanded(child: Text(label, style: const TextStyle(fontSize: 13,fontWeight:FontWeight.w700))),
    Text(value, style: TextStyle(color:bold?homeGold:Colors.white, fontWeight: bold ? FontWeight.bold : FontWeight.w700, fontSize: bold ? 17 : 14)),
  ]),
);

Widget _vibInvoiceTableHeader({required String priceLabel}) => Container(
  padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 4),
  decoration: const BoxDecoration(
    color: Color(0xFFD6AC55),
    borderRadius: BorderRadius.vertical(top: Radius.circular(10)),
  ),
  child: Row(children: [
    const SizedBox(width: 26, child: Text('م', textAlign: TextAlign.center, style: TextStyle(color: Colors.black, fontWeight: FontWeight.bold))),
    const Expanded(flex: 5, child: Text('المنتج', textAlign: TextAlign.center, style: TextStyle(color: Colors.black, fontWeight: FontWeight.bold))),
    Expanded(flex: 3, child: Text(priceLabel, textAlign: TextAlign.center, style: const TextStyle(color: Colors.black, fontWeight: FontWeight.bold))),
    const Expanded(flex: 2, child: Text('العدد', textAlign: TextAlign.center, style: TextStyle(color: Colors.black, fontWeight: FontWeight.bold))),
    const Expanded(flex: 3, child: Text('الإجمالي', textAlign: TextAlign.center, style: TextStyle(color: Colors.black, fontWeight: FontWeight.bold))),
    const SizedBox(width: 36, child: Text('حذف', textAlign: TextAlign.center, style: TextStyle(color: Colors.black, fontWeight: FontWeight.bold, fontSize: 11))),
  ]),
);

Future<void> groupedSaleDialog(BuildContext context, {required bool owner, required String branchId, String? initialProductId}) async {
  try {
    await _groupedSaleDialog(context, owner: owner, branchId: branchId, initialProductId: initialProductId);
  } catch (_) {
    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('تعذر تحميل بيانات الفاتورة. راجع الاتصال وصلاحيات الحساب وحاول مرة أخرى.')));
  }
}

Future<void> _groupedSaleDialog(BuildContext context, {required bool owner, required String branchId, String? initialProductId}) async {
  // Invoice serial numbers are allocated in the save transaction; do not block offline entry.
  final productsSnap = await _getInvoiceDataWithCacheFallback(
    // Same collection and activation rule used by manager InventoryAudit.
    db.collection('products').where('active', isEqualTo: true));
  var customersSnap = await _getInvoiceDataWithCacheFallback(db.collection('customers'));
  final addedCustomers = <String, Map<String,dynamic>>{};
  if (!context.mounted) return;

  final products = productsSnap.docs.toList()
    ..sort((a, b) => '${a.data()['name'] ?? ''}'.compareTo('${b.data()['name'] ?? ''}'));
  if (products.isEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('أضف منتجًا أولًا')));
    return;
  }

  QueryDocumentSnapshot<Map<String, dynamic>> productDoc(String id) => products.firstWhere((p) => p.id == id);
  final lines = <SaleLine>[];
  if (initialProductId != null && products.any((p) => p.id == initialProductId)) {
    final data = productDoc(initialProductId).data();
    lines.add(SaleLine(productId: initialProductId, unitPrice: (data['price'] as num?)?.toDouble() ?? 0));
  }

  String customerId = '';
  final customerPrices = <String, ({double price, double? base, DateTime date})>{};
  bool historyLoading = false, historyUnavailable = false;
  void applyCustomerPrice(SaleLine row) {
    final product = productDoc(row.productId!).data();
    final catalog = (product['price'] as num?)?.toDouble() ?? 0;
    final prior = customerPrices[row.productId];
    final updated = product['updatedAt'];
    final price = customerRepeatSalePrice(
      catalogPrice: catalog, currentCost: product['purchasePrice'] as num?,
      lastPrice: prior?.price, lastBasePrice: prior?.base,
      productEditedSinceSale: prior != null &&
        (updated is! Timestamp || updated.toDate().isAfter(prior.date)),
      canEditPrice: owner || salePriceEditable.value,
    );
    if (owner) {
      row.setDirectSalePrice(price);
    } else {
      // Keep employee pricing permissions and catalog-based discount validation unchanged.
      row.price.text = price.toStringAsFixed(2);
      row.discount.baseCost = catalog > 0 && price < catalog ? catalog : null;
      row.discount.percent = catalog > 0 && price < catalog ? (1-price/catalog)*100 : 0;
    }
  }
  bool credit = false;
  bool allowShortage = false;
  bool allowBelowCost = false;
  bool saving = false, checkout = false;
  final paid = TextEditingController(text: owner ? '' : '0');
  final invoiceDiscount = TextEditingController();
  bool discountAsPercent = false;
  double discountAmount(double gross) {
    if (!owner) return 0;
    return managerInvoiceDiscount(gross, invoiceDiscount.text, discountAsPercent);
  }
  final instaPay = TextEditingController(text: '0');
  final vodafoneCash = TextEditingController(text: '0');
  final reason = TextEditingController();
  final note = TextEditingController();
  final draftNumber = owner ? await invoiceDraftNumberPreview('sales') : 'يُخصص لدى المدير';
  final saleRef = db.collection('sales').doc();

  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (outer) => StatefulBuilder(builder: (c, update) {
      double previewTotal = 0;
      for (final row in lines) {
        final q = int.tryParse(row.quantity.text.trim()) ?? 0;
        final p = double.tryParse(row.price.text.trim().replaceAll(',', '.')) ?? 0;
        previewTotal += q * p;
      }
      final grossPreview = previewTotal;
      final previewDiscount = discountAmount(grossPreview);
      if (owner && previewDiscount.isFinite && previewDiscount > 0) {
        previewTotal = ((grossPreview * 100).round() - (previewDiscount * 100).round()) / 100;
      }
      Widget managerDiscountPanel() => _vibInvoicePanel(child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _vibMoneyRow('الإجمالي قبل الخصم', grossPreview.toStringAsFixed(2)),
          Row(children: [
            Expanded(child: ChoiceChip(label: const Text('خصم بالجنيه'), selected: !discountAsPercent,
              onSelected: saving ? null : (_) => update(() {discountAsPercent = false; invoiceDiscount.clear();}))),
            const SizedBox(width: 6),
            Expanded(child: ChoiceChip(label: const Text('خصم %'), selected: discountAsPercent,
              onSelected: saving ? null : (_) => update(() {discountAsPercent = true; invoiceDiscount.clear();}))),
          ]),
          TextField(controller: invoiceDiscount, enabled: !saving,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: _vibInvoiceInput(discountAsPercent ? 'نسبة الخصم %' : 'قيمة الخصم بالجنيه'),
            onChanged: (_) => update(() {})),
          if (!previewDiscount.isFinite) const Text('راجع قيمة الخصم', style: TextStyle(color: homeGold,fontWeight:FontWeight.w700)),
          if (previewDiscount.isFinite) _vibMoneyRow('قيمة الخصم', previewDiscount.toStringAsFixed(2)),
          _vibMoneyRow('الصافي بعد الخصم', previewTotal.toStringAsFixed(2), bold: true),
        ],
      ));
      final selectedCustomer = customerId.isEmpty ? null : addedCustomers[customerId] ?? customersSnap.docs.firstWhere((d) => d.id == customerId).data();

      final previousBalance = (selectedCustomer?['balance'] as num?)?.toDouble() ?? 0;
      final checkoutPaid = credit ? (double.tryParse(paid.text.trim().replaceAll(',', '.')) ?? 0) : previewTotal;
      final instaAmount = double.tryParse(instaPay.text.trim().replaceAll(',', '.')) ?? 0;
      final vodafoneAmount = double.tryParse(vodafoneCash.text.trim().replaceAll(',', '.')) ?? 0;
      final cashAmount = checkoutPaid - instaAmount - vodafoneAmount;
      Future<void> selectCustomerAndPrices(String id) async {
        if (historyLoading || saving || id == customerId) return;
        update(() { historyLoading = true; historyUnavailable = false; });
        final found = <String, ({double price, double? base, DateTime date})>{};
        bool unavailable = false;
        try {
          Query<Map<String,dynamic>> query = db.collection('sales').where('customerId', isEqualTo:id);
          if (!owner) query = query.where('branchId',isEqualTo:branchId);
          final sales = await query.get(const GetOptions(source:Source.server)).timeout(const Duration(seconds:6));
          for (final doc in sales.docs) {
            final data=doc.data(), created=data['createdAt'];
            if (created is! Timestamp || !visibleAfterReset(data) ||
                data['status'] == 'cancelled' || data['status'] == 'returned' ||
                data['status'] != null && data['status'] != 'completed') continue;
            final date=created.toDate();
            final raw=data['items'];
            final items=raw is List ? raw : [data];
            for (final item in items) {
              if (item is! Map) continue;
              final productId=item['productId'], price=item['unitPrice'];
              if (productId is! String || price is! num || !price.isFinite || price < 0) continue;
              if (found[productId] != null && !date.isAfter(found[productId]!.date)) continue;
              final base=item['catalogPriceAtSale'] ?? item['basePrice'];
              found[productId]=(price:price.toDouble(),base:base is num ? base.toDouble() : null,date:date);
            }
          }
        } catch (_) { unavailable = true; }
        if (!c.mounted) return;
        update(() {
          customerId=id;
          customerPrices..clear()..addAll(found);
          historyLoading=false; historyUnavailable=unavailable;
          for(final row in lines) { applyCustomerPrice(row); }
        });
      }
      Future<void> editSelected(SaleLine row, {bool adding=false}) async {
        final product=productDoc(row.productId!).data();
        final result=await showInvoiceLineEditor(c,name:'${product['name'] ?? ''}',price:row.price,quantity:row.quantity,
          discount:row.discount,priceEditable:owner || salePriceEditable.value,allowDelete:!adding,saleScreen:true,
          unitCost:product['purchasePrice'] as num?,stockStream:invoiceMainStock(row.productId!),
          salePriceLevels:owner ? catalogPriceLevels(product) : const []);
        if(!c.mounted) {if(adding) row.dispose();return;}
        if(result==InvoiceLineEditAction.apply) update(() {if(adding) lines.add(row);});
        else if(result==InvoiceLineEditAction.delete) {update(()=>lines.remove(row));row.dispose();}
        else if(adding) row.dispose();
      }
      void addSelected(String id) async {
        if (saving || historyLoading || lines.length >= 50 || lines.any((row) => row.productId == id)) return;
        if (owner) FocusScope.of(c).unfocus();
        final row=SaleLine(productId:id);
        applyCustomerPrice(row);
        await editSelected(row,adding:true);
      }
      return SalesInvoiceExitGuard(
        saving:saving,
        child:InvoiceEditorFrame(
        title: checkout ? 'حفظ فاتورة المبيعات' : 'فاتورة مبيعات',checkout:checkout,total:previewTotal,
        tableMode:true,luxury:owner,invoiceNumber:draftNumber,itemCount:lines.length,
        quantityCount:lines.fold<int>(0,(sum,row)=>sum+(int.tryParse(row.quantity.text) ?? 0)),
        headerAction:IgnorePointer(ignoring:saving,child:ChatShortcut(owner:owner)),
        entryStatus:Column(mainAxisSize:MainAxisSize.min,children:[
          if (owner && !checkout) OutlinedButton.icon(icon:const Icon(Icons.person_search),
            style:OutlinedButton.styleFrom(foregroundColor:gold,side:const BorderSide(color:gold)),
            label:Text(customerId.isEmpty ? 'اختيار العميل وأسعاره السابقة' : '${selectedCustomer?['name'] ?? ''}'),
            onPressed:saving || historyLoading ? null : () async {
              final id=await selectRegisteredCustomer(c);
              if(id==null || !c.mounted)return;
              final refreshed=await _getInvoiceDataWithCacheFallback(db.collection('customers'));
              if(!c.mounted)return;
              customersSnap=refreshed;
              await selectCustomerAndPrices(id);
            }),
          if (historyLoading) const LinearProgressIndicator(),
          if (historyUnavailable) const Text('تعذر قراءة آخر أسعار العميل — استُخدمت أسعار القائمة الحالية',style:TextStyle(color:homeGold,fontWeight:FontWeight.w700)),
          if (!owner && productsSnap.metadata.isFromCache)
            const Padding(padding:EdgeInsets.symmetric(horizontal:6,vertical:3),
              child:Text('تنبيه: الأصناف من ذاكرة الجهاز، وقد تنقص أصناف جرد المدير. اتصل بالإنترنت وأعد فتح الفاتورة لتحديثها.',
                style:TextStyle(color:homeGold,fontSize:11,fontWeight:FontWeight.w700))),
          if (!owner) EmployeeSaleEntryBalanceStrip(
            customerName:'${selectedCustomer?['name'] ?? ''}',
            previousBalance:selectedCustomer == null ? null : previousBalance,
            invoiceTotal:previewTotal,itemCount:lines.length,
            onChooseCustomer:() async {
              if(saving || historyLoading)return;
              final id=await selectRegisteredCustomer(c);
              if(id==null||!c.mounted)return;
              final refreshed=await _getInvoiceDataWithCacheFallback(db.collection('customers'));
              if(c.mounted){customersSnap=refreshed;await selectCustomerAndPrices(id);}
            },
          ),
        ]),
        toolbar:InvoiceProductsBar(inlineSearch:true,saleScreen:true,
          productCodes:{for(final product in products) product.id:catalogProductCodes(product.data())},
          unitCosts:{for(final product in products) product.id:product.data()['purchasePrice'] as num?},stockStreamFor:invoiceMainStock,
          products:[for(final product in products) if(!lines.any((row)=>row.productId == product.id))
            (id:product.id,name:'${product.data()['name'] ?? ''}')],
          enabled:!saving && !historyLoading && lines.length < 50,onSelect:addSelected,
          onSearch:() async {
            final id=await selectSaleProduct(c,products,lines.map((row)=>row.productId).whereType<String>().toSet());
            if(id != null && c.mounted) addSelected(id);
          },
        ),
        body:checkout ? ListView(children:[
          if(!owner && lines.length > 4) const Padding(padding:EdgeInsets.all(8),child:Text('أكثر من ٤ بنود: تُرسل للمدير، ولا تخصم المخزون أو تسجل الحسابات حتى الاعتماد.')),
          if(!owner) EmployeeSaleCheckoutSummary(
            items:[for(final row in lines)
              (name:'${productDoc(row.productId!).data()['name'] ?? ''}',
               quantity:int.tryParse(row.quantity.text) ?? 0,
               unitPrice:double.tryParse(row.price.text.trim().replaceAll(',','.')) ?? 0)],
            customerName:'${selectedCustomer?['name'] ?? ''}',
            previousBalance:previousBalance,total:previewTotal,paid:checkoutPaid),
          if(owner) managerDiscountPanel(),
          if(owner) ManagerSaleSettlementPanel(total:previewTotal,previousBalance:previousBalance,
            paid:paid,enabled:!saving,onChanged:()=>update(() {}))
          else PurchaseSettlementPanel(total:previewTotal,previousBalance:previousBalance,credit:credit,
            paid:paid,enabled:!saving,partyLabel:'العميل',salesMode:true,
            onModeChanged:(value)=>update(() => credit=value),onChanged:()=>update(() {})),
          if(!owner) _employeeTenderPanel(instaPay:instaPay,vodafoneCash:vodafoneCash,
            cashAmount:cashAmount,enabled:!saving,onChanged:()=>update(() {})),
          OutlinedButton.icon(icon:const Icon(Icons.person_search),
            label:Text(customerId.isEmpty ? 'اسم العميل — اختيار عميل' : '${selectedCustomer?['name'] ?? ''}',softWrap:true),
            onPressed:saving || historyLoading ? null : () async {
              final id=await selectRegisteredCustomer(c);
              if(id == null || !c.mounted) return;
              final refreshed=await _getInvoiceDataWithCacheFallback(db.collection('customers'));
              if(c.mounted){customersSnap=refreshed;await selectCustomerAndPrices(id);}
            }),
          if(owner) FilledButton.icon(icon:const Icon(Icons.person_add_alt_1),
            label:const Text('إضافة عميل'),onPressed:saving ? null : () async {
              final result=await createInvoiceParty(c,'customers',false);
              if(result != null && c.mounted) {
                addedCustomers[result.id]=result.data;
                await selectCustomerAndPrices(result.id);
              }
            }),
          const SizedBox(height:10),

          if(owner) TextField(controller:note,enabled:!saving,maxLength:1000,decoration:_vibInvoiceInput('ملاحظة الفاتورة')),
          if(owner) ExpansionTile(title:const Text('صلاحيات المدير',style:TextStyle(fontSize:13,fontWeight:FontWeight.w700)),children:[
            SwitchListTile(dense:true,title:const Text('السماح بالبيع رغم نقص الكمية'),value:allowShortage,onChanged:saving ? null : (v)=>update(()=>allowShortage=v)),
            const ListTile(dense:true,leading:Icon(Icons.lock_outline,color:Colors.redAccent),title:Text('البيع بأقل من التكلفة ممنوع للمدير والموظف حتى مع الخصم')),
            if(allowShortage || allowBelowCost) TextField(controller:reason,enabled:!saving,decoration:_vibInvoiceInput('سبب الاستثناء (إلزامي)')),
          ]),
        ]) : lines.isEmpty ? const Center(child:Text('اختر صنفًا من البحث أو القائمة')) : ListView(keyboardDismissBehavior:ScrollViewKeyboardDismissBehavior.onDrag,children:[
          for(var i=0;i<lines.length;i++) Column(
            key:ObjectKey(lines[i]),crossAxisAlignment:CrossAxisAlignment.stretch,children:[
              InvoiceCompactTableLine(
                luxury:owner,number:i+1,name:'${productDoc(lines[i].productId!).data()['name'] ?? ''}',
                price:lines[i].price,quantity:lines[i].quantity,
                onEdit:saving || historyLoading ? null : ()=>editSelected(lines[i]),
                onDelete:saving ? null : () => update(() { final removed=lines.removeAt(i); removed.dispose(); }),
              ),
              if(customerPrices[lines[i].productId] != null) Padding(
                padding:const EdgeInsets.symmetric(horizontal:12,vertical:3),
                child:Text('آخر سعر للعميل: ${customerPrices[lines[i].productId]!.price.toStringAsFixed(2)} ج.م • ${DateFormat('dd/MM/yyyy').format(customerPrices[lines[i].productId]!.date)}',
                  style:const TextStyle(color:homeGold,fontSize:12,fontWeight:FontWeight.w700))),
              if(!owner) StreamBuilder<int?>(
                stream:invoiceMainStock(lines[i].productId!),
                builder:(context,available) => Container(
                  padding:const EdgeInsets.fromLTRB(12,3,12,5),
                  color:const Color(0xFF151515),
                  child:Text('رصيد الصنف بالمخزون الرئيسي: ${available.hasError ? 'تعذر قراءة الرصيد — افتح المنتجات للتأكد من الاتصال' : !available.hasData ? 'جارٍ التحميل' : available.data}',
                    style:TextStyle(fontSize:12,fontWeight:FontWeight.bold,
                      color:available.hasError?homeGold:Colors.white)),
                ),
              ),
            ],
          ),
        ]),
        actions: [
          if(owner && !checkout && MediaQuery.viewInsetsOf(c).bottom==0) TextButton.icon(icon:const Icon(Icons.edit_note),label:const Text('تعديل فاتورة مبيعات'),
            onPressed:saving ? null : () => editSaleByNumber(c)),
          TextButton(onPressed:saving ? null : () {if(checkout) {update(()=>checkout=false);} else {requestSalesInvoiceExit(c, saving:saving);}},child:Text(checkout ? 'رجوع للبنود' : 'إلغاء')),
          FilledButton(onPressed: saving || historyLoading ? null : () async {
            FocusScope.of(c).unfocus();
            if (lines.isEmpty) {
              await showInvoiceSaveProblem(c, 'أضف منتجًا واحدًا على الأقل قبل حفظ الفاتورة');
              return;
            }
            if (!checkout) {update(() => checkout=true);return;}
            final entries = <SaleEntry>[];
            double total = 0;

            for (final row in lines) {
              final id = row.productId;
              final qty = int.tryParse(row.quantity.text.trim());
              final price = double.tryParse(row.price.text.trim().replaceAll(',', '.'));
              if (id == null || qty == null || qty <= 0 || price == null || !price.isFinite || price < 0 || entries.any((e) => e.id == id)) {
                await showInvoiceSaveProblem(c, 'راجع البنود: المنتج والكمية والسعر، ولا تكرر نفس المنتج');
                return;
              }
              final p = productDoc(id).data();
              final cost = (p['purchasePrice'] as num?)?.toDouble();
              final costError = belowCostSaleMessage(
                productName:'${p['name'] ?? id}',unitPrice:price,unitCost:cost);
              if (costError != null) {
                await showInvoiceSaveProblem(c,costError);
                return;
              }
              entries.add((id: id, name: '${p['name'] ?? ''}', qty: qty, price:price,cost:cost,discount:row.discount.percent,basePrice:row.discount.baseCost ?? price));
              total += qty * price;
            }

            final grossTotal = total;
            final appliedDiscount = discountAmount(grossTotal);
            if (!appliedDiscount.isFinite) {
              await showInvoiceSaveProblem(c, 'راجع قيمة الخصم: لا يجوز أن تزيد عن إجمالي الفاتورة');
              return;
            }
            // Allocate the invoice-wide discount into net line prices for
            // the existing stock, debt, cash and profit transaction.
            if (owner && appliedDiscount > 0 && grossTotal > 0) {
              final netCents = managerNetLineCents(
                entries.map((e) => e.qty * e.price).toList(), appliedDiscount);
              for (var i = 0; i < entries.length; i++) {
                final e = entries[i];
                final netPrice = netCents[i] / 100 / e.qty;
                final costError = belowCostSaleMessage(productName:e.name, unitPrice:netPrice, unitCost:e.cost);
                if (costError != null) {
                  await showInvoiceSaveProblem(c, costError);
                  return;
                }
                final combinedDiscount = e.basePrice > 0 ?
                  ((1 - netPrice / e.basePrice) * 100).clamp(0, 100).toDouble() : 0.0;
                entries[i] = (id:e.id,name:e.name,qty:e.qty,price:netPrice,cost:e.cost,
                  discount:combinedDiscount,basePrice:e.basePrice);
              }
              total = entries.fold<double>(0, (sum, e) => sum + e.qty * e.price);
            }
            final discountNote = appliedDiscount > 0
              ? 'خصم إجمالي: ${appliedDiscount.toStringAsFixed(2)} ج.م — قبل الخصم: ${grossTotal.toStringAsFixed(2)} ج.م'
              : '';
            final savedNote = [note.text.trim(), discountNote].where((v)=>v.isNotEmpty).join('\n');
            final payment = owner ? managerInvoicePayment(total, true, paid.text) :
                (credit ? (double.tryParse(paid.text.trim().replaceAll(',', '.')) ?? -1) : total);
            if (!payment.isFinite || payment < 0 || payment > total) {
              await showInvoiceSaveProblem(c, 'قيمة المدفوع غير صحيحة');
              return;
            }
            if (owner) credit = payment < total;
            final nonCashPaid = owner ? 0.0 :
              (double.tryParse(instaPay.text.trim().replaceAll(',', '.')) ?? -1) +
              (double.tryParse(vodafoneCash.text.trim().replaceAll(',', '.')) ?? -1);
            if(!nonCashPaid.isFinite || nonCashPaid < 0 || nonCashPaid-payment > 0.005) {
              await showInvoiceSaveProblem(c, 'مجموع إنستا باي وفودافون كاش لا يمكن أن يزيد عن المدفوع');
              return;
            }
            final paymentBreakdown=normalizeSalePaymentBreakdown(owner ? {'cash':payment} : {
              'cash':payment-nonCashPaid,
              'instapay':double.tryParse(instaPay.text.trim().replaceAll(',', '.')) ?? 0,
              'vodafoneCash':double.tryParse(vodafoneCash.text.trim().replaceAll(',', '.')) ?? 0,
            },payment);
            final due = total - payment;
            if ((!owner || credit || due > 0) && customerId.isEmpty) {
              await showInvoiceSaveProblem(c, 'اختر عميلًا مسجلًا لربط الفاتورة ورصيد المديونية بحسابه');
              return;
            }
            if ((allowShortage || allowBelowCost) && reason.text.trim().isEmpty) {
              await showInvoiceSaveProblem(c, 'اكتب سبب الاستثناء');
              return;
            }

            update(() => saving = true);
            try {
              if (!owner && entries.length > 4) {
                await submitPendingSale(saleRef.id, entries, customerId, credit, payment, total,
                    paymentBreakdown:paymentBreakdown)
                    .timeout(const Duration(seconds:8));
                if (c.mounted) Navigator.pop(c);
                if (context.mounted) await showDialog<void>(context:context,builder:(dialog)=>AlertDialog(
                  title:const Text('تم إرسال الفاتورة للمدير'),
                  content:const Text('في انتظار الاعتماد. لم يتم خصم المخزون أو تسجيل الحسابات بعد. تابع الحالة من الرئيسية ← فواتيري المعلقة ومتابعة الاعتماد.'),
                  actions:[TextButton(onPressed:()=>Navigator.pop(dialog),child:const Text('تم'))]));
                return;
              }
              Map<String,dynamic> savedInvoice;
              try {
                // Check the server once before starting a transaction. Offline transactions
                // can otherwise wait indefinitely; use the durable local queue instead.
                if (owner) {
                  await db.collection('users').doc(FirebaseAuth.instance.currentUser!.uid)
                    .get(const GetOptions(source: Source.server))
                    .timeout(const Duration(seconds: 4));
                }
                final commit=commitGroupedSale(owner:owner,branchId:branchId,entries:entries,
                  total:total,payment:payment,paymentBreakdown:paymentBreakdown,credit:credit,customerId:customerId,saleRef:saleRef,
                  invoiceNote:savedNote,allowShortage:allowShortage,allowBelowCost:allowBelowCost,overrideReason:reason.text.trim());
                savedInvoice=await commit.timeout(Duration(seconds: owner ? 12 : 8));
              } catch(e) {
                if(!owner||(!isTemporaryFirestoreOffline(e) && !isFirestoreQuotaExhausted(e))) rethrow;
                final localInvoice=await submitManagerOfflineSale(id:saleRef.id,branchId:branchId,entries:entries,customerId:customerId,
                  credit:credit,paid:payment,total:total,note:savedNote,allowShortage:allowShortage,
                  allowBelowCost:allowBelowCost,overrideReason:reason.text.trim());
                if(c.mounted)Navigator.pop(c);
                if(context.mounted)await showLocalSaleOutputActions(context,saleRef.id,localInvoice);
                return;
              }

              if (c.mounted) Navigator.pop(c);
              if (context.mounted) await showInvoiceSavedActions(context, 'sales', saleRef.id, savedInvoice);
            } catch (e) {
              if(!owner && shouldQueueEmployeeSaleFailure(e)) {
                await EmployeeOfflineSaleSync.instance.enqueue(id:saleRef.id,branchId:branchId,
                  entries:entries,customerId:customerId,credit:credit,paid:payment,total:total,
                  paymentBreakdown:paymentBreakdown);
                if(c.mounted)Navigator.pop(c);
                if(context.mounted)await showInvoiceSaveProblem(context,
                  isFirestoreQuotaExhausted(e)
                    ? 'حُفظت الفاتورة على جهاز الموظف فقط لأن Firebase رفض الحفظ (resource-exhausted). لم تصل للمدير ولم يُخصم المخزون أو تُسجل مديونية أو تحصيل. احتفظ بها في قائمة المزامنة، وراجع حصة Firebase، ثم أعد المحاولة بعد عودة الخدمة.'
                    : 'حُفظت الفاتورة على جهاز الموظف فقط. لم تصل للمدير ولم يُخصم المخزون أو تُسجل حسابات. يمكن مزامنتها بعد رجوع الإنترنت.',
                  title:'فاتورة محلية — لم تُرحّل بعد',button:'تمام',success:true);
                return;
              }
              if (c.mounted) {
                update(() => saving = false);
                final message = invoiceSaveFailureMessage(e);
                await showInvoiceSaveProblem(c, message);
              }
            }
          }, child:saving ? const InvoiceSaveButtonLabel(saving:true) : Text(checkout ? (!owner && lines.length > 4 ? 'إرسال للمدير' : 'تأكيد الحفظ') : (!owner && lines.length > 4 ? 'مراجعة وإرسال' : owner ? 'متابعة الحفظ' : 'حفظ الفاتورة'))),
        ],
        ),
      );
    }),
  );

  for (final row in lines) { row.dispose(); }
  paid.dispose();
  invoiceDiscount.dispose();
  instaPay.dispose();
  vodafoneCash.dispose();
  reason.dispose(); note.dispose();
}

Future<void> saleDialog(BuildContext context, String productId, Map<String, dynamic> product, String uid, String branchId, {bool owner = false}) async {
  await groupedSaleDialog(context, owner: owner, branchId: branchId, initialProductId: productId);
}

Widget _employeeTenderPanel({required TextEditingController instaPay,required TextEditingController vodafoneCash,
  required double cashAmount,required bool enabled,required VoidCallback onChanged}) {
  Widget amountField(String label,TextEditingController controller) => TextField(
    controller:controller,enabled:enabled,keyboardType:const TextInputType.numberWithOptions(decimal:true),
    decoration:InputDecoration(labelText:label,suffixText:'ج.م',isDense:true),onChanged:(_)=>onChanged());
  return _vibInvoicePanel(child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    const Text('توزيع المبلغ المحصّل',style:TextStyle(color:homeGold,fontWeight:FontWeight.bold)),
    const Text('اكتب التحويلات، والباقي يتحسب نقدي مع الموظف.',style:TextStyle(fontSize:12,color:Colors.white,fontWeight:FontWeight.w700)),
    amountField('إنستا باي',instaPay),amountField('فودافون كاش',vodafoneCash),
    Padding(padding:const EdgeInsets.only(top:6),child:Text('النقدي مع الموظف: ${cashAmount.toStringAsFixed(2)} ج.م',
      style:TextStyle(color:cashAmount < -0.005 ? homeGold : homeGold,fontWeight:FontWeight.bold))),
  ]));
}


class Sales extends StatefulWidget {
  final bool owner;
  final String branchId;
  const Sales({super.key, required this.owner, required this.branchId});
  @override
  State<Sales> createState() => _SalesState();
}
class _SalesState extends State<Sales> {
  final Map<String, Future<Map<String,dynamic>?>> _sellerProfiles = {};
  Future<Map<String,dynamic>?> _sellerProfile(String id) => _sellerProfiles.putIfAbsent(
    id, () async => (await db.collection('users').doc(id).get()).data());
  Widget _sellerLabel(Map<String,dynamic> sale) {
    final savedName='${sale['employeeName'] ?? sale['actorName'] ?? ''}'.trim();
    final savedPhone='${sale['employeePhone'] ?? sale['actorPhone'] ?? ''}'.trim();
    Widget label(String name,String phone) => Padding(padding:const EdgeInsets.only(top:2),child:Text(
      'الموظف: ${name.isEmpty ? 'غير مسجل' : name}${phone.isEmpty ? '' : ' • $phone'}',
      maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:12,color:Colors.white,fontWeight:FontWeight.w700)));
    if(savedName.isNotEmpty && savedPhone.isNotEmpty) return label(savedName,savedPhone);
    final employeeId='${sale['employeeId'] ?? sale['actorId'] ?? ''}'.trim();
    final canReadSellerProfile=owner || employeeId==FirebaseAuth.instance.currentUser?.uid;
    if(!canReadSellerProfile || employeeId.isEmpty) {
      return savedName.isEmpty && savedPhone.isEmpty ? const SizedBox.shrink() : label(savedName,savedPhone);
    }
    return FutureBuilder<Map<String,dynamic>?>(future:_sellerProfile(employeeId),builder:(context,snapshot){
      final profile=snapshot.data;
      final name=savedName.isNotEmpty ? savedName : '${profile?['name'] ?? ''}'.trim();
      final phone=savedPhone.isNotEmpty ? savedPhone : '${profile?['phone'] ?? ''}'.trim();
      if(name.isEmpty && phone.isEmpty) return const SizedBox.shrink();
      return label(name,phone);
    });
  }
  // Reading the sales list must not scan and assign numbers to all old invoices.
  // New invoice numbers continue to be reserved atomically when saved.
  @override void initState(){super.initState();}
  DateTime selectedFrom = DateTime.now();
  DateTime selectedTo = DateTime.now();
  bool get owner => widget.owner;
  String get branchId => widget.branchId;
  @override
  Widget build(BuildContext context) => StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
    stream: (owner ? db.collection('sales') : db.collection('sales').where('branchId', isEqualTo: branchId)).snapshots(),
    builder: (context, snap) {
    if (snap.hasError) return const Center(child: Text('تعذر عرض المبيعات'));
    if (!snap.hasData) return const Center(child: CircularProgressIndicator());
    final rows = snap.data!.docs
        .where((d) {
          final date = (d.data()['createdAt'] as Timestamp?)?.toDate();
          return visibleAfterReset(d.data()) && d.data()['status'] != 'cancelled' &&
            (owner || d.data()['branchId'] == branchId) &&
            date != null && !date.isBefore(movementReportBoundary(selectedFrom)) && date.isBefore(movementReportBoundary(selectedTo,next:true));
        })
        .toList()
      ..sort((a,b) => ((b.data()['createdAt'] as Timestamp?)?.millisecondsSinceEpoch ?? 0).compareTo((a.data()['createdAt'] as Timestamp?)?.millisecondsSinceEpoch ?? 0));
    return Column(children: [
      // Keep invoice actions focused on the invoice; receipt and approval
      // shortcuts are available separately on the home dashboard.
      Padding(padding: const EdgeInsets.fromLTRB(8, 3, 8, 2),
        child: SizedBox(width: double.infinity, child: FilledButton.icon(
          style: FilledButton.styleFrom(
            visualDensity: VisualDensity.compact,
            minimumSize: const Size(0, 36)),
          icon: const Icon(Icons.add_shopping_cart, size: 17),
          label: const Text('فاتورة جديدة'),
          onPressed: () => newSaleDialog(context, owner, branchId)))),
      if(!owner) const EmployeeOfflineSaleNotice(),
      MovementPeriodControls(key:ValueKey('${selectedFrom.toIso8601String()}-${selectedTo.toIso8601String()}'),from:selectedFrom,to:selectedTo,enabled:true,compact:true,onConfirm:(from,to)=>setState(() {selectedFrom=from;selectedTo=to;})),
      if (owner) Padding(padding: const EdgeInsets.fromLTRB(10, 0, 10, 2),
        child: Row(children: [
          Expanded(child: FilledButton.icon(
            style: FilledButton.styleFrom(visualDensity: VisualDensity.compact,
              minimumSize: const Size(0, 36), padding: const EdgeInsets.symmetric(horizontal: 6)),
            icon: const Icon(Icons.person_search, size: 18),
            label: const Text('تقرير مسحوبات عميل', maxLines: 1, overflow: TextOverflow.ellipsis),
            onPressed: () => openVibReport(context, 'تقرير مسحوبات عميل', const CustomerSalesReportPage()))),
          const SizedBox(width: 5),
          Expanded(child: OutlinedButton.icon(
            style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact,
              minimumSize: const Size(0, 36), padding: const EdgeInsets.symmetric(horizontal: 4)),
            icon: const Icon(Icons.inventory_2_outlined, size: 17),
            label: const Text('حركة صنف', maxLines: 1, overflow: TextOverflow.ellipsis),
            onPressed: () => openVibReport(context, 'حركة صنف - المبيعات',
              const ProductInvoiceMovementPage(type: 'sales')))),
          const SizedBox(width: 5),
          PopupMenuButton<String>(
            tooltip: 'تقارير وتعديل',
            icon: const Icon(Icons.more_horiz, color: gold),
            onSelected: (value) {
              if (value == 'report') {
                openVibReport(context, 'تقرير حركة المبيعات', const InvoiceMovementReportPage(type: 'sales'));
              } else if (value == 'edit') {
                editSaleByNumber(context);
              }
            },
            itemBuilder: (context) => const [
              PopupMenuItem(value: 'report', child: Text('تقرير حركة المبيعات')),
              PopupMenuItem(value: 'edit', child: Text('تعديل فاتورة')),
            ],
          ),
        ])),
      Padding(padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 3),
        child: Text('الفواتير: ${rows.length} • الإجمالي: ${movementReportMoney(rows.fold<int>(0,(sum,row){final value=row.data()['total'];return value is num && value.isFinite ? sum+(value*100).round() : sum;}))}',
          maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center,
          style: const TextStyle(color: homeGold, fontSize: 12, fontWeight: FontWeight.bold))),
      Expanded(child: rows.isEmpty ? const Center(child: Text('لا توجد فواتير في هذا التاريخ')) : ListView(children: rows.map((d) {
        final sale = d.data();
        final paymentText = sale.containsKey('paid') ? ' • مدفوع ${vibVoucherMoney(sale['paid'])} • باقي ${vibVoucherMoney(sale['due'])}' : '';
        return Card(child: ListTile(
          leading: const Icon(Icons.receipt_long_outlined, color: gold),
          title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${sale['customerName'] ?? ''}'.trim().isEmpty ? 'بدون عميل مسجل' : '${sale['customerName']}',
              style: TextStyle(color:owner ? homeGold : homeGold,fontWeight:FontWeight.bold,fontSize:16)),
            Text('رقم الفاتورة: ${invoiceDisplayNumber('sales',d.id,sale)}'),
          ]),
          subtitle: Column(crossAxisAlignment:CrossAxisAlignment.start,mainAxisSize:MainAxisSize.min,children:[
            Text('فرع: ${sale['branchId']} • ${formatDate(sale['createdAt'])}$paymentText${sale['status'] == 'cancelled' ? ' • ملغاة بالخطأ' : sale['status'] == 'returned' ? ' • مرتجعة بالكامل' : ((sale['partialReturnTotal'] as num?) ?? 0) > 0 ? ' • مرتجع جزئي ${vibVoucherMoney(sale['partialReturnTotal'])} ج.م' : ''}'),
            _sellerLabel(sale),
          ]),
          trailing: SizedBox(width: 94, child: Column(
            mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text('${vibVoucherMoney(sale['total'])} ج.م', maxLines: 1, overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: homeGold, fontWeight: FontWeight.bold, fontSize: 12)),
            if (owner && saleInvoiceCanBeCancelled(sale))
              SizedBox(height: 30, child: TextButton.icon(
                key: ValueKey('delete-sales-invoice-${d.id}'),
                style: TextButton.styleFrom(foregroundColor: Colors.redAccent,
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  visualDensity: VisualDensity.compact),
                onPressed: () => confirmSalesInvoiceCancellation(context,d.id),
                icon: const Icon(Icons.delete_outline, size: 15),
                label: const Text('مسح', style: TextStyle(fontSize: 12,fontWeight:FontWeight.w700)),
              )),
          ])),
          onTap: () => showInvoiceOverview(context, 'sales', d.id, initialData: sale),
        ));
      }).toList())),
    ]);
  });
}

Future<void> newSaleDialog(BuildContext context, bool owner, String branchId) async {
  await groupedSaleDialog(context, owner: owner, branchId: owner ? 'main' : branchId);
}


String vibStaffDisplayName(Map<String,dynamic> data) {
  final name='${data['name']??''}'.trim(),phone='${data['phone']??''}'.trim();
  if(name.isEmpty||name==phone||RegExp(r'^\+?[0-9]{7,15}$').hasMatch(name)) {
    return data['role']=='owner'?'المدير':'اسم غير مسجل';
  }
  return name;
}
String vibStaffDisplayPhone(Map<String,dynamic> data) {
  final phone='${data['phone']??''}'.trim(),name='${data['name']??''}'.trim();
  if(phone.isNotEmpty)return phone;
  return RegExp(r'^\+?[0-9]{7,15}$').hasMatch(name)?name:'رقم غير مسجل';
}
class Branches extends StatelessWidget {
  const Branches({super.key});
  @override Widget build(BuildContext context)=>StreamBuilder<QuerySnapshot<Map<String,dynamic>>>(
    stream:db.collection('branches').snapshots(),builder:(context,snap){
      if(snap.hasError)return const Center(child:Text('تعذر تحميل الفروع'));
      if(!snap.hasData)return const Center(child:CircularProgressIndicator());
      return StreamBuilder<QuerySnapshot<Map<String,dynamic>>>(stream:db.collection('users').snapshots(),builder:(context,users){
        if(users.hasError)return const Center(child:Text('تعذر تحميل الموظفين'));
        if(!users.hasData)return const Center(child:CircularProgressIndicator());
        return Column(children:[
          Padding(padding:const EdgeInsets.symmetric(horizontal:10,vertical:4),child:FilledButton.icon(
            onPressed:()=>branchDialog(context),icon:const Icon(Icons.add,size:18),label:const Text('فرع جديد',style:TextStyle(fontSize:13)))),
          Expanded(child:ListView.builder(itemCount:snap.data!.docs.length,itemBuilder:(context,i){
            final branch=snap.data!.docs[i];
            final employees=users.data!.docs.where((u)=>u.data()['branchId']==branch.id&&u.data()['role']=='employee').toList();
            return Card(margin:const EdgeInsets.symmetric(horizontal:10,vertical:4),child:Padding(
              padding:const EdgeInsets.all(10),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
                Row(children:[
                  Expanded(child:Text(branch.id=='main'?'المخزون الرئيسي':'${branch.data()['name']??'فرع غير مسمى'}',
                    style:const TextStyle(color:homeGold,fontSize:16,fontWeight:FontWeight.w900))),
                  if(branch.id!='main')IconButton(tooltip:'نقل مخزون للفرع',icon:homeGoldIcon(Icons.inventory),onPressed:()=>stockDialog(context,branch.id)),
                ]),
                if(employees.isEmpty)const Text('لا يوجد موظف مخصص',style:TextStyle(color:Colors.white,fontSize:12)),
                for(final u in employees) ListTile(contentPadding:EdgeInsets.zero,dense:true,
                  title:Text(vibStaffDisplayName(u.data()),style:const TextStyle(color:Colors.white,fontSize:14,fontWeight:FontWeight.w900)),
                  subtitle:Text(vibStaffDisplayPhone(u.data()),textDirection:TextDirection.ltr,textAlign:TextAlign.right,
                    style:const TextStyle(color:Colors.white,fontSize:12,fontWeight:FontWeight.w800)),
                  trailing:IconButton(tooltip:'صلاحيات الموظف',icon:homeGoldIcon(Icons.manage_accounts),onPressed:()=>assignEmployee(context,u.id,u.data()))),
              ])));
          })),
        ]);
      });
    });
}
Future<void> branchDialog(BuildContext context) async {
  final name = TextEditingController();
  await showDialog<void>(context: context, builder: (c) => AlertDialog(title: const Text('فرع جديد'), content: TextField(controller: name, decoration: const InputDecoration(labelText: 'اسم الفرع')), actions: [FilledButton(onPressed: () async { if (name.text.trim().isEmpty) return; await db.collection('branches').add({'name': name.text.trim(), 'active': true}); if (c.mounted) Navigator.pop(c); }, child: const Text('حفظ'))]));
}
Future<void> stockDialog(BuildContext context, String branchId) async {
  final id = TextEditingController(), qty = TextEditingController();
  await showDialog<void>(context: context, builder: (c) => AlertDialog(title: const Text('نقل من المخزون الرئيسي'), content: Column(mainAxisSize: MainAxisSize.min, children: [TextField(controller: id, decoration: const InputDecoration(labelText: 'رمز المنتج')), TextField(controller: qty, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'الكمية'))]), actions: [FilledButton(onPressed: () async {
    final q = int.tryParse(qty.text), p = id.text.trim(); if (q == null || q <= 0 || p.isEmpty) return;
    if (branchId == 'main') { ScaffoldMessenger.of(c).showSnackBar(const SnackBar(content: Text('اختر فرعًا مختلفًا عن المخزون الرئيسي'))); return; }
    try { await db.runTransaction((tx) async {
      final mainRef = db.collection('stock').doc('main_$p'), branchRef = db.collection('stock').doc('${branchId}_$p');
      final main = await tx.get(mainRef), branch = await tx.get(branchRef), product = await tx.get(db.collection('products').doc(p));
      if (!product.exists || product.data()?['active'] != true) throw Exception('الصنف غير موجود أو غير نشط');
      final available = (main.data()?['quantity'] as num?)?.toInt() ?? 0;
      if (available < q) throw Exception('المخزون الرئيسي غير كافٍ');
      tx.set(mainRef, {'branchId': 'main', 'productId': p, 'quantity': available - q});
      tx.set(branchRef, {'branchId': branchId, 'productId': p, 'quantity': ((branch.data()?['quantity'] as num?)?.toInt() ?? 0) + q});
      final transferId = db.collection('stockMovements').doc().id;
      tx.set(db.collection('stockMovements').doc(), {'productId': p, 'productName': product.data()?['name'] ?? p, 'branchId': 'main', 'kind': 'transfer_out', 'quantity': -q, 'balanceAfter': available - q, 'referenceId': transferId, 'actorId': FirebaseAuth.instance.currentUser!.uid, 'createdAt': FieldValue.serverTimestamp()});
      tx.set(db.collection('stockMovements').doc(), {'productId': p, 'productName': product.data()?['name'] ?? p, 'branchId': branchId, 'kind': 'transfer_in', 'quantity': q, 'balanceAfter': ((branch.data()?['quantity'] as num?)?.toInt() ?? 0) + q, 'referenceId': transferId, 'actorId': FirebaseAuth.instance.currentUser!.uid, 'createdAt': FieldValue.serverTimestamp()});
    }); if (c.mounted) Navigator.pop(c);
    } catch (e) { if (c.mounted) ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text('$e'))); }
  }, child: const Text('نقل'))]));
}

bool staffPresenceIsOnline(Map<String,dynamic>? presence,DateTime now) {
  final lastSeen=presence?['lastSeen'];
  if(presence?['online']!=true || lastSeen is! Timestamp) return false;
  final age=now.difference(lastSeen.toDate());
  return !age.isNegative && age<=const Duration(minutes:4);
}

class Staff extends StatefulWidget {
  const Staff({super.key});
  @override State<Staff> createState()=>_StaffState();
}
class _StaffState extends State<Staff> {
  Timer? _clock;
  @override void initState(){super.initState();_clock=Timer.periodic(const Duration(seconds:15),(_){if(mounted)setState((){});});}
  @override void dispose(){_clock?.cancel();super.dispose();}
  @override Widget build(BuildContext context)=>StreamBuilder<QuerySnapshot<Map<String,dynamic>>>(stream:db.collection('users').snapshots(),builder:(context,snapshot){
    if(snapshot.hasError)return const Center(child:Text('تعذر تحميل الموظفين'));
    if(!snapshot.hasData)return const Center(child:CircularProgressIndicator());
    final rows=snapshot.data!.docs.where((d)=>d.data()['role']!='deleted').toList();
    return StreamBuilder<QuerySnapshot<Map<String,dynamic>>>(stream:db.collection('presence').snapshots(),builder:(context,presenceSnapshot){
      final presence={for(final d in presenceSnapshot.data?.docs??const <QueryDocumentSnapshot<Map<String,dynamic>>>[]) d.id:d.data()};
      final now=DateTime.now();
      return ListView.builder(itemCount:rows.length,itemBuilder:(context,i){final row=rows[i],data=row.data(),employee=data['role']=='employee';
        final online=employee && staffPresenceIsOnline(presence[row.id],now);
        return Card(margin:const EdgeInsets.symmetric(horizontal:10,vertical:4),
          child:Padding(padding:const EdgeInsets.symmetric(horizontal:10,vertical:6),child:Row(children:[
            if(employee) Padding(padding:const EdgeInsetsDirectional.only(end:7),
              child:Tooltip(message:online?'متصل الآن':'غير متصل',child:Container(width:9,height:9,
                decoration:BoxDecoration(color:online?homeGold:Colors.grey,shape:BoxShape.circle)))),
            Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
              Text(vibStaffDisplayName(data),style:const TextStyle(color:Colors.white,fontSize:15,fontWeight:FontWeight.w900)),
              Text(vibStaffDisplayPhone(data),textDirection:TextDirection.ltr,
                style:const TextStyle(color:Colors.white,fontSize:13,fontWeight:FontWeight.w800)),
              Text(data['role']=='owner'?'المدير':data['role']=='pending'?'بانتظار التفعيل':
                data['active']==true?'دخول مسموح':'دخول مغلق',
                style:const TextStyle(color:homeGold,fontSize:12,fontWeight:FontWeight.w800)),
            ])),
            if(data['role']=='owner')homeGoldIcon(Icons.verified_user)
            else ...[
              IconButton(tooltip:'صلاحيات الموظف',icon:homeGoldIcon(Icons.manage_accounts),onPressed:()=>assignEmployee(context,row.id,data)),
              IconButton(tooltip:'حذف الموظف',icon:const Icon(Icons.delete_forever,color:Colors.redAccent,size:20),onPressed:()=>deleteEmployee(context,row.id,data)),
            ],
          ])));});
    });
  });
}
Future<void> deleteEmployee(BuildContext context,String id,Map<String,dynamic> data) async {
  final yes=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(title:const Text('حذف الموظف'),
    content:Text('حذف ${data['name'] ?? ''} ومنع دخوله؟ الفواتير وسندات القبض القديمة تظل محفوظة.'),actions:[
      TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('إلغاء')),
      FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('حذف الموظف'))]));
  if(yes!=true)return;
  try {await db.runTransaction((tx) async {
    final actor=FirebaseAuth.instance.currentUser!.uid;
    final profile=(await tx.get(db.collection('users').doc(actor))).data();
    final ref=db.collection('users').doc(id),target=(await tx.get(ref)).data();
    if(profile?['role']!='owner' || profile?['active']!=true || target?['role']=='owner' || actor==id)throw StateError('لا يمكن حذف المدير');
    if(target==null)throw StateError('الموظف غير موجود');
    tx.update(ref,{'role':'deleted','active':false,'canPurchase':false,'deletedAt':FieldValue.serverTimestamp(),'deletedBy':actor});
  });if(context.mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('تم حذف الموظف ومنع دخوله')));
  }catch(e){if(context.mounted)await showInvoiceSaveProblem(context,'تعذر حذف الموظف: $e');}
}

class Management extends StatelessWidget {
  const Management({super.key});
  Widget option(BuildContext context, String title, IconData icon, Widget page, {bool highlight = false}) =>
    Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: VibGoldMenuTile(
        key: ValueKey('vib-management-$title'),
        title: title,
        icon: icon,
        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => Directionality(
          textDirection: TextDirection.rtl,
          child: Theme(data: managerTheme(context), child: Scaffold(appBar: AppBar(title: vibMetalTitle(title)), body: SafeArea(top:false,child:page)))))),
      ),
    );
  @override
  Widget build(BuildContext context) => ListView(padding: const EdgeInsets.all(12), children: [
    option(context, 'حجم الخط', Icons.format_size_rounded, const VibFontSizePage()),
    option(context, 'الموظفون والصلاحيات', Icons.groups_outlined, const Staff()),
    option(context, 'تحصيلات الموظفين', Icons.account_balance_wallet_outlined, const EmployeeCollections()),
    option(context, 'الفروع والمخزون', Icons.storefront_outlined, const Branches()),
    option(context, 'جرد المخزون', Icons.inventory_2_outlined, const InventoryAudit()),
    option(context, 'مراجعة سلامة الحسابات والمخزون', Icons.fact_check_outlined, const ManagerIntegrityPage()),
    option(context, 'نواقص المخزون وطلبات الشراء', Icons.playlist_add_check, const StockReorderPage()),
    option(context, 'عرض فواتير المبيعات', Icons.receipt_long_outlined, const InvoiceHistoryPage(type: 'sales')),
    option(context, 'عرض فواتير المشتريات', Icons.shopping_bag_outlined, const InvoiceHistoryPage(type: 'purchases')),
    option(context, 'إرجاع فاتورة مبيعات', Icons.assignment_return, const InvoiceReturnPage(type: 'sales')),
    option(context, 'إرجاع فاتورة مشتريات', Icons.assignment_return_outlined, const InvoiceReturnPage(type: 'purchases')),
    option(context, 'فواتير المرتجع – طباعة وإرسال', Icons.receipt_long, const ReturnInvoicesPage()),
    option(context, 'جيديا — روابط الدفع بالكارت', Icons.credit_card, const GeideaPayments()),
    option(context, 'الصندوق', Icons.account_balance_wallet_outlined, const CashBox()),
    option(context, 'المصروفات', Icons.receipt_long_outlined, const Expenses()),
    option(context, 'تقرير الأرباح', Icons.bar_chart_outlined, const ProfitBreakdownReport()),
    option(context, 'تقرير بيع وشراء المنتج', Icons.swap_vert, const ItemMovementReport()),
    option(context, 'سجل حركات الحسابات', Icons.history, const AccountMovements()),
    option(context, 'الإعدادات والطباعة', Icons.settings_outlined, const AppSettings()),
    option(context, 'معالجة البيانات', Icons.cleaning_services_outlined, const DataMaintenancePage()),
    // Keep the existing red confirmation dialog; do not change the reset logic.
    Padding(padding: const EdgeInsets.only(bottom: 8), child: VibGoldMenuTile(
      key: const ValueKey('vib-management-تصفير البرنامج'),
      icon: Icons.restart_alt, title: 'تصفير البرنامج', onTap: () => resetProgram(context))),
    VibGoldMenuTile(
      key: const ValueKey('vib-management-تسجيل الخروج'),
      icon: Icons.logout, title: 'تسجيل الخروج',
      onTap: () => FirebaseAuth.instance.signOut()),
  ]);
}

class InventoryAudit extends StatefulWidget {
  const InventoryAudit({super.key});
  @override State<InventoryAudit> createState() => _InventoryAuditState();
}

class Expenses extends StatefulWidget {
  const Expenses({super.key});
  @override State<Expenses> createState() => _ExpensesState();
}

class _ExpensesState extends State<Expenses> {
  late DateTime fromDate, toDate;

  @override
  void initState() {
    super.initState();
    final today = DateTime.now();
    fromDate = toDate = DateTime(today.year, today.month, today.day);
  }

  Future<void> _chooseDate({required bool from}) async {
    final current = from ? fromDate : toDate;
    final selected = await showDatePicker(
      context: context,
      initialDate: current,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
      helpText: from ? 'تاريخ بداية المصروفات' : 'تاريخ نهاية المصروفات',
    );
    if (selected == null || !mounted) return;
    setState(() {
      final date = DateTime(selected.year, selected.month, selected.day);
      if (from) {
        fromDate = date;
        if (fromDate.isAfter(toDate)) toDate = fromDate;
      } else {
        toDate = date;
        if (toDate.isBefore(fromDate)) fromDate = toDate;
      }
    });
  }

  void _today() {
    final now = DateTime.now();
    setState(() => fromDate = toDate = DateTime(now.year, now.month, now.day));
  }

  void _month() {
    final now = DateTime.now();
    setState(() {
      fromDate = DateTime(now.year, now.month, 1);
      toDate = DateTime(now.year, now.month, now.day);
    });
  }

  Widget _dateButton(String label, DateTime value, {required bool from}) {
    return Expanded(child: OutlinedButton.icon(
      key: ValueKey(from ? 'expenses-from-button' : 'expenses-to-button'),
      onPressed: () => _chooseDate(from: from),
      style: OutlinedButton.styleFrom(
        foregroundColor: vibBlue,
        side: const BorderSide(color: vibBlue),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      icon: Icon(from ? Icons.date_range_outlined : Icons.event_available_outlined, size: 18),
      label: FittedBox(fit: BoxFit.scaleDown,
        child: Text('$label: ${DateFormat('dd/MM/yyyy').format(value)}',
          style: const TextStyle(fontWeight: FontWeight.w700))),
    ));
  }

  bool exportingPdf = false;

  Future<void> _exportPeriodPdf() async {
    if (exportingPdf) return;
    final selectedFrom = fromDate, selectedTo = toDate;
    setState(() => exportingPdf = true);
    try {
      // Re-read confirmed expense entries before exporting, as with invoice
      // reports. Never export unsynced or stale cached financial figures.
      final snapshot = await db.collection('accountMovements')
        .where('accountType', isEqualTo: 'expenses')
        .get(const GetOptions(source: Source.server));
      if (snapshot.metadata.isFromCache || snapshot.metadata.hasPendingWrites) {
        throw StateError('انتظر اكتمال مزامنة المصروفات ثم أعد المحاولة');
      }
      final summary = summarizeExpensePeriod(
        snapshot.docs.map((doc) => doc.data()), selectedFrom, selectedTo);
      if (summary.rows.isEmpty) {
        throw StateError('لا توجد مصروفات في الفترة المحددة');
      }
      final font = pw.Font.ttf(await rootBundle.load('assets/fonts/DejaVuSans.ttf'));
      final bytes = await createExpensePeriodReportPdf(
        summary, selectedFrom, selectedTo, font);
      await Printing.sharePdf(bytes: bytes,
        filename: 'VIB-EXPENSES-${DateFormat('yyyyMMdd').format(selectedFrom)}-${DateFormat('yyyyMMdd').format(selectedTo)}.pdf');
    } catch (error) {
      if (mounted) {
        await showInvoiceSaveProblem(context, '$error',
          title: 'تعذر تصدير تقرير المصروفات', button: 'رجوع للمصروفات');
      }
    } finally {
      if (mounted) setState(() => exportingPdf = false);
    }
  }

  @override Widget build(BuildContext context) {
    return Column(children: [
      Container(
        margin: const EdgeInsets.fromLTRB(12, 12, 12, 8),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: const Color(0xFF15120C),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0xFF9B741E))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            const Icon(Icons.filter_alt_outlined, color: vibNeon, size: 20),
            const SizedBox(width: 6),
            const Expanded(child: Text('مصروفات من تاريخ إلى تاريخ',
              style: TextStyle(color: homeGold, fontWeight: FontWeight.bold, fontSize: 15))),
            TextButton(onPressed: _today, child: const Text('اليوم')),
            TextButton(onPressed: _month, child: const Text('الشهر')),
          ]),
          const SizedBox(height: 6),
          Row(children: [
            _dateButton('من', fromDate, from: true),
            const SizedBox(width: 8),
            _dateButton('إلى', toDate, from: false),
          ]),
        ]),
      ),
      Padding(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
        child: Row(children: [
          Expanded(child: FilledButton.icon(
            onPressed: () => expenseDialog(context),
            style: FilledButton.styleFrom(backgroundColor: vibNeon,
              foregroundColor: const Color(0xFF15120C),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
            icon: const Icon(Icons.add_circle_outline),
            label: const FittedBox(fit: BoxFit.scaleDown,
              child: Text('تسجيل مصروف جديد',
                style: TextStyle(fontWeight: FontWeight.bold))))),
          const SizedBox(width: 8),
          OutlinedButton.icon(
            key: const ValueKey('expenses-export-pdf'),
            onPressed: exportingPdf ? null : _exportPeriodPdf,
            style: OutlinedButton.styleFrom(foregroundColor: vibBlue,
              side: const BorderSide(color: vibBlue)),
            icon: exportingPdf
              ? const SizedBox(width: 16, height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.picture_as_pdf_outlined, size: 18),
            label: const Text('PDF')),
        ]),
      ),
      Expanded(child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: db.collection('accountMovements')
          .where('accountType', isEqualTo: 'expenses').snapshots(),
        builder: (context, snap) {
          if (snap.hasError) {
            return const Center(child: Text('تعذر تحميل المصروفات',
              style: TextStyle(color: homeGold,fontWeight:FontWeight.w700)));
          }
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final summary = summarizeExpensePeriod(
            snap.data!.docs.map((d) => d.data()), fromDate, toDate);
          final rows = summary.rows;
          final totalText = '${summary.total.toStringAsFixed(2)} ج.م';
          return Column(children: [
            Container(
              margin: const EdgeInsets.fromLTRB(12, 6, 12, 8),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: const Color(0xFF242015),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: vibNeon, width: 1.2)),
              child: Row(children: [
                const Icon(Icons.account_balance_wallet_outlined,
                  color: vibNeon, size: 30),
                const SizedBox(width: 12),
                Expanded(child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Text('إجمالي مصروفات الفترة',
                      style: TextStyle(color: Colors.white, fontSize: 12,fontWeight:FontWeight.w700)),
                    FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerRight,
                      child: Text(totalText, style: const TextStyle(
                        color: homeGold, fontSize: 23, fontWeight: FontWeight.w800))),
                  ])),
                Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  const Text('عدد الحركات', style: TextStyle(
                    color: Colors.white, fontSize: 11,fontWeight:FontWeight.w700)),
                  Text('${rows.length}', style: const TextStyle(
                    color: homeGold, fontSize: 20, fontWeight: FontWeight.bold)),
                ]),
              ]),
            ),
            if (snap.data!.metadata.isFromCache || snap.data!.metadata.hasPendingWrites)
              const Padding(padding: EdgeInsets.symmetric(horizontal: 16),
                child: Text('قد توجد حركات لم تتم مزامنتها بعد',
                  style: TextStyle(color: homeGold, fontSize: 12,fontWeight:FontWeight.w700))),
            Expanded(child: rows.isEmpty
              ? const Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Icon(Icons.receipt_long_outlined, color: vibBlue, size: 38),
                  SizedBox(height: 8),
                  Text('لا توجد مصروفات في الفترة المحددة',
                    style: TextStyle(color: Colors.white,fontWeight:FontWeight.w700)),
                ]))
              : ListView.builder(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                itemCount: rows.length,
                itemBuilder: (context, index) {
                  final data = rows[index];
                  final amount = (data['amount'] as num?)?.toDouble();
                  return Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFF15120C),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: const Color(0xFF9B741E))),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Row(children: [
                        const Icon(Icons.payments_outlined,
                          color: Color(0xFFFF6B6B), size: 20),
                        const SizedBox(width: 8),
                        Expanded(child: Text('${data['reason'] ?? ''}',
                          style: const TextStyle(color: Colors.white,
                            fontWeight: FontWeight.w700, fontSize: 15))),
                        const SizedBox(width: 8),
                        Text(amount == null ? '—' : '${amount.toStringAsFixed(2)} ج.م',
                          style: const TextStyle(color: homeGold,
                            fontWeight: FontWeight.w800, fontSize: 15)),
                      ]),
                      const SizedBox(height: 8),
                      Row(children: [
                        const Icon(Icons.category_outlined, color: vibBlue, size: 16),
                        const SizedBox(width: 4),
                        Expanded(child: Text('${data['category'] ?? 'عام'}',
                          maxLines: 1, overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: homeGold, fontSize: 12,fontWeight:FontWeight.w700))),
                        const SizedBox(width: 8),
                        const Icon(Icons.schedule_outlined, color: gold, size: 16),
                        const SizedBox(width: 4),
                        Text(formatDate(data['createdAt']),
                          style: const TextStyle(color: homeGold, fontSize: 11,fontWeight:FontWeight.w700)),
                      ]),
                    ]),
                  );
                })),
          ]);
        },
      )),
    ]);
  }
}

Future<void> expenseDialog(BuildContext context) async {
  final category = TextEditingController(), reason = TextEditingController(), amount = TextEditingController();
  await showDialog<void>(context: context, builder: (dialog) => AlertDialog(title: const Text('مصروف جديد'), content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
    TextField(controller: category, decoration: const InputDecoration(labelText: 'الفئة، مثل إيجار أو رواتب')),
    TextField(controller: reason, decoration: const InputDecoration(labelText: 'وصف المصروف')),
    TextField(controller: amount, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'المبلغ')),
  ])), actions: [TextButton(onPressed: () => Navigator.pop(dialog), child: const Text('إلغاء')), FilledButton(onPressed: () async {
    final value = double.tryParse(amount.text.trim());
    if (value == null || !value.isFinite || value <= 0 || reason.text.trim().isEmpty) return;
    try {
      await db.runTransaction((tx) async {
        final cashRef = db.collection('settings').doc('cash'), snap = await tx.get(cashRef);
        final before = (snap.data()?['balance'] as num?)?.toDouble() ?? 0;
        if (before < value) throw Exception('رصيد الصندوق غير كافٍ');
        final ref = db.collection('accountMovements').doc();
        tx.set(cashRef, {'balance': before - value, 'updatedAt': FieldValue.serverTimestamp()}, SetOptions(merge: true));
        tx.set(ref, {'accountType': 'expenses', 'category': category.text.trim().isEmpty ? 'عام' : category.text.trim(), 'reason': reason.text.trim(), 'amount': value, 'actorId': FirebaseAuth.instance.currentUser!.uid, 'createdAt': FieldValue.serverTimestamp()});
        tx.set(db.collection('accountMovements').doc(), {'accountType': 'cash', 'kind': 'expense', 'accountId': ref.id, 'accountName': category.text.trim(), 'amount': value, 'delta': -value, 'balanceBefore': before, 'balanceAfter': before - value, 'reason': reason.text.trim(), 'actorId': FirebaseAuth.instance.currentUser!.uid, 'createdAt': FieldValue.serverTimestamp()});
      });
      if (dialog.mounted) Navigator.pop(dialog);
    } catch (e) { if (dialog.mounted) ScaffoldMessenger.of(dialog).showSnackBar(SnackBar(content: Text('تعذر حفظ المصروف: $e'))); }
  }, child: const Text('حفظ المصروف'))]));
}


Map<String, int> inventoryStockAmounts(Iterable<Map<String, dynamic>> entries,
    {required bool mainOnly}) {
  final amounts = <String, int>{};
  for (final data in entries) {
    final id = (data['productId'] ?? '').toString().trim();
    final branch = (data['branchId'] ?? '').toString().trim();
    final documentId = (data['_stockDocumentId'] ?? '').toString();
    if (id.isEmpty) continue;
    final raw = data['quantity'];
    if (raw is! num || !raw.isFinite || raw != raw.roundToDouble()) {
      throw StateError('كمية غير صحيحة في المخزون للصنف: ' + id);
    }
    if (mainOnly && branch != 'main' && documentId != 'main_' + id) continue;
    amounts[id] = (amounts[id] ?? 0) + raw.toInt();
  }
  return amounts;
}

class _InventoryAuditState extends State<InventoryAudit> {
  String category = 'الكل';
  String nameQuery = '';
  String stockScope = 'main';
  String stockFilter = 'all';
  static const stockFilters = {'all':'كل الأرصدة','available':'متوفر','empty':'نفد المخزون','low':'تحت حد الطلب','negative':'رصيد سالب','expired':'منتهي الصلاحية','expiring':'ينتهي خلال ٣٠ يوم'};

  @override
  Widget build(BuildContext context) => StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
    stream: db.collection('products').snapshots(includeMetadataChanges: true),
    builder: (context, products) {
      if (products.hasError) return const Center(child: Text('تعذر تحميل الأصناف'));
      if (!products.hasData) return const Center(child: CircularProgressIndicator());

      final rows = products.data!.docs.where((p) => p.data()['active'] == true).toList();
      final categories = {'الكل', ...rows.map((p) => '${p.data()['category'] ?? 'غير مصنف'}')}.toList()..sort();
      final selected = categories.contains(category) ? category : 'الكل';

      return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: db.collection('stock').snapshots(includeMetadataChanges: true),
        builder: (context, stock) {
          if (stock.hasError) return const Center(child: Text('تعذر تحميل المخزون'));
          if (!stock.hasData) return const Center(child: CircularProgressIndicator());

          final amounts = inventoryStockAmounts(
            stock.data!.docs.map((entry) => <String, dynamic>{
              ...entry.data(), '_stockDocumentId': entry.id,
            }), mainOnly: stockScope == 'main');
          final unconfirmed = products.data!.metadata.isFromCache ||
              products.data!.metadata.hasPendingWrites ||
              stock.data!.metadata.isFromCache ||
              stock.data!.metadata.hasPendingWrites;

          final today = DateTime.now();
          final filtered = rows
              .where((p) => (selected == 'الكل' || '${p.data()['category'] ?? 'غير مصنف'}' == selected) &&
                catalogProductMatches('${p.data()['name'] ?? ''}',p.id,catalogProductCodes(p.data()),nameQuery) &&
                catalogMatchesStockFilter(stockFilter,amounts[p.id] ?? 0,p.data(),today))
              .toList()
            ..sort((a, b) => '${a.data()['name']}'.compareTo('${b.data()['name']}'));

          final auditRows = filtered.map((p) {
            final data = p.data();
            return <String, dynamic>{
              'id': p.id,
              'name': data['name'] ?? '',
              'category': data['category'] ?? 'غير مصنف',
              'purchasePrice': (data['purchasePrice'] as num?)?.toDouble() ?? 0,
              'price': (data['price'] as num?)?.toDouble() ?? 0,
              'quantity': amounts[p.id] ?? 0,
            };
          }).toList();

          final totalCost = auditRows.fold<double>(0, (sum, row) => sum + ((row['purchasePrice'] as num).toDouble() * (row['quantity'] as num).toDouble()));
          final totalSale = auditRows.fold<double>(0, (sum, row) => sum + ((row['price'] as num).toDouble() * (row['quantity'] as num).toDouble()));

          return Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 3, 8, 0),
              child: TextField(
                decoration: const InputDecoration(hintText: 'بحث بالاسم أو الكود أو الباركود',
                  isDense: true, prefixIcon: Icon(Icons.search, size: 20),
                  contentPadding: EdgeInsets.symmetric(vertical: 8)),
                onChanged: (value) => setState(() => nameQuery = value),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 4, 8, 1),
              child: DropdownButtonFormField<String>(
                value: selected, isDense: true,
                decoration: const InputDecoration(labelText: 'الفئة',
                  isDense: true, contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 8)),
                items: categories.map((v) => DropdownMenuItem(value: v, child: Text(v))).toList(),
                onChanged: (v) => setState(() => category = v ?? 'الكل'),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 3, 8, 1),
              child: DropdownButtonFormField<String>(
                value: stockScope,
                isDense: true,
                decoration: const InputDecoration(labelText: 'نطاق الجرد',
                  isDense: true, contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 8)),
                items: const [
                  DropdownMenuItem(value: 'main', child: Text('المخزون الرئيسي فقط')),
                  DropdownMenuItem(value: 'all', child: Text('المخزون الرئيسي وجميع الفروع')),
                ],
                onChanged: (value) => setState(() => stockScope = value ?? 'main'),
              ),
            ),
            Padding(padding:const EdgeInsets.fromLTRB(8,3,8,1),child:DropdownButtonFormField<String>(
              value:stockFilter,isDense:true,isExpanded:true,
              decoration:const InputDecoration(labelText:'حالة المخزون',isDense:true,contentPadding:EdgeInsets.symmetric(horizontal:8,vertical:8)),
              items:stockFilters.entries.map((entry)=>DropdownMenuItem(value:entry.key,child:Text(entry.value,maxLines:1,overflow:TextOverflow.ellipsis))).toList(),
              onChanged:(value)=>setState(()=>stockFilter=value ?? 'all'),
            )),
            if (unconfirmed) const Padding(
              padding: EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              child: Text('تنبيه: البيانات محلية أو بها مزامنة معلقة، راجع الاتصال قبل اعتماد الجرد.',
                style: TextStyle(color: homeGold, fontSize: 11,fontWeight:FontWeight.w700))),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
              child: Card(child: Padding(padding: const EdgeInsets.all(6),
                child: Column(children: [
                  Text('الأصناف: ${filtered.length}  •  التكلفة: ${totalCost.toStringAsFixed(2)}',
                    maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                  Text('البيع: ${totalSale.toStringAsFixed(2)} ج.م', maxLines: 1,
                    style: const TextStyle(color: homeGold, fontSize: 12,fontWeight:FontWeight.w700)),
                  const SizedBox(height: 3),
                  Row(children: [
                    Expanded(child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact,
                        minimumSize: const Size(0, 32), padding: const EdgeInsets.symmetric(horizontal: 3),
                        textStyle: const TextStyle(fontSize: 11,fontWeight:FontWeight.w700)),
                      onPressed: () => openInventoryPrices(context),
                      icon: const Icon(Icons.price_change, size: 15),
                      label: const Text('تغيير أسعار', maxLines: 1, overflow: TextOverflow.ellipsis))),
                    const SizedBox(width: 4),
                    Expanded(child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact,
                        minimumSize: const Size(0, 32), padding: const EdgeInsets.symmetric(horizontal: 3),
                        textStyle: const TextStyle(fontSize: 11,fontWeight:FontWeight.w700)),
                      onPressed: () => Navigator.push(context,
                        MaterialPageRoute(builder: (_) => const PurchaseSalePriceAudit())),
                      icon: const Icon(Icons.fact_check_outlined, size: 15),
                      label: const Text('مراجعة الأسعار', maxLines: 1, overflow: TextOverflow.ellipsis))),
                  ]),
                  Row(children: [
                    Expanded(child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact,
                        minimumSize: const Size(0, 32), padding: const EdgeInsets.symmetric(horizontal: 3),
                        textStyle: const TextStyle(fontSize: 11,fontWeight:FontWeight.w700)),
                      onPressed: auditRows.isEmpty ? null :
                        () => printInventoryAudit(context, '$selected — ${stockFilters[stockFilter]}', auditRows, 'a4', stockScope: stockScope, unconfirmed: unconfirmed),
                      icon: const Icon(Icons.picture_as_pdf, size: 15),
                      label: const Text('PDF A4'))),
                    const SizedBox(width: 4),
                    Expanded(child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact,
                        minimumSize: const Size(0, 32), padding: const EdgeInsets.symmetric(horizontal: 3),
                        textStyle: const TextStyle(fontSize: 11,fontWeight:FontWeight.w700)),
                      onPressed: auditRows.isEmpty ? null :
                        () => printInventoryAudit(context, '$selected — ${stockFilters[stockFilter]}', auditRows, '80', stockScope: stockScope, unconfirmed: unconfirmed),
                      icon: const Icon(Icons.print, size: 15),
                      label: const Text('80 مم'))),
                  ]),
                ]))),
            ),
            Expanded(
              child: ListView.builder(itemCount: filtered.length, itemBuilder: (context, index) {
                final p = filtered[index];
                final data = p.data();
                final qty = amounts[p.id] ?? 0;
                return InventoryProductCard(number: index + 1, name: '${data['name']}', quantity: qty, unitPrice: data['price'] as num?, compactPriceBoxes: true,
                  detail: ['الفئة: ${data['category'] ?? 'غير مصنف'}','سعر الشراء: ${data['purchasePrice'] ?? 'غير مسجل'} ج.م',
                    if(catalogReorderLevel(data['reorderLevel'])!=null) 'حد الطلب: ${data['reorderLevel']}',
                    if(catalogExpiryDay(data['expiryDate'])!=null) 'الصلاحية: ${data['expiryDate']}'].join(' • '),
                  actions: [
                    IconButton(
                      tooltip: 'تعديل اسم الصنف وسعر البيع',
                      icon: const Icon(Icons.edit, color: gold),
                      onPressed: () => editInventoryProductNameAndPrice(context, p.id, data),
                    ),
                    IconButton(
                      tooltip: 'تصحيح سعر شراء الصنف',
                      icon: const Icon(Icons.price_check, color: Color(0xFFFFD66E)),
                      onPressed: () => correctInventoryPurchaseCost(context, p.id, data),
                    ),
                    IconButton(
                      tooltip: 'تعديل كمية المخزون الرئيسي',
                      icon: const Icon(Icons.edit_note, color: vibBlue),
                      onPressed: () => mainStockDialog(context, p.id, '${data['name'] ?? ''}'),
                    ),
                    IconButton(tooltip: 'حذف المنتج', icon: const Icon(Icons.delete, color: Colors.redAccent), onPressed: () => archiveProduct(context, p.id, '${data['name'] ?? ''}')),
                  ],
                );
              }),
            ),
          ]);
        },
      );
    },
  );
}


class PurchaseSalePriceAudit extends StatefulWidget {
  const PurchaseSalePriceAudit({super.key});
  @override State<PurchaseSalePriceAudit> createState() => _PurchaseSalePriceAuditState();
}

class _PurchaseSalePriceAuditState extends State<PurchaseSalePriceAudit> {
  bool loading = true;
  String error = '';
  int checked = 0, compared = 0, missing = 0, mismatches = 0, lossRisks = 0;
  List<Map<String, dynamic>> results = [];
  @override void initState() { super.initState(); load(); }

  Future<void> load() async {
    if(mounted) setState(() { loading = true; error = ''; });
    try {
      final products = await db.collection('products').get(const GetOptions(source: Source.server));
      final purchases = await db.collection('purchases').get(const GetOptions(source: Source.server));
      if(products.metadata.isFromCache || purchases.metadata.isFromCache ||
          products.metadata.hasPendingWrites || purchases.metadata.hasPendingWrites) {
        throw StateError('تحتاج اتصالًا بالسيرفر لمراجعة الأسعار');
      }
      final latest = latestPurchaseUnitCosts([
        for(final invoice in purchases.docs) <String,dynamic>{
          ...invoice.data(),'id':invoice.id,
          'createdAt':(invoice.data()['createdAt'] as Timestamp?)?.toDate(),
        },
      ]);
      final list = <Map<String,dynamic>>[];
      var total=0, matchCount=0, noPrice=0, costDiff=0, loss=0;
      for(final product in products.docs) {
        final data=product.data();
        if(data['active']==false)continue;
        total++;
        final currentCost=data['purchasePrice'] as num?,sale=data['price'] as num?;
        final last=latest[product.id];
        final diff=weightedCostNeedsReview(data) || (last!=null && inventoryPriceMismatch(usesMovingAverage(data) ? lastActualPurchaseCost(data) : currentCost,last.cost));
        final below=sale!=null && currentCost!=null && sale.isFinite &&
          currentCost.isFinite && sale>=0 && currentCost>=0 &&
          sale+0.00001<currentCost;
        if(last!=null)matchCount++;
        if(currentCost==null || !currentCost.isFinite || currentCost<0 ||
          sale==null || !sale.isFinite || sale<0 || last==null)noPrice++;
        if(diff)costDiff++;
        if(below)loss++;
        final invalidPrice = currentCost==null || !currentCost.isFinite || currentCost<0 ||
          sale==null || !sale.isFinite || sale<0;
        if(diff || below || last==null || invalidPrice) {
          list.add({'id':product.id,'data':data,'latest':last,'diff':diff,'below':below});
        }
      }
      list.sort((a,b) {
        int priority(Map<String,dynamic> r) =>
          (r['diff']==true?2:0)+(r['below']==true?1:0);
        final k=priority(b).compareTo(priority(a));
        return k!=0?k:'${a['data']['name']}'.compareTo('${b['data']['name']}');
      });
      if(mounted)setState(() {
        checked=total;compared=matchCount;missing=noPrice;mismatches=costDiff;
        lossRisks=loss;results=list;loading=false;
      });
    }catch(e) {if(mounted)setState(() {error='تعذر إكمال مراجعة الأسعار: $e';loading=false;});}
  }

  @override Widget build(BuildContext context)=>Scaffold(
    appBar:AppBar(title:const Text('مراجعة أسعار الشراء والبيع'),
      actions:[IconButton(onPressed:loading?null:load,icon:const Icon(Icons.refresh),tooltip:'تحديث المراجعة')]),
    body:loading?const Center(child:CircularProgressIndicator()) :
      error.isNotEmpty?Center(child:Column(mainAxisSize:MainAxisSize.min,children:[
        Text(error),FilledButton(onPressed:load,child:const Text('إعادة المحاولة'))])) :
      Column(children:[
        Card(child:Padding(padding:const EdgeInsets.all(12),child:Column(children:[
          Text('أصناف تمت مراجعتها: $checked • آخر شراء متاح: $compared'),
          Text('فروق في التكلفة: $mismatches • بيع أقل من التكلفة: $lossRisks',
            style:const TextStyle(color:homeGold,fontWeight:FontWeight.bold)),
          Text('سجلات أو أسعار ناقصة: $missing'),
          const Text('تقرير للمراجعة فقط. لا يتم تغيير أي سعر تلقائيًا.',style:TextStyle(fontSize:12,fontWeight:FontWeight.w700)),
        ]))),
        Expanded(child:results.isEmpty?const Center(child:Text('لم تظهر فروق بين الأسعار المسجلة')) :
          ListView.builder(itemCount:results.length,itemBuilder:(context,i) {
            final item=results[i],data=item['data'] as Map<String,dynamic>;
            final last=item['latest'] as LastPurchaseUnitCost?;
            final current=data['purchasePrice'] as num?,sale=data['price'] as num?;
            return Card(margin:const EdgeInsets.symmetric(horizontal:10,vertical:4),
              child:Padding(padding:const EdgeInsets.all(10),child:Column(
                crossAxisAlignment:CrossAxisAlignment.stretch,children:[
                  Text('${data['name']??''}',style:const TextStyle(fontWeight:FontWeight.bold)),
                  Text('تكلفة مسجلة: ${current??'غير مسجل'} ج.م • بيع: ${sale??'غير مسجل'} ج.م'),
                  if(usesMovingAverage(data)) Text('آخر سعر شراء مسجل: ${lastActualPurchaseCost(data)??'غير مسجل'} ج.م'),
                  Text(last==null?'لا توجد فاتورة شراء مؤرخة للمقارنة':
                    'آخر شراء في الفواتير: ${last.cost.toStringAsFixed(2)} ج.م'),
                  if(item['diff']==true)Text(weightedCostNeedsReview(data) ? 'متوسط التكلفة يحتاج مراجعة' : 'فرق في آخر سعر شراء مسجل',style:TextStyle(color:homeGold,fontWeight:FontWeight.w700)),
                  if(item['below']==true)const Text('تحذير: البيع أقل من التكلفة',style:TextStyle(color:homeGold,fontWeight:FontWeight.w700)),
                  if(item['diff']==true)
                    Align(alignment:AlignmentDirectional.centerEnd,
                      child:OutlinedButton.icon(icon:const Icon(Icons.edit_outlined),
                        label:const Text('راجع وصحح تكلفة الصنف'),
                        onPressed:() async {
                          await correctInventoryPurchaseCost(context,item['id'] as String,data);
                          if(mounted)await load();
                        })),
                ])));
          })),
      ]),
  );
}


Future<Uint8List> buildInventoryAuditPdf(String category,
    List<Map<String, dynamic>> rows, String paper,
    {String stockScope = 'main', bool unconfirmed = false}) async {
  final font = pw.Font.ttf(await rootBundle.load('assets/fonts/DejaVuSans.ttf'));
  final logo = pw.MemoryImage(
    (await rootBundle.load('assets/vip-logo.png')).buffer.asUint8List());
  final thermal = paper != 'a4';
  double value(Map<String, dynamic> row, String key) =>
      (row[key] as num?)?.toDouble() ?? 0;
  String money(num n) => n.toStringAsFixed(2);
  final totalCost = rows.fold<double>(0, (sum, row) =>
      sum + value(row, 'quantity') * value(row, 'purchasePrice'));
  final totalSale = rows.fold<double>(0, (sum, row) =>
      sum + value(row, 'quantity') * value(row, 'price'));
  final negative = rows.where((r) => value(r, 'quantity') < 0).length;
  if(!thermal) {
    final layout=await _VibGoldReportLayout.load(font);
    final document=pw.Document();
    document.addPage(pw.MultiPage(pageTheme:layout.pageTheme,maxPages:1000,
      header:(_)=>layout.heading('جرد مخزني - '+(stockScope=='main'?'المخزون الرئيسي':'الرئيسي وجميع الفروع'),
        subtitle:'الفئة: '+category,period:DateFormat('dd/MM/yyyy HH:mm').format(DateTime.now())),
      footer:layout.footer,build:(_)=>[
        layout.summary('عدد الأصناف',rows.length.toString()),
        layout.summary('أصناف برصيد سالب',negative.toString()),
        layout.summary('الإجمالي بسعر التكلفة',money(totalCost)+' ج.م',highlight:true),
        layout.summary('الإجمالي بسعر البيع',money(totalSale)+' ج.م'),
        if(unconfirmed)layout.text('نسخة غير معتمدة: هناك بيانات محلية أو مزامنة معلقة',color:_VibGoldReportLayout.goldInk),
        pw.SizedBox(height:10),
        layout.table(['إجمالي البيع','سعر البيع','إجمالي التكلفة','سعر التكلفة','الكمية','اسم الصنف','م'],
          [1.25,.95,1.25,.95,.65,3.1,.4],[
            for(var i=0;i<rows.length;i++)[
              money(value(rows[i],'quantity')*value(rows[i],'price')),
              money(value(rows[i],'price')),
              money(value(rows[i],'quantity')*value(rows[i],'purchasePrice')),
              money(value(rows[i],'purchasePrice')),money(value(rows[i],'quantity')),
              (rows[i]['name']??'').toString(),'${i+1}',
            ],
          ],numeric:{0,1,2,3,4,6},amounts:{0,2}),
        pw.SizedBox(height:8),
        layout.summary('إجمالي الجرد بالتكلفة',money(totalCost)+' ج.م',highlight:true),
        layout.text('الكميات المعروضة أرصدة فعلية مسجلة. تفاصيل المباع والمرتجع تحتاج مراجعة سجل الحركات ولا تُستنتج من الرصيد الحالي.',size:9),
      ]));
    return document.save();
  }
  const navy = PdfColor.fromInt(0xFF14263D);
  const pale = PdfColor.fromInt(0xFFF4F5F8);
  const edge = PdfColor.fromInt(0xFFB6C0CB);
  pw.Widget cell(String text, {bool head = false, bool name = false,
      bool bad = false}) => pw.Padding(
    padding: const pw.EdgeInsets.symmetric(horizontal: 3, vertical: 5),
    child: pw.Text(text, textAlign: name ? pw.TextAlign.right : pw.TextAlign.center,
      style: pw.TextStyle(font: font, fontSize: head ? 8 : 7.2,
        color: head ? PdfColors.white : bad ? PdfColors.red800 : PdfColors.black,
        fontWeight: head ? pw.FontWeight.bold : pw.FontWeight.normal)));
  final pdf = pw.Document();
  pdf.addPage(pw.MultiPage(
    pageFormat: invoicePageFormat(paper),
    maxPages: 1000,
    margin: thermal ? const pw.EdgeInsets.all(7) :
      const pw.EdgeInsets.fromLTRB(18, 16, 18, 25),
    theme: pw.ThemeData.withFont(base: font, bold: font),
    textDirection: pw.TextDirection.rtl,
    footer: (context) => pw.Center(child: pw.Text(
      'صفحة ' + context.pageNumber.toString() + ' من ' +
      context.pagesCount.toString(), style: pw.TextStyle(font: font, fontSize: 8))),
    build: (_) => [
      pw.Center(child: pw.Column(children: [
        pw.Image(logo, height: thermal ? 28 : 43),
        pw.Text('VIB ALAA ELGNDY - للتجارة والتوزيع',
          style: pw.TextStyle(font: font, fontSize: thermal ? 10 : 15,
            fontWeight: pw.FontWeight.bold, color: navy)),
        pw.SizedBox(height: 4),
        pw.Text('جرد مخزني - ' + (stockScope == 'main' ?
          'المخزون الرئيسي' : 'الرئيسي وجميع الفروع'),
          style: pw.TextStyle(font: font, fontSize: thermal ? 9 : 13)),
        pw.Text('الفئة: ' + category + '   |   التاريخ: ' +
          DateFormat('dd/MM/yyyy HH:mm').format(DateTime.now()),
          style: pw.TextStyle(font: font, fontSize: thermal ? 7 : 9)),
      ])),
      pw.SizedBox(height: 8),
      pw.Text('عدد الأصناف: ' + rows.length.toString() +
        '   |   أصناف برصيد سالب: ' + negative.toString(),
        style: pw.TextStyle(font: font, fontSize: thermal ? 8 : 10)),
      pw.Text('الإجمالي بسعر التكلفة: ' + money(totalCost) + ' ج.م',
        style: pw.TextStyle(font: font, fontSize: thermal ? 9 : 12,
          fontWeight: pw.FontWeight.bold)),
      pw.Text('الإجمالي بسعر البيع: ' + money(totalSale) + ' ج.م',
        style: pw.TextStyle(font: font, fontSize: thermal ? 8 : 10)),
      if (unconfirmed) pw.Text(
        'نسخة غير معتمدة: هناك بيانات محلية أو مزامنة معلقة',
        style: pw.TextStyle(font: font, fontSize: 9, color: PdfColors.red800)),
      pw.SizedBox(height: 9),
      if (!thermal)
        pw.Table(
          border: pw.TableBorder.all(color: edge, width: .45),
          columnWidths: const {
            0: pw.FlexColumnWidth(.4), 1: pw.FlexColumnWidth(3.1),
            2: pw.FlexColumnWidth(.65), 3: pw.FlexColumnWidth(.95),
            4: pw.FlexColumnWidth(1.25), 5: pw.FlexColumnWidth(.95),
            6: pw.FlexColumnWidth(1.25),
          },
          children: [
            pw.TableRow(repeat: true,
              decoration: const pw.BoxDecoration(color: navy),
              children: [
                cell('م', head: true), cell('اسم الصنف', head: true, name: true),
                cell('الكمية', head: true), cell('سعر التكلفة', head: true),
                cell('إجمالي التكلفة', head: true),
                cell('سعر البيع', head: true), cell('إجمالي البيع', head: true),
              ]),
            for (var i = 0; i < rows.length; i++)
              pw.TableRow(
                decoration: i.isOdd ? const pw.BoxDecoration(color: pale) : null,
                children: [
                  cell((i + 1).toString()),
                  cell((rows[i]['name'] ?? '').toString(), name: true),
                  cell(money(value(rows[i], 'quantity')),
                    bad: value(rows[i], 'quantity') < 0),
                  cell(money(value(rows[i], 'purchasePrice'))),
                  cell(money(value(rows[i], 'quantity') * value(rows[i], 'purchasePrice')),
                    bad: value(rows[i], 'quantity') < 0),
                  cell(money(value(rows[i], 'price'))),
                  cell(money(value(rows[i], 'quantity') * value(rows[i], 'price')),
                    bad: value(rows[i], 'quantity') < 0),
                ]),
          ])
      else
        for (var i = 0; i < rows.length; i++)
          pw.Container(
            padding: const pw.EdgeInsets.symmetric(vertical: 3),
            decoration: const pw.BoxDecoration(
              border: pw.Border(bottom: pw.BorderSide(color: edge, width: .35))),
            child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch,
              children: [
                pw.Text((i + 1).toString() + '. ' +
                  (rows[i]['name'] ?? '').toString(),
                  style: pw.TextStyle(font: font, fontSize: 8)),
                pw.Text('كمية: ' + money(value(rows[i], 'quantity')) +
                  ' | شراء: ' + money(value(rows[i], 'purchasePrice')) +
                  ' | إجمالي: ' +
                    money(value(rows[i], 'quantity') * value(rows[i], 'purchasePrice')),
                  style: pw.TextStyle(font: font, fontSize: 7,
                    color: value(rows[i], 'quantity') < 0 ?
                      PdfColors.red800 : PdfColors.black)),
              ])),
      pw.SizedBox(height: 8),
      pw.Text('إجمالي الجرد بالتكلفة: ' + money(totalCost) + ' ج.م',
        style: pw.TextStyle(font: font, fontSize: thermal ? 10 : 12,
          color: navy, fontWeight: pw.FontWeight.bold)),
      if (!thermal) pw.Text(
        'الكميات المعروضة أرصدة فعلية مسجلة. تفاصيل المباع والمرتجع '
        'تحتاج مراجعة سجل الحركات ولا تُستنتج من الرصيد الحالي.',
        style: pw.TextStyle(font: font, fontSize: 8)),
    ],
  ));
  return pdf.save();
}

Future<void> printInventoryAudit(BuildContext context, String category,
    List<Map<String, dynamic>> rows, String paper,
    {String stockScope = 'main', bool unconfirmed = false}) async {
  try {
    final bytes = await buildInventoryAuditPdf(category, rows, paper,
      stockScope: stockScope, unconfirmed: unconfirmed);
    await Printing.layoutPdf(
      name: 'VIB-INVENTORY-' + DateFormat('yyyyMMdd-HHmm').format(DateTime.now()) + '.pdf',
      onLayout: (_) async => bytes);
  } catch (error) {
    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('تعذر إنشاء جرد المخزون: ' + error.toString())));
  }
}

class ProfitReport extends StatefulWidget {
  const ProfitReport({super.key});
  @override State<ProfitReport> createState() => _ProfitReportState();
}

class _ProfitReportState extends State<ProfitReport> {
  String period = 'day';
  late DateTime start, end;
  @override void initState() {
    super.initState();
    final now = DateTime.now();
    start = DateTime(now.year, now.month, now.day);
    end = now;
  }
  void chooseProfitPeriod(String value) {
    final range = profitPresetRange(value, DateTime.now());
    setState(() { period = value; start = range.start; end = range.end; });
  }
  Future<void> chooseProfitBoundary(bool isStart) async {
    final current = isStart ? start : end;
    final date = await showDatePicker(context: context,
      initialDate: DateTime(current.year, current.month, current.day),
      firstDate: DateTime(2000), lastDate: DateTime(2100));
    if (date == null || !mounted) return;
    final time = await showTimePicker(context: context,
      initialTime: TimeOfDay(hour: current.hour, minute: current.minute));
    if (time == null || !mounted) return;
    final value = DateTime(date.year, date.month, date.day, time.hour, time.minute);
    setState(() { period = 'custom'; if (isStart) { start = value; } else { end = value; } });
  }
  String profitDateTime(DateTime value) => DateFormat('dd/MM/yyyy • HH:mm').format(value);
  @override Widget build(BuildContext context) {
    final queryEnd = profitPeriodQueryEnd(end, custom: period == 'custom');
    final validRange = queryEnd.isAfter(start);
    return Column(children: [
      Padding(padding: const EdgeInsets.symmetric(horizontal:8), child: Row(children:[
        Expanded(child:OutlinedButton.icon(key:const ValueKey('profit-from-button'),
          style:OutlinedButton.styleFrom(foregroundColor:vibBlue,side:const BorderSide(color:vibBlue)),
          onPressed:()=>chooseProfitBoundary(true),icon:const Icon(Icons.calendar_month),
          label:Text('من ${profitDateTime(start)}',maxLines:1,overflow:TextOverflow.ellipsis))),
        const SizedBox(width:6),
        Expanded(child:OutlinedButton.icon(key:const ValueKey('profit-to-button'),
          style:OutlinedButton.styleFrom(foregroundColor:vibBlue,side:const BorderSide(color:vibBlue)),
          onPressed:()=>chooseProfitBoundary(false),icon:const Icon(Icons.schedule),
          label:Text(period == 'custom' ? 'إلى ${profitDateTime(end)}' : 'إلى ${DateFormat('dd/MM/yyyy').format(end)} نهاية اليوم',maxLines:1,overflow:TextOverflow.ellipsis))),
      ])),
      Text(validRange ? 'الفترة: ${profitDateTime(start)} إلى ${period == 'custom' ? profitDateTime(end) : '${DateFormat('dd/MM/yyyy').format(end)} نهاية اليوم'}' : 'وقت النهاية لازم يكون بعد وقت البداية',
        textAlign:TextAlign.center,style:TextStyle(color:validRange ? homeGold : homeGold,fontWeight:FontWeight.w700)),
      if(!validRange) const Expanded(child:SizedBox.shrink()) else Expanded(child: StreamBuilder<QuerySnapshot<Map<String,dynamic>>>(
        stream:db.collection('sales').where('createdAt',isGreaterThanOrEqualTo:Timestamp.fromDate(start))
          .where('createdAt',isLessThan:Timestamp.fromDate(queryEnd)).snapshots(),
        builder:(context,salesSnap) {
          if(salesSnap.hasError) return const Center(child:Text('تعذر تحميل المبيعات'));
          if(!salesSnap.hasData) return const Center(child:CircularProgressIndicator());
          return StreamBuilder<QuerySnapshot<Map<String,dynamic>>>(
            stream:db.collection('salesReturns').where('createdAt',isGreaterThanOrEqualTo:Timestamp.fromDate(start))
              .where('createdAt',isLessThan:Timestamp.fromDate(queryEnd)).snapshots(),
            builder:(context,returnsSnap) {
              if(returnsSnap.hasError) return const Center(child:Text('تعذر تحميل المرتجعات'));
              if(!returnsSnap.hasData) return const Center(child:CircularProgressIndicator());
              return StreamBuilder<QuerySnapshot<Map<String,dynamic>>>(
                stream:db.collection('accountMovements').where('accountType',isEqualTo:'expenses').snapshots(),
                builder:(context,expensesSnap) {
                  if(expensesSnap.hasError) return const Center(child:Text('تعذر تحميل المصروفات'));
                  if(!expensesSnap.hasData) return const Center(child:CircularProgressIndicator());
                  try {
                    final result = _buildProfitData(salesSnap.data!.docs, returnsSnap.data!.docs,
                      expensesSnap.data!.docs,start,queryEnd);
                    Widget metric(String label,String value,{bool loss=false}) => ListTile(
                      title:Text(label,style:TextStyle(color:homeGold,fontWeight:FontWeight.w700)),
                      trailing:Text(value,style:TextStyle(color:loss ? homeGold : homeGold,fontWeight:FontWeight.bold)));
                    return ListView(padding:const EdgeInsets.all(16),children:[
                      metric('عدد فواتير البيع','${result.salesCount}'),
                      metric('عدد المرتجعات خلال الفترة','${result.returnsCount}'),
                      metric('صافي المبيعات بعد المرتجعات',_prMoney(result.revenue)),
                      metric('تكلفة الأصناف المعروفة',_prMoney(result.knownCost)),
                      metric('المصروفات',_prMoney(result.expenses)),
                      metric('الربح الإجمالي',_profitLabel(result.gross)),
                      metric('صافي الربح/الخسارة بعد المصروفات',_profitLabel(result.net),loss:(result.net ?? 0)<0),
                      if(result.missingCost>0) Text('تنبيه: تكلفة الشراء وقت البيع غير محفوظة في ${result.missingCost} بند. الربح غير مكتمل.'),
                      const SizedBox(height:16),
                      const Text('التقرير يحسب التكلفة المثبتة في فاتورة البيع، ولا يغير الفواتير أو المخزون أو الأرصدة.'),
                    ]);
                  } catch (error) {
                    return const Center(child:Text('تعذر حساب الربح: توجد بيانات غير مكتملة أو غير صحيحة'));
                  }
                });
            });
        },
      )),
    ]);
  }
}

class Purchases extends StatefulWidget {
  final bool owner;
  const Purchases({super.key, this.owner = true});
  @override State<Purchases> createState()=>_PurchasesState();
}
class _PurchasesState extends State<Purchases>{
  int _visibleLimit = 100;
  late Stream<QuerySnapshot<Map<String, dynamic>>> _purchaseStream =
      purchaseQuery().limit(_visibleLimit).snapshots();
  Query<Map<String,dynamic>> purchaseQuery()=>widget.owner ? db.collection('purchases').orderBy('createdAt',descending:true) : db.collection('purchases').where('actorId',isEqualTo:FirebaseAuth.instance.currentUser!.uid);
  void _showOlderPurchases() {
    setState(() {
      _visibleLimit += 100;
      _purchaseStream = purchaseQuery().limit(_visibleLimit).snapshots();
    });
  }
  bool get owner=>widget.owner;
  // Viewing purchases must not backfill all historical serial numbers.
  // Invoice numbering for NEW purchases remains in their save transaction.
  @override void initState(){super.initState();}
  @override
  Widget build(BuildContext context) => Column(children: [
    Padding(padding: const EdgeInsets.fromLTRB(10,8,10,4), child: Column(children: [
      Row(children: [
        Expanded(child: FilledButton.icon(style: FilledButton.styleFrom(visualDensity: VisualDensity.compact, padding: const EdgeInsets.symmetric(horizontal:4)), onPressed: () => purchaseDialog(context,owner:owner), icon: const Icon(Icons.add, size:18), label: const Text('فاتورة جديدة', maxLines:1, overflow:TextOverflow.ellipsis))),
        if(owner) const SizedBox(width:6),
        if(owner) Expanded(child: OutlinedButton.icon(style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact, padding: const EdgeInsets.symmetric(horizontal:4)), onPressed: () => openVibReport(context, 'تقرير حركة المشتريات', const InvoiceMovementReportPage(type: 'purchases')),
          icon: const Icon(Icons.summarize_outlined, size:18), label: const Text('تقرير الحركة', maxLines:1, overflow:TextOverflow.ellipsis))),
      ]),
      if(owner) Padding(padding: const EdgeInsets.only(top: 4),
        child: SizedBox(width: double.infinity, child: OutlinedButton.icon(
          key: const ValueKey('purchases-full-ledger-shortcut'),
          onPressed: () => openVibReport(context, 'كل فواتير المشتريات من البداية', const InvoiceHistoryPage(type: 'purchases')),
          icon: const Icon(Icons.all_inbox_outlined, size: 18),
          label: const Text('عرض جميع فواتير المشتريات القديمة والجديدة')))),
      if(owner) Padding(padding:const EdgeInsets.only(top:4),child:Row(children: [
        Expanded(child: OutlinedButton.icon(style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact, padding: const EdgeInsets.symmetric(horizontal:4)), onPressed: () => findInvoiceForEdit(context, 'purchases'), icon: const Icon(Icons.edit_note, size:18), label: const Text('تعديل فاتورة', maxLines:1, overflow:TextOverflow.ellipsis))),
        const SizedBox(width:6),
        Expanded(child: OutlinedButton.icon(style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact, padding: const EdgeInsets.symmetric(horizontal:4)), onPressed: () => scannedPurchaseDialog(context), icon: const Icon(Icons.camera_alt, size:18), label: const Text('تصوير فاتورة', maxLines:1, overflow:TextOverflow.ellipsis))),
      ])),
      if(owner) Padding(padding: const EdgeInsets.only(top: 4),
        child: SizedBox(width: double.infinity, child: OutlinedButton.icon(
          style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact,
            minimumSize: const Size(0, 36)),
          icon: const Icon(Icons.inventory_2_outlined, size: 18),
          label: const Text('تقرير حركة صنف في المشتريات'),
          onPressed: () => openVibReport(context, 'حركة صنف - المشتريات',
            const ProductInvoiceMovementPage(type: 'purchases'))))),
    ])),
    Expanded(child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _purchaseStream,
      builder: (context, snap) {
        if (snap.hasError) return const Center(child: Text('تعذر تحميل المشتريات'));
        if (!snap.hasData) return const Center(child: CircularProgressIndicator());
        final rows = snap.data!.docs.where((d) =>
          visibleAfterReset(d.data()) && d.data()['status'] != 'cancelled').toList();
        final groupedRows = vibGroupLegacyPurchases([
          for (final row in rows) VibPurchaseRow(row.id, row.data()),
        ]);
        final hasOlder = snap.data!.docs.length >= _visibleLimit;
        final loading = snap.connectionState == ConnectionState.waiting;
        if (rows.isEmpty && !hasOlder) return const Center(child: Text('لا توجد فواتير مشتريات بعد'));
        return ListView.builder(
          itemCount: groupedRows.length + 1,
          itemBuilder: (context, index) {
          if (index == groupedRows.length) {
            return Padding(padding: const EdgeInsets.all(16), child: Column(children: [
              Text('المعروض: ${groupedRows.length} فاتورة مشتريات من ${rows.length} سجل محفوظ'),
              if (hasOlder || loading) OutlinedButton.icon(
                onPressed: loading ? null : _showOlderPurchases,
                icon: loading ? const SizedBox(width:18,height:18,child:CircularProgressIndicator(strokeWidth:2)) : const Icon(Icons.expand_more),
                label: Text(loading ? 'جاري تحميل الفواتير…' : 'عرض فواتير أقدم'),
              ) else const Text('نهاية فواتير المشتريات'),
            ]));
          }
          final d = groupedRows[index];
          final p = d.data;
          return Card(child: ListTile(
            leading: const Icon(Icons.receipt_long_outlined, color: gold),
            title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${p['supplierName'] ?? ''}'.trim().isEmpty ? 'مورد غير مسمى' : '${p['supplierName']}',
                style: const TextStyle(color: homeGold, fontWeight: FontWeight.bold, fontSize: 16)),
              Text('رقم الفاتورة: ${invoiceDisplayNumber('purchases',d.id,p)}'),
            ]),
            subtitle: Text('${formatDate(p['createdAt'])}${p['status'] == 'returned' ? ' • مرتجع' : ''}${d.grouped ? ' • ${d.sources.length} أصناف أصلية مجمعة' : ''}'),
            trailing: SizedBox(width: 94, child: Column(
              mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.end, children: [
                Text('${vibVoucherMoney(p['total'])} ج.م', maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: homeGold, fontWeight: FontWeight.bold, fontSize: 12)),
                if (owner)
                  SizedBox(height: 30, child: PurchaseInvoiceDeleteButton(
                    invoiceId: d.id, invoice: p, grouped: d.grouped)),
              ])),
            onTap: () => showVibGroupedPurchase(context, d),
          ));
        });
      },
    )),
  ]);
}

String formatDate(dynamic value) => value is Timestamp ? DateFormat('dd/MM/yyyy HH:mm').format(value.toDate()) : 'جارٍ الحفظ';

class ScannedLine {
  String? productId;
  final quantity = TextEditingController(text: '1');
  final cost = TextEditingController();
  final sellingPrice = TextEditingController();
  bool sellingPriceEdited = false;
  final discount = PurchaseDiscountDraft();
  ScannedLine({this.productId});
  void dispose() { quantity.dispose(); cost.dispose(); sellingPrice.dispose(); }
}

String _ocrKey(String value) => value.toLowerCase().replaceAll(RegExp(r'[^a-z0-9\u0621-\u064a]'), '');
String _ocrNumber(String value) => value.replaceAllMapped(RegExp(r'[٠-٩]'), (m) => '${m.group(0)!.runes.first - 0x660}').replaceAll('٫', '.').replaceAll('٬', '');

Future<void> scannedPurchaseDialog(BuildContext context) async {
  final products = await db.collection('products').where('active', isEqualTo: true).get();
  final suppliers = await db.collection('suppliers').get();
  if (!context.mounted) return;
  if (products.docs.isEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('أضف الأصناف أولًا'))); return;
  }
  final source = await showModalBottomSheet<ImageSource>(context: context, builder: (c) => SafeArea(child: Column(mainAxisSize: MainAxisSize.min, children: [
    ListTile(leading: const Icon(Icons.camera_alt), title: const Text('التقاط صورة'), onTap: () => Navigator.pop(c, ImageSource.camera)),
    ListTile(leading: const Icon(Icons.photo_library), title: const Text('اختيار صورة'), onTap: () => Navigator.pop(c, ImageSource.gallery)),
  ])));
  if (source == null) return;
  XFile? photo;
  try { photo = await ImagePicker().pickImage(source: source, imageQuality: 90, maxWidth: 2400); }
  catch (e) { if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('تعذر فتح الكاميرا: $e'))); return; }
  if (photo == null || !context.mounted) return;
  final notice = ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('جاري قراءة الفاتورة...'), duration: Duration(minutes: 1)));
  String text = '';
  try { text = await TesseractOcr.extractText(photo.path, config: const OCRConfig(language: 'ara+eng', engine: OCREngine.tesseract)); }
  catch (_) { if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تعذرت القراءة التلقائية. يمكنك إدخال الفاتورة يدويًا.'))); }
  notice.close();
  if (!context.mounted) return;
  String? supplierId;
  final addedSuppliers=<String,Map<String,dynamic>>{};
  final whole = _ocrKey(text);
  for (final s in suppliers.docs) {
    final name = _ocrKey('${s.data()['name'] ?? ''}');
    if (name.length >= 3 && whole.contains(name)) { supplierId = s.id; break; }
  }
  final lines = <ScannedLine>[];
  for (final row in text.split('\n')) {
    final normalized = _ocrKey(row);
    for (final p in products.docs) {
      final name = _ocrKey('${p.data()['name'] ?? ''}');
      if (name.length >= 3 && normalized.contains(name) && !lines.any((e) => e.productId == p.id)) {
        lines.add(ScannedLine(productId: p.id)); break;
      }
    }
  }
  if (lines.isEmpty) lines.add(ScannedLine());
  final invoice = TextEditingController();
  final paid = TextEditingController(text: '0');
  final markup = TextEditingController();
  final scannedPurchaseRef = db.collection('purchases').doc();
  bool saving = false;
  await showDialog<void>(context: context, barrierDismissible: false, builder: (outer) => StatefulBuilder(builder: (c, update) => AlertDialog(
    title: const Text('مراجعة فاتورة المشتريات'),
    content: SizedBox(width: 500, child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
      Image.file(File(photo!.path), height: 140),
      const Text('راجع المورد والكمية وسعر الشراء لكل صنف؛ القراءة من الصورة قد تخطئ.', style: TextStyle(color: homeGold,fontWeight:FontWeight.w700)),
      ExpansionTile(title: const Text('النص المستخرج من الصورة'), children: [SelectableText(text.isEmpty ? 'لم يتم التعرف على النص' : text)]),
      DropdownButtonFormField<String>(key:ValueKey(supplierId),initialValue: supplierId, isExpanded: true, decoration: const InputDecoration(labelText: 'المورد *'), items: [
        for(final d in suppliers.docs.where((d)=>d.data()['active'] != false)) DropdownMenuItem(value:d.id,child:Text('${d.data()['name']}',overflow:TextOverflow.ellipsis)),
        for(final entry in addedSuppliers.entries) DropdownMenuItem(value:entry.key,child:Text('${entry.value['name']}',overflow:TextOverflow.ellipsis)),
      ], onChanged: saving ? null : (v) => update(() => supplierId = v)),
      FilledButton.icon(icon:const Icon(Icons.person_add_alt_1),label:const Text('إضافة مورد'),
        onPressed:saving ? null : () async {
          final result=await createInvoiceParty(c,'suppliers',true);
          if(result != null && c.mounted) update(() {addedSuppliers[result.id]=result.data;supplierId=result.id;});
        }),
      TextField(controller: invoice, decoration: const InputDecoration(labelText: 'رقم فاتورة المورد')),
      for (var i = 0; i < lines.length; i++) Card(key: ObjectKey(lines[i]), child: Padding(padding: const EdgeInsets.all(8), child: Column(children: [
        Row(children: [Expanded(child: Text('الصنف ${i + 1}')), IconButton(icon: const Icon(Icons.delete, color: Colors.redAccent), onPressed: saving ? null : () => update(() => lines.removeAt(i).dispose()))]),
        DropdownButtonFormField<String>(initialValue: lines[i].productId, isExpanded: true, decoration: const InputDecoration(labelText: 'الصنف المسجل *'), items: products.docs.map((d) => DropdownMenuItem(value: d.id, child: Text('${d.data()['name']}', overflow: TextOverflow.ellipsis))).toList(), onChanged: saving ? null : (v) => update(() => lines[i].productId = v)),
        TextField(controller: lines[i].quantity, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'الكمية *')),
        TextField(controller: lines[i].cost, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'سعر الشراء للوحدة *')),
      ]))),
      TextButton.icon(onPressed: saving || lines.length >= 30 ? null : () => update(() => lines.add(ScannedLine())), icon: const Icon(Icons.add), label: const Text('إضافة صنف')),
      TextField(controller: paid, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'المدفوع للمورد الآن')),
      TextField(controller: markup, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'زيادة سعر البيع % (اختياري؛ مثل 5 أو 10)'), onChanged: (_) => update(() {})),
      if (double.tryParse(_ocrNumber(markup.text.replaceAll(',', '.'))) case final percent?)
        for (final row in lines)
          if (row.productId != null)
            if (double.tryParse(_ocrNumber(row.cost.text.replaceAll(',', '.'))) case final cost?)
              Text('${products.docs.firstWhere((p) => p.id == row.productId).data()['name']}: سعر البيع المقترح ${(cost * (1 + percent / 100)).toStringAsFixed(2)} ج.م'),
    ]))),
    actions: [TextButton(onPressed: saving ? null : () => Navigator.pop(c), child: const Text('إلغاء')), FilledButton(onPressed: saving ? null : () async {
      final entries = <({String id, int qty, double cost})>[];
      var total = 0.0;
      for (final row in lines) {
        final qty = int.tryParse(_ocrNumber(row.quantity.text.trim()));
        final cost = double.tryParse(_ocrNumber(row.cost.text.trim().replaceAll(',', '.')));
        if (row.productId == null || qty == null || qty <= 0 || cost == null || !cost.isFinite || cost < 0 || entries.any((e) => e.id == row.productId)) {
          ScaffoldMessenger.of(c).showSnackBar(const SnackBar(content: Text('راجع كل صنف وكمية وسعر؛ لا تكرر الصنف'))); return;
        }
        entries.add((id: row.productId!, qty: qty, cost: cost)); total += qty * cost;
      }
      final payment = double.tryParse(_ocrNumber(paid.text.trim().replaceAll(',', '.')));
      final increase = markup.text.trim().isEmpty ? null : double.tryParse(_ocrNumber(markup.text.trim().replaceAll(',', '.')));
      if (markup.text.trim().isNotEmpty && (increase == null || !increase.isFinite || increase < 0 || increase > 1000)) {
        ScaffoldMessenger.of(c).showSnackBar(const SnackBar(content: Text('اكتب نسبة زيادة صحيحة من 0 إلى 1000'))); return;
      }
      if (!total.isFinite || supplierId == null || payment == null || !payment.isFinite || payment < 0 || payment > total) {
        ScaffoldMessenger.of(c).showSnackBar(const SnackBar(content: Text('اختر المورد وتأكد من المبلغ المدفوع'))); return;
      }
      update(() => saving = true);
      try {
        final supplier = addedSuppliers[supplierId] ?? suppliers.docs.firstWhere((e) => e.id == supplierId).data();
        final purchaseRef = scannedPurchaseRef;
        final requestKey=jsonEncode({'supplierId':supplierId,
          'items':entries.map((e)=>[e.id,e.qty,e.cost]).toList(),
          'paid':payment,'invoice':invoice.text.trim(),'markup':increase});
        await db.runTransaction((tx) async {
          final previous=await tx.get(purchaseRef);
          if(previous.exists) {
            if(previous.data()?['requestKey']!=requestKey) {
              throw StateError('فاتورة التصوير محفوظة ببيانات مختلفة؛ راجع قائمة المشتريات');
            }
            return;
          }
          final supplierRef = db.collection('suppliers').doc(supplierId);
          final supplierSnap = await tx.get(supplierRef);
          if (!supplierSnap.exists) throw StateError('المورد غير موجود');

          final stocks = <String, DocumentSnapshot<Map<String, dynamic>>>{};
          final purchaseProducts = <String, DocumentSnapshot<Map<String,dynamic>>>{};
          for (final e in entries) {
            stocks[e.id] = await tx.get(db.collection('stock').doc('main_${e.id}'));
            purchaseProducts[e.id] = await tx.get(db.collection('products').doc(e.id));
          }

          final before = (supplierSnap.data()?['balance'] as num?)?.toDouble() ?? 0;
          final cashRef = db.collection('settings').doc('cash');
          final cashSnapshot = await tx.get(cashRef);
          final invoiceSerial=await readInvoiceSerial(tx,'purchases',purchaseRef.id);
          final cashBefore = (cashSnapshot.data()?['balance'] as num?)?.toDouble() ?? 0;
          if (cashBefore < payment) throw Exception('رصيد الصندوق لا يكفي لسداد المشتريات');
          writeInvoiceSerial(tx,invoiceSerial);
          final due = total - payment;
          final actor = FirebaseAuth.instance.currentUser!.uid;
          final items = <Map<String, dynamic>>[];
          if (payment > 0) {
            tx.set(cashRef, {'balance': cashBefore - payment, 'updatedAt': FieldValue.serverTimestamp()}, SetOptions(merge: true));
            tx.set(db.collection('accountMovements').doc(), {'accountType': 'cash', 'kind': 'purchasePayment', 'amount': payment, 'delta': -payment, 'balanceBefore': cashBefore, 'balanceAfter': cashBefore - payment, 'accountId': supplierId, 'accountName': supplier['name'], 'referenceId': purchaseRef.id, 'reason': 'سداد فاتورة مشتريات', 'actorId': actor, 'createdAt': FieldValue.serverTimestamp()});
          }

          tx.update(supplierRef, {'balance': before + due, 'updatedAt': FieldValue.serverTimestamp()});

          for (final e in entries) {
            final p = purchaseProducts[e.id]?.data();
            if(p == null || p['active'] != true) throw StateError('الصنف غير متاح');
            final old = (stocks[e.id]?.data()?['quantity'] as num?)?.toInt() ?? 0;
            final lineTotal = e.qty * e.cost;
            final costFields = weightedPurchaseFields(p,old,e.qty,e.cost,purchaseRef.id);

            items.add({
              'productId': e.id,
              'productName': p['name'],
              'quantity': e.qty,
              'unitCost': e.cost,
              'lineTotal': lineTotal,
              'stockBeforePurchase':old,
              'averageCostBeforePurchase':p['purchasePrice'],
              'averageCostAfterPurchase':costFields['purchasePrice'],
            });

            tx.set(db.collection('stock').doc('main_${e.id}'), {
              'branchId': 'main',
              'productId': e.id,
              'quantity': old + e.qty,
            }, SetOptions(merge: true));

            tx.update(db.collection('products').doc(e.id), {
              ...costFields,
              'lastPurchaseId': purchaseRef.id,
              'lastPurchaseAt': FieldValue.serverTimestamp(),
              if (increase != null) 'price': double.parse((e.cost * (1 + increase / 100)).toStringAsFixed(2)),
              'updatedAt': FieldValue.serverTimestamp(),
            });

            tx.set(db.collection('stockMovements').doc(), {
              'productId': e.id,
              'productName': p['name'],
              'branchId': 'main',
              'kind': 'purchase',
              'quantity': e.qty,
              'balanceAfter': old + e.qty,
              'referenceId': purchaseRef.id,
              'actorId': actor,
              'createdAt': FieldValue.serverTimestamp(),
            });
          }

          tx.set(purchaseRef, {
            'invoiceNumber': invoice.text.trim(),
                  'internalNumber': invoiceSerial.data['internalNumber'],
                  'invoiceBarcode': invoiceSerial.data['invoiceBarcode'],
            'source': 'camera',
            'requestKey':requestKey,
            'supplierPreviousBalance': before,
            'supplierBalanceAfter': before + due,
            'supplierId': supplierId,
            'supplierName': supplier['name'],
            'items': items,
            'itemCount': items.length,
            'total': total,
            'paid': payment,
                  'cashPosted': true,
            'due': due,
            'status': 'completed',
            'actorId': actor,
            'createdAt': FieldValue.serverTimestamp(),
            if (items.length == 1) 'productId': items.first['productId'],
            if (items.length == 1) 'productName': items.first['productName'],
            if (items.length == 1) 'quantity': items.first['quantity'],
            if (items.length == 1) 'unitCost': items.first['unitCost'],
          });

          tx.set(db.collection('accountMovements').doc(), {
            'accountType': 'suppliers',
            'accountId': supplierId,
            'accountName': supplier['name'],
            'kind': 'purchase',
            'amount': due,
            'balanceBefore': before,
            'balanceAfter': before + due,
            'referenceId': purchaseRef.id,
            'paid': payment,
            'createdAt': FieldValue.serverTimestamp(),
            'actorId': actor,
          });
        });
        if (c.mounted) Navigator.pop(c);
        if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تم حفظ الفاتورة وتحديث المخزون وحساب المورد')));
      } catch (e) {
        if (c.mounted) { update(() => saving = false); ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text('تعذر الحفظ: $e'))); }
      }
    }, child: const Text('تأكيد وحفظ'))],
  )));
  for (final row in lines) { row.dispose(); }
  invoice.dispose(); paid.dispose(); markup.dispose();
}

Future<String?> pickPurchaseProduct(
  BuildContext context,
  List<DocumentSnapshot<Map<String, dynamic>>> products,
  Set<String> excluded,
) => showInvoiceProductChoices(context,
  products:[for(final p in products) (id:p.id,name:'${p.data()?['name'] ?? ''}')],
  excluded:excluded,productCodes:{for(final p in products) p.id:catalogProductCodes(p.data())},
  unitCosts:{for(final p in products) p.id:p.data()?['purchasePrice'] as num?},
  stockStreamFor:invoiceMainStock,
);
double purchaseInvoicePayment(double total, bool credit, String paid) => credit
    ? double.tryParse(paid.trim().replaceAll(',', '.')) ?? -1 : total;

// The owner-facing purchase editor always includes the selling-price field.
// Keep it visible in the manager APK even if a future navigation path
// accidentally passes owner=false; employee app still hides the control.
bool purchaseEditorShowsSalePrice({required bool owner, required bool employeeApp}) =>
    owner || !employeeApp;

class PurchaseInvoiceLine extends StatefulWidget {
  final int number;
  final String name;
  final TextEditingController cost, quantity;
  final TextEditingController? sellingPrice;
  final VoidCallback? onSellingPriceChanged;
  final bool enabled;
  final bool priceEditable;
  final bool totalEditable;
  final bool discountEditable;
  final bool showProductActions;
  final PurchaseDiscountDraft? discountDraft;
  final VoidCallback onChoose, onDelete, onChanged;
  const PurchaseInvoiceLine({super.key, required this.number, required this.name, required this.cost,
    required this.quantity, this.sellingPrice, this.onSellingPriceChanged, required this.enabled, required this.onChoose, required this.onDelete, required this.onChanged,this.priceEditable = true,this.totalEditable = false,this.discountEditable=false,this.discountDraft,this.showProductActions=true});
  @override
  State<PurchaseInvoiceLine> createState() => _PurchaseInvoiceLineState();
}

class _PurchaseInvoiceLineState extends State<PurchaseInvoiceLine> {
  final _total = TextEditingController();
  final _discount = TextEditingController();
  late PurchaseDiscountDraft _draft;
  String? _discountError;
  bool _updatingCost = false;
  String? _totalError;
  String _percentText(double value) => widget.discountEditable
    ? value.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '')
    : value.toString();
  @override
  void initState() {
    super.initState();
    _draft = widget.discountDraft ?? PurchaseDiscountDraft();
    _draft.baseCost ??= double.tryParse(widget.cost.text.replaceAll(',', '.')) ?? 0;
    _discount.text = _percentText(_draft.percent);
    widget.cost.addListener(_costChanged);
    widget.quantity.addListener(_syncTotal);
    _syncTotal();
  }
  @override
  void didUpdateWidget(covariant PurchaseInvoiceLine oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.cost != widget.cost || oldWidget.quantity != widget.quantity) {
      oldWidget.cost.removeListener(_costChanged);
      oldWidget.quantity.removeListener(_syncTotal);
      widget.cost.addListener(_costChanged);
      widget.quantity.addListener(_syncTotal);
      _syncTotal();
    }
  }
  void _costChanged() {
    if (_updatingCost) return;
    _draft.baseCost = double.tryParse(widget.cost.text.replaceAll(',', '.')) ?? 0;
    _draft.percent = 0;
    _discount.text = '0';
    _discountError = null;
    _syncTotal();
  }
  void _applyDiscount(String text) {
    final percent = double.tryParse(text.trim().replaceAll(',', '.'));
    final valid = percent != null && percent.isFinite && percent >= 0 && percent <= 100;
    _updatingCost = true;
    if (valid) {
      _draft.percent = percent;
      widget.cost.text = ((_draft.baseCost ?? 0) * (1 - percent / 100)).toString();
    } else {
      widget.cost.text = ''; // Existing invoice validation prevents saving an invalid discount.
    }
    _updatingCost = false;
    _syncTotal();
    setState(() => _discountError = valid ? null : 'من 0 إلى 100');
    widget.onChanged();
  }
  void _stepDiscount(double step) {
    final value = (double.tryParse(_discount.text.replaceAll(',', '.')) ?? _draft.percent);
    _discount.text = _percentText((value + step).clamp(0, 100).toDouble());
    _applyDiscount(_discount.text);
  }
  void _syncTotal() {
    if (_updatingCost) return;
    final qty = int.tryParse(widget.quantity.text.trim()) ?? 0;
    final cost = double.tryParse(widget.cost.text.trim().replaceAll(',', '.')) ?? 0;
    final value = qty * cost;
    final text = value.isFinite ? value.toStringAsFixed(2) : '';
    if (_total.text != text) _total.text = text;
    _totalError = null;
  }
  void _costFromTotal(String text) {
    final qty = int.tryParse(widget.quantity.text.trim()) ?? 0;
    final amount = double.tryParse(text.trim().replaceAll(',', '.'));
    final valid = qty > 0 && amount != null && amount.isFinite && amount >= 0;
    _updatingCost = true;
    // Retain division precision: rounding the unit cost to cents changes
    // the supplier's line total when the quantity does not divide evenly.
    widget.cost.text = valid ? (amount / qty).toString() : '';
    if (valid) {
      final netCost = amount / qty;
      final base = _draft.baseCost ?? 0;
      if (base > 0 && netCost <= base) {
        _draft.percent = (1 - netCost / base) * 100;
      } else {
        _draft.baseCost = netCost;
        _draft.percent = 0;
      }
      _discount.text = _draft.percent.toStringAsFixed(2);
      _discountError = null;
    }
    _updatingCost = false;
    setState(() => _totalError = valid ? null : qty <= 0 ? 'أدخل العدد أولًا' : 'إجمالي غير صحيح');
    widget.onChanged();
  }
  @override
  void dispose() {
    widget.cost.removeListener(_costChanged);
    widget.quantity.removeListener(_syncTotal);
    _total.dispose();
    _discount.dispose();
    super.dispose();
  }
  @override
  Widget build(BuildContext context) {
    final number = widget.number, name = widget.name;
    final cost = widget.cost, quantity = widget.quantity;
    final enabled = widget.enabled, priceEditable = widget.priceEditable;
    final onChoose = widget.onChoose, onDelete = widget.onDelete, onChanged = widget.onChanged;
    final total = (int.tryParse(quantity.text.trim()) ?? 0) *
      (double.tryParse(cost.text.trim().replaceAll(',', '.')) ?? 0);
    Widget field(TextEditingController controller, String label, {bool integer = false}) => TextField(
      controller: controller, enabled: enabled && (integer || priceEditable), textAlign: TextAlign.center,
      style:TextStyle(fontSize:13,color:staffApp ? (integer ? homeGold : homeGold) : null,fontWeight:FontWeight.w700),
      onTapAlwaysCalled: true, onTap: () => selectInvoiceNumberText(controller),
      keyboardType: TextInputType.numberWithOptions(decimal: !integer),
      decoration: InputDecoration(filled:staffApp,fillColor:staffApp ? (integer ? const Color(0xFF665C16) : const Color(0xFF4A3514)) : null,labelText: label, floatingLabelBehavior: FloatingLabelBehavior.always,
        labelStyle: const TextStyle(fontSize: 11,fontWeight:FontWeight.w700), isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 5, vertical: 8), border: const OutlineInputBorder()),
      onChanged: (_) => onChanged());
    return Container(margin: const EdgeInsets.only(bottom: 5), padding: const EdgeInsets.all(5),
      decoration: BoxDecoration(color: const Color(0xFF121212), borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFF4A3A18))),
      child: Column(children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(padding: const EdgeInsets.only(top: 5), child: Text('$number.', style: const TextStyle(fontSize: 12, color: homeGold,fontWeight:FontWeight.w700))),
          const SizedBox(width: 5),
          Expanded(child: InkWell(onTap: enabled && widget.showProductActions ? onChoose : null,
            child: Padding(padding: const EdgeInsets.symmetric(vertical: 5),
              child: Text(name,softWrap:true,style:TextStyle(color:staffApp ? homeGold : null,fontSize:13,fontWeight:FontWeight.w700))))),
          if(widget.showProductActions) IconButton(tooltip: 'تغيير الصنف', onPressed: enabled ? onChoose : null,
            padding: EdgeInsets.zero, constraints: const BoxConstraints.tightFor(width: 30, height: 30),
            icon: const Icon(Icons.search, size: 18, color: gold)),
          if(widget.showProductActions) IconButton(tooltip: 'حذف البند', onPressed: enabled ? onDelete : null,
            padding: EdgeInsets.zero, constraints: const BoxConstraints.tightFor(width: 30, height: 30),
            icon: const Icon(Icons.delete_outline, size: 18, color: Colors.redAccent)),
        ]),
        const SizedBox(height: 3),
        Row(children: [
          Expanded(flex: 4, child: field(cost, 'السعر')),
          const SizedBox(width: 5), Expanded(flex: 2, child: field(quantity, 'العدد', integer: true)),
          const SizedBox(width: 5), Expanded(flex: 4, child: widget.totalEditable ? TextField(
            controller: _total, enabled: enabled && priceEditable, textAlign: TextAlign.center,
            onTapAlwaysCalled:true,onTap:()=>selectInvoiceNumberText(_total),
            style:TextStyle(fontSize:13,fontWeight:FontWeight.bold,color:staffApp ? Colors.white : homeGold),
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(filled:staffApp,fillColor:staffApp ? const Color(0xFF544100) : null,labelText: 'الإجمالي', errorText: _totalError,
              floatingLabelBehavior: FloatingLabelBehavior.always, labelStyle: const TextStyle(fontSize: 11,fontWeight:FontWeight.w700),
              isDense: true, contentPadding: const EdgeInsets.symmetric(horizontal: 5, vertical: 8),
              border: const OutlineInputBorder()), onChanged: _costFromTotal,
          ) : Container(padding:const EdgeInsets.all(5),decoration:BoxDecoration(color:staffApp ? const Color(0xFF544100) : null,borderRadius:BorderRadius.circular(5)),child:Column(children: [
            const Text('الإجمالي', style: TextStyle(fontSize: 11,fontWeight:FontWeight.w700)),
            FittedBox(fit: BoxFit.scaleDown, child: Text(total.toStringAsFixed(2),
              style:TextStyle(fontSize:14,fontWeight:FontWeight.bold,color:staffApp ? Colors.white : homeGold))),
          ]))),
          if (widget.sellingPrice != null) ...[
            const SizedBox(width: 5),
            Expanded(flex: 4, child: TextField(
              key: const ValueKey('purchase-item-dialog-sale-price'),
              controller: widget.sellingPrice,
              enabled: enabled,
              textAlign: TextAlign.center,
              onTapAlwaysCalled: true,
              onTap: () => selectInvoiceNumberText(widget.sellingPrice!),
              keyboardType: const TextInputType.numberWithOptions(decimal:true),
              style: const TextStyle(fontSize: 13, color: homeGold,
                fontWeight: FontWeight.bold),
              decoration: const InputDecoration(
                labelText: 'سعر البيع',
                floatingLabelBehavior: FloatingLabelBehavior.always,
                labelStyle: TextStyle(fontSize: 11, color: homeGold,fontWeight:FontWeight.w700),
                isDense: true, filled: true, fillColor: Color(0xFF3B3317),
                contentPadding: EdgeInsets.symmetric(horizontal: 4, vertical: 8),
                border: OutlineInputBorder(),
              ),
              onChanged: (_) {
                widget.onSellingPriceChanged?.call();
                onChanged();
              },
            )),
          ],
        ]),
        if(widget.totalEditable || widget.discountEditable) Padding(padding:const EdgeInsets.only(top:6),child:Row(children:[
          IconButton(tooltip:'تقليل نسبة الخصم',onPressed:enabled && (priceEditable || widget.discountEditable) ? ()=>_stepDiscount(-1) : null,
            constraints:const BoxConstraints.tightFor(width:32,height:32),padding:EdgeInsets.zero,
            icon:const Icon(Icons.remove,size:18,color:gold)),
          Expanded(child:TextField(controller:_discount,enabled:enabled && (priceEditable || widget.discountEditable),textAlign:TextAlign.center,
            onTapAlwaysCalled:true,onTap:()=>selectInvoiceNumberText(_discount),
            keyboardType:const TextInputType.numberWithOptions(decimal:true),style:const TextStyle(fontSize:12,fontWeight:FontWeight.w700),
            inputFormatters: widget.discountEditable ? [TextInputFormatter.withFunction((oldValue, newValue) =>
              RegExp(r'^\d*(?:[.,]\d{0,2})?$').hasMatch(newValue.text) ? newValue : oldValue)] : null,
            decoration:InputDecoration(labelText:'خصم %',errorText:_discountError,isDense:true,
              floatingLabelBehavior:FloatingLabelBehavior.always,contentPadding:const EdgeInsets.symmetric(horizontal:5,vertical:7),
              border:const OutlineInputBorder()),onChanged:_applyDiscount)),
          IconButton(tooltip:'زيادة نسبة الخصم',onPressed:enabled && (priceEditable || widget.discountEditable) ? ()=>_stepDiscount(1) : null,
            constraints:const BoxConstraints.tightFor(width:32,height:32),padding:EdgeInsets.zero,
            icon:const Icon(Icons.add,size:18,color:gold)),
        ])),
      ]));
  }
}


class ManagerSaleSettlementPanel extends StatelessWidget {
  final double total, previousBalance;
  final TextEditingController paid;
  final bool enabled;
  final VoidCallback onChanged;
  const ManagerSaleSettlementPanel({super.key,required this.total,required this.previousBalance,
    required this.paid,required this.enabled,required this.onChanged});
  @override
  Widget build(BuildContext context) {
    final payment = managerInvoicePayment(total,true,paid.text);
    final valid = payment.isFinite;
    final due = valid ? ((total-payment)*100).round()/100 : total;
    String money(double value) => '${vibVoucherMoney(value)} ج.م';
    Widget row(String label,double value,{bool strong=false,Color color=Colors.white}) =>
      Padding(padding:const EdgeInsets.symmetric(vertical:6),child:Row(children:[
        Expanded(child:Text(label,style:const TextStyle(color:Colors.white,fontSize:14,fontWeight:FontWeight.w700))),
        Flexible(child:Text(money(value),textAlign:TextAlign.end,style:TextStyle(
          color:color,fontSize:strong?17:14,fontWeight:strong?FontWeight.bold:FontWeight.w700))),
      ]));
    return _vibInvoicePanel(child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      row('صافي الفاتورة',total,strong:true,color:gold),
      row('الرصيد السابق',previousBalance),
      row('الإجمالي المستحق',previousBalance+total),
      const SizedBox(height:8),
      TextField(key:const ValueKey('manager-sale-actual-payment'),controller:paid,enabled:enabled,
        style:const TextStyle(color:Colors.white,fontSize:18,fontWeight:FontWeight.w700),
        keyboardType:const TextInputType.numberWithOptions(decimal:true),
        decoration:_vibInvoiceInput('المبلغ المستلم من العميل'),
        onChanged:(_)=>onChanged()),
      Wrap(spacing:8,children:[
        OutlinedButton(onPressed:enabled?(){paid.text=total.toStringAsFixed(2);onChanged();}:null,
          child:const Text('دفع كامل')),
        OutlinedButton(onPressed:enabled?(){paid.text='0';onChanged();}:null,child:const Text('آجل بالكامل')),
      ]),
      if(!valid) const Text('اكتب مبلغًا من صفر حتى صافي الفاتورة',style:TextStyle(color:homeGold,fontWeight:FontWeight.w700)),
      if(valid) ...[
        row('المدفوع',payment,color:homeGold),
        row('باقي هذه الفاتورة',due,strong:true,color:due>0?Colors.redAccent:homeGold),
        row('رصيد العميل بعد الفاتورة',previousBalance+due,strong:true,color:gold),
        Text(due>0?'نوع الفاتورة: آجل':'نوع الفاتورة: نقدي',style:const TextStyle(color:Colors.white,fontWeight:FontWeight.w700)),
      ],
    ]));
  }
}

class PurchaseSettlementPanel extends StatelessWidget {
  final double total, previousBalance;
  final bool credit, enabled, salesMode;
  final TextEditingController paid;
  final ValueChanged<bool> onModeChanged;
  final VoidCallback onChanged;
  final String partyLabel;
  const PurchaseSettlementPanel({super.key, required this.total, required this.previousBalance,
    required this.credit, required this.paid, required this.enabled, required this.onModeChanged, required this.onChanged,
    this.partyLabel = 'المورد', this.salesMode = false});
  @override
  Widget build(BuildContext context) {
    final payment = purchaseInvoicePayment(total, credit, paid.text);
    final due = payment.isFinite ? (total - payment).clamp(0, double.infinity).toDouble() : total;
    Widget money(String label, double value, {bool bold = false}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 2), child: Row(children: [
        Expanded(flex: 3, child: Text(label, style: const TextStyle(fontSize: 12,fontWeight:FontWeight.w700))),
        const SizedBox(width: 6), Expanded(flex: 2, child: Align(alignment: Alignment.centerLeft,
          child: FittedBox(fit: BoxFit.scaleDown, child: Text('${value.toStringAsFixed(2)} ج.م',
            style: TextStyle(fontSize: bold ? 16 : 13, color: salesMode ? (credit ? homeGold : homeGold) : (bold ? homeGold : Colors.white),
              fontWeight: bold ? FontWeight.bold : FontWeight.w700))))),
      ]));
    return _vibInvoicePanel(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      money('إجمالي الفاتورة', total, bold: true),
      Row(children: [
        Expanded(child: ChoiceChip(
          label: Text('نقدي', style: TextStyle(fontSize: 12,
            fontWeight: salesMode ? FontWeight.bold : null,
            color: salesMode ? (!credit ? Colors.black : homeGold) : null)),
          backgroundColor: salesMode ? const Color(0xFF151515) : null,
          selectedColor: salesMode ? homeGold : null,
          side: salesMode ? BorderSide(color: gold, width: !credit ? 2 : 0.8) : null,
          showCheckmark: false, selected: !credit,
          onSelected: enabled ? (_) => onModeChanged(false) : null)),
        const SizedBox(width: 6),
        Expanded(child: ChoiceChip(
          label: Text('آجل', style: TextStyle(fontSize: 12,
            fontWeight: salesMode ? FontWeight.bold : null,
            color: salesMode ? (credit ? Colors.black : homeGold) : null)),
          backgroundColor: salesMode ? const Color(0xFF151515) : null,
          selectedColor: salesMode ? homeGold : null,
          side: salesMode ? BorderSide(color: gold, width: credit ? 2 : 0.8) : null,
          showCheckmark: false, selected: credit,
          onSelected: enabled ? (_) => onModeChanged(true) : null)),
      ]),
      if (credit) TextField(controller: paid, enabled: enabled, style: const TextStyle(fontSize: 13,fontWeight:FontWeight.w700),
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: const InputDecoration(labelText: 'المدفوع نقدًا الآن', isDense: true,
          contentPadding: EdgeInsets.symmetric(vertical: 7, horizontal: 5)), onChanged: (_) => onChanged())
      else money('المدفوع نقدًا الآن', payment),
      money('باقي هذه الفاتورة', due, bold: true),
      money('الرصيد السابق', previousBalance),
      money(partyLabel == 'العميل' ? 'إجمالي المديونية' : 'المتبقي للمورد', previousBalance + due, bold: true),
    ]));
  }
}

Future<void> purchaseDialog(BuildContext context,{bool owner=true}) async {
  final products = await db.collection('products').where('active', isEqualTo: true).get();
  final productDocs = <DocumentSnapshot<Map<String, dynamic>>>[...products.docs];
  final suppliers = await db.collection('suppliers').get();
  if (!context.mounted) return;
  final activeSuppliers=suppliers.docs.where((d)=>d.data()['active'] != false).toList();

  // Reuse the old document ID when retrying a timed-out purchase commit.
  final draftStore = PurchaseDraftStore(
    await SharedPreferences.getInstance(),
    userId: FirebaseAuth.instance.currentUser!.uid, owner: owner);
  Map<String, dynamic>? recovered = draftStore.read();
  if (recovered != null) {
    bool serverVerified = false;
    try {
      final existing = await db.collection('purchases').doc(recovered['id'] as String)
        .get(const GetOptions(source: Source.server))
        .timeout(const Duration(seconds: 5));
      serverVerified = true;
      if (existing.exists) {
        await draftStore.clear();
        if (context.mounted) {
          await showInvoiceSavedActions(context, 'purchases', existing.id, existing.data()!);
        }
        return;
      }
    } catch (_) {
      // The previous request may have committed. Do not give it a new ID yet.
    }
    if (!context.mounted) return;
    final decision = await showDialog<bool>(
      context: context, barrierDismissible: false,
      builder: (popup) => AlertDialog(
        title: const Text('استرجاع فاتورة مشتريات'),
        content: Text(serverVerified
          ? 'لقيت مسودة على الموبايل. استرجع البنود والأسعار وكمل.'
          : 'الاتصال بالخادم مش مؤكد، وممكن الفاتورة تكون اتحفظت. استرجع نفس المسودة بنفس رقم العملية علشان ما تتسجلش مرتين.'),
        actions: [
          if (serverVerified) TextButton(
            onPressed: () => Navigator.pop(popup, false),
            child: const Text('تجاهل المسودة')),
          FilledButton(
            onPressed: () => Navigator.pop(popup, true),
            child: const Text('استرجاع البنود')),
        ],
      ),
    );
    if (!context.mounted) return;
    if (decision == false) {
      await draftStore.clear();
      recovered = null;
    } else if (decision != true) { return; }
  }
  final addedSuppliers = <String,Map<String,dynamic>>{};
  String supplierId = '';
  final lines = <ScannedLine>[];
  final paid = TextEditingController(text: '0');
  final invoice = TextEditingController();
  final markup = TextEditingController();
  final note = TextEditingController();
  final stablePurchaseId = (recovered?['id'] as String?) ?? db.collection('purchases').doc().id;
  final employeePurchaseRef=db.collection('purchases').doc(stablePurchaseId);
  final managerPurchaseRef=db.collection('purchases').doc(stablePurchaseId);
  final draftNumber = owner ? await invoiceDraftNumberPreview('purchases') : 'يُخصص رقمها عند المدير';
  bool saving = false, credit = true, checkout = false;

  if (recovered != null) {
    final savedSupplierId = (recovered['supplierId'] ?? '').toString();
    if (activeSuppliers.any((doc) => doc.id == savedSupplierId)) supplierId = savedSupplierId;
    paid.text = (recovered['paid'] ?? '0').toString();
    invoice.text = (recovered['invoice'] ?? '').toString();
    markup.text = (recovered['markup'] ?? '').toString();
    note.text = (recovered['note'] ?? '').toString();
    credit = recovered['credit'] != false;
    var missing = 0;
    for (final item in recovered['items'] as List) {
      if (item is! Map) continue;
      final id = (item['id'] ?? '').toString();
      if (!productDocs.any((doc) => doc.id == id) ||
          lines.any((line) => line.productId == id) ||
          lines.length >= (owner ? 50 : 4)) {
        missing++; continue;
      }
      final line = ScannedLine(productId: id);
      line.quantity.text = (item['quantity'] ?? '1').toString();
      line.cost.text = (item['cost'] ?? '').toString();
      line.sellingPrice.text = (item['sellingPrice'] ??
          productDocs.firstWhere((doc) => doc.id == id).data()?['price'] ?? '').toString();
      line.sellingPriceEdited = item['sellingPriceEdited'] == true;
      line.discount.baseCost = (item['baseCost'] as num?)?.toDouble();
      line.discount.percent = (item['discountPercent'] as num?)?.toDouble() ?? 0;
      lines.add(line);
    }
    if (missing > 0 && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('في أصناف من المسودة مش متاحة. راجع البنود قبل الحفظ.')));
    }
  }
  Map<String, dynamic> draftSnapshot() => {
    'version': 1, 'kind': 'purchase', 'id': stablePurchaseId,
    'supplierId': supplierId, 'credit': credit,
    'paid': paid.text, 'invoice': invoice.text,
    'markup': markup.text, 'note': note.text,
    'items': [
      for (final line in lines)
        if (line.productId != null) {
          'id': line.productId,
          'quantity': line.quantity.text, 'cost': line.cost.text,
          'sellingPrice': line.sellingPrice.text,
          'sellingPriceEdited': line.sellingPriceEdited,
          'baseCost': line.discount.baseCost,
          'discountPercent': line.discount.percent,
        },
    ],
  };
  final autosave = PurchaseDraftAutosave(draftStore);
  autosave.start(draftSnapshot);


  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (dialogContext) => StatefulBuilder(builder: (c, setLocal) {
      double previewTotal = 0;
      for (final row in lines) {
        final q = int.tryParse(row.quantity.text.trim()) ?? 0;
        final cost = double.tryParse(row.cost.text.trim().replaceAll(',', '.')) ?? 0;
        previewTotal += q * cost;
      }
      final selectedSupplier = supplierId.isEmpty ? null : addedSuppliers[supplierId] ?? activeSuppliers.firstWhere((d) => d.id == supplierId).data();
      final previousSupplierBalance = (selectedSupplier?['balance'] as num?)?.toDouble() ?? 0;
      Future<void> editSelected(ScannedLine row, {bool adding=false}) async {
        final product=productDocs.firstWhere((d)=>d.id==row.productId).data()!;
        final result=await showInvoiceLineEditor(c,name:'${product['name'] ?? ''}',price:row.cost,quantity:row.quantity,
          discount:row.discount,allowDelete:!adding,unitCost:product['purchasePrice'] as num?,
          stockStream:invoiceMainStock(row.productId!),
          sellingPrice:purchaseEditorShowsSalePrice(owner:owner,employeeApp:staffApp) ? row.sellingPrice : null,
          onSellingPriceChanged:() => row.sellingPriceEdited=true);
        if(!c.mounted) {if(adding) row.dispose();return;}
        if(result==InvoiceLineEditAction.apply) setLocal(() {if(adding) lines.add(row);});
        else if(result==InvoiceLineEditAction.delete) {setLocal(()=>lines.remove(row));row.dispose();}
        else if(adding) row.dispose();
      }
      void addSelected(String id) async {
        if(saving || lines.length >= (owner?50:4) || lines.any((row)=>row.productId == id)) return;
        final product=productDocs.firstWhere((d)=>d.id == id);
        final row=ScannedLine(productId:id);
        row.cost.text=(lastActualPurchaseCost(product.data()!)?.toDouble() ?? 0).toStringAsFixed(2);
        final currentSale = product.data()?['price'];
        row.sellingPrice.text = currentSale is num ? currentSale.toStringAsFixed(2) : '';
        await editSelected(row,adding:true);
      }
      return PurchaseInvoiceExitGuard(
        saving:saving,
        onDiscard: () => autosave.stop(clear: true),
        child:InvoiceEditorFrame(
        title:checkout ? 'حفظ فاتورة المشتريات' : 'فاتورة مشتريات',checkout:checkout,total:previewTotal,
        tableMode:true,purchaseSellingPriceColumn:purchaseEditorShowsSalePrice(owner:owner,employeeApp:staffApp),invoiceNumber:draftNumber,itemCount:lines.length,
        quantityCount:lines.fold<int>(0,(sum,row)=>sum+(int.tryParse(row.quantity.text) ?? 0)),
        headerAction:IgnorePointer(ignoring:saving,child:ChatShortcut(owner:owner)),
        toolbar:Column(children:[
          InvoiceProductsBar(inlineSearch:true,
          productCodes:{for(final product in productDocs) product.id:catalogProductCodes(product.data())},
          unitCosts:{for(final product in productDocs) product.id:product.data()?['purchasePrice'] as num?},stockStreamFor:invoiceMainStock,
          products:[for(final product in productDocs) if(!lines.any((row)=>row.productId == product.id))
            (id:product.id,name:'${product.data()?['name'] ?? ''}')],
          enabled:!saving && lines.length < (owner?50:4),onSelect:addSelected,
          onSearch:() async {
            final id=await pickPurchaseProduct(c,productDocs,lines.map((row)=>row.productId).whereType<String>().toSet());
            if(id != null && c.mounted) addSelected(id);
          },
        ),
        if(owner) Wrap(alignment:WrapAlignment.end,spacing:8,children:[
          TextButton.icon(
            key:const ValueKey('add-purchase-product'),
            onPressed:saving || lines.length >= 50 ? null : () async {
              final product=await _createPurchaseProduct(c);
              if(product != null && c.mounted) {
                setLocal(()=>productDocs.add(product));
                addSelected(product.id);
              }
            },
            icon:const Icon(Icons.add_box_outlined),label:const Text('إضافة صنف جديد'),
          ),
        ]),
        ]),
        body:checkout ? ListView(children:[
          if(!owner) const Text('حتى 4 أصناف في الفاتورة؛ المشتريات تُضاف للمخزون الرئيسي وحساب المورد والصندوق.'),
          PurchaseSettlementPanel(total:previewTotal,previousBalance:previousSupplierBalance,credit:credit,
            paid:paid,enabled:!saving,onModeChanged:(value)=>setLocal(()=>credit=value),onChanged:()=>setLocal(() {})),
          DropdownButtonFormField<String>(key:ValueKey(supplierId),initialValue:supplierId.isEmpty ? null : supplierId,isExpanded:true,
            decoration:_vibInvoiceInput('اسم المورد'),
            items:[
              for(final d in activeSuppliers) DropdownMenuItem(value:d.id,child:Text('${d.data()['name'] ?? ''}',maxLines:2,overflow:TextOverflow.ellipsis)),
              for(final entry in addedSuppliers.entries) DropdownMenuItem(value:entry.key,child:Text('${entry.value['name'] ?? ''}',maxLines:2,overflow:TextOverflow.ellipsis)),
            ],
            onChanged:saving ? null : (id) {if(id != null) setLocal(()=>supplierId=id);}),
          if(owner) FilledButton.icon(icon:const Icon(Icons.person_add_alt_1),label:const Text('إضافة مورد'),
            onPressed:saving ? null : () async {
              final result=await createInvoiceParty(c,'suppliers',true);
              if(result != null && c.mounted) setLocal(() {addedSuppliers[result.id]=result.data;supplierId=result.id;});
            }),
          const SizedBox(height:10),

          TextField(controller:note,enabled:!saving,maxLength:1000,decoration:_vibInvoiceInput('ملاحظة الفاتورة')),
          ExpansionTile(title:const Text('تفاصيل إضافية (اختياري)',style:TextStyle(fontSize:13,fontWeight:FontWeight.w700)),children:[
            TextField(controller:invoice,enabled:!saving,decoration:_vibInvoiceInput('رقم فاتورة المورد')),
            const SizedBox(height:8),
            if(owner) TextField(controller:markup,enabled:!saving,keyboardType:const TextInputType.numberWithOptions(decimal:true),
              decoration:_vibInvoiceInput('زيادة سعر البيع %')),
          ]),
        ]) : lines.isEmpty ? const Center(child:Text('اختر صنفًا من البحث أو القائمة')) : ListView(children:[
          for(var i=0;i<lines.length;i++) InvoiceCompactTableLine(
            key:ObjectKey(lines[i]),number:i+1,name:'${productDocs.firstWhere((d)=>d.id==lines[i].productId).data()?['name'] ?? ''}',
            price:lines[i].cost,quantity:lines[i].quantity,
            sellingPrice:purchaseEditorShowsSalePrice(owner:owner,employeeApp:staffApp) ? lines[i].sellingPrice : null,
            sellingPriceEditable:!saving && owner,
            onSellingPriceChanged:()=>setLocal(()=>lines[i].sellingPriceEdited=true),
            onEdit:saving ? null : ()=>editSelected(lines[i]),
            onDelete:saving ? null : () => setLocal(() { final removed=lines.removeAt(i); removed.dispose(); }),
          ),
        ]),
        actions: [
          TextButton(onPressed:saving ? null : () {if(checkout) {setLocal(()=>checkout=false);} else {requestPurchaseInvoiceExit(c, saving:saving, onDiscard: () => autosave.stop(clear: true));}},child:Text(checkout ? 'رجوع للبنود' : 'إلغاء')),
          FilledButton(onPressed: saving ? null : () async {
            FocusScope.of(c).unfocus();
            if (lines.isEmpty) {
              await showInvoiceSaveProblem(c, 'أضف منتجًا واحدًا على الأقل قبل حفظ الفاتورة');
              return;
            }
            if (!checkout) {setLocal(() => checkout=true);return;}
            if(supplierId.isEmpty) {await showInvoiceSaveProblem(c,'اختر المورد لحفظ الفاتورة في حسابه');return;}
            final entries = <({String id, int qty, double cost, double sellingPrice, bool changeSellingPrice})>[];
            double total = 0;
            for (final row in lines) {
              final qty = int.tryParse(row.quantity.text.trim());
              final unitCost = double.tryParse(row.cost.text.trim().replaceAll(',', '.'));
              if (row.productId == null || qty == null || qty <= 0 || unitCost == null || !unitCost.isFinite || unitCost < 0 || entries.any((e) => e.id == row.productId)) {
                await showInvoiceSaveProblem(c, 'راجع كل بند: المنتج والكمية والسعر، ولا تكرر نفس المنتج');
                return;
              }
              final salePrice = double.tryParse(row.sellingPrice.text.trim().replaceAll(',', '.'));
              if (owner && row.sellingPriceEdited &&
                  (salePrice == null || !salePrice.isFinite || salePrice < unitCost)) {
                await showInvoiceSaveProblem(c,
                  'سعر البيع المعدل لازم يكون رقم صحيح ومش أقل من سعر الشراء للصنف');
                return;
              }
              entries.add((id: row.productId!, qty: qty, cost: unitCost,
                sellingPrice: salePrice ?? 0,
                changeSellingPrice: owner && row.sellingPriceEdited));
              total += qty * unitCost;
            }
            final payment = purchaseInvoicePayment(total, credit, paid.text);
            final increase = markup.text.trim().isEmpty ? null : double.tryParse(markup.text.trim().replaceAll(',', '.'));
            if (!total.isFinite || !payment.isFinite || payment < 0 || payment > total) {
              await showInvoiceSaveProblem(c, 'قيمة المدفوع غير صحيحة');
              return;
            }
            if (markup.text.trim().isNotEmpty && (increase == null || !increase.isFinite || increase < 0 || increase > 1000)) {
              await showInvoiceSaveProblem(c, 'نسبة زيادة سعر البيع غير صحيحة');
              return;
            }

            // Durable local copy must exist before the multi-document transaction.
            try {
              await autosave.save(draftSnapshot());
            } catch (_) {
              if (c.mounted) await showInvoiceSaveProblem(c,
                'تعذر حفظ مسودة المشتريات على الموبايل. راجع مساحة التخزين.');
              return;
            }
            if(!owner) {
              setLocal(()=>saving=true);
              try {
                final saved=await saveEmployeePurchase(employeePurchaseRef.id,supplierId,
                  [for(final e in entries) (id:e.id,qty:e.qty,cost:e.cost)],
                  payment,invoice.text.trim(),note.text.trim());
                try { await autosave.stop(clear: true); } catch (_) {}
                if(c.mounted)Navigator.pop(c);
                if(context.mounted)await showInvoiceSavedActions(context,'purchases',employeePurchaseRef.id,saved);
              } catch(e) {if(c.mounted){setLocal(()=>saving=false);await showInvoiceSaveProblem(c,'تعذر حفظ مشتريات الموظف: $e');}}
              return;
            }
            setLocal(() => saving = true);
            final purchaseRef = managerPurchaseRef;
            final requestKey = jsonEncode({
              'supplierId':supplierId,
              'items':entries.map((e)=>[e.id,e.qty,e.cost,
                if(e.changeSellingPrice) e.sellingPrice]).toList(),
              'paid':payment,'invoice':invoice.text.trim(),
              'note':note.text.trim(),'markup':increase,
            });
            try {
              final supplier = addedSuppliers[supplierId] ?? suppliers.docs.firstWhere((d) => d.id == supplierId).data();
              final savedInvoice = await db.runTransaction<Map<String, dynamic>>((tx) async {
                final previous = await tx.get(purchaseRef);
                if(previous.exists) {
                  if(previous.data()?['requestKey'] != requestKey) {
                    throw StateError('هذه الفاتورة سبق حفظها ببيانات مختلفة؛ راجعها من فواتير المشتريات');
                  }
                  return previous.data()!;
                }
                final supplierRef = db.collection('suppliers').doc(supplierId);
                final supplierSnap = await tx.get(supplierRef);
                if (!supplierSnap.exists) throw Exception('المورد غير موجود');

                final stockSnaps = <String, DocumentSnapshot<Map<String, dynamic>>>{};
                final purchaseProducts = <String,DocumentSnapshot<Map<String,dynamic>>>{};
                for (final e in entries) {
                  stockSnaps[e.id] = await tx.get(db.collection('stock').doc('main_${e.id}'));
                  purchaseProducts[e.id] = await tx.get(db.collection('products').doc(e.id));
                }

                final beforeBalance = (supplierSnap.data()?['balance'] as num?)?.toDouble() ?? 0;
                final cashRef = db.collection('settings').doc('cash');
          final cashSnapshot = await tx.get(cashRef);
          final invoiceSerial=await readInvoiceSerial(tx,'purchases',purchaseRef.id);
          final cashBefore = (cashSnapshot.data()?['balance'] as num?)?.toDouble() ?? 0;
          if (cashBefore < payment) throw Exception('رصيد الصندوق لا يكفي لسداد المشتريات');
          writeInvoiceSerial(tx,invoiceSerial);
          final due = total - payment;
                final actor = FirebaseAuth.instance.currentUser!.uid;
                final items = <Map<String, dynamic>>[];
          if (payment > 0) {
            tx.set(cashRef, {'balance': cashBefore - payment, 'updatedAt': FieldValue.serverTimestamp()}, SetOptions(merge: true));
            tx.set(db.collection('accountMovements').doc(), {'accountType': 'cash', 'kind': 'purchasePayment', 'amount': payment, 'delta': -payment, 'balanceBefore': cashBefore, 'balanceAfter': cashBefore - payment, 'accountId': supplierId, 'accountName': supplier['name'], 'referenceId': purchaseRef.id, 'reason': 'سداد فاتورة مشتريات', 'actorId': actor, 'createdAt': FieldValue.serverTimestamp()});
          }

                tx.update(supplierRef, {'balance': beforeBalance + due, 'updatedAt': FieldValue.serverTimestamp()});

                for (final e in entries) {
                  final product = purchaseProducts[e.id]?.data();
                  if(product == null || product['active'] != true) throw StateError('الصنف غير متاح');
                  final oldQty = (stockSnaps[e.id]?.data()?['quantity'] as num?)?.toInt() ?? 0;
                  final lineTotal = e.qty * e.cost;
                  final costFields = weightedPurchaseFields(product,oldQty,e.qty,e.cost,purchaseRef.id);
                  items.add({
                    'productId': e.id,
                    'productName': product['name'],
                    'quantity': e.qty,
                    'unitCost': e.cost,
                    'lineTotal': lineTotal,
                    'stockBeforePurchase':oldQty,
                    'averageCostBeforePurchase':product['purchasePrice'],
                    'averageCostAfterPurchase':costFields['purchasePrice'],
                    'sellingPriceAtPurchase': e.changeSellingPrice ? e.sellingPrice :
                      increase != null ? double.parse((e.cost * (1 + increase / 100)).toStringAsFixed(2)) :
                      (product['price'] as num?)?.toDouble(),
                  });

                  tx.set(db.collection('stock').doc('main_${e.id}'), {
                    'branchId': 'main',
                    'productId': e.id,
                    'quantity': oldQty + e.qty,
                  }, SetOptions(merge: true));

                  tx.update(db.collection('products').doc(e.id), {
                    ...costFields,
                    'lastPurchaseId': purchaseRef.id,
                    'lastPurchaseAt': FieldValue.serverTimestamp(),
                    if (e.changeSellingPrice) 'price': e.sellingPrice
                    else if (increase != null) 'price': double.parse((e.cost * (1 + increase / 100)).toStringAsFixed(2)),
                    'updatedAt': FieldValue.serverTimestamp(),
                  });

                  tx.set(db.collection('stockMovements').doc(), {
                    'productId': e.id,
                    'productName': product['name'],
                    'branchId': 'main',
                    'kind': 'purchase',
                    'quantity': e.qty,
                    'balanceAfter': oldQty + e.qty,
                    'referenceId': purchaseRef.id,
                    'actorId': actor,
                    'createdAt': FieldValue.serverTimestamp(),
                  });
                }

                final invoiceData = <String, dynamic>{
                  'invoiceNumber': invoice.text.trim(),
                  if(note.text.trim().isNotEmpty) 'note':note.text.trim(),
                  'internalNumber': invoiceSerial.data['internalNumber'],
                  'invoiceBarcode': invoiceSerial.data['invoiceBarcode'],
                  'supplierId': supplierId,
                  'supplierName': supplier['name'],
                  'items': items,
                  'itemCount': items.length,
                  'total': total,
                  'paid': payment,
                  'cashPosted': true,
                  'paymentStatus': due > 0 ? 'credit' : 'cash',
                  'supplierPreviousBalance': beforeBalance,
                  'supplierBalanceAfter': beforeBalance + due,
                  'due': due,
                  'status': 'completed',
                  'source': 'manual',
                  'requestKey':requestKey,
                  'actorId': actor,
                  'createdAt': FieldValue.serverTimestamp(),
                  if (items.length == 1) 'productId': items.first['productId'],
                  if (items.length == 1) 'productName': items.first['productName'],
                  if (items.length == 1) 'quantity': items.first['quantity'],
                  if (items.length == 1) 'unitCost': items.first['unitCost'],
                };
                tx.set(purchaseRef, invoiceData);

                tx.set(db.collection('accountMovements').doc(), {
                  'accountType': 'suppliers',
                  'accountId': supplierId,
                  'accountName': supplier['name'],
                  'kind': 'purchase',
                  'amount': due,
                  'balanceBefore': beforeBalance,
                  'balanceAfter': beforeBalance + due,
                  'referenceId': purchaseRef.id,
                  'paid': payment,
                  'createdAt': FieldValue.serverTimestamp(),
                  'actorId': actor,
                });
                return {...invoiceData, 'createdAt': Timestamp.now()};
              });

              try { await autosave.stop(clear: true); } catch (_) {}
              if (c.mounted) Navigator.pop(c);
              if (context.mounted) await showInvoiceSavedActions(context, 'purchases', purchaseRef.id, savedInvoice);
            } catch (e) {
              if (c.mounted) {
                setLocal(() => saving = false);
                await showInvoiceSaveProblem(c, invoiceSaveFailureMessage(e));
              }
            }
          }, child:saving ? const InvoiceSaveButtonLabel(saving:true) : Text(checkout ? 'تأكيد الحفظ' : 'حفظ الفاتورة')),
        ],
      ));
    }),
  );

  try {
    if (PurchaseDraftStore.hasInput(draftSnapshot())) {
      await autosave.save(draftSnapshot());
    }
    await autosave.stop(clear: false);
  } catch (_) { await autosave.stop(clear: false); }
  for (final row in lines) { row.dispose(); }
  paid.dispose();
  invoice.dispose();
  markup.dispose(); note.dispose();
}


class AccountMovements extends StatelessWidget {
  const AccountMovements({super.key});
  @override
  Widget build(BuildContext context) => StreamBuilder<QuerySnapshot<Map<String,dynamic>>>(
    stream: db.collection('sales').orderBy('createdAt',descending:true).limit(500).snapshots(),
    builder:(context,salesSnap){
      if(salesSnap.hasError)return const Center(child:Text('تعذر تحميل فواتير المبيعات'));
      if(!salesSnap.hasData)return const Center(child:CircularProgressIndicator());
      return StreamBuilder<QuerySnapshot<Map<String,dynamic>>>(
        stream:db.collection('purchases').orderBy('createdAt',descending:true).limit(500).snapshots(),
        builder:(context,purchaseSnap){
          if(purchaseSnap.hasError)return const Center(child:Text('تعذر تحميل فواتير المشتريات'));
          if(!purchaseSnap.hasData)return const Center(child:CircularProgressIndicator());
          final sales=salesSnap.data!.docs.where((d)=>visibleAfterReset(d.data())&&d.data()['status']=='completed').toList();
          final purchases=purchaseSnap.data!.docs.where((d)=>visibleAfterReset(d.data())&&d.data()['status']=='completed').toList();
          double val(Map<String,dynamic> d,String key)=>((d[key] as num?)?.toDouble()??0);
          double total(List<QueryDocumentSnapshot<Map<String,dynamic>>> rows,String key)=>rows.fold(0,(s,d)=>s+val(d.data(),key));
          final st=total(sales,'total'), sp=total(sales,'paid'), sd=total(sales,'due');
          final pt=total(purchases,'total'), pp=total(purchases,'paid'), pd=total(purchases,'due');
          Widget pane(String title,List<QueryDocumentSnapshot<Map<String,dynamic>>> rows,Color color,String kind){
            return SizedBox(width:340,child:Card(child:Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
              Text(title,textAlign:TextAlign.center,style:TextStyle(color:homeGold,fontWeight:FontWeight.bold,fontSize:18)),
              const Divider(),
              SizedBox(height:340,child:rows.isEmpty?const Center(child:Text('لا توجد فواتير')):ListView(children:rows.map((d){
                final x=d.data(); return ListTile(dense:true,title:Text('${x['customerName']??x['supplierName']??'طرف غير محدد'}'),subtitle:Text('فاتورة: ${x['invoiceNumber']??d.id}\n${formatDate(x['createdAt'])}'),trailing:Text('${val(x,'total').toStringAsFixed(2)} ج.م'));
              }).toList())),
            ]))));
          }
          return ListView(padding:const EdgeInsets.all(8),children:[
            SingleChildScrollView(scrollDirection:Axis.horizontal,child:Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
              pane('فواتير المبيعات',sales,homeGold,'sale'),pane('فواتير المشتريات',purchases,Colors.orangeAccent,'purchase')
            ])),
            Card(child:Padding(padding:const EdgeInsets.all(14),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
              const Text('إجمالي الحركة خلال الفترة المعروضة',style:TextStyle(color:homeGold,fontWeight:FontWeight.bold,fontSize:18)),
              Text('المبيعات • إجمالي الفواتير: ${st.toStringAsFixed(2)} ج.م | المدفوع: ${sp.toStringAsFixed(2)} ج.م | المتبقي: ${sd.toStringAsFixed(2)} ج.م'),
              Text('المشتريات • إجمالي الفواتير: ${pt.toStringAsFixed(2)} ج.م | المدفوع: ${pp.toStringAsFixed(2)} ج.م | المتبقي: ${pd.toStringAsFixed(2)} ج.م'),
              const Divider(),
              Text('صافي المبيعات بعد المشتريات: ${(st-pt).toStringAsFixed(2)} ج.م'),
              Text('صافي المدفوع نقدًا: ${(sp-pp).toStringAsFixed(2)} ج.م'),
              Text('عدد فواتير المبيعات: ${sales.length} | عدد فواتير المشتريات: ${purchases.length}')
            ])))
          ]);
        });
    });
}

String movementName(String kind) => switch (kind) { 'purchase' => 'مشتريات', 'payment' => 'سداد مورد', 'collection' => 'تحصيل عميل', 'sale' => 'مبيعات', 'sales_return' => 'مرتجع مبيعات', 'purchase_return' => 'مرتجع مشتريات', 'transfer_in' => 'تحويل وارد', 'transfer_out' => 'تحويل صادر', 'adjustment' => 'تسوية مخزون', 'saleCorrection' => 'تعديل فاتورة بيع', 'purchaseCorrection' => 'تعديل فاتورة مشتريات', 'purchasePayment' => 'سداد فاتورة مشتريات', 'supplierPayment' => 'سداد مورد', 'customerCollection' => 'تحصيل عميل', 'collectionCancellation' => 'إلغاء سند قبض', 'paymentCancellation' => 'إلغاء سند صرف', 'deposit' => 'إيداع بالصندوق', 'withdrawal' => 'سحب من الصندوق', 'expense' => 'مصروف', 'opening' => 'رصيد افتتاحي', _ => kind };

Future<void> assignEmployee(BuildContext context, String uid, Map<String, dynamic> data) async {
  if(data['role']=='owner'||data['role']=='deleted')return;
  final name = TextEditingController(text: vibStaffDisplayName(data)=='اسم غير مسجل'?'':vibStaffDisplayName(data));
  final branches = await db.collection('branches').get();
  if (!context.mounted) {name.dispose();return;}
  if (branches.docs.isEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('أضف فرعًا أولًا')));
    name.dispose();return;
  }
  String? selected = branches.docs.any((d) => d.id == data['branchId'])
      ? data['branchId'] as String : null;
  bool enabled = data['active'] == true;
  bool canPrint = data['canPrint'] == true;
  final sectionPermissions=vibSectionPermissions(data);
  bool showSaleCost=data['showSaleCost']==true;
  bool canEditSalePrice=data['canEditSalePrice']==true;
  bool canViewCustomerBalance=data['canViewCustomerBalance']==true;
  bool canViewCustomerStatement=data['canViewCustomerStatement']==true;
  bool canAddCustomer=data['canAddCustomer']==true;
  bool saving=false;
  await showDialog<void>(context: context, barrierDismissible:false,builder: (dialogContext) => StatefulBuilder(
    builder: (c, setDialogState) => AlertDialog(
      title: const Text('صلاحيات الموظف'),
      content: SingleChildScrollView(child:Column(mainAxisSize: MainAxisSize.min, children: [
        Text(vibStaffDisplayPhone(data),textDirection:TextDirection.ltr,
          style:const TextStyle(color:homeGold,fontSize:14,fontWeight:FontWeight.w900)),
        TextField(controller:name,enabled:!saving,decoration:const InputDecoration(labelText:'اسم الموظف',isDense:true)),
        DropdownButtonFormField<String>(initialValue:selected,isExpanded:true,
          decoration:const InputDecoration(labelText:'الفرع',isDense:true),
          items:branches.docs.map((d)=>DropdownMenuItem(value:d.id,child:Text(d.id=='main'?'المخزون الرئيسي':'${d.data()['name']??'فرع غير مسمى'}',maxLines:1,overflow:TextOverflow.ellipsis))).toList(),
          onChanged:saving?null:(v)=>setDialogState(()=>selected=v)),
        SwitchListTile(dense:true,contentPadding:EdgeInsets.zero,title:const Text('تفعيل الدخول'),value:enabled,
          onChanged:saving?null:(v)=>setDialogState(()=>enabled=v)),
        const Divider(),
        const Align(alignment:AlignmentDirectional.centerStart,child:Text('الأقسام',style:TextStyle(color:homeGold,fontWeight:FontWeight.w900))),
        for(final entry in vibSectionTitles.entries)
          SwitchListTile(dense:true,contentPadding:EdgeInsets.zero,
            title:Text(entry.value,style:const TextStyle(fontSize:13,color:Colors.white,fontWeight:FontWeight.w800)),
            value:sectionPermissions[entry.key]==true,onChanged:saving?null:(v)=>setDialogState(()=>vibSetStaffSection(sectionPermissions,entry.key,v))),
        const Divider(),
        const Align(alignment:AlignmentDirectional.centerStart,child:Text('الخدمات بالتفصيل',style:TextStyle(color:homeGold,fontWeight:FontWeight.w900))),
        for(final entry in vibStaffServiceTitles.entries)
          SwitchListTile(dense:true,contentPadding:EdgeInsets.zero,
            title:Text(entry.value,style:const TextStyle(fontSize:13,color:Colors.white,fontWeight:FontWeight.w800)),
            value:sectionPermissions[entry.key]==true,onChanged:saving?null:(v)=>setDialogState(()=>vibSetStaffService(sectionPermissions,entry.key,v))),
        const Divider(),
        const Align(alignment:AlignmentDirectional.centerStart,child:Text('صلاحيات إضافية',style:TextStyle(color:homeGold,fontWeight:FontWeight.w900))),
        SwitchListTile(dense:true,contentPadding:EdgeInsets.zero,title:const Text('تعديل سعر البيع'),value:canEditSalePrice,onChanged:saving?null:(v)=>setDialogState(()=>canEditSalePrice=v)),
        SwitchListTile(dense:true,contentPadding:EdgeInsets.zero,title:const Text('عرض سعر التكلفة'),value:showSaleCost,onChanged:saving?null:(v)=>setDialogState(()=>showSaleCost=v)),
        SwitchListTile(dense:true,contentPadding:EdgeInsets.zero,title:const Text('طباعة الفواتير'),value:canPrint,onChanged:saving?null:(v)=>setDialogState(()=>canPrint=v)),
        SwitchListTile(dense:true,contentPadding:EdgeInsets.zero,title:const Text('عرض رصيد العميل'),value:canViewCustomerBalance,onChanged:saving?null:(v)=>setDialogState(()=>canViewCustomerBalance=v)),
        SwitchListTile(dense:true,contentPadding:EdgeInsets.zero,title:const Text('كشف حساب العميل'),value:canViewCustomerStatement,onChanged:saving?null:(v)=>setDialogState(()=>canViewCustomerStatement=v)),
        SwitchListTile(dense:true,contentPadding:EdgeInsets.zero,title:const Text('إضافة عميل جديد'),value:canAddCustomer,onChanged:saving?null:(v)=>setDialogState(()=>canAddCustomer=v)),
        const Text('التقارير شخصية، والمصروفات والموردون للعرض فقط.',style:TextStyle(fontSize:11,color:homeGold)),
      ])),
      actions: [TextButton(onPressed:saving?null:()=>Navigator.pop(c),child:const Text('إلغاء')),
        FilledButton(onPressed:saving?null:() async {
          if(name.text.trim().isEmpty||selected==null){
            await showInvoiceSaveProblem(c,'اكتب اسم الموظف واختر الفرع.',title:'صلاحيات الموظف');return;
          }
          setDialogState(()=>saving=true);
          try {
            await db.runTransaction((tx) async {
              final actor=FirebaseAuth.instance.currentUser!.uid;
              final ref=db.collection('users').doc(uid);
              final actorData=(await tx.get(db.collection('users').doc(actor))).data();
              final target=(await tx.get(ref)).data();
              if(actor==uid||actorData?['role']!='owner'||actorData?['active']!=true||target==null||target['role']=='owner'||target['role']=='deleted')throw StateError('لا يمكن تعديل هذا الحساب');
              tx.update(ref,{
              'name': name.text.trim(), 'role': 'employee', 'branchId': selected,
              'active': enabled, 'canPrint': canPrint, 'canPurchase':sectionPermissions['purchases']==true,
              'allowStaffPurchases':sectionPermissions['purchases']==true,
              'sectionPermissions':sectionPermissions,
              'showSaleCost':showSaleCost, 'canEditSalePrice':canEditSalePrice,
              'canViewCustomerBalance':canViewCustomerBalance,
              'canViewCustomerStatement':canViewCustomerStatement,
              'canAddCustomer':canAddCustomer,
              });
            });
            if (c.mounted) Navigator.pop(c);
          } catch (_) {
            if (c.mounted) {setDialogState(()=>saving=false);ScaffoldMessenger.of(c).showSnackBar(const SnackBar(content: Text('تعذر حفظ صلاحيات الموظف')));}
          }
        }, child: Text(saving?'جارٍ الحفظ…':'حفظ الصلاحيات'))],
    ),
  ));
  name.dispose();
}

Future<void> mainStockDialog(BuildContext context, String productId, String name) async {
  final desired = TextEditingController();
  final reason = TextEditingController();
  final stockRef = db.collection('stock').doc('main_$productId');
  final current = await stockRef.get();
  if (!context.mounted) return;
  final original = (current.data()?['quantity'] as num?)?.toInt() ?? 0;
  desired.text = '$original';
  await showDialog<void>(context: context, builder: (c) => AlertDialog(
    title: Text('تسوية المخزون الرئيسي: $name'),
    content: Column(mainAxisSize: MainAxisSize.min, children: [
      Text('الرصيد الحالي: $original'),
      TextField(controller: desired, keyboardType: const TextInputType.numberWithOptions(signed: true),
        decoration: const InputDecoration(labelText: 'الرصيد الصحيح بعد التسوية')),
      TextField(controller: reason, maxLength: 160,
        decoration: const InputDecoration(labelText: 'سبب التسوية')),
    ]),
    actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('إلغاء')), FilledButton(onPressed: () async {
      final target = int.tryParse(desired.text.trim());
      if (target == null || reason.text.trim().isEmpty) {
        ScaffoldMessenger.of(c).showSnackBar(const SnackBar(content: Text('اكتب الرصيد الصحيح وسبب التسوية')));
        return;
      }
      try {
        await db.runTransaction((tx) async {
          final snapshot = await tx.get(stockRef);
          final before = (snapshot.data()?['quantity'] as num?)?.toInt() ?? 0;
          if (before != original) throw Exception('الرصيد اتغير؛ افتح التسوية مرة تانية');
          if (before == target) throw Exception('الرصيد الجديد مطابق للحالي');
          tx.set(stockRef, {'branchId': 'main', 'productId': productId, 'quantity': target});
          tx.set(db.collection('stockAdjustments').doc(), {
            'productId': productId, 'productName': name, 'branchId': 'main',
            'before': before, 'after': target, 'delta': target - before,
            'reason': reason.text.trim(), 'actorId': FirebaseAuth.instance.currentUser!.uid,
            'createdAt': FieldValue.serverTimestamp(),
          });
          tx.set(db.collection('stockMovements').doc(), {'productId': productId, 'productName': name, 'branchId': 'main', 'kind': 'adjustment', 'quantity': target - before, 'balanceAfter': target, 'reason': reason.text.trim(), 'actorId': FirebaseAuth.instance.currentUser!.uid, 'createdAt': FieldValue.serverTimestamp()});
        });
        if (c.mounted) Navigator.pop(c);
      } catch (e) { if (c.mounted) ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text('تعذر التسوية: $e'))); }
    }, child: const Text('حفظ التسوية'))],
  ));
}

class ReceiptVouchers extends StatelessWidget {
  final bool owner;
  final String branchId;
  const ReceiptVouchers({super.key, required this.owner, required this.branchId});

  @override
  Widget build(BuildContext context) {
    Query<Map<String, dynamic>> query = db.collection('receipts');
    if (!owner) query = query.where('actorId', isEqualTo: FirebaseAuth.instance.currentUser!.uid);
    return Column(children: [
      Padding(padding: const EdgeInsets.all(12), child: SizedBox(width: double.infinity,
        child: FilledButton.icon(onPressed: () => createReceiptVoucher(context, branchId, owner: owner),
          icon: const Icon(Icons.add), label: Text(owner ? 'إنشاء سند قبض' : 'إنشاء وإرسال سند قبض للمدير')))),
      Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: PendingReceiptShortcut(owner: owner)),
      Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: SizedBox(width: double.infinity,
        child: OutlinedButton.icon(onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) =>
          Directionality(textDirection: TextDirection.rtl, child: owner ? const CustomerPaymentReport(owner:true) : VibStaffAccessGate(uid:FirebaseAuth.instance.currentUser!.uid,section:'cash.report',child:const CustomerPaymentReport(owner:false))))),
          icon: const Icon(Icons.assessment_outlined), label: const Text('تقرير حركة سداد العملاء')))),
      Expanded(child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: query.snapshots(),
        builder: (context, snapshot) {
          if (snapshot.hasError) return const Center(child: Text('تعذر تحميل سندات القبض؛ تحقق من الاتصال وصلاحيات الحساب'));
          if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
          final rows = snapshot.data!.docs.where((d) => visibleAfterReset(d.data())).toList()
            ..sort((a, b) => ((receiptEffectiveTimestamp(b.data()) as Timestamp?)?.millisecondsSinceEpoch ?? 0)
              .compareTo((receiptEffectiveTimestamp(a.data()) as Timestamp?)?.millisecondsSinceEpoch ?? 0));
          Widget renderRows(Set<String> cancelledIds) {
            final activeRows = owner ? rows.where((d) => !cancelledIds.contains(d.id)).toList() : rows;
            if (activeRows.isEmpty) return const Center(child: Text('لا توجد سندات قبض نشطة'));
            return ListView.builder(itemCount: activeRows.length, itemBuilder: (context, index) {
              final row = activeRows[index], data = row.data();
              final rawNumber = '${data['receiptNumber'] ?? row.id}';
              final shortNumber = rawNumber.length > 18
                  ? '${rawNumber.substring(0, 10)}…${rawNumber.substring(rawNumber.length - 5)}'
                  : rawNumber;
              return Card(child: Padding(padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Row(children: [
                    const Icon(Icons.payments_outlined, color: gold, size: 21), const SizedBox(width: 8),
                    Expanded(child: Text('${data['customerName'] ?? 'عميل غير مسجل'}', maxLines: 1,
                      overflow: TextOverflow.ellipsis, style: const TextStyle(color: homeGold,
                        fontWeight: FontWeight.bold, fontSize: 15))),
                    const SizedBox(width: 8), Text(vibReceiptCurrency(data['amount']),
                      style: const TextStyle(color: homeGold, fontWeight: FontWeight.bold)),
                  ]),
                  Padding(padding: const EdgeInsetsDirectional.only(start: 29, top: 4),
                    child: Text('سند: $shortNumber • ${formatDate(receiptEffectiveTimestamp(data))}',
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12,fontWeight:FontWeight.w700))),
                  Padding(padding: const EdgeInsetsDirectional.only(start: 29, top: 2),
                    child: Text('الموظف: ${data['actorName'] ?? 'المدير'}', maxLines: 1,
                      overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: Colors.white,fontWeight:FontWeight.w700))),
                  Padding(padding: const EdgeInsetsDirectional.only(start: 29, top: 2),
                    child: Text(customerReceiptBalanceText((data['balanceAfter'] as num?) ?? 0),
                      style: const TextStyle(color: homeGold, fontWeight: FontWeight.bold, fontSize: 13))),
                  Wrap(alignment: WrapAlignment.start, spacing: 2, runSpacing: 0, children: [
                    IconButton(visualDensity: VisualDensity.compact, tooltip: 'إرسال سند القبض PDF للعميل',
                      icon: const Icon(Icons.share, color: homeGold, size: 21),
                      onPressed: () => shareReceiptVoucher(context, row.id, data)),
                    IconButton(visualDensity: VisualDensity.compact, tooltip: 'طباعة / حفظ PDF',
                      icon: const Icon(Icons.picture_as_pdf, size: 21),
                      onPressed: () => printReceiptVoucher(context, row.id, data)),
                    if (owner) IconButton(visualDensity: VisualDensity.compact,
                      tooltip: 'إلغاء سند القبض وعكس أثره المحاسبي',
                      icon: const Icon(Icons.undo, color: Colors.redAccent, size: 21),
                      onPressed: () => cancelReceiptVoucher(context, row.id, data)),
                  ]),
                ])));
            });
          }
          if (!owner) return renderRows({});
          return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
            stream: db.collection('voucherCancellations').where('type', isEqualTo: 'receipt').snapshots(),
            builder: (context, cancellations) {
              if (cancellations.hasError) return const Center(child: Text('تعذر تحميل حالات إلغاء السندات'));
              if (!cancellations.hasData) return const Center(child: CircularProgressIndicator());
              final cancelledIds = cancellations.data!.docs
                .map((d) => '${d.data()['originalId'] ?? ''}').where((id) => id.isNotEmpty).toSet();
              return renderRows(cancelledIds);
            },
          );
        },
      )),
    ]);
  }
}

class ReceiptCustomerTotal {
  final String id, name;
  final List<Map<String, dynamic>> receipts;
  final int amountCents;
  const ReceiptCustomerTotal(this.id, this.name, this.receipts, this.amountCents);
}

class ReceiptDayReport {
  final List<ReceiptCustomerTotal> customers;
  final int receiptCount, totalCents;
  const ReceiptDayReport(this.customers, this.receiptCount, this.totalCents);
}

// Use the same local calendar day as the date picker. Sum money in piastres.
ReceiptDayReport summarizeReceiptDay(List<Map<String, dynamic>> receipts, DateTime day) {
  final start = DateTime(day.year, day.month, day.day);
  final end = DateTime(day.year, day.month, day.day + 1);
  return summarizeReceiptBetween(receipts,start,end);
}

ReceiptDayReport summarizeReceiptPeriod(List<Map<String,dynamic>> receipts,DateTime from,DateTime to) {
  if(to.isBefore(from))throw StateError('راجع بداية ونهاية الفترة');
  return summarizeReceiptBetween(receipts,movementReportBoundary(from),movementReportBoundary(to,next:true));
}

ReceiptDayReport summarizeReceiptBetween(List<Map<String,dynamic>> receipts,DateTime start,DateTime end) {
  final groups = <String, List<Map<String, dynamic>>>{};
  var totalCents = 0, count = 0;
  for (final receipt in receipts) {
    final stamp = receiptEffectiveTimestamp(receipt);
    if (stamp is! Timestamp) continue;
    final at = stamp.toDate().toLocal();
    if (at.isBefore(start) || !at.isBefore(end)) continue;
    final amount = receipt['amount'];
    if (amount is! num || !amount.toDouble().isFinite || amount <= 0) {
      throw StateError('يوجد سند قبض بمبلغ غير صحيح؛ راجع السند قبل اعتماد التقرير');
    }
    final cents = (amount * 100).round();
    final customerId = '${receipt['customerId'] ?? ''}';
    final key = customerId.isEmpty ? 'receipt:${receipt['id']}' : 'customer:$customerId';
    groups.putIfAbsent(key, () => []).add(receipt);
    totalCents += cents;
    count++;
  }
  final customers = groups.entries.map((entry) {
    final rows = entry.value..sort((a, b) {
      final order = receiptEffectiveTimestamp(a)!.compareTo(receiptEffectiveTimestamp(b)!);
      return order != 0 ? order : '${a['id']}'.compareTo('${b['id']}');
    });
    return ReceiptCustomerTotal('${rows.last['customerId'] ?? ''}',
      '${rows.last['customerName'] ?? 'عميل غير مسمى'}', rows,
      rows.fold<int>(0, (sum, row) => sum + ((row['amount'] as num) * 100).round()));
  }).toList()..sort((a, b) {
    final order = a.name.compareTo(b.name);
    return order != 0 ? order : a.id.compareTo(b.id);
  });
  return ReceiptDayReport(customers, count, totalCents);
}

ReceiptDayReport filterReceiptReportByCustomer(ReceiptDayReport report, String query) {
  final needle = invoiceSearchText(query);
  if (needle.isEmpty) return report;
  final matches = report.customers.where((c) =>
    invoiceSearchText(c.name).contains(needle) || invoiceSearchText(c.id).contains(needle)).toList();
  return ReceiptDayReport(matches, matches.fold<int>(0, (sum, c) => sum + c.receipts.length),
    matches.fold<int>(0, (sum, c) => sum + c.amountCents));
}

// Use recorded account IDs rather than matching only similar display names.
String vibReceiptPartySelectionKey(ReceiptCustomerTotal customer) {
  final id = customer.id.trim();
  if (id.isNotEmpty) return 'customer:' + id;
  return 'receipt:' + customer.receipts.first['id'].toString();
}

ReceiptDayReport vibSelectReceiptParty(
    ReceiptDayReport report, String query, String? partyKey) {
  if (partyKey == null) return filterReceiptReportByCustomer(report, query);
  final matched = report.customers.where(
      (customer) => vibReceiptPartySelectionKey(customer) == partyKey).toList();
  return ReceiptDayReport(
    matched,
    matched.fold<int>(0, (sum, c) => sum + c.receipts.length),
    matched.fold<int>(0, (sum, c) => sum + c.amountCents),
  );
}

// A fresh server snapshot may be printed only if it exactly matches visible rows.
String vibReceiptReportFingerprint(ReceiptDayReport report) {
  final records = <String>[];
  for (final party in report.customers) {
    for (final row in party.receipts) {
      final date = receiptEffectiveTimestamp(row);
      records.add([
        row['id'] ?? '',
        row['customerId'] ?? '',
        row['customerName'] ?? '',
        ((row['amount'] as num) * 100).round(),
        date?.millisecondsSinceEpoch ?? -1,
        row['receiptNumber'] ?? '',
        row['note'] ?? '',
        row['paymentMethod'] ?? '',
        vibRecordedPaymentBalance(row,before:true) ?? '',
        vibRecordedPaymentBalance(row,before:false) ?? '',
      ].join('§'));
    }
  }
  records.sort();
  return records.join('\n');
}

List<Map<String,dynamic>> receiptRowsForCustomer(List<Map<String,dynamic>> rows,String customerId)=>
  rows.where((row)=>'${row['customerId']??''}'==customerId).toList();

String receiptDisplayNumber(Map<String,dynamic> row) {
  final existing='${row['receiptNumber']??''}'.trim();
  if(existing.isNotEmpty)return existing;
  final stamp=receiptEffectiveTimestamp(row);
  final date=stamp is Timestamp?DateFormat('yyyyMMdd').format(stamp.toDate().toLocal()):'';
  final id='${row['id']??''}';
  return 'VIB-RC-$date-${id.length>6?id.substring(0,6).toUpperCase():id.toUpperCase()}';
}

Timestamp? receiptEffectiveTimestamp(Map<String,dynamic> row)=>(row['receiptDate'] ?? row['createdAt']) as Timestamp?;

Map<String,dynamic> supplierPaymentReportRow(String id,Map<String,dynamic> source)=>{
  ...source,
  'id':id,
  'customerId':source['accountId']??'',
  'customerName':source['accountName']??'مورد غير مسمى',
  'receiptDate':source['createdAt'],
  'receiptNumber':supplierPaymentVoucherDisplayNumber(source),
  'paymentMethod':'صرف للمورد',
};

double? parseReceiptAmount(String value) {
  final normalized = _ocrNumber(value.trim()).replaceAll(',', '.');
  final amount = double.tryParse(normalized);
  return amount != null && amount.isFinite ? amount : null;
}

String receiptReportMoney(int cents) => '${(cents / 100).toStringAsFixed(2)} ج.م';


// Only use recorded account values; never subtract a receipt a second time.
int? vibPaymentMoneyCents(Object? value) {
  if(value is! num || !value.toDouble().isFinite)return null;
  final scaled=value.toDouble()*100;
  if(!scaled.isFinite)return null;
  return scaled.round();
}

int? vibRecordedPaymentBalance(Map<String,dynamic> row,{required bool before}) {
  if(row['paymentSource']=='invoice') return null;
  final previous=vibPaymentMoneyCents(row['balanceBefore']);
  final remaining=vibPaymentMoneyCents(row['balanceAfter']);
  final paid=vibPaymentMoneyCents(row['amount']);
  // An inconsistent legacy voucher is not a reliable source for a balance.
  if(previous!=null && remaining!=null && paid!=null &&
      previous-paid!=remaining)return null;
  return before?previous:remaining;
}

String vibReportBalanceText(int? cents) {
  if(cents==null)return 'غير مسجل';
  if(cents<0)return '${receiptReportMoney(cents.abs())} (رصيد دائن للعميل)';
  if(cents==0)return '${receiptReportMoney(0)} (الحساب متعادل)';
  return '${receiptReportMoney(cents)} (مديونية)';
}

class VibPaymentBalanceSummary {
  final int? beforeCents,afterCents,currentCents;
  const VibPaymentBalanceSummary(this.beforeCents,this.afterCents,this.currentCents);
}
VibPaymentBalanceSummary? vibPaymentBalanceSummary(ReceiptDayReport report,{int? currentCents}) {
  if(report.customers.length!=1 || report.customers.single.receipts.isEmpty)return null;
  final rows=report.customers.single.receipts;
  return VibPaymentBalanceSummary(
    vibRecordedPaymentBalance(rows.first,before:true),
    vibRecordedPaymentBalance(rows.last,before:false),currentCents);
}

bool vibCanViewPaymentBalance(Map<String,dynamic>? profile,{required bool owner}) =>
  owner || (profile?['role']=='employee' && profile?['active']==true &&
      profile?['canViewCustomerBalance']==true);

class VibPaymentBalancePanel extends StatefulWidget {
  final ReceiptDayReport report;
  final bool confirmed;
  const VibPaymentBalancePanel({super.key,required this.report,required this.confirmed});
  @override State<VibPaymentBalancePanel> createState()=>_VibPaymentBalancePanelState();
}
class _VibPaymentBalancePanelState extends State<VibPaymentBalancePanel> {
  late final Stream<DocumentSnapshot<Map<String,dynamic>>>? balanceStream;
  @override void initState(){
    super.initState();
    final id=widget.report.customers.single.id.trim();
    balanceStream=id.isEmpty?null:db.collection('customers').doc(id)
      .snapshots(includeMetadataChanges:true);
  }
  Widget item(String label,String value,{bool highlight=false})=>Padding(
    padding:const EdgeInsets.symmetric(vertical:2),
    child:Row(children:[
      Expanded(child:Text(label,style:TextStyle(fontSize:highlight?13:11,
        fontWeight:FontWeight.w800,color:highlight?homeGold:Colors.white))),
      const SizedBox(width:6),
      Flexible(child:Text(value,textAlign:TextAlign.end,style:TextStyle(
        fontSize:highlight?14:11,fontWeight:FontWeight.w900,
        color:highlight?homeGold:Colors.white))),
    ]));
  @override Widget build(BuildContext context)=>StreamBuilder<DocumentSnapshot<Map<String,dynamic>>>(
    stream:balanceStream,builder:(context,snapshot){
      final confirmed=widget.confirmed && snapshot.hasData && !snapshot.hasError &&
        !snapshot.data!.metadata.isFromCache && !snapshot.data!.metadata.hasPendingWrites;
      final current=confirmed?vibPaymentMoneyCents(snapshot.data!.data()?['balance']):null;
      final summary=vibPaymentBalanceSummary(widget.report,currentCents:current)!;
      final currentText=confirmed?vibReportBalanceText(summary.currentCents):
        snapshot.hasError || balanceStream==null?'غير متاح':'في انتظار تأكيد المزامنة';
      return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        const Divider(height:8),
        item('الرصيد قبل أول سداد',vibReportBalanceText(summary.beforeCents)),
        item('الرصيد بعد آخر سداد (وقت السند)',vibReportBalanceText(summary.afterCents)),
        item('إجمالي المديونية الحالية',currentText,highlight:true),
      ]);
    });
}

class CustomerPaymentReport extends StatefulWidget {
  final bool owner;
  final bool suppliers;
  const CustomerPaymentReport({super.key, required this.owner,this.suppliers=false});
  @override
  State<CustomerPaymentReport> createState() => _CustomerPaymentReportState();
}

class _CustomerPaymentReportState extends State<CustomerPaymentReport> {
  final customerSearch = TextEditingController();
  String? selectedPaymentPartyKey;
  bool _printing80mm=false;
  Future<void> _printThermalReport(ReceiptDayReport report) async {
    if(_printing80mm)return;
    setState(()=>_printing80mm=true);
    try {
      await printCustomerPaymentReport(context,day,report,owner:widget.owner,thermal:true,
        to:endDay,suppliers:widget.suppliers,customerQuery:customerSearch.text,
        selectedPartyKey:selectedPaymentPartyKey);
    } finally {if(mounted)setState(()=>_printing80mm=false);}
  }
  late DateTime day, endDay, draftDay, draftEndDay;
  late final Stream<QuerySnapshot<Map<String, dynamic>>> receipts;
  late final Stream<QuerySnapshot<Map<String, dynamic>>> cancellations;
  late final Stream<VibSalesPaymentSnapshot> invoicePayments;
  late final Stream<DocumentSnapshot<Map<String,dynamic>>>? staffPaymentProfile;

  @override
  void initState() {
    super.initState();
    final now = tz.TZDateTime.now(tz.getLocation('Africa/Cairo'));
    day = endDay = draftDay = draftEndDay = DateTime(now.year, now.month, now.day);
    Query<Map<String, dynamic>> q = widget.suppliers
        ? db.collection('accountMovements').where('accountType',isEqualTo:'suppliers')
        : db.collection('receipts');
    if (!widget.owner) q = q.where('actorId', isEqualTo: FirebaseAuth.instance.currentUser!.uid);
    receipts = q.snapshots(includeMetadataChanges: true);
    staffPaymentProfile=widget.owner || widget.suppliers ? null :
      db.collection('users').doc(FirebaseAuth.instance.currentUser!.uid)
        .snapshots(includeMetadataChanges:true);
    cancellations = widget.owner
        ? db.collection('voucherCancellations').snapshots(includeMetadataChanges: true)
        : const Stream<QuerySnapshot<Map<String, dynamic>>>.empty();
    invoicePayments = widget.owner && !widget.suppliers
        ? db.collection('sales').snapshots(includeMetadataChanges:true).map((q) =>
          VibSalesPaymentSnapshot(
            [for (final d in q.docs) <String,dynamic>{...d.data(),'id':d.id}],
            fromCache:q.metadata.isFromCache,hasPendingWrites:q.metadata.hasPendingWrites))
        : Stream<VibSalesPaymentSnapshot>.value(const VibSalesPaymentSnapshot([]));
  }

  Future<void> _choosePaymentParty(ReceiptDayReport allReceipts) async {
    final nameFilter = TextEditingController(text: customerSearch.text);
    final selected = await showDialog<String>(
      context: context,
      builder: (dialog) => StatefulBuilder(
        builder: (dialog, refresh) {
          final keyword = invoiceSearchText(nameFilter.text);
          final customers = allReceipts.customers.where((c) =>
              invoiceSearchText(c.name).contains(keyword) ||
              invoiceSearchText(c.id).contains(keyword)).toList();
          return AlertDialog(
            title: Text(widget.suppliers ? 'اختار المورد' : 'اختار العميل',
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            contentPadding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
            content: SizedBox(
              width: MediaQuery.sizeOf(dialog).width * .9,
              height: MediaQuery.sizeOf(dialog).height * .55,
              child: Column(children: [
                TextField(
                  controller: nameFilter,
                  autofocus: true,
                  textAlign: TextAlign.right,
                  textDirection: TextDirection.rtl,
                  decoration: const InputDecoration(
                    isDense: true,
                    hintText: 'اكتب الاسم واختاره من النتائج',
                    prefixIcon: Icon(Icons.search, size: 20)),
                  onChanged: (_) => refresh(() {}),
                ),
                const SizedBox(height: 8),
                Expanded(child: customers.isEmpty
                  ? const Center(child: Text('مفيش سندات للاسم ده في الفترة المحددة'))
                  : ListView.separated(
                    itemCount: customers.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (context, i) {
                      final customer = customers[i];
                      return ListTile(
                        dense: true,
                        title: Text(customer.name, textAlign: TextAlign.right,
                          maxLines: 2),
                        subtitle: Text(customer.receipts.length.toString() +
                          (widget.suppliers ? ' سند صرف • ' : ' عملية سداد • ') + receiptReportMoney(customer.amountCents),
                          textAlign: TextAlign.right),
                        onTap: () => Navigator.pop(dialog,
                          vibReceiptPartySelectionKey(customer)),
                      );
                    },
                  ),
                ),
              ]),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialog, '__all__'),
                child: const Text('عرض كل العملاء')),
              TextButton(
                onPressed: () => Navigator.pop(dialog),
                child: const Text('إلغاء')),
            ],
          );
        },
      ),
    );
    nameFilter.dispose();
    if (selected == null || !mounted) return;
    setState(() {
      if (selected == '__all__') {
        selectedPaymentPartyKey = null;
        customerSearch.clear();
      } else {
        final customer = allReceipts.customers.firstWhere(
          (c) => vibReceiptPartySelectionKey(c) == selected);
        selectedPaymentPartyKey = selected;
        customerSearch.text = customer.name;
      }
    });
  }

  @override void dispose() {
    customerSearch.dispose();
    super.dispose();
  }

  Future<void> _pickReportDate({required bool end}) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: end ? draftEndDay : draftDay,
      firstDate: DateTime(2018),
      lastDate: DateTime(2100),
      helpText: end ? 'اختر تاريخ النهاية' : 'اختر تاريخ البداية',
    );
    if (picked != null && mounted) {
      setState(() {
        final selected = DateTime(picked.year, picked.month, picked.day);
        if (end) { draftEndDay = selected; } else { draftDay = selected; }
      });
    }
  }

  void _applyReportPeriod() {
    if (draftDay.isAfter(draftEndDay)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تاريخ البداية يجب أن يكون قبل تاريخ النهاية')),
      );
      return;
    }
    setState(() { day = draftDay; endDay = draftEndDay; });
  }

  void _setReportPeriodToday() {
    final now = tz.TZDateTime.now(tz.getLocation('Africa/Cairo'));
    final today = DateTime(now.year, now.month, now.day);
    setState(() { day = endDay = draftDay = draftEndDay = today; });
  }

  Widget _compactDateButton(String label, DateTime value, VoidCallback onPressed) =>
      Expanded(child: OutlinedButton.icon(
        onPressed: onPressed,
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 42),
          padding: const EdgeInsets.symmetric(horizontal: 8),
          visualDensity: VisualDensity.compact,
        ),
        icon: const Icon(Icons.calendar_month, size: 17),
        label: Text('$label ${DateFormat('dd/MM/yy').format(value)}',
          maxLines: 1, overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
      ));

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.suppliers?'حركة سداد الموردين':'حركة سداد العملاء')),
    body: Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(8, 4, 8, 2),
        child: Column(children: [
          Row(children: [
            _compactDateButton('من', draftDay, () => _pickReportDate(end: false)),
            const SizedBox(width: 6),
            _compactDateButton('إلى', draftEndDay, () => _pickReportDate(end: true)),
          ]),
          TextField(
            key: const ValueKey('receipt-customer-search'),
            controller: customerSearch,
            onChanged: (_) => setState(() => selectedPaymentPartyKey = null),
            decoration: InputDecoration(
              isDense: true, hintText: widget.suppliers ? 'بحث عن مورد' : 'بحث عن عميل',
              prefixIcon: const Icon(Icons.search, size: 19),
              suffixIcon: customerSearch.text.trim().isEmpty ? null : IconButton(
                icon: const Icon(Icons.close, size: 18), tooltip: 'مسح البحث',
                onPressed: () { customerSearch.clear(); setState(() => selectedPaymentPartyKey = null); }),
              contentPadding: const EdgeInsets.symmetric(vertical: 8, horizontal: 10),
            ),
          ),
          Row(children: [
            TextButton.icon(
              onPressed: _setReportPeriodToday,
              style: TextButton.styleFrom(visualDensity: VisualDensity.compact, padding: const EdgeInsets.symmetric(horizontal: 8)),
              icon: const Icon(Icons.today, size: 17),
              label: const Text('اليوم'),
            ),
            const Spacer(),
            FilledButton.icon(
              onPressed: _applyReportPeriod,
              style: FilledButton.styleFrom(minimumSize: const Size(0, 36), padding: const EdgeInsets.symmetric(horizontal: 14), visualDensity: VisualDensity.compact),
              icon: const Icon(Icons.check, size: 17),
              label: const Text('تطبيق'),
            ),
          ]),
        ]),
      ),
      Expanded(child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: cancellations,
        builder: (context, cancelSnapshot) {
          if (widget.owner && cancelSnapshot.hasError) {
            return const Center(child: Text('تعذر تحميل حالات إلغاء السداد'));
          }
          if (widget.owner && !cancelSnapshot.hasData) return const Center(child: CircularProgressIndicator());
          final cancelledIds = widget.owner
              ? cancelSnapshot.data!.docs
                  .where((d) => d.data()['type'] == (widget.suppliers ? 'supplierPayment' : 'receipt'))
                  .map((d) => '${d.data()['originalId'] ?? ''}').toSet()
              : <String>{};
          return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
            stream: widget.suppliers
              ? db.collection('settings').doc(supplierPaymentLegacyRegistryId)
                  .snapshots(includeMetadataChanges:true)
              : null,
            builder:(context, legacySnapshot) {
              if(widget.suppliers && legacySnapshot.hasError)
                return const Center(child:Text('تعذر تحميل أرقام سندات الصرف القديمة'));
              if(widget.suppliers && !legacySnapshot.hasData)
                return const Center(child:CircularProgressIndicator());
              final legacyNumbers=readSupplierPaymentLegacyRegistry(legacySnapshot.data?.data());
              return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
            stream: receipts,
            builder: (context, snapshot) {
              if (snapshot.hasError) return const Center(child: Text('تعذر تحميل تقرير السداد؛ راجع الاتصال والصلاحيات'));
              if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
              return StreamBuilder<VibSalesPaymentSnapshot>(
                stream:invoicePayments,
                builder:(context, invoiceSnapshot) {
                if (invoiceSnapshot.hasError) return const Center(child:Text('تعذر تحميل المدفوع من فواتير المبيعات'));
                if (!invoiceSnapshot.hasData) return const Center(child:CircularProgressIndicator());
              final receiptRows = snapshot.data!.docs.where((d) => visibleAfterReset(d.data()) &&
                  !cancelledIds.contains(d.id) && (!widget.suppliers || d.data()['kind']=='payment'))
                .map((d) {
                  final source=d.data();
                  if(!widget.suppliers)return <String,dynamic>{...source,'id':d.id};
                  return supplierPaymentReportRow(d.id,
                    supplierPaymentWithLegacySerial(d.id,source,legacyNumbers));
                }).toList();
              final rows = widget.suppliers ? receiptRows : vibCustomerPaymentReportRows(
                receipts:receiptRows,sales:invoiceSnapshot.data!.rows,cancelledReceiptIds:cancelledIds);
              final allReceipts = summarizeReceiptPeriod(rows, day, endDay);
              final report = vibSelectReceiptParty(
                allReceipts, customerSearch.text, selectedPaymentPartyKey);
              final pending = snapshot.data!.metadata.hasPendingWrites || invoiceSnapshot.data!.hasPendingWrites ||
                (widget.owner && cancelSnapshot.data!.metadata.hasPendingWrites) ||
                (widget.suppliers && legacySnapshot.data!.metadata.hasPendingWrites);
              final cached = snapshot.data!.metadata.isFromCache || invoiceSnapshot.data!.fromCache ||
                (widget.owner && cancelSnapshot.data!.metadata.isFromCache) ||
                (widget.suppliers && legacySnapshot.data!.metadata.isFromCache);
              return StreamBuilder<DocumentSnapshot<Map<String,dynamic>>>(
                stream:staffPaymentProfile,builder:(context,profileSnapshot){
                final profileConfirmed=profileSnapshot.hasData && !profileSnapshot.hasError &&
                  !profileSnapshot.data!.metadata.isFromCache && !profileSnapshot.data!.metadata.hasPendingWrites;
                final showBalances=!widget.suppliers && vibCanViewPaymentBalance(
                  profileConfirmed?profileSnapshot.data!.data():null,owner:widget.owner);
                return Column(children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 2, 8, 4),
                  child: Text(
                    '${DateFormat('dd/MM/yy').format(day)} — ${DateFormat('dd/MM/yy').format(endDay)}',
                    style: const TextStyle(color: homeGold, fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                ),
                Card(
                  margin: const EdgeInsets.fromLTRB(8, 2, 8, 4),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                        Text(widget.suppliers ? 'إجمالي الصرف' : 'إجمالي القبض',
                          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                        const SizedBox(width: 8),
                        Flexible(child: Text(receiptReportMoney(report.totalCents),
                          maxLines: 1, overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: homeGold, fontSize: 17, fontWeight: FontWeight.bold))),
                      ]),
                      Text('${report.customers.length} ${widget.suppliers ? 'مورد' : 'عميل'} • ${report.receiptCount} ${widget.suppliers ? 'سند صرف' : 'عملية سداد'}',
                        style: const TextStyle(fontSize: 12,fontWeight:FontWeight.w700)),
                      if(showBalances && report.customers.length==1)
                        VibPaymentBalancePanel(key:ValueKey(vibReceiptPartySelectionKey(report.customers.single)),
                          report:report,confirmed:!cached&&!pending),
                      if (cached || pending)
                        const Text('انتظر تأكيد مزامنة البيانات قبل الطباعة', style: TextStyle(fontSize: 11,fontWeight:FontWeight.w700)),
                    ]),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 0, 8, 5),
                  child: SizedBox(width: double.infinity, child: OutlinedButton.icon(
                    onPressed: allReceipts.receiptCount == 0 ? null : () => _choosePaymentParty(allReceipts),
                    icon: const Icon(Icons.person_search, size: 19),
                    label: Text(selectedPaymentPartyKey == null
                      ? (widget.suppliers ? 'اختيار مورد من قائمة الأسماء' : 'اختيار عميل من قائمة الأسماء')
                      : 'العميل المحدد: ' + customerSearch.text),
                  )),
                ),
                Row(children: [
                  Expanded(child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact, padding: const EdgeInsets.symmetric(vertical: 6)),
                    onPressed: report.receiptCount == 0 || cached || pending ? null :
                      () => printCustomerPaymentReport(context, day, report, owner: widget.owner,
                      to: endDay, suppliers: widget.suppliers,
                      customerQuery: customerSearch.text, selectedPartyKey: selectedPaymentPartyKey),
                    icon: const Icon(Icons.picture_as_pdf), label: const Text('طباعة A4'))),
                  const SizedBox(width: 6),
                  Expanded(child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact, padding: const EdgeInsets.symmetric(vertical: 6)),
                    onPressed: report.receiptCount == 0 || cached || pending ? null :
                      () => printCustomerPaymentReport(context, day, report, owner: widget.owner,
                      to: endDay, suppliers: widget.suppliers, share: true,
                      customerQuery: customerSearch.text, selectedPartyKey: selectedPaymentPartyKey),
                    icon: const Icon(Icons.share_outlined), label: const Text('إرسال PDF واتساب', textAlign: TextAlign.center))),
                ]),
                Row(children: [
                  Expanded(child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact, padding: const EdgeInsets.symmetric(vertical: 6)),
                    onPressed: report.receiptCount == 0 || cached || pending || _printing80mm ? null : () => _printThermalReport(report),
                    icon: const Icon(Icons.receipt_long), label: Text(_printing80mm?'جاري الطباعة…':'طباعة 80 مم'))),
                ]),
                Expanded(child: report.receiptCount == 0
                  ? const Center(child: Text('لا توجد حركات سداد في الفترة المختارة'))
                  : ListView(children: report.customers.expand((customer) => customer.receipts.map((row) => Card(
                      margin: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                      child: ListTile(
                        dense: true,
                        visualDensity: const VisualDensity(vertical: -2),
                        contentPadding: const EdgeInsets.symmetric(horizontal: 10),
                        minVerticalPadding: 3,
                        leading: CircleAvatar(
                          radius: 19,
                          backgroundColor: vibNeon.withValues(alpha: .12),
                          child: Icon(widget.suppliers ? Icons.outbound : Icons.south_west, color: vibNeon, size: 20),
                        ),
                        title: Text('${customer.name} • ${receiptReportStamp(row, endDay)}',
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                        trailing: Text(receiptReportMoney(((row['amount'] as num) * 100).round()),
                          style: const TextStyle(color: homeGold, fontWeight: FontWeight.bold, fontSize: 13)),
                        subtitle: Text('${row['paymentSource'] == 'invoice' ? 'رقم الفاتورة' : 'رقم السند'}: ${receiptDisplayNumber(row)} • ${row['paymentSourceLabel'] ?? (widget.suppliers ? 'سند صرف' : 'سند قبض')} • المسؤول: ${row['actorName'] ?? ''}\n${row['note'] ?? ''}' +
                            (showBalances && row['paymentSource']!='invoice' ?
                              '\nالرصيد بعد السداد: '+vibReportBalanceText(vibRecordedPaymentBalance(row,before:false)):''),
                          style: const TextStyle(fontSize: 11, height: 1.15,fontWeight:FontWeight.w700)),
                      ),
                    ))).toList())),
              ]);
                });
                },
              );
            },
          );
            },
          );
        },
      )),
    ]),
  );
}

String receiptReportStamp(Map<String,dynamic> row,DateTime? to) {
  final at=receiptEffectiveTimestamp(row)!.toDate();
  return to==null ? DateFormat('HH:mm').format(at.toLocal()) : DateFormat('dd/MM/yyyy HH:mm').format(tz.TZDateTime.from(at,tz.getLocation('Africa/Cairo')));
}

Future<Uint8List> createCustomerPaymentReportPdf(DateTime day,
    ReceiptDayReport report, pw.Font font, {required bool owner,
    bool thermal = false, DateTime? to, bool suppliers = false,
    bool showBalances=false,int? currentBalanceCents}) =>
  createVibCustomerPaymentDetailPdf(day, report, font,
    owner: owner, thermal: thermal, to: to, suppliers: suppliers,
    showBalances:showBalances,currentBalanceCents:currentBalanceCents);

Future<void> printCustomerPaymentReport(BuildContext context, DateTime day, ReceiptDayReport report, {required bool owner, bool thermal = false,DateTime? to,bool suppliers=false,
    String customerQuery = '', String? selectedPartyKey, bool share = false}) async {
  try {
    Query<Map<String,dynamic>> query=suppliers
      ? db.collection('accountMovements').where('accountType',isEqualTo:'suppliers')
      : db.collection('receipts');
    if(!owner)query=query.where('actorId',isEqualTo:FirebaseAuth.instance.currentUser!.uid);
    final snapshot=await query.get(const GetOptions(source:Source.server));
    if(snapshot.metadata.isFromCache || snapshot.metadata.hasPendingWrites) throw StateError('انتظر تأكيد السداد من السيرفر');
    Set<String> cancelledIds = {};
    if(owner) {
      final cancelled = await db.collection('voucherCancellations')
        .where('type',isEqualTo:suppliers?'supplierPayment':'receipt')
        .get(const GetOptions(source:Source.server));
      if(cancelled.metadata.isFromCache || cancelled.metadata.hasPendingWrites) throw StateError('انتظر تأكيد حالات الإلغاء من السيرفر');
      cancelledIds = cancelled.docs.map((d)=>'${d.data()['originalId'] ?? ''}').toSet();
    }
    final registrySnapshot = suppliers
      ? await db.collection('settings').doc(supplierPaymentLegacyRegistryId)
          .get(const GetOptions(source:Source.server))
      : null;
    if(suppliers && (registrySnapshot!.metadata.isFromCache ||
        registrySnapshot.metadata.hasPendingWrites)) {
      throw StateError('انتظر تأكيد أرقام السندات القديمة من الخادم');
    }
    final legacyNumbers = readSupplierPaymentLegacyRegistry(registrySnapshot?.data());
    final receiptRows=snapshot.docs.where((d)=>visibleAfterReset(d.data())&&!cancelledIds.contains(d.id)&&(!suppliers||d.data()['kind']=='payment')).map((d){
      final source=d.data();
      if(!suppliers)return <String,dynamic>{...source,'id':d.id};
      return supplierPaymentReportRow(d.id,
        supplierPaymentWithLegacySerial(d.id,source,legacyNumbers));
    }).toList();
    final invoiceRows=<Map<String,dynamic>>[];
    if(owner && !suppliers) {
      final saleSnap=await db.collection('sales').get(const GetOptions(source:Source.server));
      if(saleSnap.metadata.isFromCache || saleSnap.metadata.hasPendingWrites) throw StateError('انتظر تأكيد فواتير البيع من السيرفر');
      for(final sale in saleSnap.docs) {
        invoiceRows.add(<String,dynamic>{...sale.data(),'id':sale.id});
      }
    }
    final rows=suppliers ? receiptRows : vibCustomerPaymentReportRows(
      receipts:receiptRows,sales:invoiceRows,cancelledReceiptIds:cancelledIds);
    final allConfirmed=to==null ? summarizeReceiptDay(rows,day) : summarizeReceiptPeriod(rows,day,to);
    final confirmed=vibSelectReceiptParty(allConfirmed,customerQuery,selectedPartyKey);
    if(vibReceiptReportFingerprint(confirmed)!=vibReceiptReportFingerprint(report)) {
      throw StateError('بيانات السداد اتغيرت بعد عرض التقرير. افتح التقرير من جديد قبل الطباعة.');
    }
    if(confirmed.receiptCount==0) throw StateError('لا توجد حركات سداد في الفترة المحددة');
    final font = pw.Font.ttf(await rootBundle.load('assets/fonts/DejaVuSans.ttf'));
    Map<String,dynamic>? staffProfile;
    if(!owner && !suppliers){
      final profileSnapshot=await db.collection('users').doc(FirebaseAuth.instance.currentUser!.uid)
        .get(const GetOptions(source:Source.server));
      if(profileSnapshot.metadata.isFromCache || profileSnapshot.metadata.hasPendingWrites)
        throw StateError('انتظر تأكيد صلاحيات الموظف من السيرفر');
      staffProfile=profileSnapshot.data();
    }
    final showBalances=!suppliers && vibCanViewPaymentBalance(staffProfile,owner:owner);
    int? currentBalanceCents;
    if(showBalances && confirmed.customers.length==1 && confirmed.customers.single.id.trim().isNotEmpty){
      final account=await db.collection('customers').doc(confirmed.customers.single.id)
        .get(const GetOptions(source:Source.server));
      if(account.metadata.isFromCache || account.metadata.hasPendingWrites)
        throw StateError('انتظر تأكيد الرصيد الحالي من السيرفر');
      currentBalanceCents=vibPaymentMoneyCents(account.data()?['balance']);
    }
    final bytes = await createCustomerPaymentReportPdf(day, confirmed, font, owner: owner, thermal: thermal,to:to,suppliers:suppliers,
      showBalances:showBalances,currentBalanceCents:currentBalanceCents);
    final filename = 'VIB-${suppliers?'SUPPLIER-PAYMENTS':'CUSTOMER-PAYMENTS'}-${DateFormat('yyyy-MM-dd').format(day)}-${DateFormat('yyyy-MM-dd').format(to ?? day)}-${thermal ? '80MM' : 'A4'}.pdf';
    if (share) {
      await Printing.sharePdf(bytes: bytes, filename: filename);
    } else if (thermal) {
      final prefs = await SharedPreferences.getInstance();
      await _printPdfOnBluetoothThermal(context, bytes, printerMac: prefs.getString(_thermalPrinterMacKey));
    } else {
      await Printing.layoutPdf(name: filename, onLayout: (_) async => bytes);
    }
  } catch (e) {
    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(share ? 'تعذر إرسال تقرير السداد: $e' : 'تعذر طباعة تقرير السداد: $e')));
  }
}

// Signed account balances: positive = debt, negative = customer advance.
int customerBalanceAfterReceiptCents(int balanceCents, int paidCents) {
  if (paidCents <= 0) throw ArgumentError.value(paidCents, 'paidCents', 'Must be positive');
  return balanceCents - paidCents;
}
String customerReceiptBalanceText(num balance) =>
    '${accountBalanceLabel(balance, supplier: false)}: ${vibReceiptCurrency(balance.abs())}';

Future<void> createReceiptVoucher(BuildContext context, String branchId, {required bool owner, String? initialCustomerId}) async {
  if (!owner) { await createPendingReceiptVoucher(context, branchId, initialCustomerId: initialCustomerId); return; }
  final amount = TextEditingController(), note = TextEditingController();
  DateTime selectedReceiptDate=tz.TZDateTime.now(tz.getLocation('Africa/Cairo'));
  // Reuse this ID on transaction retries and after an uncertain network response.
  final receiptRef = db.collection('receipts').doc();
  final customerMovement = db.collection('accountMovements').doc();
  final cashMovement = db.collection('accountMovements').doc();
  String? customerId = initialCustomerId;
  bool saving = false;
  String paymentMethod='نقدي';
  String? saveError;
  await showDialog<void>(context: context, barrierDismissible: false, builder: (dialog) => StatefulBuilder(
    builder: (dialog, update) => AlertDialog(
      backgroundColor:const Color(0xFF080808),
      insetPadding:const EdgeInsets.symmetric(horizontal:10,vertical:12),
      shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(18),side:const BorderSide(color:gold)),
      title:const VibGoldDocumentHeading(title:'سند قبض',icon:Icons.receipt_long),
      content: SizedBox(width:600,child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch, children: [
        const Text('رقم السند: يُخصص عند الحفظ',style:TextStyle(color:homeGold,fontSize:12,fontWeight:FontWeight.w700)),
        const SizedBox(height:8),
        OutlinedButton.icon(icon: const Icon(Icons.person_search),
          label: const Text('اختيار عميل مسجل / تغيير العميل'),
          onPressed: saving ? null : () async {
            final id = await selectRegisteredCustomer(dialog);
            if (id != null && dialog.mounted) update(() => customerId = id);
          }),
        if (customerId != null) StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
          stream: db.collection('customers').doc(customerId).snapshots(),
          builder: (context, snap) {
            final data=snap.data?.data();
            if(snap.hasError || data==null) return Text(snap.hasError?'تعذر تحميل رصيد العميل':'جارٍ تحميل الرصيد',style:const TextStyle(color:homeGold,fontWeight:FontWeight.w700));
            final balance=(data['balance'] as num?)?.toDouble()??0;
            final entered=parseReceiptAmount(amount.text);
            final valid=entered!=null && entered.isFinite && entered>0;
            return _vibInvoicePanel(child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
              Text('${data['name'] ?? ''}',style:const TextStyle(color:homeGold,fontSize:17,fontWeight:FontWeight.bold)),
              _vibMoneyRow('الرصيد قبل السداد',vibReceiptCurrency(balance)),
              if(valid) _vibMoneyRow('الرصيد بعد السداد',vibReceiptCurrency(((balance*100).round()-(entered*100).round())/100),valueColor:homeGold,bold:true),
            ]));
          },
        ),
        const SizedBox(height:12),
        TextField(controller: amount, enabled: !saving,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          textAlign:TextAlign.center,style:const TextStyle(color:homeGold,fontSize:26,fontWeight:FontWeight.bold),
          onChanged: (_) => update(() => saveError = null),
          decoration: _vibInvoiceInput('المبلغ المقبوض',icon:Icons.payments).copyWith(suffixText:'ج.م')),
        const SizedBox(height:8),
        OutlinedButton.icon(icon:const Icon(Icons.calendar_month),label:Text('تاريخ ووقت السداد: ${DateFormat('dd/MM/yyyy HH:mm').format(selectedReceiptDate)}'),
          onPressed:saving ? null : () async {
            final day=await showDatePicker(context:dialog,initialDate:selectedReceiptDate,firstDate:DateTime(2000),lastDate:DateTime(2100));
            if(day==null || !dialog.mounted)return;
            final time=await showTimePicker(context:dialog,initialTime:TimeOfDay.fromDateTime(selectedReceiptDate));
            if(time!=null && dialog.mounted)update(()=>selectedReceiptDate=tz.TZDateTime(tz.getLocation('Africa/Cairo'),day.year,day.month,day.day,time.hour,time.minute));
          }),
        DropdownButtonFormField<String>(value:paymentMethod,isExpanded:true,dropdownColor:const Color(0xFF181818),decoration:_vibInvoiceInput('طريقة الدفع',icon:Icons.account_balance_wallet),
          items:const ['نقدي','تحويل إنستا باي','تحويل فودافون كاش','تحويل محفظة X','تحويل عن طريق الحساب البنكي']
            .map((x)=>DropdownMenuItem(value:x,child:Text(x))).toList(),
          onChanged:saving?null:(v)=>update(()=>paymentMethod=v??'نقدي')),
        const SizedBox(height:8),
        TextField(controller: note, enabled: !saving, decoration: _vibInvoiceInput('البيان / ملاحظات',icon:Icons.edit_note)),
        const SizedBox(height: 12),
        Text(owner ? 'يُخصم المبلغ من مديونية العميل، وتُحفظ الزيادة رصيدًا لصالحه. يُضاف كامل المقبوض للصندوق.' : 'بعد الإرسال سيظهر السند في نسخة المدير، ويُحدّث رصيد العميل والصندوق.'),
        if (saveError != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(saveError!, style: const TextStyle(color: homeGold,fontWeight:FontWeight.w700)) ),
      ]))),
      actions: [
        TextButton(onPressed: saving ? null : () => Navigator.pop(dialog), child: const Text('إلغاء')),
        FilledButton(onPressed: saving ? null : () async {
          final paid = parseReceiptAmount(amount.text);
          final id = customerId;
          if (id == null || paid == null || !paid.isFinite || paid <= 0) {
            update(() => saveError = 'اختر العميل واكتب مبلغًا صحيحًا أكبر من صفر.');
            return;
          }
          final paidCents=(paid*100).round();
          if(paidCents<=0) {update(()=>saveError='المبلغ أقل من قرش واحد');return;}
          update(() { saving = true; saveError = null; });
          try {
            final actor = FirebaseAuth.instance.currentUser!.uid;
            final profile = (await db.collection('users').doc(actor).get()).data();
            final receiptDate=Timestamp.fromDate(selectedReceiptDate);
            Map<String,dynamic>? savedReceipt;
            await db.runTransaction((tx) async {
              final existing = await tx.get(receiptRef);
              if (existing.exists) return;
              final customerRef = db.collection('customers').doc(id);
              final customer = await tx.get(customerRef);
              final cashRef = db.collection('settings').doc('cash');
              final cash = await tx.get(cashRef);
              final receiptCounterRef = db.collection('settings').doc('receiptCounter');
              final receiptCounter = await tx.get(receiptCounterRef);
              final receiptNumber = ((receiptCounter.data()?['lastNumber'] as num?)?.toInt() ?? 0) + 1;
              if (!customer.exists || customer.data()?['active'] == false) throw Exception('العميل غير متاح');
              final balanceCents=(((customer.data()?['balance'] as num?) ?? 0)*100).round();
              final beforeCashCents=(((cash.data()?['balance'] as num?) ?? 0)*100).round();
              final amountCents=paidCents/100;
              final balance=balanceCents/100;
              final remaining=customerBalanceAfterReceiptCents(balanceCents,paidCents)/100;
              final beforeCash=beforeCashCents/100;
              final cashAfter=(beforeCashCents+paidCents)/100;
              final now = FieldValue.serverTimestamp();
              final customerName = '${customer.data()?['name'] ?? ''}';
              savedReceipt={
                'customerId':id,'customerName':customerName,'customerPhone':'${customer.data()?['phone'] ?? ''}',
                'receiptDate':receiptDate,'createdAt':receiptDate,'amount':amountCents,'balanceBefore':balance,
                'balanceAfter':remaining,'actorId':actor,'actorName':'${profile?['name'] ?? ''}',
                'branchId':branchId,'note':note.text.trim(),'paymentMethod':paymentMethod,'receiptNumber':'$receiptNumber',
              };
              tx.update(customerRef, {'balance': remaining, 'lastReceiptId': receiptRef.id, 'updatedAt': now});
              tx.set(cashRef, {'balance': cashAfter, 'lastReceiptId': receiptRef.id, 'updatedAt': now}, SetOptions(merge: true));
              tx.set(receiptCounterRef, {'lastNumber': receiptNumber, 'updatedAt': now}, SetOptions(merge: true));
              tx.set(receiptRef, {
                'customerId': id, 'customerName': customerName, 'customerPhone': '${customer.data()?['phone'] ?? ''}',
                'receiptDate':receiptDate,
                'amount': amountCents, 'balanceBefore': balance, 'balanceAfter': remaining,
                'cashBefore': beforeCash, 'cashAfter': cashAfter,
                'actorId': actor, 'actorName': '${profile?['name'] ?? ''}', 'branchId': branchId,
                'note': note.text.trim(), 'paymentMethod':paymentMethod,'receiptNumber':'$receiptNumber', 'createdAt': now,
                'customerMovementId': customerMovement.id, 'cashMovementId': cashMovement.id,
              });
              tx.set(customerMovement, {
                'accountType': 'customers', 'accountId': id, 'accountName': customerName, 'kind': 'collection',
                'amount': amountCents, 'balanceBefore': balance, 'balanceAfter': remaining,
                'referenceId': receiptRef.id, 'actorId': actor, 'branchId': branchId, 'createdAt': now, 'receiptDate':receiptDate,
              });
              tx.set(cashMovement, {
                'accountType': 'cash', 'accountId': id, 'accountName': customerName, 'kind': 'customerCollection',
                'amount': amountCents, 'delta': amountCents, 'balanceBefore': beforeCash, 'balanceAfter': cashAfter,
                'referenceId': receiptRef.id, 'reason': 'سند قبض من عميل', 'actorId': actor, 'branchId': branchId, 'createdAt': now, 'receiptDate':receiptDate,
              });
            });
            final saved=savedReceipt;
            if (dialog.mounted) Navigator.pop(dialog);
            if (context.mounted && saved != null) {
              await showDialog<void>(context:context,builder:(resultDialog)=>AlertDialog(
                backgroundColor:const Color(0xFF080808),
                shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(16),side:const BorderSide(color:gold)),
                title:const VibGoldDocumentHeading(title:'تم حفظ سند القبض',icon:Icons.check_circle_outline),
                content:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
                  _vibMoneyRow('رقم السند','${saved['receiptNumber']}'),
                  _vibMoneyRow('المبلغ المدفوع',vibReceiptCurrency(saved['amount']),valueColor:gold,bold:true),
                  _vibMoneyRow('الرصيد بعد السداد',vibReceiptCurrency(saved['balanceAfter']),valueColor:homeGold,bold:true),
                ]),
                actions:[
                  TextButton(onPressed:()=>Navigator.pop(resultDialog),child:const Text('تم')),
                  OutlinedButton.icon(onPressed:()=>printReceiptVoucher(resultDialog,receiptRef.id,saved),icon:const Icon(Icons.print),label:const Text('طباعة')),
                  FilledButton.icon(onPressed:()=>shareReceiptVoucher(resultDialog,receiptRef.id,saved),icon:const Icon(Icons.share),label:const Text('إرسال')),
                ],
              ));
            } else if(context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('تم حفظ سند القبض. يمكنك مراجعته من السندات.')));
            }
          } catch (e) {
            if (dialog.mounted) {
              update(() { saving = false; saveError = 'تعذر حفظ/إرسال سند القبض: $e'; });
            }
          }
        }, child: Text(saving ? (owner ? 'جارٍ الحفظ…' : 'جارٍ الإرسال…') : (owner ? 'حفظ سند القبض' : 'حفظ وإرسال للمدير'))),
      ],
    ),
  ));
  amount.dispose();
  note.dispose();
}

Future<void> printReceiptVoucher(BuildContext context, String id, Map<String, dynamic> data) async {
  try {
    final font = pw.Font.ttf(await rootBundle.load('assets/fonts/DejaVuSans.ttf'));
    final bytes=await createReceiptVoucherPdf(id,data,font,digital:false);
    await Printing.layoutPdf(name: 'VIB-RECEIPT-$id.pdf', onLayout: (_) async => bytes);
  } catch (e) {
    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('تعذر طباعة سند القبض: $e')));
  }
}

Future<void> shareReceiptVoucher(BuildContext context,String id,Map<String,dynamic> data) async {
  try {
    final font=pw.Font.ttf(await rootBundle.load('assets/fonts/DejaVuSans.ttf'));
    final bytes=await createReceiptVoucherPdf(id,data,font);
    await Printing.sharePdf(bytes:bytes,filename:'VIB-RECEIPT-$id.pdf');
  } catch(e) {
    if(context.mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('تعذر إرسال سند القبض PDF: $e')));
  }
}

Future<Uint8List> createReceiptVoucherPdf(String id,Map<String,dynamic> data,pw.Font font,{bool digital=true}) async {
  final pdf=pw.Document();
  Map<String,dynamic> brand={};
  try {
    if(Firebase.apps.isNotEmpty) {
    final a=(await db.collection('settings').doc('invoiceBranding').get()).data();
    final b=(await db.collection('settings').doc('main').get()).data();
    brand={...?b,...?a};
    }
  } catch (_) {}
  pw.ImageProvider? logo;
  final encoded='${brand['logoBase64']??''}';
  try {
    if(encoded.isNotEmpty)logo=pw.MemoryImage(base64Decode(encoded));
    else logo=pw.MemoryImage((await rootBundle.load('assets/vip-logo.png')).buffer.asUint8List());
  } catch (_) {}
  final stamp=receiptEffectiveTimestamp(data);
  final date=stamp is Timestamp?DateFormat('dd/MM/yyyy').format(stamp.toDate().toLocal()):DateFormat('dd/MM/yyyy').format(DateTime.now());
  final name='${brand['companyName']??'VIB للتجارة والتوزيع'}';
  final before=(data['balanceBefore'] as num?)?.toDouble()??0;
  final paid=(data['amount'] as num?)?.toDouble()??0;
  final after=(data['balanceAfter'] as num?)?.toDouble()??(before-paid);
  final number='${data['receiptNumber']??'VIB-RC-$date-${id.length>6?id.substring(0,6).toUpperCase():id.toUpperCase()}'}';
  if(digital) return createVibGoldDigitalReceipt(
    font:font,logo:logo,brand:brand,company:name,number:number,date:date,
    data:data,before:before,paid:paid,after:after);
  pw.Widget detail(String label,String value,{bool strong=false})=>pw.Container(
    margin:const pw.EdgeInsets.only(bottom:8),padding:const pw.EdgeInsets.symmetric(horizontal:12,vertical:10),
    decoration:pw.BoxDecoration(color:strong?const PdfColor(0.97,0.94,0.87):const PdfColor(0.99,0.99,0.99),
      border:pw.Border.all(color:const PdfColor(0.78,0.62,0.29),width:strong?1.2:.6),borderRadius:pw.BorderRadius.circular(5)),
    child:pw.Row(children:[pw.Expanded(child:pw.Text(label,style:pw.TextStyle(fontWeight:pw.FontWeight.bold))),
      pw.Text(value,style:pw.TextStyle(fontWeight:pw.FontWeight.bold,fontSize:strong?13:11))]));
  pdf.addPage(pw.Page(pageFormat:PdfPageFormat.a4,theme:pw.ThemeData.withFont(base:font,bold:font),
    margin:const pw.EdgeInsets.all(32),build:(_)=>pw.Directionality(textDirection:pw.TextDirection.rtl,
      child:pw.Column(crossAxisAlignment:pw.CrossAxisAlignment.stretch,children:[
        pw.Container(padding:const pw.EdgeInsets.all(15),decoration:pw.BoxDecoration(
          border:pw.Border.all(color:const PdfColor(0.72,0.53,0.18),width:2),borderRadius:pw.BorderRadius.circular(8)),
          child:pw.Row(crossAxisAlignment:pw.CrossAxisAlignment.center,children:[
            pw.SizedBox(width:110,child:logo==null?pw.Text('VIB',textAlign:pw.TextAlign.center,style:pw.TextStyle(fontSize:30,fontWeight:pw.FontWeight.bold,color:const PdfColor(0.72,0.53,0.18))):pw.Image(logo!,height:78,fit:pw.BoxFit.contain)),
            pw.SizedBox(width:16),
            pw.Expanded(child:pw.Column(crossAxisAlignment:pw.CrossAxisAlignment.start,children:[
              pw.Text(name,style:pw.TextStyle(fontSize:20,fontWeight:pw.FontWeight.bold,color:const PdfColor(0.12,0.12,0.12))),
              pw.SizedBox(height:7),
              for(final line in [
                if('${brand['taxNumber']??''}'.isNotEmpty)'البطاقة الضريبية: ${brand['taxNumber']}',
                if('${brand['commercialRegister']??''}'.isNotEmpty)'السجل التجاري: ${brand['commercialRegister']}',
                if('${brand['phone']??''}'.isNotEmpty)'تليفون: ${brand['phone']}',
                if('${brand['phone2']??''}'.isNotEmpty)'تليفون إضافي: ${brand['phone2']}',
                if('${brand['address']??''}'.isNotEmpty)'العنوان: ${brand['address']}',
              ])pw.Padding(padding:const pw.EdgeInsets.only(bottom:3),child:pw.Text(line,style:const pw.TextStyle(fontSize:9))),
            ]))
          ])),
        pw.SizedBox(height:18),
        pw.Container(padding:const pw.EdgeInsets.symmetric(vertical:9),decoration:const pw.BoxDecoration(color:PdfColor(0.10,0.10,0.10)),
          child:pw.Text('سند قبض',textAlign:pw.TextAlign.center,style:pw.TextStyle(color:const PdfColor(0.88,0.71,0.39),fontSize:21,fontWeight:pw.FontWeight.bold))),
        pw.SizedBox(height:12),
        detail('تاريخ السند',date,strong:true),
        detail('رقم السند',number,strong:true),
        pw.SizedBox(height:8),
        pw.Text('استلمنا من العميل /',style:pw.TextStyle(fontSize:14,fontWeight:pw.FontWeight.bold)),
        detail('اسم العميل','${data['customerName']??''}'),
        detail('رقم التليفون','${data['customerPhone']??'غير مسجل'}'),
        detail('المبلغ المستحق قبل السداد',vibReceiptCurrency(before)),
        detail('المبلغ المدفوع',vibReceiptCurrency(paid),strong:true),
        detail(accountBalanceLabel(after,supplier:false),vibReceiptCurrency(after.abs()),strong:true),
        detail('طريقة الدفع','${data['paymentMethod']??'نقدي'}'),
        if('${data['note']??''}'.trim().isNotEmpty)detail('البيان','${data['note']}'),
        pw.SizedBox(height:20),
        pw.Row(children:[pw.Expanded(child:pw.Text('توقيع المستلم: ____________________')),pw.Text('ختم الشركة: ______________')]),
        pw.Spacer(),
        pw.Container(padding:const pw.EdgeInsets.all(12),decoration:pw.BoxDecoration(
          color:const PdfColor(0.97,0.94,0.87),border:pw.Border.all(color:const PdfColor(0.78,0.62,0.29))),
          child:pw.Text('شكراً لثقتكم وتعاملكم الكريم مع VIB للتجارة والتوزيع.\nنسعد دائمًا بخدمتكم ونتمنى لكم دوام النجاح والتوفيق.',
            textAlign:pw.TextAlign.center,style:pw.TextStyle(fontSize:11,fontWeight:pw.FontWeight.bold))),
      ]))));
  return pdf.save();
}

class Accounts extends StatelessWidget {
  final bool startWithSuppliers;
  const Accounts({super.key, this.startWithSuppliers = false});

  // Customers and suppliers have independent directories; don't expose the
  // opposite account type via a tab inside a search screen.
  @override
  Widget build(BuildContext context) => AccountDirectory(suppliers: startWithSuppliers);
}

class AccountDirectoryRow extends StatelessWidget {
  final String name, balanceText;
  final VoidCallback onTap, onStatement;

  const AccountDirectoryRow({super.key, required this.name, required this.balanceText,
    required this.onTap, required this.onStatement});

  @override
  Widget build(BuildContext context) => SizedBox(
    width: double.infinity,
    child: Material(
      color: Theme.of(context).colorScheme.surface,
      child: InkWell(
        onTap: onTap,
        child: ListTile(
          dense: true,
          minLeadingWidth: 42,
          contentPadding: const EdgeInsetsDirectional.fromSTEB(12, 4, 8, 4),
          leading: CircleAvatar(radius: 21, backgroundColor: vibBlue.withValues(alpha: .14),
            child: const Icon(Icons.person_outline, color: vibBlue, size: 23)),
          title: Text(name, key: const ValueKey('account-directory-name'), maxLines: 1,
            softWrap: false, overflow: TextOverflow.ellipsis, textDirection: TextDirection.rtl,
            style: const TextStyle(color: homeGold, fontWeight: FontWeight.bold, fontSize: 15)),
          subtitle: Text(balanceText, maxLines: 1, softWrap: false, overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: homeGold, fontWeight: FontWeight.bold, fontSize: 13)),
          trailing: IconButton(tooltip: 'كشف الحساب',
            constraints: const BoxConstraints(minWidth: 42, minHeight: 42),
            padding: EdgeInsets.zero, icon: const Icon(Icons.summarize_outlined, color: vibBlue),
            onPressed: onStatement),
        ),
      ),
    ),
  );
}

class AccountDirectory extends StatefulWidget {
  final bool suppliers;
  const AccountDirectory({super.key, required this.suppliers});
  @override State<AccountDirectory> createState() => _AccountDirectoryState();
}

class _AccountDirectoryState extends State<AccountDirectory> {
  String query = '';
  @override
  Widget build(BuildContext context) {
    final suppliers = widget.suppliers;
    final collection = suppliers ? 'suppliers' : 'customers';
    return Column(children: [
      Padding(padding: const EdgeInsets.fromLTRB(10,8,10,4), child: Column(children: [
        Text(suppliers ? 'حسابات الموردين' : 'حسابات العملاء',
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 17)),
        const SizedBox(height:4),
        Row(children: [
          Expanded(child: OutlinedButton.icon(style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact, padding: const EdgeInsets.symmetric(horizontal:4)),
            onPressed: () => openVibReport(context, suppliers ? 'تقرير ذمم الموردين' : 'تقرير ذمم العملاء', DebtReportPage(suppliers: suppliers)),
            icon: const Icon(Icons.summarize_outlined, size:18), label: Text(suppliers ? 'تقرير الموردين' : 'تقرير العملاء', maxLines:1, overflow:TextOverflow.ellipsis))),
          const SizedBox(width:6),
          if(suppliers) Expanded(child: OutlinedButton.icon(style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact, padding: const EdgeInsets.symmetric(horizontal:4)),
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) =>
              Directionality(textDirection: TextDirection.rtl, child: Scaffold(
                appBar: AppBar(title: const Text('سندات صرف الموردين')),
                body: const SafeArea(child: SupplierPaymentVouchers()))))),
            icon: const Icon(Icons.receipt_long, size:18), label: const Text('سندات الصرف', maxLines:1, overflow:TextOverflow.ellipsis))),
          if(!suppliers) Expanded(child: FilledButton.icon(style: FilledButton.styleFrom(visualDensity: VisualDensity.compact, padding: const EdgeInsets.symmetric(horizontal:4)),
            onPressed: () => createAccountDialog(context, collection, suppliers), icon: const Icon(Icons.person_add, size:18), label: const Text('إضافة عميل', maxLines:1, overflow:TextOverflow.ellipsis))),
        ]),
        Padding(padding:const EdgeInsets.only(top:4),child:SizedBox(width:double.infinity,child:OutlinedButton.icon(
          onPressed:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>Directionality(textDirection:TextDirection.rtl,
            child:CustomerPaymentReport(owner:true,suppliers:suppliers)))),
          icon:const Icon(Icons.query_stats,color:vibNeon),
          label:Text(suppliers?'تقرير إجمالي حركة سداد الموردين':'تقرير إجمالي حركة سداد العملاء',style:const TextStyle(color:homeGold,fontWeight:FontWeight.w700)),
        ))),
        if(suppliers) Padding(padding:const EdgeInsets.only(top:4),child:FilledButton.icon(style: FilledButton.styleFrom(visualDensity: VisualDensity.compact, padding: const EdgeInsets.symmetric(horizontal:12)),
          onPressed: () => createAccountDialog(context, collection, suppliers), icon: const Icon(Icons.person_add, size:18), label: const Text('إضافة مورد'))),
        const SizedBox(height: 6),
        TextField(
          key: ValueKey(suppliers ? 'suppliers-only-search' : 'customers-only-search'),
          onChanged: (value) => setState(() => query = invoiceSearchText(value.trim())),
          decoration: InputDecoration(
            isDense: true,
            prefixIcon: const Icon(Icons.search),
            hintText: suppliers ? 'بحث في الموردين فقط بالاسم أو الهاتف' : 'بحث في العملاء فقط بالاسم أو الهاتف',
          ),
        ),
      ])),
      Expanded(child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: db.collection(collection).snapshots(),
        builder: (context, snapshot) {
          if (snapshot.hasError) return const Center(child: Text('تعذر تحميل الحسابات'));
          if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
          final docs = snapshot.data!.docs
              .where((d) {
                if (d.data()['active'] == false) return false;
                final record = d.data();
                final haystack = invoiceSearchText('${record['name'] ?? ''} ${record['phone'] ?? ''}');
                return query.isEmpty || haystack.contains(query);
              })
              .toList()
            ..sort((a, b) => '${a.data()['name'] ?? ''}'.compareTo('${b.data()['name'] ?? ''}'));
          if (docs.isEmpty) return Center(child: Text(query.isNotEmpty
            ? (suppliers ? 'لا يوجد مورد مطابق للبحث' : 'لا يوجد عميل مطابق للبحث')
            : (suppliers ? 'لا يوجد موردون مسجلون' : 'لا يوجد عملاء مسجلون')));
          return ListView.builder(itemCount: docs.length, itemBuilder: (context, index) {
            final d = docs[index], account = d.data();
            final balance=(account['balance'] as num?) ?? 0;
            return AccountDirectoryRow(
              name: '${account['name'] ?? ''}',
              balanceText: '${accountBalanceLabel(balance,supplier:suppliers)}: ${balance.toStringAsFixed(2)} ج.م',
              onStatement: () => openVibReport(context, 'كشف حساب ${account['name'] ?? ''}',
                AccountStatementPage(collection: collection, id: d.id)),
              onTap: () => showModalBottomSheet<void>(context: context, builder: (c) => SafeArea(child: Column(
                mainAxisSize: MainAxisSize.min, children: [
                  ListTile(leading: const Icon(Icons.summarize),
                    title: const Text('كشف حساب من تاريخ إلى تاريخ'),
                    onTap: () { Navigator.pop(c); openVibReport(context, 'كشف حساب ${account['name'] ?? ''}',
                      AccountStatementPage(collection: collection, id: d.id)); }),
                  ListTile(leading: const Icon(Icons.payments),
                    title: Text(suppliers ? 'سند صرف للمورد' : 'سند قبض من العميل'),
                    onTap: () { Navigator.pop(c); accountDialog(context, collection, d.id, account); }),
                ]))),
            );
          });
        },
      )),
    ]);
  }
}

Future<String?> createAccountDialog(BuildContext context, String collection, bool supplier) async {
  final result=await createInvoiceParty(context,collection,supplier,allowOpeningBalance:true);
  return result?.id;
}

Future<void> accountDialog(BuildContext context, String collection, String id, Map<String, dynamic> account) async {
  if (collection == 'customers') {
    await createReceiptVoucher(context, 'main', owner: true, initialCustomerId: id);
    return;
  }
  await createSupplierPaymentVoucher(context, initialSupplierId: id);
}

({double supplierAfter, double cashAfter}) supplierPaymentBalances(double balance, double cash, double amount) {
  if (!balance.isFinite || !cash.isFinite || !amount.isFinite || amount <= 0) throw StateError('اكتب مبلغًا صحيحًا أكبر من صفر');
  final paid = (amount * 100).round(), debt = (balance * 100).round(), available = (cash * 100).round();
  if (paid <= 0) throw StateError('المبلغ أقل من قرش');
  if (paid > debt) throw StateError('المبلغ أكبر من مديونية المورد');
  if (paid > available) throw StateError('رصيد الصندوق لا يكفي');
  return (supplierAfter: (debt - paid) / 100, cashAfter: (available - paid) / 100);
}

class SupplierPaymentVouchers extends StatelessWidget {
  const SupplierPaymentVouchers({super.key});
  @override Widget build(BuildContext context) => Column(children: [
    Padding(padding:const EdgeInsets.fromLTRB(12,12,12,0),child:SizedBox(width:double.infinity,child:OutlinedButton.icon(
      onPressed:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>Directionality(textDirection:TextDirection.rtl,
        child:const CustomerPaymentReport(owner:true,suppliers:true)))),
      icon:const Icon(Icons.query_stats,color:vibNeon),label:const Text('تقرير إجمالي حركة سداد الموردين',style:TextStyle(color:homeGold,fontWeight:FontWeight.w700))))),
    Padding(padding: const EdgeInsets.all(12), child: FilledButton.icon(onPressed: () => createSupplierPaymentVoucher(context), icon: const Icon(Icons.add), label: const Text('إنشاء سند صرف لمورد'))),
    Expanded(child: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: db.collection('settings').doc(supplierPaymentLegacyRegistryId).snapshots(includeMetadataChanges: true),
      builder: (context, legacySnap) {
        if (legacySnap.hasError) return const Center(child: Text('تعذر تحميل أرقام سندات الصرف القديمة'));
        if (!legacySnap.hasData) return const Center(child: CircularProgressIndicator());
        final legacyNumbers = readSupplierPaymentLegacyRegistry(legacySnap.data?.data());
        return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: db.collection('accountMovements')
            .where('accountType', isEqualTo: 'suppliers').snapshots(includeMetadataChanges: true),
          builder: (context, snapshot) {
      if (snapshot.hasError) return Center(child: Text('تعذر تحميل سندات الصرف: ${snapshot.error}'));
      if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
      final rows = snapshot.data!.docs.where((d) => d.data()['kind'] == 'payment' && visibleAfterReset(d.data())).toList()
        ..sort((a,b) => ((b.data()['createdAt'] as Timestamp?)?.millisecondsSinceEpoch ?? 0).compareTo((a.data()['createdAt'] as Timestamp?)?.millisecondsSinceEpoch ?? 0));
      if (rows.isEmpty) return const Center(child: Text('لا توجد سندات صرف للموردين بعد'));
      final missingCount = rows.where((d) =>
        supplierPaymentVoucherDisplayNumber(
          supplierPaymentWithLegacySerial(d.id,d.data(),legacyNumbers)) == 'سابق بدون ترقيم').length;
      return Column(children: [
        if (missingCount > 0) Padding(
          padding: const EdgeInsets.fromLTRB(12,4,12,8),
          child: SizedBox(width:double.infinity,
            child: ValueListenableBuilder<bool>(
              valueListenable:supplierPaymentLegacyNumberingBusy,
              builder:(context,busy,_) => FilledButton.icon(
                key:const ValueKey('supplier-payment-number-old-vouchers'),
                style:FilledButton.styleFrom(
                  backgroundColor:vibNeon,foregroundColor:const Color(0xFF15120C),
                  padding:const EdgeInsets.symmetric(vertical:12,horizontal:10)),
                onPressed: busy || legacySnap.data!.metadata.isFromCache ||
                    legacySnap.data!.metadata.hasPendingWrites ||
                    snapshot.data!.metadata.isFromCache ||
                    snapshot.data!.metadata.hasPendingWrites
                  ? null : () => promptOldSupplierPaymentNumbering(context,missingCount),
                icon:busy
                  ? const SizedBox(width:18,height:18,
                      child:CircularProgressIndicator(strokeWidth:2))
                  : const Icon(Icons.format_list_numbered),
                label:FittedBox(fit:BoxFit.scaleDown,
                  child:Text(busy ? 'جارٍ ترقيم السندات القديمة'
                    : 'ترقيم $missingCount سند صرف قديم بالأرقام',
                    style:const TextStyle(fontWeight:FontWeight.bold))),
              )))),
        Expanded(child:ListView.builder(
          itemCount:rows.length,
          itemBuilder:(context,i) {
        final row = rows[i];
        final data = supplierPaymentWithLegacySerial(row.id,row.data(),legacyNumbers);
        final confirmed = !row.metadata.hasPendingWrites &&
          !snapshot.data!.metadata.isFromCache &&
          !legacySnap.data!.metadata.isFromCache &&
          !legacySnap.data!.metadata.hasPendingWrites;
        return Card(child: Padding(padding: const EdgeInsets.all(12), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('${data['accountName'] ?? ''} • ${vibVoucherMoney(data['amount'])} ج.م', style: const TextStyle(color: homeGold, fontWeight: FontWeight.bold)),
          Text('رقم السند: ${supplierPaymentVoucherDisplayNumber(data)}\n${formatDate(data['createdAt'])}\nالباقي للمورد: ${vibVoucherMoney(data['balanceAfter'])} ج.م'),
          if (!confirmed) const Text('بانتظار تأكيد البيانات من الخادم'),
          Wrap(spacing: 8, children: [for (final thermal in [false,true]) OutlinedButton.icon(onPressed: confirmed ? () => printSupplierPaymentVoucher(context, row.id, data, thermal: thermal) : null, icon: const Icon(Icons.print), label: Text(thermal ? 'طباعة 80 مللي' : 'طباعة A4')),
            StreamBuilder<DocumentSnapshot<Map<String,dynamic>>>(stream:db.collection('voucherCancellations').doc('payment_${row.id}').snapshots(),builder:(context,cancelSnap)=>cancelSnap.data?.exists==true
              ? const Padding(padding:EdgeInsets.all(12),child:Text('ملغي',style:TextStyle(color:homeGold,fontWeight:FontWeight.bold)))
              : IconButton(tooltip:'إلغاء سند الصرف وعكس أثره المحاسبي',icon:const Icon(Icons.undo,color:Colors.redAccent),onPressed:()=>cancelSupplierPaymentVoucher(context,row.id,data)))]),
        ])));
          })),
      ]);
        },
      );
    })),
  ]);
}

Future<void> createSupplierPaymentVoucher(BuildContext context, {String? initialSupplierId}) async {
  final amount = TextEditingController(), note = TextEditingController();
  final voucherRef = db.collection('accountMovements').doc(), cashMovement = db.collection('accountMovements').doc();
  String? supplierId = initialSupplierId;
  int? savedNumber;
  bool saving = false;
  await showDialog<void>(context: context, barrierDismissible: false, builder: (dialog) => StatefulBuilder(builder: (dialog, update) => AlertDialog(
    title: const Text('سند صرف لمورد'),
    content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
      StreamBuilder<QuerySnapshot<Map<String,dynamic>>>(stream: db.collection('suppliers').snapshots(), builder: (context,snap) {
        if (snap.hasError) return const Text('تعذر تحميل الموردين');
        if (!snap.hasData) return const CircularProgressIndicator();
        final rows = snap.data!.docs.where((d) => d.data()['active'] != false).toList()..sort((a,b) => '${a.data()['name']}'.compareTo('${b.data()['name']}'));
        return DropdownButtonFormField<String>(initialValue: rows.any((d) => d.id == supplierId) ? supplierId : null, isExpanded: true, decoration: const InputDecoration(labelText: 'اختيار المورد'), items: rows.map((d) => DropdownMenuItem(value: d.id, child: Text('${d.data()['name']}'))).toList(), onChanged: saving ? null : (id) => update(() => supplierId = id));
      }),
      if (supplierId != null) StreamBuilder<DocumentSnapshot<Map<String,dynamic>>>(stream: db.collection('suppliers').doc(supplierId).snapshots(), builder: (_,snap) => Text('مديونية المورد الحالية: ${vibVoucherMoney(snap.data?.data()?['balance'], missing: '…')} ج.م')),
      TextField(controller: amount, enabled: !saving, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'المبلغ المصروف للمورد')),
      TextField(controller: note, enabled: !saving, maxLength: 2000, decoration: const InputDecoration(labelText: 'البيان / ملاحظات')),
      const Text('حفظ السند يخصم المبلغ من الصندوق ومن مديونية المورد معًا.'),
    ])),
    actions: [TextButton(onPressed: saving ? null : () => Navigator.pop(dialog), child: const Text('إلغاء')), FilledButton(onPressed: saving ? null : () async {
      final raw = double.tryParse(amount.text.trim().replaceAll(',', '.')), id = supplierId;
      if (id == null || raw == null || !raw.isFinite || raw <= 0) { await showInvoiceSaveProblem(dialog,'اختر المورد واكتب مبلغًا صحيحًا',title:'سند صرف المورد',button:'رجوع للسند'); return; }
      final paid = (raw * 100).round() / 100;
      update(() => saving = true);
      try {
        final actor = FirebaseAuth.instance.currentUser!.uid;
        await db.runTransaction((tx) async {
          final existing = await tx.get(voucherRef);
          if (existing.exists) {
            if(existing.data()?['accountId'] != id || existing.data()?['amount'] != paid) throw StateError('تم حفظ السند السابق بالفعل؛ افتح سندًا جديدًا للمبلغ الجديد');
            savedNumber = existing.data()?['paymentNumber'] as int?;
            return;
          }
          final user = (await tx.get(db.collection('users').doc(actor))).data();
          if (user?['role'] != 'owner' || user?['active'] != true) throw StateError('سند الصرف متاح للمدير فقط');
          final supplierRef = db.collection('suppliers').doc(id), cashRef = db.collection('settings').doc('cash');
          final counterRef = db.collection('settings').doc('supplierPaymentVoucherCounter');
          final supplier = (await tx.get(supplierRef)).data(), cash = (await tx.get(cashRef)).data();
          final counter = await tx.get(counterRef);
          if (supplier == null || supplier['active'] == false) throw StateError('المورد غير متاح');
          final paymentNumber = nextSupplierPaymentVoucherNumber(counter.data()?['lastNumber']);
          final balance = (supplier['balance'] as num).toDouble(), beforeCash = ((cash?['balance'] as num?) ?? 0).toDouble();
          final after = supplierPaymentBalances(balance,beforeCash,paid), now = FieldValue.serverTimestamp();
          tx.update(supplierRef, {'balance': after.supplierAfter,'updatedAt': now});
          tx.set(cashRef, {'balance': after.cashAfter,'updatedAt': now},SetOptions(merge: true));
          tx.set(counterRef, {'lastNumber':paymentNumber,'updatedAt':now},SetOptions(merge:true));
          tx.set(voucherRef, {'accountType':'suppliers','accountId':id,'accountName':supplier['name'],'supplierPhone':supplier['phone'] ?? '', 'kind':'payment','paymentNumber':paymentNumber,'amount':paid,'balanceBefore':balance,'balanceAfter':after.supplierAfter,'cashBefore':beforeCash,'cashAfter':after.cashAfter,'referenceId':voucherRef.id,'cashMovementId':cashMovement.id,'note':note.text.trim(),'actorId':actor,'actorName':user?['name'] ?? '', 'createdAt':now});
          tx.set(cashMovement, {'accountType':'cash','accountId':id,'accountName':supplier['name'],'kind':'supplierPayment','paymentNumber':paymentNumber,'amount':paid,'delta':-paid,'balanceBefore':beforeCash,'balanceAfter':after.cashAfter,'referenceId':voucherRef.id,'reason':'سند صرف لمورد رقم $paymentNumber','actorId':actor,'createdAt':now});
          savedNumber = paymentNumber;
        });
        if (dialog.mounted) Navigator.pop(dialog);
        if (context.mounted) await showInvoiceSaveProblem(context,'تم حفظ سند الصرف رقم ${savedNumber ?? '—'} وتحديث حساب المورد والصندوق. السند متاح للطباعة في سندات صرف الموردين.', title:'تم حفظ سند الصرف', button:'تمام', success:true);
      } catch(e) { if (dialog.mounted) { update(() => saving = false); await showInvoiceSaveProblem(dialog,'تعذر حفظ سند الصرف: $e',title:'سند صرف المورد',button:'رجوع للسند'); } }
    }, child: Text(saving ? 'جارٍ الحفظ…' : 'حفظ سند الصرف'))],
  )));
  amount.dispose(); note.dispose();
}

Future<Uint8List> createSupplierPaymentVoucherPdf(String id, Map<String,dynamic> data, pw.Font font, {bool thermal = false}) async {
  final pdf = pw.Document();
  final lines = ['رقم السند: ${supplierPaymentVoucherDisplayNumber(data)}', 'التاريخ: ${formatDate(receiptEffectiveTimestamp(data))}', 'صرفنا إلى المورد: ${data['accountName'] ?? ''}', 'الهاتف: ${data['supplierPhone'] ?? ''}', 'المبلغ المصروف: ${vibVoucherMoney(data['amount'])} ج.م', 'رصيد المورد قبل السداد: ${vibVoucherMoney(data['balanceBefore'])} ج.م', 'الباقي عليك للمورد بعد السداد: ${vibVoucherMoney(data['balanceAfter'])} ج.م', 'الصندوق قبل الصرف: ${vibVoucherMoney(data['cashBefore'], missing: 'غير مسجل')} ج.م', 'الصندوق بعد الصرف: ${vibVoucherMoney(data['cashAfter'], missing: 'غير مسجل')} ج.م', 'المسؤول: ${data['actorName'] ?? data['actorId'] ?? ''}', 'البيان: ${data['note'] ?? ''}'];
  if(!thermal) {
    final layout=await _VibGoldReportLayout.load(font);
    pdf.addPage(pw.MultiPage(pageTheme:layout.pageTheme,maxPages:1000,
      header:(_)=>layout.heading('سند صرف لمورد'),
      footer:layout.footer,build:(_)=>[
        for(final line in lines) ...[
          layout.text(line,size:12),
          pw.SizedBox(height:8),layout.divider(),pw.SizedBox(height:8),
        ],
        layout.summary('المبلغ المصروف',vibVoucherMoney(data['amount'])+' ج.م',highlight:true),
        pw.SizedBox(height:16),layout.text('توقيع المستلم: __________________'),
      ]));
    return pdf.save();
  }
  final widgets = <pw.Widget>[
    pw.Text('VIB للتجارة والتوزيع',textAlign:pw.TextAlign.center,style:pw.TextStyle(fontSize:thermal ? 14 : 22)),
    pw.SizedBox(height:12),pw.Text('سند صرف لمورد',textAlign:pw.TextAlign.center,style:pw.TextStyle(fontSize:thermal ? 16 : 20,fontWeight:pw.FontWeight.bold)),
    for (final line in lines) pw.Padding(padding:const pw.EdgeInsets.symmetric(vertical:6),child:pw.Text(line,style:pw.TextStyle(fontSize:thermal ? 10 : 13))),
    pw.SizedBox(height:20),pw.Text('توقيع المستلم: __________________'),
  ];
  final theme = pw.ThemeData.withFont(base:font,bold:font);
  if(thermal) {
    pdf.addPage(pw.Page(pageFormat:PdfPageFormat.roll80,margin:const pw.EdgeInsets.all(4 * PdfPageFormat.mm),theme:theme,build:(_) => pw.Directionality(textDirection:pw.TextDirection.rtl,child:pw.Column(crossAxisAlignment:pw.CrossAxisAlignment.stretch,children:widgets))));
  } else {
    pdf.addPage(pw.MultiPage(pageFormat:PdfPageFormat.a4,margin:const pw.EdgeInsets.all(30),theme:theme,textDirection:pw.TextDirection.rtl,build:(_) => widgets));
  }
  return pdf.save();
}

Future<void> printSupplierPaymentVoucher(BuildContext context,String id,Map<String,dynamic> data,{bool thermal=false}) async {
  try {
    final font = pw.Font.ttf(await rootBundle.load('assets/fonts/DejaVuSans.ttf'));
    final bytes = await createSupplierPaymentVoucherPdf(id,data,font,thermal:thermal);
    if (thermal) {
      final prefs = await SharedPreferences.getInstance();
      await _printPdfOnBluetoothThermal(context, bytes, printerMac: prefs.getString(_thermalPrinterMacKey));
    } else {
      await Printing.layoutPdf(name:'VIB-SUPPLIER-PAYMENT-${supplierPaymentVoucherDisplayNumber(data)}-A4.pdf',onLayout:(_) async => bytes);
    }
  } catch(e) { if(context.mounted) await showInvoiceSaveProblem(context,'تعذر طباعة سند الصرف: $e',title:'طباعة سند الصرف',button:'تمام'); }
}


class CashBox extends StatelessWidget {
  const CashBox({super.key});
  @override
  Widget build(BuildContext context) => Column(children: [
    StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: db.collection('settings').doc('cash').snapshots(),
      builder: (context, snap) => Padding(
        padding: const EdgeInsets.all(16),
        child: Text('رصيد الصندوق: ${vibVoucherMoney(snap.data?.data()?['balance'])} ج.م',
          style: const TextStyle(fontSize: 22, color: homeGold,fontWeight:FontWeight.w700)),
      ),
    ),
    Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: Row(children: [
      Expanded(child: FilledButton.icon(onPressed: () => cashDialog(context, true),
        icon: const Icon(Icons.add), label: const Text('إضافة للصندوق'))),
      const SizedBox(width: 8),
      Expanded(child: OutlinedButton.icon(onPressed: () => cashDialog(context, false),
        icon: const Icon(Icons.remove), label: const Text('خصم من الصندوق'))),
    ])),
    Expanded(child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: db.collection('accountMovements').where('accountType', isEqualTo: 'cash').snapshots(),
      builder: (context, snap) {
        if (snap.hasError) return const Center(child: Text('تعذر عرض حركة الصندوق'));
        if (!snap.hasData) return const Center(child: CircularProgressIndicator());
        final rows = snap.data!.docs.where((d) => visibleAfterReset(d.data())).toList()..sort((a, b) =>
          ((b.data()['createdAt'] as Timestamp?)?.millisecondsSinceEpoch ?? 0)
          .compareTo((a.data()['createdAt'] as Timestamp?)?.millisecondsSinceEpoch ?? 0));
        if (rows.isEmpty) return const Center(child: Text('لا توجد حركات للصندوق'));
        return ListView.builder(itemCount: rows.length, itemBuilder: (context, i) {
          final m = rows[i].data();
          final date = m['createdAt'] is Timestamp
            ? DateFormat('dd/MM/yyyy HH:mm').format((m['createdAt'] as Timestamp).toDate())
            : 'جارٍ الحفظ';
          final delta = (m['delta'] as num?)?.toDouble() ?? 0;
          final movementColor = delta > 0 ? vibNeon : delta < 0 ? vibRed : gold;
          return ListTile(title: Text('${m['reason'] ?? ''}',
              style: TextStyle(color: homeGold, fontWeight: FontWeight.w700)),
            subtitle: Text('$date • بواسطة ${m['actorId'] ?? ''}'),
            trailing: Text('${vibVoucherMoney(delta)} ج.م',
              style: TextStyle(color: homeGold, fontWeight: FontWeight.bold)));
        });
      },
    )),
  ]);
}

Future<void> cashDialog(BuildContext context, bool deposit) async {
  final amount = TextEditingController(), reason = TextEditingController();
  await showDialog<void>(context: context, builder: (c) => AlertDialog(
    title: Text(deposit ? 'إضافة للصندوق' : 'خصم من الصندوق'),
    content: Column(mainAxisSize: MainAxisSize.min, children: [
      TextField(controller: amount, keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: const InputDecoration(labelText: 'المبلغ')),
      TextField(controller: reason, maxLength: 160,
        decoration: const InputDecoration(labelText: 'سبب الحركة')),
    ]),
    actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('إلغاء')),
      FilledButton(onPressed: () async {
        final value = double.tryParse(amount.text.trim());
        if (value == null || !value.isFinite || value <= 0 || reason.text.trim().isEmpty) {
          ScaffoldMessenger.of(c).showSnackBar(const SnackBar(content: Text('اكتب مبلغ صحيح وسبب الحركة')));
          return;
        }
        try {
          await db.runTransaction((tx) async {
            final ref = db.collection('settings').doc('cash');
            final snapshot = await tx.get(ref);
            final before = (snapshot.data()?['balance'] as num?)?.toDouble() ?? 0;
            final delta = deposit ? value : -value;
            if (before + delta < 0) throw Exception('رصيد الصندوق لا يكفي');
            tx.set(ref, {'balance': before + delta, 'updatedAt': FieldValue.serverTimestamp()});
            tx.set(db.collection('accountMovements').doc(), {
              'accountType': 'cash',
              'kind': deposit ? 'deposit' : 'withdrawal', 'amount': value,
              'delta': delta, 'balanceBefore': before, 'balanceAfter': before + delta,
              'reason': reason.text.trim(),
              'actorId': FirebaseAuth.instance.currentUser!.uid,
              'createdAt': FieldValue.serverTimestamp(),
            });
          });
          if (c.mounted) Navigator.pop(c);
        } catch (e) {
          if (c.mounted) ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text('تعذر حفظ الحركة: $e')));
        }
      }, child: const Text('حفظ الحركة'))],
  ));
}

class AppSettings extends StatefulWidget {
  const AppSettings({super.key});
  @override State<AppSettings> createState() => _AppSettingsState();
}

class _AppSettingsState extends State<AppSettings> {
  final company = TextEditingController(text: 'VIB للتجارة والتوزيع');
  final phone = TextEditingController(), phone2 = TextEditingController(), whatsapp = TextEditingController(), address = TextEditingController();
  final taxNumber = TextEditingController(), commercialRegister = TextEditingController();
  final footer = TextEditingController(text: 'خالص مع الشكر');
  String logoBase64 = '';
  String paper = 'a4';
  String thermalPrinterLabel = 'غير محددة';
  bool loading = true, saving = false;
  bool openingChimeEnabled = true;
  @override void initState() { super.initState(); load(); }
  Future<void> load() async {
    final localPrefs = await SharedPreferences.getInstance();
    thermalPrinterLabel = localPrefs.getString('vib.thermal.printer.name') ?? 'غير محددة';
    openingChimeEnabled = localPrefs.getBool('vib_login_chime') ?? true;
    final d = (await db.collection('settings').doc('main').get()).data();
    if (d != null) {
      company.text = '${d['companyName'] ?? company.text}'; phone.text = '${d['phone'] ?? ''}';
      whatsapp.text = '${d['whatsapp'] ?? ''}'; address.text = '${d['address'] ?? ''}';
      phone2.text = '${d['phone2'] ?? ''}'; footer.text = '${d['invoiceFooter'] ?? 'شكراً لتعاملكم معنا'}';
      taxNumber.text = '${d['taxNumber'] ?? ''}'; commercialRegister.text = '${d['commercialRegister'] ?? ''}';
      logoBase64 = '${d['logoBase64'] ?? ''}';
      paper = ['a4', '58', '80'].contains(d['paperSize']) ? '${d['paperSize']}' : 'a4';
    }
    if (mounted) setState(() => loading = false);
  }
  Future<void> save() async {
    if (company.text.trim().isEmpty) return;
    setState(() => saving = true);
    try {
      final branding = {'companyName': company.text.trim(), 'phone': phone.text.trim(), 'phone2': phone2.text.trim(),
        'whatsapp': whatsapp.text.trim(), 'address': address.text.trim(), 'paperSize': paper,
        'taxNumber': taxNumber.text.trim(), 'commercialRegister': commercialRegister.text.trim(),
        'invoiceFooter': footer.text.trim(), 'logoBase64': logoBase64};
      final batch = db.batch();
      batch.set(db.collection('settings').doc('main'), {...branding, 'updatedAt': FieldValue.serverTimestamp(),
        'updatedBy': FirebaseAuth.instance.currentUser!.uid}, SetOptions(merge: true));
      batch.set(db.collection('settings').doc('invoiceBranding'), branding);
      await batch.commit();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تم حفظ الإعدادات')));
    } catch (e) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('تعذر الحفظ: $e'))); }
    finally { if (mounted) setState(() => saving = false); }
  }
  @override Widget build(BuildContext context) => loading ? const Center(child: CircularProgressIndicator()) : ListView(padding: const EdgeInsets.all(16), children: [
    TextField(controller: company, decoration: const InputDecoration(labelText: 'اسم الشركة على الفاتورة')),
    TextField(controller: phone, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'رقم الهاتف')),
    TextField(controller: phone2, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'رقم تليفون إضافي')),
    TextField(controller: whatsapp, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'رقم واتساب')),
    TextField(controller: address, decoration: const InputDecoration(labelText: 'العنوان')),
    TextField(controller: taxNumber, decoration: const InputDecoration(labelText: 'رقم البطاقة الضريبية')),
    TextField(controller: commercialRegister, decoration: const InputDecoration(labelText: 'رقم السجل التجاري')),
    TextField(controller: footer, maxLines: 3, maxLength: 300, decoration: const InputDecoration(labelText: 'النص أسفل الفاتورة')),
    if (!staffApp) ...[
      const SizedBox(height: 16),
      const Text('نغمة فتح تطبيق مانيجر', style: TextStyle(color: homeGold, fontSize: 20,fontWeight:FontWeight.w700)),
      SwitchListTile(
        secondary: const Icon(Icons.music_note, color: gold),
        title: const Text('تشغيل نغمة الدخول بعد فتح المدير'),
        subtitle: const Text('احفظ اختيارك على الموبايل، ويمكن إيقاف الرنة في أي وقت.'),
        value: openingChimeEnabled,
        onChanged: (enabled) async {
          final prefs = await SharedPreferences.getInstance();
          await prefs.setBool('vib_login_chime', enabled);
          if (mounted) setState(() => openingChimeEnabled = enabled);
        },
      ),
      ListTile(
        leading: const Icon(Icons.library_music_outlined, color: gold),
        title: const Text('اختيار نغمة من نغمات الرسائل'),
        subtitle: const Text('نغمة الإشعار المختارة تشتغل مرة واحدة بعد فتح مانيجر (حد أقصى ثانية ونص).'),
        enabled: openingChimeEnabled,
        onTap: openingChimeEnabled ? () => vibChooseManagerRingtone(context) : null,
      ),
      OutlinedButton.icon(
        icon: const Icon(Icons.play_arrow),
        label: const Text('تجربة نغمة الدخول'),
        onPressed: openingChimeEnabled ? () => vibPreviewManagerRingtone(context) : null,
      ),
    ],
    const SizedBox(height: 10),
    OutlinedButton.icon(icon: const Icon(Icons.image_outlined), label: const Text('اختيار لوجو الشركة'), onPressed: saving ? null : () async {
      final file = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 512, maxHeight: 512, imageQuality: 80);
      if (file == null) return;
      final bytes = await file.readAsBytes();
      if (!mounted) return;
      if (bytes.length > 220000) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('اختر لوجو أصغر من 220 كيلوبايت'))); return;
      }
      setState(() => logoBase64 = base64Encode(bytes));
    }),
    if (logoBase64.isNotEmpty) Padding(padding: const EdgeInsets.all(8), child: Image.memory(base64Decode(logoBase64), height: 70)),
    if (logoBase64.isNotEmpty) TextButton(onPressed: saving ? null : () => setState(() => logoBase64 = ''), child: const Text('استخدام لوجو VIB الافتراضي')),
    const SizedBox(height: 12), const Text('إعدادات الطباعة', style: TextStyle(color: homeGold, fontSize: 20,fontWeight:FontWeight.w700)),
    DropdownButtonFormField<String>(value: paper, decoration: const InputDecoration(labelText: 'مقاس ورق الفاتورة'), items: const [DropdownMenuItem(value: 'a4', child: Text('A4 عادي')), DropdownMenuItem(value: '58', child: Text('إيصال حراري 58 مم')), DropdownMenuItem(value: '80', child: Text('إيصال حراري 80 مم'))], onChanged: (v) => setState(() => paper = v ?? 'a4')),
    const SizedBox(height: 12), const Text('احفظ بيانات الشركة ليظهر اللوجو والتليفونات والنص في طباعة المدير والموظف.'),
    const SizedBox(height: 20), FilledButton.icon(onPressed: saving ? null : save, icon: const Icon(Icons.save), label: const Text('حفظ الإعدادات')),
    const SizedBox(height: 12), OutlinedButton.icon(onPressed: saving ? null : () async {
      if (paper == '80') {
        final selected = await _chooseBluetoothThermalPrinter(context);
        if (selected == null || !mounted) return;
        setState(() => thermalPrinterLabel = selected.name);
        await printTestPage(context, paper, bluetoothMac: selected.mac);
      } else {
        await printTestPage(context, paper);
      }
    }, icon: const Icon(Icons.print), label: Text(paper == '80' ? 'اختيار طابعة البلوتوث وطباعة تجربة' : 'اختيار الطابعة وطباعة صفحة تجربة')),
    Text(paper == '80' ? 'الطابعة المحفوظة: $thermalPrinterLabel. اقرن XP-P323B بالموبايل من إعدادات البلوتوث أولًا.' : 'لطباعة 80 مم مباشرة، اختار إيصال حراري 80 مم واحفظ الطابعة من زر التجربة.'),
    const SizedBox(height: 14),
    Card(child: ListTile(
      leading: const Icon(Icons.fingerprint, color: gold),
      title: const Text('استرجاع كلمة السر بالبصمة'),
      subtitle: const Text('يعمل تلقائيًا ومجانًا على نفس الموبايل بعد أول تسجيل دخول ناجح، بدون SMS أو فوترة.'),
      onTap: () => showDialog<void>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('الاسترجاع بالبصمة جاهز'),
          content: const Text('من شاشة الدخول اضغط «نسيت كلمة السر؟ استرجاع بالبصمة». يلزم أن يكون الحساب سبق تسجيل دخوله بنجاح على نفس الموبايل.'),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('تمام'),
            ),
          ],
        ),
      ),
    )),
    const SizedBox(height: 8),
    const Card(child: ListTile(leading: Icon(Icons.cloud_done, color: gold), title: Text('حفظ البيانات طويل المدة'), subtitle: Text('الفواتير والحركات لا تُحذف وتظل محفوظة في قاعدة البيانات.'))),
    const SizedBox(height: 10),
    Card(child: ListTile(
      leading: const Icon(Icons.cloud_upload, color: gold),
      title: const Text('إضافة نسخة احتياطية على Google Drive'),
      subtitle: const Text('يتم إنشاء ملف نسخة احتياطية ثم اختيار Google Drive من شاشة المشاركة.'),
      onTap: () => backupToDrive(context),
    )),
    Card(child: ListTile(leading: const Icon(Icons.upload_file, color: gold), title: const Text('إضافة الأصناف من ملف'), subtitle: const Text('إضافة أسماء الأصناف وأسعار الشراء والبيع والكميات من ملف الأصناف المجهّز.'), onTap: () => openProductImport(context))),
    Card(child: ListTile(
      leading: const Icon(Icons.cloud_download, color: gold),
      title: const Text('فحص نسخة احتياطية من Google Drive'),
      subtitle: const Text('افحص بنية ملف VIB Backup دون حذف أو استبدال البيانات الحالية.'),
      onTap: () => restoreFromDrive(context),
    )),
    const SizedBox(height: 10),
    Card(
      child: ListTile(
        leading: const Icon(Icons.restart_alt, color: Colors.redAccent),
        title: const Text('تصفير البرنامج'),
        subtitle: const Text('يمسح بيانات التشغيل والحسابات والمخزون والفواتير مع الاحتفاظ بتسجيل الدخول وإعدادات الشركة والفروع والموظفين.'),
        onTap: () => resetProgram(context),
      ),
    ),
  ]);
}

const _backupCollections = <String>[
  'products',
  'stock',
  'stockMovements',
  'stockAdjustments',
  'sales',
  'purchases',
  'salesReturns',
  'purchaseReturns',
  'customers',
  'suppliers',
  'accountMovements',
  'receipts',
  'branches',
  'settings',
];
// Voucher cancellations affect the actual paid totals and must be backed up.
const _backupV2Collections = <String>[..._backupCollections, 'voucherCancellations'];

Map<String, dynamic> validateVibBackup(Map<String, dynamic> payload) {
  if (payload['app'] != 'VIB Sales' || payload['projectId'] != _vibProjectId ||
      (payload['version'] != 1 && payload['version'] != 2) || payload['collections'] is! Map) {
    throw const FormatException('هذه النسخة ليست نسخة VIB Sales صالحة لهذا المشروع');
  }
  final collections = Map<String, dynamic>.from(payload['collections'] as Map);
  final requiredCollections = payload['version'] == 2 ? _backupV2Collections : _backupCollections;
  for (final name in requiredCollections) {
    final docs = collections[name];
    if (docs is! Map) throw FormatException('النسخة ناقصة: $name');
    for (final entry in docs.entries) {
      if (entry.key is! String || (entry.key as String).isEmpty ||
          (entry.key as String).contains('/') || entry.value is! Map) {
        throw FormatException('سجل غير صالح داخل $name');
      }
      // Decode now, before any destructive write, to catch malformed data.
      Map<String, dynamic>.from(_decodeBackupValue(entry.value) as Map);
    }
  }
  return collections;
}


dynamic _encodeBackupValue(dynamic value) {
  if (value is Timestamp) {
    return {'__vibType': 'timestamp', 'milliseconds': value.millisecondsSinceEpoch};
  }
  if (value is Map) {
    return value.map((key, item) => MapEntry('$key', _encodeBackupValue(item)));
  }
  if (value is Iterable) {
    return value.map(_encodeBackupValue).toList();
  }
  return value;
}

dynamic _decodeBackupValue(dynamic value) {
  if (value is Map) {
    if (value['__vibType'] == 'timestamp' && value['milliseconds'] is num) {
      return Timestamp.fromMillisecondsSinceEpoch((value['milliseconds'] as num).toInt());
    }
    return value.map((key, item) => MapEntry('$key', _decodeBackupValue(item)));
  }
  if (value is List) return value.map(_decodeBackupValue).toList();
  return value;
}

Future<void> backupToDrive(BuildContext context) async {
  final messenger = ScaffoldMessenger.of(context);
  final notice = messenger.showSnackBar(const SnackBar(content: Text('جاري تجهيز النسخة الاحتياطية...'), duration: Duration(minutes: 2)));
  try {
    final collections = <String, dynamic>{};
    for (final name in _backupV2Collections) {
      final snap = await db.collection(name).get(const GetOptions(source: Source.server));
      collections[name] = {
        for (final doc in snap.docs) doc.id: _encodeBackupValue(doc.data()),
      };
    }

    final payload = {
      'app': 'VIB Sales',
      'version': 2,
      'createdAt': DateTime.now().toIso8601String(),
      'projectId': _vibProjectId,
      'collections': collections,
    };

    final dir = await getTemporaryDirectory();
    final stamp = DateFormat('yyyyMMdd-HHmmss').format(DateTime.now());
    final file = File('${dir.path}/VIB-BACKUP-$stamp.json');
    await file.writeAsString(jsonEncode(payload), flush: true);

    notice.close();
    final result = await Share.shareXFiles([XFile(file.path)], text: 'نسخة احتياطية VIB Sales - اختر Google Drive للحفظ');
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (!context.mounted || uid == null || result.status == ShareResultStatus.dismissed) return;
    // Android's share result does not prove the file reached Drive.
    final confirmed = await showDialog<bool>(context:context,builder:(dialog)=>AlertDialog(
      title:const Text('تأكيد حفظ النسخة'),
      content:const Text('هل تم حفظ ملف النسخة الاحتياطية بالفعل في Google Drive أو مكان آمن؟'),
      actions:[TextButton(onPressed:()=>Navigator.pop(dialog,false),child:const Text('ليس بعد')),
        FilledButton(onPressed:()=>Navigator.pop(dialog,true),child:const Text('تم الحفظ'))]));
    if (confirmed == true && FirebaseAuth.instance.currentUser?.uid == uid) {
      await VibBackupNotice.recordConfirmed(uid);
    }
  } catch (e) {
    notice.close();
    if (context.mounted) messenger.showSnackBar(SnackBar(content: Text('تعذر إنشاء النسخة الاحتياطية: $e')));
  }
}

Future<void> restoreFromDrive(BuildContext context) async {
  final picked = await FilePicker.platform.pickFiles(
    type: FileType.custom,
    allowedExtensions: const ['json'],
    withData: true,
  );
  if (picked == null || picked.files.isEmpty || !context.mounted) return;

  Uint8List? bytes = picked.files.single.bytes;
  final path = picked.files.single.path;
  if (bytes == null && path != null) bytes = await File(path).readAsBytes();
  if (bytes == null) {
    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تعذر قراءة ملف النسخة الاحتياطية')));
    return;
  }

  Map<String, dynamic> payload;
  try {
    final raw = jsonDecode(utf8.decode(bytes));
    if (raw is! Map) throw const FormatException('صيغة غير صحيحة');
    payload = Map<String, dynamic>.from(raw);
    validateVibBackup(payload);
  } catch (e) {
    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('ملف النسخة الاحتياطية غير صالح: $e')));
    return;
  }

  // Existing security rules deliberately forbid deleting receipts and stock/account
  // movements. A client-side clear-and-replace would partially destroy live data
  // before hitting those rules. Keep this operation read-only and fail closed.
  if (!context.mounted) return;
  await showDialog<void>(
    context: context,
    builder: (c) => AlertDialog(
      title: const Text('تم فحص النسخة الاحتياطية'),
      content: Text('تم التأكد من بنية الملف. لم يتم تغيير بياناتك الحالية. الاسترجاع الكامل يحتاج إجراء استرجاع آمن من الخادم لأن السجلات المالية محمية من الحذف.' +
        (payload['version'] == 1 ? '\nتنبيه: النسخة القديمة لا تشمل سجلات إلغاء السندات.' : '')),
      actions: [
        FilledButton(onPressed: () => Navigator.pop(c), child: const Text('حسنًا')),
      ],
    ),
  );
}

Future<void> resetProgram(BuildContext context) async {
  final accepted = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (c) => AlertDialog(
      title: const Row(children: [
        Icon(Icons.warning_amber_rounded, color: Colors.redAccent),
        SizedBox(width: 8),
        Expanded(child: Text('تصفير البرنامج')),
      ]),
      content: const Text(
        'سيبدأ البرنامج دورة جديدة من الصفر: سيتم تصفير المخزون والصندوق وأرصدة العملاء والموردين وإخفاء المنتجات والفواتير والحركات القديمة من البرنامج.\n\n'
        'تسجيل الدخول والفروع والموظفون وإعدادات الشركة ستظل محفوظة.\n\n'
        'هل تريد تنفيذ التصفير الآن؟',
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('إلغاء')),
        FilledButton.icon(
          style: FilledButton.styleFrom(backgroundColor: Colors.redAccent, foregroundColor: Colors.white),
          onPressed: () => Navigator.pop(c, true),
          icon: const Icon(Icons.restart_alt),
          label: const Text('نعم، صفّر البرنامج'),
        ),
      ],
    ),
  ) ?? false;
  if (!accepted || !context.mounted) return;

  final messenger = ScaffoldMessenger.of(context);
  messenger.hideCurrentSnackBar();
  final progress = messenger.showSnackBar(
    const SnackBar(content: Text('جاري تصفير البرنامج...'), duration: Duration(minutes: 3)),
  );

  try {
    final resetAt = Timestamp.now();

    // Hide all current products without deleting them.
    final products = await db.collection('products').get();
    for (var i = 0; i < products.docs.length; i += 400) {
      final batch = db.batch();
      for (final doc in products.docs.skip(i).take(400)) {
        batch.update(doc.reference, {
          'active': false,
          'updatedAt': FieldValue.serverTimestamp(),
        });
      }
      await batch.commit();
    }

    // Zero all stock balances using update (allowed by the current production rules).
    final stock = await db.collection('stock').get();
    for (var i = 0; i < stock.docs.length; i += 400) {
      final batch = db.batch();
      for (final doc in stock.docs.skip(i).take(400)) {
        batch.update(doc.reference, {'quantity': 0});
      }
      await batch.commit();
    }

    // Zero and hide customers and suppliers.
    for (final collection in ['customers', 'suppliers']) {
      final snap = await db.collection(collection).get();
      for (var i = 0; i < snap.docs.length; i += 400) {
        final batch = db.batch();
        for (final doc in snap.docs.skip(i).take(400)) {
          batch.update(doc.reference, {
            'openingBalance': 0,
            'balance': 0,
            'active': false,
            'updatedAt': FieldValue.serverTimestamp(),
          });
        }
        await batch.commit();
      }
    }

    // Store the reset boundary on every user so manager and employees start from the same clean cycle.
    final users = await db.collection('users').get();
    for (var i = 0; i < users.docs.length; i += 400) {
      final batch = db.batch();
      for (final doc in users.docs.skip(i).take(400)) {
        batch.update(doc.reference, {'resetAt': resetAt});
      }
      await batch.commit();
    }

    await db.collection('settings').doc('main').set({
      'resetAt': resetAt,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));

    await db.collection('settings').doc('cash').set({
      'balance': 0,
      'updatedAt': FieldValue.serverTimestamp(),
      'resetBy': FirebaseAuth.instance.currentUser?.uid,
    }, SetOptions(merge: true));

    activeResetAt = resetAt;

    final stockCheck = await db.collection('stock').get();
    final hasStock = stockCheck.docs.any((d) => ((d.data()['quantity'] as num?)?.toInt() ?? 0) != 0);
    final activeProducts = await db.collection('products').where('active', isEqualTo: true).limit(1).get();
    final activeCustomers = await db.collection('customers').where('active', isEqualTo: true).limit(1).get();
    final activeSuppliers = await db.collection('suppliers').where('active', isEqualTo: true).limit(1).get();
    final cashCheck = await db.collection('settings').doc('cash').get();
    final cashBalance = (cashCheck.data()?['balance'] as num?)?.toDouble() ?? 0;

    if (hasStock || activeProducts.docs.isNotEmpty || activeCustomers.docs.isNotEmpty ||
        activeSuppliers.docs.isNotEmpty || cashBalance != 0) {
      throw Exception('بعض الأرصدة لم يتم تصفيرها بالكامل');
    }

    progress.close();
    if (context.mounted) {
      await showDialog<void>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('تم التصفير'),
          content: const Text('تم بدء دورة جديدة من الصفر. الفواتير والحركات القديمة محفوظة في قاعدة البيانات للأرشيف لكنها لن تظهر أو تدخل في التقارير الجديدة.'),
          actions: [
            FilledButton(onPressed: () => Navigator.pop(c), child: const Text('تم')),
          ],
        ),
      );
    }
  } catch (e) {
    progress.close();
    if (context.mounted) {
      await showDialog<void>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('التصفير لم يكتمل'),
          content: SelectableText('السبب: $e'),
          actions: [
            FilledButton(onPressed: () => Navigator.pop(c), child: const Text('إغلاق')),
          ],
        ),
      );
    }
  }
}

PdfPageFormat invoicePageFormat(String paper) => switch (paper) {
  '58' => PdfPageFormat(58 * PdfPageFormat.mm, 180 * PdfPageFormat.mm, marginAll: 3 * PdfPageFormat.mm),
  '80' => PdfPageFormat(80 * PdfPageFormat.mm, 180 * PdfPageFormat.mm, marginAll: 4 * PdfPageFormat.mm),
  _ => PdfPageFormat.a4,
};

const _thermalPrinterMacKey = 'vib.thermal.printer.mac';
const _thermalPrinterNameKey = 'vib.thermal.printer.name';

// Paired headphones and speakers are not compatible thermal receipt printers.
bool _isBluetoothAudioDevice(String name) {
  final lower = name.toLowerCase();
  return const ['airpods', 'earbuds', 'headphone', 'headset', 'galaxy buds',
    'soundcore', 'earphone', 'speaker', 'سماعة'].any(lower.contains);
}

Future<bool> _ensureThermalBluetoothPermission(BuildContext context) async {
  if (!Platform.isAndroid) return true;
  try {
    var connectStatus = await Permission.bluetoothConnect.status;
    if (!connectStatus.isGranted) {
      connectStatus = await Permission.bluetoothConnect.request();
    }
    var scanStatus = await Permission.bluetoothScan.status;
    if (!scanStatus.isGranted) {
      scanStatus = await Permission.bluetoothScan.request();
    }
    if (connectStatus.isGranted && scanStatus.isGranted) return true;
    final deniedStatus = connectStatus.isPermanentlyDenied ? connectStatus : scanStatus;
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: const Text('اسمح للتطبيق بإذن «الأجهزة القريبة» للاتصال بالطابعة.'),
        action: deniedStatus.isPermanentlyDenied
            ? SnackBarAction(label: 'الإعدادات', onPressed: () { openAppSettings(); })
            : null,
      ));
    }
    return false;
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('تعذر طلب إذن البلوتوث: $e')));
    }
    return false;
  }
}

Future<({String mac, String name})?> _chooseBluetoothThermalPrinter(BuildContext context) async {
  try {
    if (!await _ensureThermalBluetoothPermission(context)) return null;
    if (!await PrintBluetoothThermal.bluetoothEnabled) {
      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('شغّل البلوتوث واقرن طابعة XP-P323B بالموبايل أولًا.')));
      return null;
    }
    final printers = (await PrintBluetoothThermal.pairedBluetooths)
        .where((device) => !_isBluetoothAudioDevice(device.name)).toList();
    if (!context.mounted) return null;
    if (printers.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('مافيش طابعة حرارية مقترنة. اقرن طابعة 80 مم من إعدادات البلوتوث. السماعات مش هتظهر ضمن الطابعات.')));
      return null;
    }
    final selectedMac = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('اختار طابعة البلوتوث'),
        content: SizedBox(width: double.maxFinite, child: ListView(shrinkWrap: true, children: [
          for (final printer in printers)
            ListTile(
              leading: const Icon(Icons.print),
              title: Text(printer.name),
              subtitle: Text(printer.macAdress),
              onTap: () => Navigator.pop(dialogContext, printer.macAdress),
            ),
        ])),
        actions: [TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('إلغاء'))],
      ),
    );
    if (selectedMac == null) return null;
    final selected = printers.firstWhere((printer) => printer.macAdress == selectedMac);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_thermalPrinterMacKey, selected.macAdress);
    await prefs.setString(_thermalPrinterNameKey, selected.name);
    return (mac: selected.macAdress, name: selected.name);
  } catch (e) {
    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('تعذر العثور على طابعة البلوتوث: $e')));
    return null;
  }
}

bool _thermalPrintInProgress = false;

Future<void> _printPdfOnBluetoothThermal(
  BuildContext context,
  Uint8List pdfBytes, {
  String? printerMac,
}) async {
  if (_thermalPrintInProgress) {
    throw StateError('في طباعة شغالة بالفعل؛ انتظر لحين اكتمالها.');
  }
  _thermalPrintInProgress = true;
  var connected = false;
  try {
    if (!await _ensureThermalBluetoothPermission(context)) throw StateError('لم يتم السماح بالاتصال بطابعة البلوتوث.');
    if (!await PrintBluetoothThermal.bluetoothEnabled) throw StateError('شغّل البلوتوث على الموبايل.');
    var mac = printerMac;
    var name = '';
    final printers = (await PrintBluetoothThermal.pairedBluetooths)
        .where((device) => !_isBluetoothAudioDevice(device.name)).toList();
    if (mac == null || !printers.any((printer) => printer.macAdress == mac)) {
      final selected = await _chooseBluetoothThermalPrinter(context);
      if (selected == null) throw StateError('لم يتم اختيار طابعة حرارية؛ لم تتم الطباعة.');
      mac = selected.mac;
      name = selected.name;
    } else {
      name = printers.firstWhere((printer) => printer.macAdress == mac).name;
    }
    final pages = await Printing.raster(pdfBytes, dpi: 203).toList();
    final bands = <Uint8List>[];
    for (final page in pages) {
      bands.addAll(thermalRasterBands(page.asImage()));
    }
    if (bands.isEmpty) throw StateError('صفحات المستند فارغة.');
    if (!await PrintBluetoothThermal.connect(macPrinterAddress: mac)) {
      throw StateError('تعذر الاتصال بـ$name. تأكد أن الطابعة مشحونة ومقترنة.');
    }
    connected = true;
    await sendThermalRasterJob(bands,
      write: writeThermalRawBytes,
      pause: (duration) => Future<void>.delayed(duration));
  } finally {
    try {
      if (connected) await PrintBluetoothThermal.disconnect;
    } finally {
      _thermalPrintInProgress = false;
    }
  }
}

Future<void> printTestPage(BuildContext context, String paper, {String? bluetoothMac}) async {
  try {
    final font = pw.Font.ttf(await rootBundle.load('assets/fonts/DejaVuSans.ttf'));
    final pdf = pw.Document();
    if (paper == '80') {
      pdf.addPage(pw.Page(
        pageFormat: PdfPageFormat(80*PdfPageFormat.mm, 110*PdfPageFormat.mm, marginAll: 4*PdfPageFormat.mm),
        theme: pw.ThemeData.withFont(base: font, bold: font),
        textDirection: pw.TextDirection.rtl,
        build: (_) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          children: [
            pw.Text('VIB | اختبار طباعة ٨٠ مم', textAlign: pw.TextAlign.center,
              style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold)),
            pw.Divider(color: PdfColors.black, thickness: 1),
            for (var i = 1; i <= 8; i++) ...[
              pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
                pw.Text('سطر $i - الكتابة العربية', style: const pw.TextStyle(fontSize: 10)),
                pw.Directionality(textDirection: pw.TextDirection.ltr,
                  child: pw.Text('1234567890', style: const pw.TextStyle(fontSize: 10))),
              ]),
              pw.Divider(color: PdfColors.black, thickness: .7),
            ],
            pw.Text('نهاية الاختبار', textAlign: pw.TextAlign.center, style: const pw.TextStyle(fontSize: 10)),
          ],
        )));
    } else {
    pdf.addPage(pw.Page(pageFormat: invoicePageFormat(paper), build: (_) => pw.Align(alignment: pw.Alignment.topCenter, child: pw.Text('VIB للتجارة والتوزيع\nتجربة الطباعة\n${paper == 'a4' ? 'A4' : '$paper مم'}', textAlign: pw.TextAlign.center,
      style: pw.TextStyle(font: font, fontSize: paper == 'a4' ? 22 : 11)))));
    }
    final bytes = await pdf.save();
    if (paper == '80') {
      await _printPdfOnBluetoothThermal(context, bytes, printerMac: bluetoothMac);
      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تم إرسال صفحة التجربة لطابعة 80 مم.')));
    } else {
      await Printing.layoutPdf(name: 'VIB-PRINT-TEST.pdf', format: invoicePageFormat(paper), dynamicLayout: false, onLayout: (_) async => bytes);
    }
  } catch (e) {
    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('تعذر الطباعة: $e')));
  }
}

Future<void> invoiceActions(BuildContext context, String type, String id, Map<String, dynamic> data, {bool canReturn = true}) async {
  // Opening invoice actions is read-only; don't backfill serial numbers here.
  final returned = data['status'] == 'returned' || data['status'] == 'cancelled';
  // The cached signed-in role is enough to expose an existing PDF. Restrict
  // privileged invoice edits/returns when the role cannot be verified.
  Map<String, dynamic>? profile;
  final userRef = db.collection('users').doc(FirebaseAuth.instance.currentUser!.uid);
  try {
    profile = (await userRef.get(const GetOptions(source: Source.cache))).data();
  } catch (_) {}
  if (profile == null) {
    try {
      profile = (await userRef.get(const GetOptions(source: Source.server))
        .timeout(const Duration(seconds: 3))).data();
    } catch (_) { /* With no verified role, only read-only actions are shown. */ }
  }
  if (!context.mounted) return;
  final canPrint = profile?['role'] == 'owner' || profile?['canPrint'] == true;
  await showModalBottomSheet<void>(context: context, builder: (c) => SafeArea(child: Wrap(children: [
    ListTile(leading: const Icon(Icons.receipt_long_outlined, color: gold), title: const Text('عرض تفاصيل الفاتورة'),
      onTap: () { Navigator.pop(c); showInvoiceOverview(context, type, id); }),
    ListTile(leading: const Icon(Icons.picture_as_pdf, color: gold), title: const Text('حفظ أو مشاركة الفاتورة PDF'), onTap: () { Navigator.pop(c); exportInvoicePdf(context, type, id, data); }),
    if (type == 'sales' && !returned && profile?['role'] == 'owner') ListTile(leading: const Icon(Icons.credit_card, color: gold), title: const Text('رابط دفع بالكارت — جيديا'), onTap: () { Navigator.pop(c); openGeideaPayments(context, invoiceId:id); }),
    if (type == 'sales' && !returned && profile?['role'] == 'owner') ListTile(leading: const Icon(Icons.edit_note, color: gold),
      title: const Text('تعديل فاتورة مبيعات — إضافة أو تعديل أصناف'),
      onTap: () { Navigator.pop(c); appendInvoiceDialog(context, type, id, replaceSale:true); }),
    if (type != 'sales' && !returned && profile?['role'] == 'owner') ListTile(leading: const Icon(Icons.playlist_add, color: gold), title: const Text('تعديل فاتورة مشتريات — إضافة أو تعديل أصناف'), onTap: () { Navigator.pop(c); appendInvoiceDialog(context, type, id, replacePurchase: true); }),
    if(canPrint && data['internalNumber'] is int)ListTile(leading:const Icon(Icons.qr_code,color:gold),title:const Text('طباعة باركود الفاتورة'),onTap:(){Navigator.pop(c);printInvoiceBarcode(context,type,id,data);}),
    if (canPrint) ListTile(leading: const Icon(Icons.print, color: gold), title: Text(data['printedAt'] == null ? 'طباعة الفاتورة' : 'إعادة طباعة الفاتورة'), onTap: () { Navigator.pop(c); selectInvoicePaper(context, type, id, data); }),
    if (type == 'sales') ListTile(leading: const Icon(Icons.chat, color: homeGold), title: const Text('إرسال الفاتورة PDF على واتساب'), onTap: () { Navigator.pop(c); sendInvoiceWhatsApp(context, id, data); }),
    if (!returned && profile?['role'] == 'owner') ListTile(leading: const Icon(Icons.assignment_return, color: Colors.orangeAccent), title: const Text('إرجاع صنف من الفاتورة'), onTap: () { Navigator.pop(c); type=='sales' ? confirmPartialSalesReturn(context, id) : confirmPartialPurchaseReturn(context,id); }),
    if (type == 'sales' && profile?['role'] == 'owner' &&
        saleInvoiceCanBeCancelled(data))
      ListTile(leading: const Icon(Icons.cancel_outlined, color: Colors.redAccent),
        title: const Text('إلغاء فاتورة مبيعات معمولة بالغلط'),
        onTap: () async {
          Navigator.pop(c);
          await confirmSalesInvoiceCancellation(context, id);
        }),
    if (type == 'purchases' && profile?['role'] == 'owner' &&
        purchaseInvoiceCanBeCancelled(data) && visibleAfterReset(data))
      ListTile(leading: const Icon(Icons.delete_outline, color: Colors.redAccent),
        title: const Text('مسح فاتورة مشتريات معمولة بالغلط'),
        onTap: () async {
          Navigator.pop(c);
          await confirmPurchaseInvoiceCancellation(context, id);
        }),
    if (canReturn) ListTile(leading: Icon(Icons.undo, color: returned ? Colors.grey : Colors.redAccent), title: Text(returned ? 'تم إرجاع الفاتورة' : type == 'sales' ? 'إرجاع فاتورة المبيعات' : 'إرجاع فاتورة المشتريات'), enabled: !returned, onTap: returned ? null : () { Navigator.pop(c); confirmReturn(context, type, id, data); }),
  ])));
}

Future<void> appendInvoiceLocally(String type, String id, int revision,
    String requestId, List<Map<String, dynamic>> additions, double extraPaid) async {
  int cents(num value) => (value * 100).round();
  final actor = FirebaseAuth.instance.currentUser!.uid;
  final invoiceRef = db.collection(type).doc(id);
  final editRef = db.collection('invoiceEdits').doc(requestId);
  final requestKey = jsonEncode({'type': type, 'id': id, 'revision': revision,
    'items': additions, 'paid': extraPaid});
  if(additions.map((e)=>e['productId']).toSet().length!=additions.length)throw StateError('لا تكرر نفس الصنف في الإضافات');
  await db.runTransaction((tx) async {
    final profile = (await tx.get(db.collection('users').doc(actor))).data();
    if (profile?['active'] != true || profile?['role'] != 'owner') {
      throw Exception('تعديل الفاتورة متاح للمدير فقط');
    }
    final previousEdit = (await tx.get(editRef)).data();
    if (previousEdit != null) {
      if (previousEdit['actorId'] != actor || previousEdit['requestKey'] != requestKey) {
        throw Exception('طلب التعديل محفوظ ببيانات مختلفة');
      }
      return;
    }
    final old = (await tx.get(invoiceRef)).data();
    if (old == null || old['status'] != 'completed') throw Exception('الفاتورة غير متاحة للتعديل');
    if(hasPostedPartialReturn(old)) throw StateError('الفاتورة عليها مرتجع جزئي؛ أنشئ فاتورة جديدة بدل تعديل البنود');
    if(invoiceHasLinkedVoucher(old)) throw StateError('الفاتورة مرتبطة بسند ولا يمكن تعديلها');
    if(type=='sales' && old['onlinePaymentEver']==true)throw StateError('الفاتورة لها سداد بالكارت؛ أنشئ فاتورة جديدة');
    if ((old['revision'] ?? 0) != revision) throw Exception('الفاتورة اتعدلت؛ افتحها من جديد');
    if (old['total'] is! num || old['paid'] is! num || old['due'] is! num ||
        cents(old['total'] as num) - cents(old['paid'] as num) != cents(old['due'] as num)) {
      throw Exception('هذه فاتورة قديمة تحتاج مراجعة أرصدتها قبل إضافة بنود');
    }
    final purchase = type == 'purchases';
    final stockBranch = purchase ? 'main' : '${old['stockBranchId'] ?? old['branchId'] ?? ''}';
    if (stockBranch.isEmpty) throw Exception('مخزون الفاتورة غير صحيح');
    final productSnaps = <DocumentSnapshot<Map<String, dynamic>>>[];
    final stockSnaps = <DocumentSnapshot<Map<String, dynamic>>>[];
    for (final row in additions) {
      productSnaps.add(await tx.get(db.collection('products').doc('${row['productId']}')));
      stockSnaps.add(await tx.get(db.collection('stock').doc('${stockBranch}_${row['productId']}')));
    }
    final accountId = '${old[purchase ? 'supplierId' : 'customerId'] ?? ''}';
    final accountRef = accountId.isEmpty ? null : db.collection(purchase ? 'suppliers' : 'customers').doc(accountId);
    final account = accountRef == null ? null : (await tx.get(accountRef)).data();
    final cashRef = db.collection('settings').doc('cash');
    final cash = (await tx.get(cashRef)).data();
    final items = (old['items'] is List && (old['items'] as List).isNotEmpty)
      ? (old['items'] as List).map((x) => Map<String, dynamic>.from(x as Map)).toList()
      : <Map<String, dynamic>>[{'productId': old['productId'], 'productName': old['productName'],
          'quantity': old['quantity'], purchase ? 'unitCost' : 'unitPrice': old[purchase ? 'unitCost' : 'unitPrice'],
          'lineTotal': old['total'], if (old['purchasePriceAtSale'] != null) 'purchasePriceAtSale': old['purchasePriceAtSale']}];
    var addedTotal = 0;
    final added = <Map<String, dynamic>>[];
    for (var i = 0; i < additions.length; i++) {
      final row = additions[i], product = productSnaps[i].data();
      final quantity = row['quantity'] as int;
      final rawPrice = (row['unitPrice'] as num).toDouble();
      final changedSellingPrice=purchase && row['sellingPrice'] is num ? (row['sellingPrice'] as num).toDouble() : null;
      if (!rawPrice.isFinite || rawPrice < 0 ||
          (changedSellingPrice!=null && (!changedSellingPrice.isFinite || changedSellingPrice<rawPrice))) throw Exception('راجع سعر الشراء وسعر البيع');
      final price = cents(rawPrice);
      final lineCents = purchase ? cents(rawPrice * quantity) : price * quantity;
      if (product == null || product['active'] != true || quantity <= 0 || quantity > 1000000 || price < 0) {
        throw Exception('راجع الصنف والسعر والكمية');
      }
      if (!purchase) {
        requireReviewedWeightedCost(product);
        final problem=belowCostSaleMessage(productName:'${product['name']}',unitPrice:price/100,unitCost:validRecordedCost(product['purchasePrice']));
        if(problem!=null)throw StateError(problem);
      }
      final available = (stockSnaps[i].data()?['quantity'] as num?)?.toInt() ?? 0;
      if (!purchase && available < quantity) throw Exception('الكمية غير متاحة للصنف ${product['name']}');
      final key = purchase ? 'unitCost' : 'unitPrice';
      final matching = items.where((x) => x['productId'] == row['productId']);
      final existing = matching.isEmpty ? null : matching.first;
      if (existing != null && (purchase
          ? ((existing[key] as num).toDouble() - rawPrice).abs() > 0.000000001
          : cents(existing[key] as num) != price)) throw Exception('الصنف موجود بسعر مختلف');
      final addition = <String, dynamic>{'productId': row['productId'], 'productName': product['name'],
        'quantity': quantity, key: purchase ? rawPrice : price / 100, 'lineTotal': lineCents / 100,
        if (changedSellingPrice!=null) 'sellingPriceAtPurchase':changedSellingPrice,
        if (!purchase) 'purchasePriceAtSale': (product['purchasePrice'] as num?)?.toDouble() ?? 0};
      addedTotal += lineCents;
      if (existing == null) {
        items.add(Map<String, dynamic>.from(addition));
      } else {
        final oldQty = existing['quantity'] as int;
        if (!purchase) {
          final mergedCost=editedSaleUnitCost(oldQuantity:oldQty,oldCost:validRecordedCost(existing['purchasePriceAtSale']),
            newQuantity:oldQty+quantity,currentCost:validRecordedCost(addition['purchasePriceAtSale']));
          if(mergedCost==null) throw StateError('تكلفة تاريخية غير مسجلة؛ أضف الصنف في فاتورة جديدة');
          existing['purchasePriceAtSale']=mergedCost;
        }
        existing['quantity'] = oldQty + quantity;
        existing['lineTotal'] = (cents(existing['lineTotal'] as num) + lineCents) / 100;
      }
      added.add(addition);
    }
    final payment = cents(extraPaid), addedDue = addedTotal - payment;
    if (purchase && cents((cash?['balance'] as num?) ?? 0) < payment) throw Exception('رصيد الصندوق لا يكفي لسداد المشتريات');
    if (additions.isEmpty || items.length > 50 || addedTotal > 1000000000000 || payment < 0 || addedDue < 0) {
      throw Exception('راجع البنود وقيمة المدفوع');
    }
    if ((purchase || addedDue > 0) && (account == null || account['active'] == false)) {
      throw Exception('الفاتورة غير مرتبطة بحساب نشط');
    }
    for (var i = 0; i < added.length; i++) {
      final row = added[i];
      final after = ((stockSnaps[i].data()?['quantity'] as num?)?.toInt() ?? 0) +
        (purchase ? row['quantity'] as int : -(row['quantity'] as int));
      tx.set(stockSnaps[i].reference, {'branchId': stockBranch, 'productId': row['productId'],
        'quantity': after, if (!purchase) 'lastSaleId': id}, SetOptions(merge: true));
      tx.set(db.collection('stockMovements').doc('${requestId}_item_$i'), {
        'productId': row['productId'], 'productName': row['productName'], 'branchId': stockBranch,
        'kind': purchase ? 'purchase' : 'sale', 'quantity': purchase ? row['quantity'] : -(row['quantity'] as int),
        'balanceAfter': after, 'referenceId': id, 'editId': requestId, 'actorId': actor,
        'createdAt': FieldValue.serverTimestamp()});
      if (purchase) tx.update(productSnaps[i].reference, {
        ...weightedPurchaseFields(productSnaps[i].data()!,
          (stockSnaps[i].data()?['quantity'] as num?)?.toInt() ?? 0,
          row['quantity'] as int,row['unitCost'] as num,id),
        if(row['sellingPriceAtPurchase']!=null) 'price':row['sellingPriceAtPurchase'],
        'lastPurchaseId': id,
        'lastPurchaseAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
    }
    if (addedDue > 0) {
      final before = cents((account!['balance'] as num?) ?? 0);
      tx.update(accountRef!, {'balance': (before + addedDue) / 100, 'updatedAt': FieldValue.serverTimestamp()});
      tx.set(db.collection('accountMovements').doc('${requestId}_account'), {
        'accountType': purchase ? 'suppliers' : 'customers', 'accountId': accountId, 'accountName': account['name'],
        'kind': purchase ? 'purchase' : 'sale', 'amount': addedDue / 100, 'balanceBefore': before / 100,
        'balanceAfter': (before + addedDue) / 100, 'referenceId': id, 'editId': requestId,
        'actorId': actor, 'createdAt': FieldValue.serverTimestamp()});
    }
    if (payment > 0) {
      final before = cents((cash?['balance'] as num?) ?? 0), delta = purchase ? -payment : payment;
      tx.set(cashRef, {'balance': (before + delta) / 100, 'updatedAt': FieldValue.serverTimestamp()}, SetOptions(merge: true));
      tx.set(db.collection('accountMovements').doc('${requestId}_cash'), {
        'accountType': 'cash', 'accountId': accountId, 'accountName': account?['name'] ?? '',
        'kind': purchase ? 'purchase' : 'sale', 'amount': payment / 100, 'delta': delta / 100,
        'balanceBefore': before / 100, 'balanceAfter': (before + delta) / 100,
        'referenceId': id, 'editId': requestId, 'actorId': actor, 'createdAt': FieldValue.serverTimestamp()});
    }
    final total = cents(old['total'] as num) + addedTotal, paid = cents(old['paid'] as num) + payment;
    tx.update(invoiceRef, {'items': items, 'itemCount': items.length, 'total': total / 100, 'paid': paid / 100,
      'due': (total - paid) / 100, 'paymentStatus': total > paid ? 'credit' : 'cash',
      if(!purchase) 'paymentBreakdown':adjustSalePaymentBreakdown(old['paymentBreakdown'],(old['paid'] as num).toDouble(),paid/100),
      'revision': revision + 1, 'updatedAt': FieldValue.serverTimestamp(), 'lastEditedBy': actor,
      if (purchase) 'cashPaidPosted': (cents((old['cashPaidPosted'] as num?) ?? 0) + payment) / 100,
      if (!purchase) 'customerBalanceAfter': account == null ? 0 :
        (cents((account['balance'] as num?) ?? 0) + addedDue) / 100,
      if (items.length == 1) ...{'productId': items.first['productId'], 'productName': items.first['productName'],
        'quantity': items.first['quantity'], purchase ? 'unitCost' : 'unitPrice': items.first[purchase ? 'unitCost' : 'unitPrice']}});
    tx.set(editRef, {'invoiceId': id, 'invoiceType': type, 'addedItems': added, 'totalAdded': addedTotal / 100,
      'paidAdded': payment / 100, 'revision': revision + 1, 'requestKey': requestKey,
      'actorId': actor, 'createdAt': FieldValue.serverTimestamp()});
  });
}

Future<void> appendInvoiceDialog(BuildContext context, String type, String id, {bool replaceSale = false, bool replacePurchase = false}) async {
  final replacing = replaceSale || replacePurchase;
  final List<SaleLine> lines = [];
  final paid = TextEditingController(text: '0');
  final search = TextEditingController();
  try {
    if(replaceSale && await ManagerSaleEditQueue.instance.hasPending(id)) {
      if(context.mounted) await showInvoiceSaveProblem(context,'يوجد تعديل محفوظ لهذا الرقم ينتظر المزامنة. راجعه من الرئيسية قبل تعديل الفاتورة مرة أخرى.');
      return;
    }
    final invoiceRef = db.collection(type).doc(id);
    DocumentSnapshot<Map<String,dynamic>> invoice;
    try {
      invoice = replaceSale
        ? await invoiceRef.get(const GetOptions(source:Source.server)).timeout(const Duration(seconds:6))
        : await invoiceRef.get();
    } catch(e) {
      if(!replaceSale || !shouldQueueEmployeeSaleFailure(e)) rethrow;
      invoice = await invoiceRef.get(const GetOptions(source:Source.cache));
    }
    final data = invoice.data();
    final products = replaceSale ? (await _getInvoiceDataWithCacheFallback(db.collection('products'))).docs : (await db.collection('products').get()).docs;
    if (!context.mounted) return;
    if (data == null || data['status'] != 'completed' || products.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('الفاتورة أو الأصناف غير متاحة للتعديل')));
      return;
    }
    if (replaceSale) {
      try { await assertSaleEditable({...data, 'id': id}); }
      catch(e) { if(!shouldQueueEmployeeSaleFailure(e)) rethrow; }
    }
    if (replacePurchase) await assertPurchaseEditable({...data, 'id': id});
    if (!context.mounted) return;
    final purchase = type == 'purchases';
    String selectedCustomerId='${data['customerId'] ?? ''}';
    String selectedCustomerName='${data['customerName'] ?? ''}';
    final revision = (data['revision'] as num?)?.toInt() ?? 0;
    final requestId = db.collection('invoiceEdits').doc().id;
    final originalItems = replacing ? purchase ? purchaseItems(data) : saleItems(data) : (data['items'] as List?) ?? const [];
    double priceFor(QueryDocumentSnapshot<Map<String, dynamic>> product) {
      for (final item in originalItems) {
        if (item is Map && item['productId'] == product.id) {
          return ((item[purchase ? 'unitCost' : 'unitPrice'] as num?)?.toDouble() ?? 0);
        }
      }
      return purchase ? (lastActualPurchaseCost(product.data())?.toDouble() ?? 0) :
        (product.data()['price'] as num?)?.toDouble() ?? 0;
    }
    if (replacing) {
      for (final item in originalItems) {
        if (!products.any((p) => p.id == item['productId'])) throw Exception('صنف الفاتورة غير موجود');
        final line=SaleLine(productId: '${item['productId']}', unitPrice: (item[purchase ? 'unitCost' : 'unitPrice'] as num).toDouble())..quantity.text = '${item['quantity']}';
        if(purchase) {
          line.price.text='${item['unitCost']}';
          final current = products.firstWhere((p)=>p.id==line.productId).data()['price'];
          line.sellingPrice.text=current is num ? current.toStringAsFixed(2) : '';
        }
        lines.add(line);
      }
      paid.text = '${data['paid']}';
    } else if (!purchase) {
      lines.add(SaleLine(productId: products.first.id, unitPrice: priceFor(products.first)));
    }
    bool saving = false, cash = replacing ? data['paymentStatus'] == 'cash' :
      purchase ? ((data['due'] as num?)?.toDouble() ?? 0) == 0 : true;
    await showDialog<void>(context: context, barrierDismissible: false, builder: (dialog) => StatefulBuilder(
      builder: (c, update) {
        final addedTotal = lines.fold<double>(0, (sum, line) => sum +
          (int.tryParse(line.quantity.text) ?? 0) * (double.tryParse(line.price.text.replaceAll(',', '.')) ?? 0));
        final extraPaid = cash ? addedTotal : (double.tryParse(paid.text.replaceAll(',', '.')) ?? 0);
        return AlertDialog(
          insetPadding: const EdgeInsets.symmetric(horizontal: 5, vertical: 8),
          titlePadding: const EdgeInsets.fromLTRB(8, 12, 8, 4),
          contentPadding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
          actionsPadding: const EdgeInsets.fromLTRB(7, 5, 7, 7),
          title: Text(replacing ? purchase ? 'تعديل المشتريات' : 'تعديل المبيعات'
            : 'إضافة بنود للفاتورة', textAlign: TextAlign.center,
            style: const TextStyle(color: homeGold, fontSize: 19, fontWeight: FontWeight.bold)),
          content: SizedBox(
            width: MediaQuery.sizeOf(c).width,
            height: (MediaQuery.sizeOf(c).height -
              MediaQuery.viewInsetsOf(c).bottom - 170).clamp(185.0, 700.0).toDouble(),
            child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text('فاتورة ${invoiceDisplayNumber(type,id,data)}',
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
            if(replaceSale) OutlinedButton.icon(icon:const Icon(Icons.person_search),
              label:Text(selectedCustomerName.isEmpty ? 'اختيار العميل الصحيح' : 'العميل: $selectedCustomerName — تغيير العميل',softWrap:true),
              onPressed:saving ? null : () async {
                final selected=await selectRegisteredCustomer(c);
                if(selected==null || !c.mounted) return;
                try {
                  final customer=(await db.collection('customers').doc(selected).get(const GetOptions(source:Source.server))).data();
                  if(customer==null || customer['active']==false) throw StateError('العميل غير متاح');
                  if(c.mounted) update(() {selectedCustomerId=selected;selectedCustomerName='${customer['name'] ?? ''}';});
                } catch(e) {if(c.mounted) await showInvoiceSaveProblem(c,'تعذر اختيار العميل: $e');}
              }) else Text('${purchase ? 'المورد' : 'العميل'}: ${data[purchase ? 'supplierName' : 'customerName'] ?? 'غير محدد'}'),
            if(replaceSale && selectedCustomerId!='${data['customerId'] ?? ''}')
              const Text('سيُنقل باقي الفاتورة للعميل الجديد عند الحفظ',
                style: TextStyle(color:homeGold,fontSize:11,fontWeight:FontWeight.w700)),
            Text('السابق: ${vibVoucherMoney(data['total'])}  •  مدفوع: ${vibVoucherMoney(data['paid'])}  •  باقي: ${vibVoucherMoney(data['due'])}',
              style: const TextStyle(fontSize: 11,fontWeight:FontWeight.w700)),
            const SizedBox(height: 3),
            for (var i = 0; i < lines.length; i++)
              if (purchase) PurchaseInvoiceLine(
                key: ObjectKey(lines[i]), number: i + 1, name: '${products.firstWhere((p) => p.id == lines[i].productId).data()['name']}',
                cost: lines[i].price, quantity: lines[i].quantity, enabled: !saving, totalEditable: true, discountDraft: lines[i].discount,
                sellingPrice:lines[i].sellingPrice,
                onSellingPriceChanged:()=>lines[i].sellingPriceEdited=true,
                onChanged: () => update(() {}),
                onDelete: () => update(() { lines.removeAt(i).dispose(); }),
                onChoose: () async {
                  final selected = await pickPurchaseProduct(c, products.where((p) => p.data()['active'] == true).toList(),
                    lines.where((line) => line != lines[i]).map((line) => line.productId!).toSet());
                  if (selected == null || !c.mounted) return;
                  update(() {
                    lines[i].productId = selected;
                    final selectedProduct=products.firstWhere((p)=>p.id==selected);
                    lines[i].price.text=priceFor(selectedProduct).toStringAsFixed(2);
                    final sale=selectedProduct.data()['price'];
                    lines[i].sellingPrice.text=sale is num ? sale.toStringAsFixed(2) : '';
                    lines[i].sellingPriceEdited=false;
                  });
                },
              ) else PurchaseInvoiceLine(
                key:ObjectKey(lines[i]),number:i+1,
                name:'${products.firstWhere((p)=>p.id==lines[i].productId).data()['name'] ?? ''}',
                cost:lines[i].price,quantity:lines[i].quantity,enabled:!saving,
                onChanged:()=>update(() {}),onDelete:()=>update(() {lines.removeAt(i).dispose();}),
                onChoose:() async {
                  final row=lines[i];
                  final selected=await selectSaleProduct(c,products.where((p)=>p.data()['active']==true).toList(),
                    lines.where((other)=>other != row).map((line)=>line.productId!).toSet());
                  if(selected != null && c.mounted) update(() {
                    row.productId=selected;row.price.text=priceFor(products.firstWhere((p)=>p.id==selected)).toStringAsFixed(2);
                  });
                },
              ),
            TextButton.icon(onPressed: saving || lines.length >= 50 ? null : () async {
              final selected = await pickPurchaseProduct(c, products.where((p) => p.data()['active'] == true).toList(),
                lines.where((line) => line.productId != null).map((line) => line.productId!).toSet());
              if (selected == null || !c.mounted) return;
              final product=products.firstWhere((p)=>p.id==selected);
              final line=SaleLine(productId:selected,unitPrice:priceFor(product));
              if(purchase) {
                final sale=product.data()['price'];
                line.sellingPrice.text=sale is num ? sale.toStringAsFixed(2) : '';
              }
              update(()=>lines.add(line));
            }, icon: const Icon(Icons.add), label: Text(purchase ? 'إضافة بند جديد' : 'إضافة بند')),
            SwitchListTile(title: Text(replacing ? 'نقدي — مدفوع بالكامل' : 'دفع قيمة البنود المضافة بالكامل'), value: cash,
              onChanged: saving ? null : (value) => update(() {
                if(cash && !value) paid.text='0';
                cash=value;
              })),
            if(replacing && !cash) const Text('دين / آجل — المدفوع صفر للدين الكامل، أو اكتب الدفعة الجزئية.'),
            if (!cash) TextField(controller: paid, enabled: !saving, keyboardType: const TextInputType.numberWithOptions(decimal: true),
              onTapAlwaysCalled:true,onTap:()=>selectInvoiceNumberText(paid),
              decoration: InputDecoration(labelText: replacing ? 'إجمالي المدفوع في الفاتورة' : 'المدفوع عن البنود المضافة'), onChanged: (_) => update(() {})),
            Text('الإجمالي الجديد: ${((replacing ? 0 : (data['total'] as num?)?.toDouble() ?? 0) + addedTotal).toStringAsFixed(2)} ج.م'),
            Text('المدفوع الجديد: ${((replacing ? 0 : (data['paid'] as num?)?.toDouble() ?? 0) + extraPaid).toStringAsFixed(2)} ج.م'),
            Text('الباقي الجديد: ${((replacing ? 0 : (data['due'] as num?)?.toDouble() ?? 0) + addedTotal - extraPaid).toStringAsFixed(2)} ج.م'),
          ]))),
          actions: [
            TextButton(onPressed: saving ? null : () => Navigator.pop(c), child: const Text('إلغاء')),
            FilledButton(onPressed: saving ? null : () async {
              final items = <Map<String, dynamic>>[];
              final used = <String>{};
              for (final line in lines) {
                final quantity = int.tryParse(line.quantity.text);
                final price = double.tryParse(line.price.text.replaceAll(',', '.'));
                if (line.productId == null || quantity == null || quantity <= 0 || price == null ||
                    !price.isFinite || price < 0 || !used.add(line.productId!)) {
                  ScaffoldMessenger.of(c).showSnackBar(const SnackBar(content: Text('راجع الأصناف والأسعار والكميات ولا تكرر الصنف')));
                  return;
                }
                double? editedSalePrice;
                if(purchase && line.sellingPriceEdited) {
                  editedSalePrice=double.tryParse(line.sellingPrice.text.trim().replaceAll(',', '.'));
                  if(editedSalePrice==null || !editedSalePrice.isFinite || editedSalePrice<price) {
                    ScaffoldMessenger.of(c).showSnackBar(const SnackBar(content:Text('سعر البيع المعدل لازم يكون صحيح ومش أقل من سعر الشراء')));
                    return;
                  }
                }
                items.add({'productId': line.productId, 'quantity': quantity, 'unitPrice': price,
                  if(editedSalePrice!=null) 'sellingPrice':editedSalePrice});
              }
              if (items.isEmpty || !extraPaid.isFinite || extraPaid < 0 || extraPaid > addedTotal) {
                ScaffoldMessenger.of(c).showSnackBar(const SnackBar(content: Text('راجع البنود وقيمة المدفوع')));
                return;
              }
              update(() => saving = true);
              try {
                if (replaceSale) {
                  try {
                    await replaceSaleLocally(id, revision, requestId, items, extraPaid, correctedCustomerId:selectedCustomerId).timeout(const Duration(seconds:15));
                  } catch(e) {
                    if(!shouldQueueEmployeeSaleFailure(e)) rethrow;
                    final preview=<String,dynamic>{'invoiceNumber':invoiceDisplayNumber(type,id,data),
                      'customerName':selectedCustomerName,'createdAtMs':(data['createdAt'] is Timestamp ? (data['createdAt'] as Timestamp).millisecondsSinceEpoch : DateTime.now().millisecondsSinceEpoch),
                      'items':[for(final item in items) {...item,'productName':'${products.firstWhere((p)=>p.id==item['productId']).data()['name'] ?? ''}',
                        'lineTotal':(item['quantity'] as num)*(item['unitPrice'] as num)}],
                      'total':addedTotal,'paid':extraPaid,'due':addedTotal-extraPaid};
                    await ManagerSaleEditQueue.instance.preserve(id:id,revision:revision,requestId:requestId,
                      items:items,paid:extraPaid,customerId:selectedCustomerId,number:'${invoiceDisplayNumber(type,id,data)}',customerName:selectedCustomerName,preview:preview);
                    if(c.mounted) Navigator.pop(c);
                    if(context.mounted) await showLocalSaleOutputActions(context,id,preview);
                    return;
                  }
                } else if (replacePurchase) {
                  await replacePurchaseLocally(id, revision, requestId, items, extraPaid);
                } else {
                  await appendInvoiceLocally(type, id, revision, requestId, items, extraPaid);
                }
                if (c.mounted) Navigator.pop(c);
                if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('تم تعديل نفس الفاتورة وتحديث المخزون والحسابات')));
              } catch (e) {
                if (c.mounted) {
                  update(() => saving = false);
                  final message = replaceSale && selectedCustomerId!='${data['customerId'] ?? ''}' && e is FirebaseException && e.code=='permission-denied'
                    ? 'السيرفر لم يسمح بتغيير العميل؛ يلزم تفعيل قواعد تعديل العميل أولًا. لم تتغير الفاتورة ولا أرصدة العملاء.'
                    : 'تعذر حفظ التعديل: $e';
                  await showInvoiceSaveProblem(c, message);
                }
              }
            }, child: saving ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)) : const Text('حفظ على نفس الفاتورة')),
          ],
        );
      },
    ));
  } catch (e) {
    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('تعذر فتح الفاتورة: $e')));
  } finally {
    for (final line in lines) { line.dispose(); }
    paid.dispose(); search.dispose();
  }
}

Future<void> sendInvoiceWhatsApp(BuildContext context,String id,Map<String,dynamic> data) => shareInvoicePdfForWhatsApp(context,'sales',id,data);
Future<void> shareInvoicePdfForWhatsApp(BuildContext context,String type,String id,Map<String,dynamic> data) async {
  final paper=await showModalBottomSheet<String>(context:context,builder:(sheet)=>SafeArea(child:Wrap(children:[
    const ListTile(title:Text('إرسال فاتورة PDF على واتساب')),
    for(final choice in [('a4','فاتورة A4 — التصميم الذهبي'),('80','فاتورة 80 مللي — للطباعة الحرارية')])ListTile(leading:const Icon(Icons.picture_as_pdf),title:Text(choice.$2),onTap:()=>Navigator.pop(sheet,choice.$1)),
  ])));
  if(paper!=null && context.mounted)await exportInvoicePdf(context,type,id,data,paperChoice:paper);
}


class InvoiceSaveButtonLabel extends StatelessWidget {
  final bool saving;
  const InvoiceSaveButtonLabel({super.key, required this.saving});
  @override Widget build(BuildContext context) => saving
    ? const Row(mainAxisSize: MainAxisSize.min, children: [
        SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
        SizedBox(width: 8), Text('جاري حفظ الفاتورة…'),
      ])
    : const Text('حفظ الفاتورة');
}

String invoiceSaveFailureMessage(Object error) {
  if(error is StateError) return '${error.message}';
  if(error is TimeoutException) return 'تعذر الوصول إلى Firebase في الوقت المحدد. الفاتورة ما زالت معلقة؛ حاول بعد رجوع الخدمة من نفس الفاتورة.';
  if (isFirestoreQuotaExhausted(error)) {
    return 'خدمة Firestore رفضت العملية بسبب استنفاد حصة الاستخدام أو ضغط الخدمة (resource-exhausted). '
      'الفاتورة لم تُعتمد حتى الآن؛ لا تُنشئ نسخة ثانية منها. '
      'اتركها معلقة وراجع Firebase Console ← Firestore ← Usage / Billing، ثم أعد المحاولة من نفس الفاتورة بعد عودة الخدمة.';
  }
  if (error is FirebaseException) {
    if (error.code == 'permission-denied') {
      return 'تعذر حفظ الفاتورة: الخادم رفض صلاحيات العملية. راجع تفعيل الحساب وقواعد حفظ الفواتير.\nرمز الخطأ: permission-denied';
    }
    if (error.code == 'unavailable' || error.code == 'deadline-exceeded') {
      return 'تعذر تأكيد حفظ الفاتورة بسبب الاتصال بالخادم. راجع الاتصال ثم حاول مرة أخرى من نفس الفاتورة.\nرمز الخطأ: ${error.code}';
    }
    if (error.code == 'unauthenticated') return 'انتهت جلسة الدخول. سجّل الدخول مرة أخرى ثم أعد المحاولة.';
  }
  return 'تعذر حفظ الفاتورة: $error';
}

Future<void> showInvoiceSaveProblem(BuildContext context, String message, {String title = 'تنبيه حفظ الفاتورة', String button = 'رجوع لتعديل الفاتورة', bool success = false}) async {
  if (!context.mounted) return;
  FocusScope.of(context).unfocus();
  await showDialog<void>(
    context: context, useRootNavigator: true, barrierDismissible: false,
    builder: (dialog) => Directionality(textDirection: TextDirection.rtl,
      child: AlertDialog(
        title: Row(children: [
          Icon(success ? Icons.check_circle_outline : Icons.error_outline, color: success ? gold : Colors.orangeAccent), const SizedBox(width: 8),
          Expanded(child: Text(title)),
        ]),
        content: SingleChildScrollView(child: SelectableText(message)),
        actions: [FilledButton(onPressed: () => Navigator.pop(dialog), child: Text(button))],
      )),
  );
}

class InvoiceSavedDialog extends StatelessWidget {
  final String invoiceId;
  const InvoiceSavedDialog({super.key, required this.invoiceId});
  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    child: AlertDialog(
      title: const Column(mainAxisSize: MainAxisSize.min, children: [
        Icon(Icons.check_circle, color: homeGold, size: 52),
        SizedBox(height: 12),
        Text('تم حفظ الفاتورة بنجاح', textAlign: TextAlign.center),
      ]),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('رقم الفاتورة: $invoiceId', textAlign: TextAlign.center),
        const SizedBox(height: 16),
        FilledButton.icon(onPressed: () => Navigator.pop(context, 'print'),
          icon: const Icon(Icons.print), label: const Text('طباعة الفاتورة — A4 أو 80 مللي')),
        const SizedBox(height: 10),
        FilledButton.icon(onPressed: () => Navigator.pop(context, 'print80'),
          icon: const Icon(Icons.print), label: const Text('طباعة مباشرة — 80 مم')),
        const SizedBox(height: 10),
        OutlinedButton.icon(onPressed: () => Navigator.pop(context, 'share'),
          icon: const Icon(Icons.share), label: const Text('إرسال الفاتورة PDF على واتساب')),
        const SizedBox(height: 8),
        const Text('لإرسال الملف اختَر واتساب ثم العميل من قائمة المشاركة.', textAlign: TextAlign.center),
      ]),
      actions: [TextButton(onPressed: () => Navigator.pop(context, 'close'), child: const Text('إغلاق'))],
    ),
  );
}

Future<void> showInvoiceSavedActions(BuildContext context, String type, String id, Map<String, dynamic> data) async {
  // Persistence already succeeded; output errors must never suggest saving again.
  if (!context.mounted) return;
  try {
    final action = await showDialog<String>(context: context, barrierDismissible: false,
      builder: (_) => Directionality(textDirection: TextDirection.rtl, child: InvoiceSavedDialog(invoiceId: invoiceDisplayNumber(type,id,data))));
    if (!context.mounted) return;
    if (action == 'print') await selectInvoicePaper(context, type, id, data);
    if (action == 'print80') await printInvoice(context, type, id, data, paperChoice: '80');
    if (action == 'share') await shareInvoicePdfForWhatsApp(context,type,id,data);
  } catch (_) {
    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('الفاتورة محفوظة بالفعل. يمكنك طباعتها أو مشاركة PDF من قائمة الفواتير.')));
  }
}

Future<void> selectInvoicePaper(BuildContext context, String type, String id, Map<String, dynamic> data) async {
  final selected = await showModalBottomSheet<String>(context: context, builder: (sheet) => SafeArea(child: Wrap(children: [
    const ListTile(title: Text('مقاس ورق الفاتورة')),
    for (final choice in [('a4', 'ورق A4'), ('58', 'إيصال 58 مم'), ('80', 'إيصال 80 مم')]) ListTile(title: Text(choice.$2), onTap: () => Navigator.pop(sheet, choice.$1)),
  ])));
  if (selected != null && context.mounted) await printInvoice(context, type, id, data, paperChoice: selected);
}

Future<Uint8List> createInvoicePdf(String type, String id, Map<String, dynamic> data,
    {String? paperChoice, Map<String, dynamic>? settingsOverride}) async {
  // Viewing or sharing an existing invoice PDF must never start a Firestore
  // transaction merely to backfill its number; this fails when quota is full.
  // invoiceDisplayNumber keeps the saved invoiceNumber as fallback.

  Map<String, dynamic> settings = settingsOverride ?? {};
  if (settingsOverride == null) {
    try {
      settings = (await db.collection('settings').doc('invoiceBranding')
        .get(const GetOptions(source: Source.cache))).data() ?? {};
      if (settings.isEmpty) settings = (await db.collection('settings').doc('main')
        .get(const GetOptions(source: Source.cache))).data() ?? {};
    } catch (_) { /* Authorized staff can print with the bundled VIB brand if settings are unavailable. */ }
  }
  final font = pw.Font.ttf(await rootBundle.load('assets/fonts/DejaVuSans.ttf'));
  final boldFont = pw.Font.ttf(await rootBundle.load('assets/fonts/DejaVuSans-Bold.ttf'));
  Uint8List logoBytes;
  try {
    logoBytes = base64Decode('${settings['logoBase64'] ?? ''}');
    if (logoBytes.isEmpty) throw const FormatException('No custom logo');
  } catch (_) {
    logoBytes = (await rootBundle.load('assets/vip-logo.png')).buffer.asUint8List();
  }
  final logo = pw.MemoryImage(logoBytes), pdf = pw.Document();
  final isSale = type == 'sales';
  final paper = paperChoice ?? (['a4', '58', '80'].contains(settings['paperSize']) ? '${settings['paperSize']}' : 'a4');
  final thermal = paper != 'a4', narrow = paper == '58';
  final size = thermal ? (narrow ? 8.0 : 9.0) : 10.0;
  final navy = thermal ? PdfColors.black : const PdfColor.fromInt(0xFF14263D);
  final accent = thermal ? PdfColors.black : const PdfColor.fromInt(0xFFB58A38);
  final pale = thermal ? PdfColors.white : const PdfColor.fromInt(0xFFF3F5F8);
  String money(dynamic value) => ((value as num?)?.toDouble() ?? 0).toStringAsFixed(2);
  String configured(String key, String fallback) {
    final value = '${settings[key] ?? ''}'.trim(); return value.isEmpty ? fallback : value;
  }
  final company=configured('companyName', 'VIB للتجارة والتوزيع').replaceAll('VIP', 'VIB');
  final address = configured('address', '');
  final taxNumber = configured('taxNumber', ''), commercialRegister = configured('commercialRegister', '');
  final phones = ['phone', 'phone2', 'whatsapp'].map((key) => configured(key, '')).where((x) => x.isNotEmpty).toSet().toList();
  final footer = data['localUnconfirmed']==true ? 'نسخة مؤقتة — في انتظار تأكيد المزامنة؛ ليست تأكيدًا نهائيًا للحسابات. ${configured('invoiceFooter', 'شكراً لتعاملكم معنا')}' : configured('invoiceFooter', 'شكراً لتعاملكم معنا');
  final number=invoiceDisplayNumber(type,id,data);
  final barcode='${data['invoiceBarcode'] ?? invoiceSerialCache[serialKey(type,id)]?['invoiceBarcode'] ?? ''}';
  final items = <Map<String, dynamic>>[];
  if (data['items'] is List) {
    for (final raw in data['items'] as List) { if (raw is Map) items.add(Map<String, dynamic>.from(raw)); }
  }
  if (items.isEmpty) items.add({'productName': data['productName'] ?? '', 'quantity': data['quantity'] ?? 0,
    isSale ? 'unitPrice' : 'unitCost': data[isSale ? 'unitPrice' : 'unitCost'] ?? 0, 'lineTotal': data['total'] ?? 0});
  double unit(Map<String, dynamic> item) => (item[isSale ? 'unitPrice' : 'unitCost'] as num?)?.toDouble() ?? 0;
  double lineTotal(Map<String, dynamic> item) => (item['lineTotal'] as num?)?.toDouble() ?? ((item['quantity'] as num?)?.toDouble() ?? 0) * unit(item);
  final total = (data['total'] as num?)?.toDouble() ?? 0;
  final paid = (data['paid'] as num?)?.toDouble() ?? (isSale ? total : 0);
  final due = (data['due'] as num?)?.toDouble() ?? total - paid;
  final receiptPaid = (data['receiptPaid'] as num?)?.toDouble() ?? 0;
  // Historical invoice PDFs must not display live/stale supplier balances as
  // though they were the original balance on the invoice.
  final num? supplierBalance = ((data['revision'] as num?)?.toInt() ?? 0) == 0
    ? data['supplierBalanceAfter'] as num? : null;
  const liveSupplierBalance = false;
  return createStyledA4InvoicePdf(font: font,boldFont:boldFont, logo: logo, isSale: isSale,
    number: number, barcode: barcode, data: data, items: items, company: company,
    address: address, taxNumber: taxNumber, commercialRegister: commercialRegister,
    phones: phones, footer: footer, supplierBalance: supplierBalance,
    liveSupplierBalance:liveSupplierBalance,paper:paper);
}

Future<void> exportInvoicePdf(BuildContext context, String type, String id, Map<String, dynamic> data,{String paperChoice='a4'}) async {
  Uint8List bytes;
  try {
    bytes = await createInvoicePdf(type,id,data,paperChoice:paperChoice);
  } catch (e) {
    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('تعذر إنشاء PDF: $e')));
    return;
  }
  try {
    await Printing.sharePdf(bytes: bytes,
      filename: 'VIB-${type=='sales'?'SALE':'PURCHASE'}-${invoiceDisplayNumber(type,id,data)}-$paperChoice.pdf');
  } catch (e) {
    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('تم تجهيز PDF لكن تعذر فتح المشاركة: $e')));
  }
}

Future<void> printInvoice(BuildContext context, String type, String id, Map<String, dynamic> data, {String? paperChoice}) async {
  try {
    final bytes = await createInvoicePdf(type, id, data, paperChoice: paperChoice);
    if (paperChoice == '80') {
      final prefs = await SharedPreferences.getInstance();
      await _printPdfOnBluetoothThermal(context, bytes, printerMac: prefs.getString(_thermalPrinterMacKey));
    } else {
      final sentToPrinter = await Printing.layoutPdf(
        name: 'VIB-${type=='sales'?'SALE':'PURCHASE'}-${invoiceDisplayNumber(type,id,data)}-$paperChoice.pdf',
        format: invoicePageFormat(paperChoice ?? 'a4'),
        dynamicLayout: false,
        onLayout: (_) async => bytes);
      if (!sentToPrinter) return; // No print audit after cancelled OS dialog.
    }
    // Printing and the optional printedAt server audit are separate outcomes.
    try {
      await db.collection(type).doc(id).set({
        'printedAt': FieldValue.serverTimestamp(),
        'printedBy': FirebaseAuth.instance.currentUser!.uid,
      }, SetOptions(merge: true));
    } catch (e) {
      if (!isFirestoreQuotaExhausted(e) && !isTemporaryFirestoreOffline(e)) rethrow;
      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تم إرسال الفاتورة للطباعة؛ تسجيل التاريخ ينتظر Firebase.')));
    }
  } catch (e) { if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('تعذر الطباعة: $e'))); }
}

List<Map<String, dynamic>> _saleReturnInvoiceItems(Map<String, dynamic> invoice) {
  final raw = invoice['items'];
  final result = <Map<String, dynamic>>[];
  if (raw is List) {
    for (final item in raw) {
      if (item is Map) result.add(Map<String, dynamic>.from(item));
    }
  }
  if (result.isEmpty) result.add({
    'productId': invoice['productId'],
    'productName': invoice['productName'],
    'quantity': invoice['quantity'] ?? 0,
    'unitPrice': invoice['unitPrice'] ?? 0,
    'lineTotal': invoice['total'] ?? 0,
  });
  return result;
}

// Allocate each partial return from the cumulative cent value. This guarantees
// that multiple returns of the same row refund exactly the original row amount,
// including when one piastre is split across three or more units.
int allocatedPartialReturnCents(int lineCents, int lineQuantity,
    int alreadyReturned, int returningNow) {
  if(lineCents < 0 || lineQuantity <= 0 || alreadyReturned < 0 ||
      returningNow <= 0 || alreadyReturned + returningNow > lineQuantity) {
    throw StateError('قيمة أو كمية المرتجع غير صحيحة');
  }
  int upTo(int qty) => (lineCents * qty / lineQuantity).round();
  return upTo(alreadyReturned + returningNow) - upTo(alreadyReturned);
}

// A quota rejection is a server-side failure, not an invalid return quantity.
// Never claim a financial or stock change succeeded without server proof.
String returnFailureMessage(Object error) {
  if (isFirestoreQuotaExhausted(error)) {
    return 'Firebase رفض تسجيل المرتجع بسبب استنفاد الحصة أو موارد الخدمة '
      '(resource-exhausted). تسجيل المرتجع لم يتأكد من السيرفر؛ '
      'لا تكرر نفس العملية قبل مراجعة سجل المرتجعات وحركة الفاتورة. '
      'لا تعدّل المخزون أو الأرصدة يدويًا. '
      'يحتاج مدير المشروع إلى فحص Firestore Usage وBilling.';
  }
  if (error is FirebaseException &&
      (error.code == 'unavailable' || error.code == 'deadline-exceeded')) {
    return 'الاتصال بـ Firebase انقطع أثناء المرتجع؛ لا يمكن تأكيد حالته. '
      'راجع الفاتورة وسجل المرتجعات قبل أي محاولة جديدة.';
  }
  return 'تعذر تسجيل المرتجع: $error';
}

Future<void> confirmPartialSalesReturn(BuildContext context, String id) async {
  try {
    final invoice = (await db.collection('sales').doc(id).get(const GetOptions(source: Source.server))).data();
    if (invoice == null || invoice['status'] != 'completed' || !invoiceAllowedForReturn(invoice)) {
      throw StateError('الفاتورة غير متاحة للمرتجع');
    }
    if (((invoice['onlinePaid'] as num?) ?? 0) > 0) {
      if (context.mounted) await showInvoiceSaveProblem(context,
        'الفاتورة لها سداد بالكارت. أتمم رد المبلغ من سجل جيديا قبل إرجاع الصنف.',
        title: 'رد الكارت أولًا', button: 'تمام');
      return;
    }
    final returned = await db.collection('salesReturns').where('sourceInvoiceId', isEqualTo: id)
        .get(const GetOptions(source: Source.server));
    final priorLines = returnedQuantitiesBySourceLine(returned.docs
        .where((d) => d.data()['returnType'] == 'partial')
        .map((d) => d.data()).toList());
    final items = _saleReturnInvoiceItems(invoice);
    final available = <int, int>{};
    for (var i = 0; i < items.length; i++) {
      final rawQty = items[i]['quantity'];
      final qty = rawQty is num && rawQty.isFinite ? rawQty.toInt() : 0;
      final remaining = qty - (priorLines[i] ?? 0);
      if (remaining > 0) available[i] = remaining;
    }
    if (available.isEmpty) throw StateError('تم إرجاع كل أصناف الفاتورة بالفعل');
    if (!context.mounted) return;
    final indexes = available.keys.toList();
    var selected = indexes.first;
    final quantity = TextEditingController(text: '1');
    final choice = await showDialog<Map<String, int>>(context: context, builder: (dialogContext) => StatefulBuilder(
      builder: (dialogContext, setDialogState) => AlertDialog(
        scrollable: true,
        insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
        actionsPadding: const EdgeInsets.fromLTRB(12, 6, 12, 12),
        title: const Text('إرجاع صنف من الفاتورة'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          DropdownButtonFormField<int>(
            value: selected,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'الصنف'),
            items: indexes.map((i) => DropdownMenuItem<int>(
              value: i,
              child: Text('${items[i]['productName'] ?? 'صنف'} • المتاح للإرجاع ${available[i]}'),
            )).toList(),
            onChanged: (value) { if (value != null) setDialogState(() { selected = value; quantity.text = '1'; }); },
          ),
          const SizedBox(height: 10),
          TextField(controller: quantity, keyboardType: TextInputType.number,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => FocusScope.of(dialogContext).unfocus(),
            onChanged: (_) => setDialogState(() {}),
            decoration: InputDecoration(labelText: 'الكمية (المتاح ${available[selected]})')),
          if ((int.tryParse(invoiceSearchText(quantity.text)) ?? 0) < 1 ||
              (int.tryParse(invoiceSearchText(quantity.text)) ?? 0) > (available[selected] ?? 0))
            Text('اختار كمية من 1 إلى ${available[selected]}', style: const TextStyle(color: homeGold, fontSize: 12,fontWeight:FontWeight.w700)),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('إلغاء')),
          FilledButton(onPressed: (int.tryParse(invoiceSearchText(quantity.text)) ?? 0) < 1 ||
              (int.tryParse(invoiceSearchText(quantity.text)) ?? 0) > (available[selected] ?? 0)
              ? null : () {
            final qty = int.tryParse(invoiceSearchText(quantity.text));
            if (qty == null || qty < 1 || qty > (available[selected] ?? 0)) {
              ScaffoldMessenger.of(dialogContext).showSnackBar(const SnackBar(content: Text('اكتب كمية صحيحة لا تتجاوز المتاح')));
              return;
            }
            Navigator.pop(dialogContext, {'sourceItemIndex': selected, 'quantity': qty});
          }, child: const Text('تأكيد الكمية ومراجعة المرتجع')),
        ],
      ),
    ));
    quantity.dispose();
    if (choice == null || !context.mounted) return;
    final index = choice['sourceItemIndex']!;
    final qty = choice['quantity']!;
    final row = items[index];
    final lineQty = (row['quantity'] as num?)?.toInt() ?? 0;
    final lineTotal = (row['lineTotal'] as num?)?.toDouble() ??
        lineQty * ((row['unitPrice'] as num?)?.toDouble() ?? 0);
    final alreadyReturned = priorLines[index] ?? 0;
    final returnValue = lineQty > 0
      ? allocatedPartialReturnCents((lineTotal * 100).round(),lineQty,alreadyReturned,qty)/100
      : 0.0;
    final yes = await showDialog<bool>(context: context, builder: (c) => AlertDialog(
      title: const Text('تأكيد إرجاع الصنف'),
      content: Text('الصنف: ${row['productName'] ?? ''}\nالكمية: $qty\nقيمة الصنف: ${returnValue.toStringAsFixed(2)} ج.م\nسيُحدّث المخزون والذمة والصندوق حسب تسوية الفاتورة.'),
      actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('رجوع')),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('تأكيد الإرجاع'))],
    )) ?? false;
    if (!yes || !context.mounted) return;
    await returnSalesInvoiceItem(id, index, qty);
    if (context.mounted) await showInvoiceSaveProblem(context,
      'تم إرجاع الصنف وتحديث المخزون والذمة والصندوق، مع حفظ الفاتورة الأصلية.',
      title: 'تم تسجيل مرتجع الصنف', button: 'تمام', success: true);
  } catch (e) {
    if (context.mounted) await showInvoiceSaveProblem(context, returnFailureMessage(e),
      title: 'لم يتأكد تسجيل المرتجع', button: 'رجوع');
  }
}

Future<void> returnSalesInvoiceItem(String id, int sourceItemIndex, int quantity) async {
  if (sourceItemIndex < 0 || quantity <= 0) throw StateError('بيانات الصنف غير صحيحة');
  final actor = FirebaseAuth.instance.currentUser!.uid;
  final invoiceRef = db.collection('sales').doc(id);
  await db.runTransaction((tx) async {
    final invoiceSnap = await tx.get(invoiceRef);
    final d = invoiceSnap.data();
    if (d == null || d['status'] != 'completed' || !invoiceAllowedForReturn(d)) throw StateError('الفاتورة غير متاحة للمرتجع');
    final profileSnap = await tx.get(db.collection('users').doc(actor));
    if (profileSnap.data()?['active'] != true || profileSnap.data()?['role'] != 'owner') throw StateError('المرتجعات للمدير فقط');
    if (((d['onlinePaid'] as num?) ?? 0) > 0) throw StateError('يجب تأكيد رد مبلغ الكارت أولًا');

    final returnedByLine = <int, int>{};
    final rawReturnedQuantities = d['partialReturnQuantities'];
    if (rawReturnedQuantities is Map) {
      for (final entry in rawReturnedQuantities.entries) {
        final lineIndex = int.tryParse('${entry.key}');
        final returnedQty = entry.value;
        if (lineIndex != null && returnedQty is num && returnedQty.isFinite && returnedQty >= 0) {
          returnedByLine[lineIndex] = returnedQty.toInt();
        }
      }
    }
    final items = _saleReturnInvoiceItems(d);
    if (sourceItemIndex >= items.length) throw StateError('الصنف غير موجود في الفاتورة');
    final item = items[sourceItemIndex];
    final sourceQty = (item['quantity'] as num?)?.toInt() ?? 0;
    final alreadyReturned = returnedByLine[sourceItemIndex] ?? 0;
    if (sourceQty <= 0 || quantity > sourceQty - alreadyReturned) throw StateError('الكمية المطلوبة أكبر من المتبقي في الفاتورة');
    final productId = '${item['productId'] ?? ''}';
    if (productId.isEmpty || productId == 'null') throw StateError('الصنف لا يحتوي على رمز مخزون');

    final branchId = '${d['stockBranchId'] ?? d['branchId'] ?? ''}';
    if (branchId.isEmpty || branchId == 'null') throw StateError('مخزون الفاتورة غير مسجل');
    final stockRef = db.collection('stock').doc('${branchId}_$productId');
    final stockSnap = await tx.get(stockRef);
    final returnProductRef = db.collection('products').doc(productId);
    final returnProduct = (await tx.get(returnProductRef)).data();
    final customerId = '${d['customerId'] ?? ''}';
    final customerRef = customerId.isEmpty ? null : db.collection('customers').doc(customerId);
    final customerSnap = customerRef == null ? null : await tx.get(customerRef);
    final cashRef = db.collection('settings').doc('cash');
    final cashSnap = await tx.get(cashRef);

    final settlement = returnSettlement(d, sales: true);
    final priorCash = (((d['partialCashRefund'] as num?) ?? 0) * 100).round();
    final priorDebt = (((d['partialDebtReduction'] as num?) ?? 0) * 100).round();
    final cashAvailable = ((settlement.cash * 100).round() - priorCash).clamp(0, 1000000000000).toInt();
    final debtAvailable = ((settlement.debt * 100).round() - priorDebt).clamp(0, 1000000000000).toInt();
    final sourceLineCents = ((item['lineTotal'] as num?)?.toDouble() ??
        sourceQty * ((item['unitPrice'] as num?)?.toDouble() ?? 0)) * 100;
    final amountCents = allocatedPartialReturnCents(
      sourceLineCents.round(),sourceQty,alreadyReturned,quantity);
    final totalAvailable = cashAvailable + debtAvailable;
    final cashRefundCents = partialReturnCashCents(valueCents: amountCents,
      cashAvailableCents: cashAvailable, debtAvailableCents: debtAvailable);
    final debtReductionCents = amountCents - cashRefundCents;
    if (amountCents > totalAvailable) throw StateError('تسوية المرتجع تجاوزت المتبقي من الفاتورة');
    if (debtReductionCents > 0 && (customerRef == null || customerSnap?.exists != true)) {
      throw StateError('الفاتورة الآجلة تحتاج حساب عميل مسجل');
    }
    final cashBefore = (cashSnap.data()?['balance'] as num?)?.toDouble() ?? 0;
    if (cashBefore * 100 < cashRefundCents) throw StateError('رصيد الصندوق لا يكفي لرد المبلغ المحصل');
    final stockBefore = (stockSnap.data()?['quantity'] as num?)?.toInt() ?? 0;
    final now = FieldValue.serverTimestamp();
    final returnRef = db.collection('salesReturns').doc();

    tx.set(stockRef, {'branchId': branchId, 'productId': productId, 'quantity': stockBefore + quantity}, SetOptions(merge: true));
    if(branchId=='main' && returnProduct!=null && usesMovingAverage(returnProduct)) {
      tx.update(returnProductRef, {...weightedSaleReturnFields(returnProduct,stockBefore,quantity,item['purchasePriceAtSale']), 'updatedAt':now});
    }
    tx.set(db.collection('stockMovements').doc(), {
      'productId': productId, 'productName': item['productName'], 'branchId': branchId,
      'kind': 'sales_return', 'quantity': quantity, 'balanceAfter': stockBefore + quantity,
      'referenceId': returnRef.id, 'actorId': actor, 'createdAt': now,
    });
    if (debtReductionCents > 0) {
      final customerBefore = (customerSnap!.data()?['balance'] as num?)?.toDouble() ?? 0;
      final customerAfter = (customerBefore * 100).round() / 100 - debtReductionCents / 100;
      tx.update(customerRef!, {'balance': customerAfter, 'updatedAt': now});
      tx.set(db.collection('accountMovements').doc(), {
        'accountType': 'customers', 'accountId': customerId, 'accountName': d['customerName'],
        'kind': 'sales_return', 'amount': debtReductionCents / 100,
        'balanceBefore': customerBefore, 'balanceAfter': customerAfter,
        'referenceId': returnRef.id, 'createdAt': now, 'actorId': actor,
      });
    }
    if (cashRefundCents > 0) {
      final cashAfter = (cashBefore * 100).round() / 100 - cashRefundCents / 100;
      tx.set(cashRef, {'balance': cashAfter, 'updatedAt': now}, SetOptions(merge: true));
      tx.set(db.collection('accountMovements').doc(), {
        'accountType': 'cash', 'kind': 'sales_return', 'amount': cashRefundCents / 100,
        'delta': -cashRefundCents / 100, 'balanceBefore': cashBefore, 'balanceAfter': cashAfter,
        'accountId': customerId, 'accountName': d['customerName'], 'referenceId': returnRef.id,
        'reason': 'رد قيمة صنف من فاتورة مبيعات', 'createdAt': now, 'actorId': actor,
      });
    }
    final historicalCustomerBalance = (customerSnap?.data()?['balance'] as num?)?.toDouble();
    final newReturn = {
      'sourceInvoiceId': id, 'returnType': 'partial', 'sourceItemIndex': sourceItemIndex,
      'items': [{'sourceItemIndex': sourceItemIndex, 'productId': productId,
        'productName': item['productName'], 'quantity': quantity,
        'unitPrice': item['unitPrice'] ?? 0,
        if (item['purchasePriceAtSale'] is num)
          'purchasePriceAtSale': item['purchasePriceAtSale'],
        'lineTotal': amountCents / 100}],
      'total': amountCents / 100, 'cashRefund': cashRefundCents / 100,
      'debtReduction': debtReductionCents / 100, 'branchId': branchId,
      if (historicalCustomerBalance != null) 'balanceBefore': historicalCustomerBalance,
      if (historicalCustomerBalance != null) 'balanceAfter':
        (((historicalCustomerBalance * 100).round() - debtReductionCents) / 100),
      'customerId': customerId, 'customerName': d['customerName'],
      'invoiceNumber': d['invoiceNumber'], 'internalNumber': d['internalNumber'],
      'invoiceBarcode': d['invoiceBarcode'], 'createdAt': now, 'actorId': actor,
    };
    tx.set(returnRef, newReturn);
    final allReturned = items.asMap().entries.every((entry) {
      final lineQty = (entry.value['quantity'] as num?)?.toInt() ?? 0;
      final returnedQty = (returnedByLine[entry.key] ?? 0) + (entry.key == sourceItemIndex ? quantity : 0);
      return lineQty > 0 && returnedQty >= lineQty;
    });
    final quantityByLine = Map<String, dynamic>.from(d['partialReturnQuantities'] is Map ? d['partialReturnQuantities'] as Map : {});
    quantityByLine['$sourceItemIndex'] = alreadyReturned + quantity;
    final priorReturnTotal = (d['partialReturnTotal'] as num?)?.toDouble() ?? 0;
    final priorCashRefund = (d['partialCashRefund'] as num?)?.toDouble() ?? 0;
    final priorDebtReduction = (d['partialDebtReduction'] as num?)?.toDouble() ?? 0;
    tx.update(invoiceRef, {
      'partialReturnQuantities': quantityByLine,
      'partialReturnTotal': ((priorReturnTotal * 100).round() + amountCents) / 100,
      'partialCashRefund': ((priorCashRefund * 100).round() + cashRefundCents) / 100,
      'partialDebtReduction': ((priorDebtReduction * 100).round() + debtReductionCents) / 100,
      'lastPartialReturnId': returnRef.id,
      if (allReturned) 'status': 'returned',
      if (allReturned) 'returnedAt': now,
      if (allReturned) 'returnId': returnRef.id,
    });
  });
}

Future<void> confirmPartialPurchaseReturn(BuildContext context, String id) async {
  try {
    final invoice=(await db.collection('purchases').doc(id).get(const GetOptions(source:Source.server))).data();
    if(invoice==null||invoice['status']=='returned'||!invoiceAllowedForReturn(invoice))throw StateError('الفاتورة غير متاحة للمرتجع');
    final items=_saleReturnInvoiceItems(invoice), returnedByLine=<int,int>{};
    final raw=invoice['partialReturnQuantities'];
    if(raw is Map){for(final entry in raw.entries){final i=int.tryParse('${entry.key}'),q=entry.value;if(i!=null&&q is num&&q.isFinite&&q>=0)returnedByLine[i]=q.toInt();}}
    final available=<int,int>{};
    for(var i=0;i<items.length;i++){final q=items[i]['quantity'];final total=q is num&&q.isFinite?q.toInt():0;final remain=total-(returnedByLine[i]??0);if(remain>0)available[i]=remain;}
    if(available.isEmpty)throw StateError('تم إرجاع كل أصناف الفاتورة بالفعل');
    if(!context.mounted)return;
    final indexes=available.keys.toList();var selected=indexes.first;final quantity=TextEditingController(text:'1');
    final choice=await showDialog<Map<String,int>>(context:context,builder:(dialogContext)=>StatefulBuilder(builder:(dialogContext,setDialogState)=>AlertDialog(
      scrollable:true,
      insetPadding:const EdgeInsets.symmetric(horizontal:12,vertical:14),
      actionsPadding:const EdgeInsets.fromLTRB(12,6,12,12),
      title:const Text('إرجاع صنف من فاتورة المشتريات'),content:Column(mainAxisSize:MainAxisSize.min,children:[
        DropdownButtonFormField<int>(value:selected,isExpanded:true,decoration:const InputDecoration(labelText:'الصنف'),items:indexes.map((i)=>DropdownMenuItem(value:i,child:Text('${items[i]['productName']??'صنف'} • المتاح للإرجاع ${available[i]}'))).toList(),onChanged:(v){if(v!=null)setDialogState((){selected=v;quantity.text='1';});}),
        TextField(controller:quantity,keyboardType:TextInputType.number,textInputAction:TextInputAction.done,onSubmitted:(_)=>FocusScope.of(dialogContext).unfocus(),onChanged:(_)=>setDialogState((){}),decoration:InputDecoration(labelText:'الكمية (المتاح ${available[selected]})')),
        if((int.tryParse(invoiceSearchText(quantity.text))??0)<1 || (int.tryParse(invoiceSearchText(quantity.text))??0)>(available[selected]??0))
          Text('اختار كمية من 1 إلى ${available[selected]}', style:const TextStyle(color:homeGold,fontSize:12,fontWeight:FontWeight.w700)),
      ]),actions:[TextButton(onPressed:()=>Navigator.pop(dialogContext),child:const Text('إلغاء')),FilledButton(onPressed:(int.tryParse(invoiceSearchText(quantity.text))??0)<1 || (int.tryParse(invoiceSearchText(quantity.text))??0)>(available[selected]??0) ? null : (){final q=int.tryParse(invoiceSearchText(quantity.text));if(q==null||q<1||q>(available[selected]??0)){ScaffoldMessenger.of(dialogContext).showSnackBar(const SnackBar(content:Text('اكتب كمية صحيحة لا تتجاوز المتاح')));return;}Navigator.pop(dialogContext,{'sourceItemIndex':selected,'quantity':q});},child:const Text('تأكيد الكمية ومراجعة المرتجع'))])));
    quantity.dispose();if(choice==null||!context.mounted)return;
    final index=choice['sourceItemIndex']!,qty=choice['quantity']!,row=items[index];
    final lineQty=(row['quantity'] as num?)?.toInt()??0;final lineTotal=(row['lineTotal'] as num?)?.toDouble()??lineQty*((row['unitCost'] as num?)?.toDouble()??0);
    final value=lineQty>0?allocatedPartialReturnCents(
      (lineTotal*100).round(),lineQty,returnedByLine[index]??0,qty)/100:0.0;
    final yes=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(title:const Text('تأكيد إرجاع الصنف'),content:Text('الصنف: ${row['productName']??''}\nالكمية: $qty\nقيمة الصنف: ${value.toStringAsFixed(2)} ج.م\nسيُخصم من المخزون الرئيسي ويُحدّث حساب المورد والصندوق.'),actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('رجوع')),FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('تأكيد الإرجاع'))]))??false;
    if(!yes||!context.mounted)return;await returnPurchaseInvoiceItem(id,index,qty);
    if(context.mounted)await showInvoiceSaveProblem(context,'تم إرجاع الصنف وتحديث المخزون وحساب المورد والصندوق مع حفظ الفاتورة الأصلية.',title:'تم تسجيل مرتجع الصنف',button:'تمام',success:true);
  }catch(e){if(context.mounted)await showInvoiceSaveProblem(context,returnFailureMessage(e),title:'لم يتأكد تسجيل المرتجع',button:'رجوع');}
}

Future<void> returnPurchaseInvoiceItem(String id,int sourceItemIndex,int quantity) async {
  if(sourceItemIndex<0||quantity<=0)throw StateError('بيانات الصنف غير صحيحة');
  final actor=FirebaseAuth.instance.currentUser!.uid,invoiceRef=db.collection('purchases').doc(id);
  await db.runTransaction((tx)async{
    final snap=await tx.get(invoiceRef),d=snap.data();
    if(d==null||d['status']=='returned'||!invoiceAllowedForReturn(d))throw StateError('الفاتورة غير متاحة للمرتجع');
    final profile=(await tx.get(db.collection('users').doc(actor))).data();if(profile?['active']!=true||profile?['role']!='owner')throw StateError('المرتجعات للمدير فقط');
    final rawItems=d['items'];final items=<Map<String,dynamic>>[];if(rawItems is List){for(final raw in rawItems){if(raw is Map)items.add(Map<String,dynamic>.from(raw));}}
    if(items.isEmpty)items.add({'productId':d['productId'],'productName':d['productName'],'quantity':d['quantity']??0,'unitCost':d['unitCost']??0,'lineTotal':d['total']??0});
    if(sourceItemIndex>=items.length)throw StateError('الصنف غير موجود في الفاتورة');
    final item=items[sourceItemIndex],qty=(item['quantity'] as num?)?.toInt()??0;
    final rawReturned=d['partialReturnQuantities'];final returnedByLine=<int,int>{};if(rawReturned is Map){for(final e in rawReturned.entries){final i=int.tryParse('${e.key}'),q=e.value;if(i!=null&&q is num&&q.isFinite&&q>=0)returnedByLine[i]=q.toInt();}}
    final already=returnedByLine[sourceItemIndex]??0;if(qty<=0||quantity>qty-already)throw StateError('الكمية المطلوبة أكبر من المتبقي في الفاتورة');
    final productId='${item['productId']??''}';if(productId.isEmpty||productId=='null')throw StateError('الصنف لا يحتوي على رمز مخزون');
    final stockRef=db.collection('stock').doc('main_$productId'),stockSnap=await tx.get(stockRef),before=(stockSnap.data()?['quantity'] as num?)?.toInt()??0;
    final returnProductRef=db.collection('products').doc(productId),returnProduct=(await tx.get(returnProductRef)).data();
    if(before<quantity)throw StateError('المخزون الرئيسي لا يكفي لإرجاع الصنف: ${item['productName']??''}');
    final supplierId='${d['supplierId']??''}';if(supplierId.isEmpty)throw StateError('الفاتورة لا تحتوي على حساب مورد');
    final supplierRef=db.collection('suppliers').doc(supplierId),supplierSnap=await tx.get(supplierRef);if(!supplierSnap.exists)throw StateError('حساب المورد غير موجود');
    final cashRef=db.collection('settings').doc('cash'),cashSnap=await tx.get(cashRef);
    final settlement=returnSettlement(d,sales:false);
    final priorCash=((d['partialCashRefund'] as num?)?.toDouble()??0),priorDebt=((d['partialDebtReduction'] as num?)?.toDouble()??0);
    final cashAvailable=((settlement.cash*100).round()-(priorCash*100).round()).clamp(0,1000000000000).toInt();
    final debtAvailable=((settlement.debt*100).round()-(priorDebt*100).round()).clamp(0,1000000000000).toInt();
    final lineValue=(item['lineTotal'] as num?)?.toDouble()??qty*((item['unitCost'] as num?)?.toDouble()??0);
    final amount=allocatedPartialReturnCents(
      (lineValue*100).round(),qty,already,quantity);
    final cashRefund=partialReturnCashCents(valueCents:amount,cashAvailableCents:cashAvailable,debtAvailableCents:debtAvailable),debtReduction=amount-cashRefund;
    if(amount<=0 || amount>cashAvailable+debtAvailable)throw StateError('قيمة المرتجع أكبر من المتبقي في تسوية الفاتورة');
    final returnRef=db.collection('purchaseReturns').doc(),now=FieldValue.serverTimestamp();
    tx.set(stockRef,{'branchId':'main','productId':productId,'quantity':before-quantity},SetOptions(merge:true));
    if(returnProduct!=null && usesMovingAverage(returnProduct)) {
      tx.update(returnProductRef,{...weightedPurchaseReturnFields(returnProduct,before,quantity,item['unitCost']),'updatedAt':now});
    }
    tx.set(db.collection('stockMovements').doc(),{'productId':productId,'productName':item['productName'],'branchId':'main','kind':'purchase_return','quantity':-quantity,'balanceAfter':before-quantity,'referenceId':returnRef.id,'actorId':actor,'createdAt':now});
    final supplierBefore=(supplierSnap.data()?['balance'] as num?)?.toDouble()??0,supplierAfter=((supplierBefore*100).round()-debtReduction)/100;
    if(debtReduction>0){tx.update(supplierRef,{'balance':supplierAfter,'updatedAt':now});tx.set(db.collection('accountMovements').doc(),{'accountType':'suppliers','accountId':supplierId,'accountName':d['supplierName'],'kind':'purchase_return','amount':debtReduction/100,'balanceBefore':supplierBefore,'balanceAfter':supplierAfter,'referenceId':returnRef.id,'createdAt':now,'actorId':actor});}
    final cashBefore=(cashSnap.data()?['balance'] as num?)?.toDouble()??0,cashAfter=((cashBefore*100).round()+cashRefund)/100;
    if(cashRefund>0){tx.set(cashRef,{'balance':cashAfter,'updatedAt':now},SetOptions(merge:true));tx.set(db.collection('accountMovements').doc(),{'accountType':'cash','kind':'purchase_return','amount':cashRefund/100,'delta':cashRefund/100,'balanceBefore':cashBefore,'balanceAfter':cashAfter,'accountId':supplierId,'accountName':d['supplierName'],'referenceId':returnRef.id,'reason':'استرداد نقدية مرتجع صنف مشتريات','actorId':actor,'createdAt':now});}
    tx.set(returnRef,{'sourceInvoiceId':id,'returnType':'partial','sourceItemIndex':sourceItemIndex,'sourceLineKey':'$sourceItemIndex','sourceQuantity':quantity,'items':[{'sourceItemIndex':sourceItemIndex,'productId':productId,'productName':item['productName'],'quantity':quantity,'unitCost':item['unitCost']??0,'lineTotal':amount/100}],'total':amount/100,'cashRefund':cashRefund/100,'debtReduction':debtReduction/100,'balanceBefore':supplierBefore,'balanceAfter':supplierAfter,'supplierId':supplierId,'supplierName':d['supplierName'],'invoiceNumber':d['invoiceNumber'],'internalNumber':d['internalNumber'],'invoiceBarcode':d['invoiceBarcode'],'createdAt':now,'actorId':actor});
    final quantities=Map<String,dynamic>.from(rawReturned is Map?rawReturned:{});quantities['$sourceItemIndex']=already+quantity;
    final allReturned=items.asMap().entries.every((entry) {
      final original=(entry.value['quantity'] as num?)?.toInt()??0;
      final returned=(quantities['${entry.key}'] as num?)?.toInt()??0;
      return original>0 && returned>=original;
    });
    final priorTotal=((d['partialReturnTotal'] as num?)?.toDouble()??0),priorCashTotal=((d['partialCashRefund'] as num?)?.toDouble()??0),priorDebtTotal=((d['partialDebtReduction'] as num?)?.toDouble()??0);
    tx.update(invoiceRef,{'partialReturnQuantities':quantities,'partialReturnTotal':((priorTotal*100).round()+amount)/100,'partialCashRefund':((priorCashTotal*100).round()+cashRefund)/100,'partialDebtReduction':((priorDebtTotal*100).round()+debtReduction)/100,'lastPartialReturnId':returnRef.id,if(allReturned)'status':'returned',if(allReturned)'returnedAt':now,if(allReturned)'returnId':returnRef.id});
  });
}

({double cash, double debt}) returnSettlement(Map<String, dynamic> data, {required bool sales}) {
  double read(String key, double fallback) {
    final value = data[key];
    if (value == null) return fallback;
    if (value is! num || !value.isFinite || value < 0) throw StateError('قيمة تسوية الفاتورة غير صحيحة');
    return value.toDouble();
  }
  final total = data['total'] == null ? read('paid', 0) + read('due', 0) : read('total', 0);
  final paid = read('paid', total);
  final due = read('due', total - paid);
  if (((paid * 100).round() + (due * 100).round() - (total * 100).round()).abs() > 1) {
    throw StateError('إجمالي الفاتورة لا يطابق المدفوع والباقي');
  }
  if (sales) {
    final receipts = read('receiptPaid', 0);
    if (receipts > due + 0.005) throw StateError('التحصيل المرتبط أكبر من باقي الفاتورة');
    return (cash: paid + receipts, debt: (due - receipts).clamp(0, due).toDouble());
  }
  final postedCash = data['cashPosted'] == true ? paid : read('cashPaidPosted', 0);
  if (postedCash > paid + 0.005) throw StateError('المبلغ المسجل في الصندوق أكبر من المدفوع');
  return (cash: postedCash, debt: due);
}

Future<void> confirmReturn(BuildContext context, String type, String id, Map<String, dynamic> data) async {
  try {
    final current = (await db.collection(type).doc(id).get(const GetOptions(source: Source.server))).data();
    if (current == null || current['status'] != 'completed' || !invoiceAllowedForReturn(current)) throw StateError('الفاتورة غير متاحة للمرتجع');
    if (type == 'sales' || type == 'purchases') {
      final priorReturns = await db.collection(type=='sales'?'salesReturns':'purchaseReturns').where('sourceInvoiceId', isEqualTo: id)
          .get(const GetOptions(source: Source.server));
      if (priorReturns.docs.any((d) => d.data()['returnType'] == 'partial')) {
        if (context.mounted) await showInvoiceSaveProblem(context,
          'بدأ إرجاع أصناف منفردة من هذه الفاتورة. استخدم «إرجاع صنف من الفاتورة» للكميات المتبقية؛ لا يمكن إرجاع الفاتورة كاملة بعد بدء المرتجع الجزئي.',
          title: 'أكمل المرتجع الجزئي', button: 'تمام');
        return;
      }
    }
    if(type=='sales' && ((current['onlinePaid'] as num?)??0)>0){
      if(context.mounted){await showInvoiceSaveProblem(context,'الفاتورة لها سداد بالكارت. رد المبلغ من سجل جيديا وانتظر تأكيده قبل إرجاع الفاتورة.',title:'رد الكارت أولًا',button:'تمام');
        if(context.mounted)await openGeideaPayments(context,invoiceId:id);}
      return;
    }
    final sales = type == 'sales', settlement = returnSettlement(current, sales: type == 'sales');
    final partyId = '${current[sales ? 'customerId' : 'supplierId'] ?? ''}';
    final party = partyId.isEmpty ? null : (await db.collection(sales ? 'customers' : 'suppliers').doc(partyId).get(const GetOptions(source: Source.server))).data();
    final balance = (party?['balance'] as num?)?.toDouble() ?? 0;
    final after = ((balance * 100).round() - (settlement.debt * 100).round()) / 100;
    if (!context.mounted) return;
    final yes = await showDialog<bool>(context: context, builder: (c) => AlertDialog(title: const Text('مراجعة وتأكيد المرتجع'), content: SingleChildScrollView(child: Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
      Text('الفاتورة: $id\n${sales ? 'العميل' : 'المورد'}: ${current[sales ? 'customerName' : 'supplierName'] ?? ''}'),
      Text(sales ? 'ستُضاف كميات الفاتورة إلى المخزون.' : 'ستُخصم كميات الفاتورة من المخزون الرئيسي.'),
      Text('تخفيض الذمة: ${settlement.debt.toStringAsFixed(2)} ج.م'),
      if(party != null) Text('الرصيد الحالي: ${balance.toStringAsFixed(2)}\nالرصيد بعد المرتجع: ${after.toStringAsFixed(2)} • ${accountBalanceLabel(after,supplier:!sales)}'),
      Text('${sales ? 'رد من الصندوق' : 'استرداد إلى الصندوق'}: ${settlement.cash.toStringAsFixed(2)} ج.م'),
      if(!sales) const Text('سندات الصرف العامة للمورد تظل مسجلة. أي رصيد سالب بعد المرتجع يُحسب مبلغًا لك عند المورد، ولا يُرد من الصندوق مرة أخرى.'),
      if(sales) const Text('سندات القبض المرتبطة بهذه الفاتورة تدخل في رد النقدية. سندات القبض العامة تظل محفوظة؛ أي زيادة بعد المرتجع تصبح رصيدًا للعميل عندك.'),
      const Text('الفاتورة الأصلية تظل محفوظة، ولا يمكن إرجاعها مرتين. الأرصدة تُراجع مجددًا عند التنفيذ.'),
    ])), actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('إلغاء')),FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('تأكيد المرتجع'))])) ?? false;
    if (!yes || !context.mounted) return;
    await returnInvoice(type, id, expectedSignature: invoiceReturnSignature(current));
    if (context.mounted) await showInvoiceSaveProblem(context,'تم تسجيل المرتجع وتحديث المخزون والذمة والصندوق وحفظ الفاتورة الأصلية.',title:'تم تسجيل المرتجع',button:'تمام',success:true);
  } catch (e) { if (context.mounted) await showInvoiceSaveProblem(context,returnFailureMessage(e),title:'لم يتأكد تسجيل المرتجع',button:'رجوع'); }
}

String accountBalanceLabel(num balance, {required bool supplier}) => balance < 0
  ? (supplier ? 'رصيد لك عند المورد' : 'رصيد للعميل عندك')
  : balance == 0 ? 'الحساب متعادل' : supplier ? 'المتبقي عليك للمورد' : 'المتبقي على العميل';

String invoiceReturnSignature(Map<String,dynamic> data) => jsonEncode({for(final key in
  ['status','revision','items','productId','quantity','branchId','stockBranchId','customerId','supplierId','total','due','paid','receiptPaid','onlinePaid','onlinePaymentEver','cashPosted','cashPaidPosted','partialReturnQuantities','partialReturnTotal','partialCashRefund','partialDebtReduction']) key:data[key]});

Future<void> returnInvoice(String type, String id,
    {String? expectedSignature, String? expectedCancellationSnapshot,
     String? cancellationReason,
     List<String> cancelledReceiptIds = const []}) async {
  final cancelling = cancellationReason != null;
  final cancellingSale = cancelling && type == 'sales';
  final cancellingPurchase = cancelling && type == 'purchases';
  if (cancelling && cancellationReason!.trim().length < 5) {
    throw StateError('سبب الإلغاء مطلوب');
  }
  if (!['sales', 'purchases'].contains(type)) throw StateError('نوع الفاتورة غير صحيح');
  final preflight = (await db.collection(type).doc(id).get()).data();
  if (preflight == null) throw Exception('الفاتورة غير موجودة');
  await db.runTransaction((tx) async {
    final invoiceRef = db.collection(type).doc(id);
    final invoiceSnap = await tx.get(invoiceRef);
    final d = invoiceSnap.data();
    if (d == null) throw Exception('الفاتورة غير موجودة');
    final actor = FirebaseAuth.instance.currentUser!.uid;
    final profile = await tx.get(db.collection('users').doc(actor));
    if (profile.data()?['active'] != true || profile.data()?['role'] != 'owner') throw StateError('المرتجعات للمدير فقط');
    if (!invoiceAllowedForReturn(d)) throw StateError('الفاتورة تخص دورة مالية مقفولة');
    if (cancellingSale) {
      if (expectedCancellationSnapshot == null ||
          saleCancellationFinancialSnapshot(d) != expectedCancellationSnapshot) {
        throw StateError('تغير إجمالي الفاتورة أو المدفوع أو الأصناف أو العميل فعلًا؛ افتح الفاتورة وراجع بياناتها قبل الإلغاء.');
      }
    } else if (cancellingPurchase) {
      if (expectedSignature == null ||
          invoiceReturnSignature(d) != expectedSignature ||
          !purchaseInvoiceCanBeCancelled(d)) {
        throw StateError('فاتورة المشتريات تغيّرت أو بدأت لها مرتجعات؛ افتحها من جديد قبل الإلغاء.');
      }
    } else if (expectedSignature != null &&
        invoiceReturnSignature(d) != expectedSignature) {
      throw StateError('الفاتورة تغيّرت؛ افتح مراجعة المرتجع من جديد');
    }
    if(type=='sales' && ((d['onlinePaid'] as num?)??0)>0)throw StateError('يجب تأكيد رد مبلغ الكارت أولًا');
    if (d['status'] != 'completed') throw StateError('الفاتورة ملغاة أو مرتجعة أو غير معتمدة بالفعل');
    if (cancellingSale) {
      if (!saleInvoiceCanBeCancelled(d)) {
        throw StateError('الفاتورة غير متاحة للإلغاء');
      }
      if (cancelledReceiptIds.length > 50 ||
          cancelledReceiptIds.toSet().length != cancelledReceiptIds.length) {
        throw StateError('سجلات سندات القبض غير صالحة للإلغاء الآمن');
      }
      var receiptCents = 0;
      for (final receiptId in cancelledReceiptIds) {
        final receiptSnap = await tx.get(db.collection('receipts').doc(receiptId));
        final cancellationSnap = await tx.get(
          db.collection('voucherCancellations').doc('receipt_$receiptId'));
        final receipt = receiptSnap.data();
        final cancellation = cancellationSnap.data();
        if (receipt == null || receipt['invoiceId'] != id ||
            cancellation == null || cancellation['type'] != 'receipt' ||
            cancellation['originalId'] != receiptId) {
          throw StateError('أحد سندات القبض لم يُلغَ بالفعل؛ ألغِ السند أولًا');
        }
        final amount = receipt['amount'];
        if (amount is! num || !amount.isFinite || amount <= 0) {
          throw StateError('قيمة سند القبض المرتبط غير صحيحة');
        }
        receiptCents += (amount * 100).round();
      }
      if (receiptCents != (((d['receiptPaid'] as num?) ?? 0) * 100).round() ||
          ('${d['receiptId'] ?? ''}'.trim().isNotEmpty &&
           !cancelledReceiptIds.contains('${d['receiptId']}'))) {
        throw StateError('سندات القبض المتصلة بالفاتورة تغيرت؛ راجعها قبل الإلغاء');
      }
    }
    final returnedLines=d['partialReturnQuantities'];
    if(((d['partialReturnTotal'] as num?)?.toDouble()??0)>0||(returnedLines is Map&&returnedLines.isNotEmpty))throw StateError('الفاتورة بدأ لها مرتجع أصناف؛ أكمل الأصناف المتبقية بدل إرجاعها كاملة');

    final now = FieldValue.serverTimestamp();
    var items = <Map<String, dynamic>>[];
    final rawItems = d['items'];
    if (rawItems is List && rawItems.isNotEmpty) {
      for (final raw in rawItems) {
        if (raw is Map) items.add(Map<String, dynamic>.from(raw));
      }
    }
    if (items.isEmpty) {
      items.add({
        'productId': d['productId'],
        'productName': d['productName'],
        'quantity': d['quantity'] ?? 0,
        'unitPrice': d['unitPrice'],
        'unitCost': d['unitCost'],
        if(d['purchasePriceAtSale']!=null) 'purchasePriceAtSale':d['purchasePriceAtSale'],
        'lineTotal': d['total'],
      });
    }

    final sourceReturnItems=items.map((e)=>Map<String,dynamic>.from(e)).toList();
    items = groupedReturnItems(items);
    if (type == 'sales') {
      final branchId = '${d['stockBranchId'] ?? d['branchId']}';
      if (branchId.isEmpty || branchId == 'null') throw StateError('مخزون الفاتورة غير مسجل');
      final stockSnaps = <String, DocumentSnapshot<Map<String, dynamic>>>{};
      final returnProducts = <String,DocumentSnapshot<Map<String,dynamic>>>{};
      for (final item in items) {
        final productId = '${item['productId']}';
        stockSnaps[productId] = await tx.get(db.collection('stock').doc('${branchId}_$productId'));
        if(branchId=='main') returnProducts[productId]=await tx.get(db.collection('products').doc(productId));
      }

      DocumentSnapshot<Map<String, dynamic>>? customerSnap;
      final customerId = '${d['customerId'] ?? ''}';
      final due = (cancellingSale ? saleCancellationSettlement(d) : returnSettlement(d, sales: true)).debt;
      if (due > 0 && customerId.isEmpty) throw StateError('الفاتورة الآجلة بدون حساب عميل؛ راجع الفاتورة');
      if (customerId.isNotEmpty) {
        customerSnap = await tx.get(db.collection('customers').doc(customerId));
      }

      DocumentSnapshot<Map<String, dynamic>>? cashSnap;
      final hasFinancialFields = d.containsKey('paid') || d.containsKey('due');
      final paid = hasFinancialFields ? (cancellingSale ? saleCancellationSettlement(d) : returnSettlement(d, sales: true)).cash : 0;
      if (paid > 0) {
        cashSnap = await tx.get(db.collection('settings').doc('cash'));
        if (((cashSnap.data()?['balance'] as num?)?.toDouble() ?? 0) < paid) throw Exception('رصيد الصندوق لا يكفي لرد المبلغ المحصل');
      }
      if (customerSnap != null && !customerSnap.exists) throw Exception('حساب العميل غير موجود');
      // General receipts are account-level credit and remain posted. Only
      // this invoice's receiptPaid is refunded; unrelated collections are retained.

      final ret = db.collection('salesReturns').doc();
      for (final item in items) {
        final productId = '${item['productId']}';
        final qty = (item['quantity'] as num?)?.toInt() ?? 0;
        final stockRef = db.collection('stock').doc('${branchId}_$productId');
        final before = (stockSnaps[productId]?.data()?['quantity'] as num?)?.toInt() ?? 0;
        tx.set(stockRef, {'branchId': branchId, 'productId': productId, 'quantity': before + qty}, SetOptions(merge: true));
        final returnProduct=returnProducts[productId]?.data();
        if(returnProduct!=null && usesMovingAverage(returnProduct)) {
          final returnedCost=weightedReturnedUnitCost(sourceReturnItems.where((row)=>'${row['productId']}'==productId));
          tx.update(returnProducts[productId]!.reference, {...weightedSaleReturnFields(returnProduct,before,qty,returnedCost),'updatedAt':now});
        }
        tx.set(db.collection('stockMovements').doc(), {
          'productId': productId,
          'productName': item['productName'],
          'branchId': branchId,
          'kind': 'sales_return',
          'quantity': qty,
          'balanceAfter': before + qty,
          'referenceId': ret.id,
          'actorId': FirebaseAuth.instance.currentUser!.uid,
          'createdAt': now,
        });
      }

      if (customerSnap != null && customerSnap.exists && due > 0) {
        final beforeCustomer = (customerSnap.data()?['balance'] as num?)?.toDouble() ?? 0;
        final afterCustomer = ((beforeCustomer * 100).round() - (due * 100).round()) / 100;
        tx.update(db.collection('customers').doc(customerId), {'balance': afterCustomer, 'updatedAt': now});
        tx.set(db.collection('accountMovements').doc(), {
          'accountType': 'customers',
          'accountId': customerId,
          'accountName': d['customerName'],
          'kind': 'sales_return',
          'amount': due,
          'balanceBefore': beforeCustomer,
          'balanceAfter': afterCustomer,
          'referenceId': ret.id,
          'createdAt': now,
          'actorId': FirebaseAuth.instance.currentUser!.uid,
        });
      }

      if (cashSnap != null && paid > 0) {
        final beforeCash = (cashSnap.data()?['balance'] as num?)?.toDouble() ?? 0;
        final afterCash = ((beforeCash * 100).round() - (paid * 100).round()) / 100;
        tx.set(db.collection('settings').doc('cash'), {'balance': afterCash, 'updatedAt': now}, SetOptions(merge: true));
        tx.set(db.collection('accountMovements').doc(), {
          'accountType': 'cash',
          'kind': 'sales_return',
          'accountId': customerId,
          'accountName': d['customerName'],
          'amount': paid,
          'delta': -paid,
          'balanceBefore': beforeCash,
          'balanceAfter': afterCash,
          'referenceId': ret.id,
          'reason': cancellingSale ? 'إلغاء فاتورة مبيعات أُنشئت بالخطأ' : 'رد قيمة فاتورة مبيعات',
          'createdAt': now,
          'actorId': FirebaseAuth.instance.currentUser!.uid,
        });
      }

      final balanceAtReturn = (customerSnap?.data()?['balance'] as num?)?.toDouble();
      tx.set(ret, {...d, 'sourceInvoiceId': id,
        'returnType': cancellingSale ? 'cancellation' : 'full',
        'cashRefund': paid, 'debtReduction': due,
        if (balanceAtReturn != null) 'balanceBefore': balanceAtReturn,
        if (balanceAtReturn != null) 'balanceAfter':
          (((balanceAtReturn * 100).round() - (due * 100).round()) / 100),
        if (cancellingSale) 'cancellationReason': cancellationReason,
        if (cancellingSale) 'cancelledReceiptIds': cancelledReceiptIds,
        'actorId': FirebaseAuth.instance.currentUser!.uid, 'createdAt': now});
      tx.update(invoiceRef, {
        'status': cancellingSale ? 'cancelled' : 'returned',
        'returnedAt': now, 'returnId': ret.id,
      });
    } else {
      final supplierRef = db.collection('suppliers').doc('${d['supplierId']}');
      final supplier = await tx.get(supplierRef);
      if (!supplier.exists) throw Exception('حساب المورد غير موجود');
      final oldBalance = (supplier.data()?['balance'] as num?)?.toDouble() ?? 0;
      final refund = returnSettlement(d, sales: false).cash;
      final cashRef = db.collection('settings').doc('cash');
      final cash = await tx.get(cashRef);
      final cashBefore = (cash.data()?['balance'] as num?)?.toDouble() ?? 0;
      final due = returnSettlement(d, sales: false).debt;
      final supplierAfter = ((oldBalance * 100).round() - (due * 100).round()) / 100;
      final cashAfter = ((cashBefore * 100).round() + (refund * 100).round()) / 100;

      final stockSnaps = <String, DocumentSnapshot<Map<String, dynamic>>>{};
      final returnProducts = <String,DocumentSnapshot<Map<String,dynamic>>>{};
      for (final item in items) {
        final productId = '${item['productId']}';
        stockSnaps[productId] = await tx.get(db.collection('stock').doc('main_$productId'));
        returnProducts[productId]=await tx.get(db.collection('products').doc(productId));
      }
      for (final item in items) {
        final productId = '${item['productId']}';
        final qty = (item['quantity'] as num?)?.toInt() ?? 0;
        final before = (stockSnaps[productId]?.data()?['quantity'] as num?)?.toInt() ?? 0;
        if (before < qty) throw Exception('المخزون الرئيسي لا يكفي لإرجاع الصنف: ${item['productName'] ?? ''}');
      }

      final ret = db.collection('purchaseReturns').doc();
      for (final item in items) {
        final productId = '${item['productId']}';
        final qty = (item['quantity'] as num?)?.toInt() ?? 0;
        final stockRef = db.collection('stock').doc('main_$productId');
        final before = (stockSnaps[productId]?.data()?['quantity'] as num?)?.toInt() ?? 0;
        tx.set(stockRef, {'branchId': 'main', 'productId': productId, 'quantity': before - qty}, SetOptions(merge: true));
        final returnProduct=returnProducts[productId]?.data();
        if(returnProduct!=null && usesMovingAverage(returnProduct)) {
          final rawCost=weightedPurchaseReturnUnitCost(sourceReturnItems.where((row)=>'${row['productId']}'==productId));
          tx.update(returnProducts[productId]!.reference,{...weightedPurchaseReturnFields(returnProduct,before,qty,rawCost),'updatedAt':now});
        }
        tx.set(db.collection('stockMovements').doc(), {
          'productId': productId,
          'productName': item['productName'],
          'branchId': 'main',
          'kind': 'purchase_return',
          'quantity': -qty,
          'balanceAfter': before - qty,
          'referenceId': ret.id,
          'actorId': FirebaseAuth.instance.currentUser!.uid,
          'createdAt': now,
        });
      }

      if (refund > 0) {
        tx.set(cashRef, {'balance': cashAfter, 'updatedAt': now}, SetOptions(merge: true));
        tx.set(db.collection('accountMovements').doc(), {'accountType': 'cash', 'kind': 'purchase_return', 'amount': refund, 'delta': refund, 'balanceBefore': cashBefore, 'balanceAfter': cashAfter, 'accountId': d['supplierId'], 'accountName': d['supplierName'], 'referenceId': ret.id, 'reason': 'استرداد نقدية مرتجع مشتريات', 'actorId': FirebaseAuth.instance.currentUser!.uid, 'createdAt': now});
      }
      tx.update(supplierRef, {'balance': supplierAfter, 'updatedAt': now});
      tx.set(ret, {...d, 'sourceInvoiceId': id, 'returnType': cancellingPurchase ? 'cancellation' : 'full',
        if (cancellingPurchase) 'cancellationReason': cancellationReason,
        'cashRefund': refund, 'debtReduction': due,
        'balanceBefore': oldBalance, 'balanceAfter': supplierAfter,
        'actorId': FirebaseAuth.instance.currentUser!.uid, 'createdAt': now});
      tx.set(db.collection('accountMovements').doc(), {
        'accountType': 'suppliers',
        'accountId': d['supplierId'],
        'accountName': d['supplierName'],
        'kind': 'purchase_return',
        'amount': due,
        'balanceBefore': oldBalance,
        'balanceAfter': supplierAfter,
        'referenceId': ret.id,
        'createdAt': now,
        'actorId': FirebaseAuth.instance.currentUser!.uid,
      });
      tx.update(invoiceRef, {'status': cancellingPurchase ? 'cancelled' : 'returned',
        'returnedAt': now, 'returnId': ret.id});
    }
  });
}


// Presentation-only: invoice serials are optional; no inventory data is changed.
String vibProductMovementPartyLabel({
  required bool purchasing,
  required String party,
  required String invoiceNumber,
  required bool showInvoiceNumber,
}) {
  final counterpart = '${purchasing ? 'المورد' : 'العميل'}: $party';
  if (!showInvoiceNumber || invoiceNumber.trim().isEmpty) return counterpart;
  return '$counterpart\nفاتورة: $invoiceNumber';
}

class ItemMovementReport extends StatefulWidget {
  const ItemMovementReport({super.key});
  @override State<ItemMovementReport> createState() => _ItemMovementReportState();
}

class _ItemMovementReportState extends State<ItemMovementReport> {
  String? productId, branchId='main';
  DateTimeRange? range;
  bool showMovementInvoiceNumbers = false;
  bool showMovementFilters = false;

  Future<Map<String,String>> _movementCounterparties(
      List<QueryDocumentSnapshot<Map<String,dynamic>>> rows) async {
    final labels = <String,String>{};
    final invoiceCache = <String,Map<String,dynamic>?>{};
    for (final row in rows) {
      final data = row.data();
      final kind = (data['kind'] ?? '').toString();
      final invoiceId = (data['referenceId'] ?? '').toString();
      final collection = kind == 'sale' || kind == 'saleCorrection' ||
              kind == 'correction_sale' || kind == 'correction_return'
          ? 'sales'
          : kind == 'purchase' || kind == 'purchaseCorrection'
              ? 'purchases'
              : kind == 'sales_return' ? 'salesReturns'
              : kind == 'purchase_return' ? 'purchaseReturns' : null;
      if (collection == null || invoiceId.isEmpty) {
        labels[row.id] = _movementFallbackParty(data);
        continue;
      }
      try {
        final key = '$collection/$invoiceId';
        if (!invoiceCache.containsKey(key)) {
          invoiceCache[key] = (await db.collection(collection).doc(invoiceId)
              .get(const GetOptions(source: Source.server))).data();
        }
        final invoice = invoiceCache[key];
        if (invoice == null) {
          labels[row.id] = 'الفاتورة الأصلية غير متاحة';
          continue;
        }
        final purchasing = collection == 'purchases' ||
            collection == 'purchaseReturns';
        final party = (invoice[purchasing ? 'supplierName' : 'customerName'] ??
            'غير مسجل').toString();
        final invoiceType = purchasing ? 'purchases' : 'sales';
        final originalId = (invoice['sourceInvoiceId'] ?? invoiceId).toString();
        labels[row.id] = vibProductMovementPartyLabel(
          purchasing: purchasing,
          party: party,
          invoiceNumber: vibReadableProductInvoiceNumber(
            invoiceType, originalId, invoice),
          showInvoiceNumber: showMovementInvoiceNumbers,
        );
      } catch (_) {
        labels[row.id] = 'تعذر قراءة الفاتورة الأصلية';
      }
    }
    return labels;
  }

  String _movementFallbackParty(Map<String, dynamic> data) {
    final kind = '${data['kind'] ?? ''}';
    if (kind == 'transfer_in') return 'تحويل وارد من المخزون';
    if (kind == 'transfer_out') return 'تحويل إلى فرع';
    if (kind == 'adjustment') {
      final reason = '${data['reason'] ?? ''}'.trim();
      return reason.isEmpty ? 'تسوية مخزون' : 'سبب التسوية: $reason';
    }
    return '';
  }

  Future<void> _chooseMovementProduct(
      List<QueryDocumentSnapshot<Map<String, dynamic>>> products) async {
    final options = <VibMovementProductChoice>[
      for (final product in products)
        (
          id: product.id,
          name: (product.data()['name'] ?? product.id).toString(),
          code: (product.data()['code'] ?? product.data()['sku'] ??
              product.data()['barcode'] ?? product.id).toString(),
        ),
    ];
    final Query<Map<String, dynamic>> stockQuery = branchId == null
        ? db.collection('stock')
        : db.collection('stock').where('branchId', isEqualTo: branchId);
    final selected = await showVibMovementProductPicker(context, options,
      stockStream: stockQuery.snapshots(includeMetadataChanges: true));
    if (selected != null && mounted) setState(() => productId = selected);
  }

  // Both buttons export the exact same stock movement report and date range.
  // This is read-only; sending never creates an invoice or changes stock.
  Future<Uint8List> _createMovementReportPdf(
      String productName,String productCode,
      List<QueryDocumentSnapshot<Map<String,dynamic>>> rows,
      Map<String,String> parties,ProductPeriodTotals total) async {
    final font=pw.Font.ttf(await rootBundle.load('assets/fonts/DejaVuSans.ttf'));
    return createProductTracePdf(productName,
      rows.map((r)=><String,dynamic>{...r.data(),'id':r.id}).toList(),
      parties,total,font,range:range,productCode:productCode);
  }

  Future<void> _printMovementReport(BuildContext context,String productName,String productCode,List<QueryDocumentSnapshot<Map<String,dynamic>>> rows,
      Map<String,String> parties,ProductPeriodTotals total) async {
    try {
      final bytes=await _createMovementReportPdf(productName,productCode,rows,parties,total);
      await Printing.layoutPdf(name:'VIB-PRODUCT-MOVEMENT.pdf',onLayout:(_)async=>bytes);
    }catch(e){if(context.mounted)await showInvoiceSaveProblem(context,'تعذر طباعة حركة المنتج: $e');}
  }

  Future<void> _shareMovementReportWhatsApp(
      BuildContext context,String productName,String productCode,
      List<QueryDocumentSnapshot<Map<String,dynamic>>> rows,
      Map<String,String> parties,ProductPeriodTotals total) async {
    try {
      final bytes=await _createMovementReportPdf(productName,productCode,rows,parties,total);
      // Native share sheet: select WhatsApp / WhatsApp Business and recipient.
      await Printing.sharePdf(
        bytes:bytes,
        filename:'VIB-PRODUCT-MOVEMENT.pdf',
      );
    }catch(e){
      if(context.mounted)await showInvoiceSaveProblem(
        context,'تعذر مشاركة تقرير حركة الصنف PDF: $e');
    }
  }

  Widget _ledgerCell(String value,double width,{bool heading=false,Color? tint,bool bold=false}) =>
    Container(width:width,constraints:const BoxConstraints(minHeight:40),
      padding:const EdgeInsets.symmetric(horizontal:4,vertical:8),
      alignment:Alignment.center,
      decoration:BoxDecoration(
        color:tint,border:Border.all(color:heading?const Color(0xFF302510):const Color(0xFFBAA57C),width:.5)),
      child:Text(value,textAlign:TextAlign.center,maxLines:3,
        overflow:TextOverflow.ellipsis,
        style:TextStyle(color:heading?Colors.white:Colors.black,
          fontSize:heading?12:11,fontWeight:heading||bold?FontWeight.bold:FontWeight.w700)));
  Widget _ledgerTableRow({required String date,required String incoming,
      required String outgoing,required String balance,required String description,
      bool heading=false,bool opening=false,bool alternate=false}) {
    final base=heading?const Color(0xFF302510):alternate?const Color(0xFFFFF9EB):Colors.white;
    // Keep all five columns visible on a phone; don't bury half the report
    // behind horizontal scrolling. The description stays wider than numbers.
    return LayoutBuilder(builder:(context,constraints) {
      final width=constraints.maxWidth;
      final dateWidth=(width*.225).clamp(68.0,104.0);
      final movementWidth=(width*.125).clamp(36.0,64.0);
      final balanceWidth=(width*.14).clamp(42.0,70.0);
      final descriptionWidth=width-dateWidth-movementWidth*2-balanceWidth;
      return Row(textDirection:TextDirection.rtl,children:[
        _ledgerCell(date,dateWidth,heading:heading,tint:base),
        _ledgerCell(incoming,movementWidth,heading:heading,
          tint:heading?base:incoming.isNotEmpty?const Color(0xFFFFF0CF):base),
        _ledgerCell(outgoing,movementWidth,heading:heading,
          tint:heading?base:outgoing.isNotEmpty?const Color(0xFFFFE2D5):base),
        _ledgerCell(balance,balanceWidth,heading:heading,tint:base,bold:true),
        _ledgerCell(description,descriptionWidth,heading:heading,tint:base,bold:opening),
      ]);
    });
  }

  @override
  Widget build(BuildContext context) => Column(children: [
    FutureBuilder<List<QuerySnapshot<Map<String, dynamic>>>>(
      future: Future.wait([db.collection('products').get(), db.collection('branches').get()]),
      builder: (context, snap) {
        if (snap.hasError) {
          return Padding(
            padding: const EdgeInsets.all(12),
            child: Text('تعذر تحميل المنتجات أو الفروع: ${snap.error}', style: const TextStyle(color: homeGold,fontWeight:FontWeight.w700)),
          );
        }
        if (!snap.hasData) return const LinearProgressIndicator();
        final products = snap.data![0].docs.where((d) => d.data()['active'] != false).toList();
        final branches = snap.data![1].docs;
        return Padding(
          padding: const EdgeInsets.fromLTRB(8, 8, 8, 4),
          child: Column(children: [
            Builder(builder: (context) {
              final selected = products.where((d) => d.id == productId).toList();
              final selectedName = selected.isEmpty
                  ? 'اضغط للبحث واختيار المنتج'
                  : (selected.first.data()['name']?.toString() ?? '');
              return InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: products.isEmpty ? null : () => _chooseMovementProduct(products),
                child: InputDecorator(
                  decoration: _vibInvoiceInput('اختر المنتج', icon: Icons.inventory_2_outlined)
                      .copyWith(suffixIcon: const Icon(Icons.search, color: vibNeonBlue)),
                  child: Text(selectedName, textAlign: TextAlign.right, maxLines: 2, overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: selected.isEmpty ? Colors.white : homeGold, fontSize: 16, fontWeight: FontWeight.w700)),
                ),
              );
            }),
            const SizedBox(height: 4),
            Row(children:[
              Expanded(child: OutlinedButton.icon(
                style:OutlinedButton.styleFrom(
                  visualDensity:VisualDensity.compact,
                  minimumSize:const Size(0,32),
                  padding:const EdgeInsets.symmetric(horizontal:6)),
                icon:Icon(showMovementFilters ? Icons.expand_less : Icons.tune,size:17),
                label:Text(showMovementFilters ? 'إخفاء خيارات التاريخ والفرع' : 'التاريخ والفرع',
                  style:const TextStyle(fontSize:12,fontWeight:FontWeight.w700),maxLines:1,overflow:TextOverflow.ellipsis),
                onPressed:()=>setState(()=>showMovementFilters=!showMovementFilters))),
              const SizedBox(width:4),
              const Text('رقم الفاتورة',style:TextStyle(fontSize:12,fontWeight:FontWeight.w700)),
              Checkbox(
                key: const ValueKey('product-ledger-optional-invoice-number'),
                value:showMovementInvoiceNumbers,
                visualDensity:VisualDensity.compact,
                onChanged:(checked)=>setState(
                  ()=>showMovementInvoiceNumbers=checked??false)),
            ]),
            if (!showMovementFilters) Padding(
              padding:const EdgeInsets.only(bottom:2),
              child:Text(
                range==null ? 'كل الحركات' :
                  '${DateFormat('dd/MM/yyyy').format(range!.start)} - ${DateFormat('dd/MM/yyyy').format(range!.end)}',
                style:const TextStyle(fontSize:10,color:Colors.white,fontWeight:FontWeight.w700))),
            if (showMovementFilters) ...[
              DropdownButtonFormField<String>(
                initialValue:branchId,
                isExpanded:true,
                decoration:_vibInvoiceInput('الفرع'),
                items:[
                  const DropdownMenuItem<String>(value:null,child:Text('كل الفروع')),
                  const DropdownMenuItem(value:'main',child:Text('المخزون الرئيسي')),
                  ...branches.where((d)=>d.id!='main').map((d)=>
                    DropdownMenuItem(value:d.id,
                      child:Text('${d.data()['name']}',overflow:TextOverflow.ellipsis))),
                ],
                onChanged:(v)=>setState(()=>branchId=v)),
              MovementPeriodControls(
                from:range?.start??DateTime(DateTime.now().year,DateTime.now().month,1),
                to:range?.end??DateTime.now(),enabled:true,
                onConfirm:(a,b)=>setState(()=>range=DateTimeRange(start:a,end:b))),
              Row(children:[
                Expanded(child:TextButton(
                  onPressed:()=>setState(()=>range=null),
                  child:const Text('عرض كل الحركات'))),
                Expanded(child:TextButton.icon(
                  onPressed:products.isEmpty ? null : (){
                    if(productId==null){_chooseMovementProduct(products);}
                    else {setState((){});}
                  },
                  icon:const Icon(Icons.refresh,size:16),
                  label:const Text('تحديث التقرير'))),
              ]),
            ],
          ]),
        );
      },
    ),
    Expanded(
      child: productId == null
          ? const Center(child: Text('اختر المنتج لعرض تاريخه كامل'))
          : StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
              stream: db.collection('stockMovements').where('productId', isEqualTo: productId).snapshots(includeMetadataChanges:true),
              builder: (context, snap) {
                if (snap.hasError) {
                  return Center(child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text('تعذر تحميل حركة المنتج: ${snap.error}', textAlign: TextAlign.center, style: const TextStyle(color: homeGold,fontWeight:FontWeight.w700)),
                  ));
                }
                if (!snap.hasData) return const Center(child: CircularProgressIndicator());

                final rows = snap.data!.docs.where((d) {
                  final x = d.data();
                  if (!visibleAfterReset(x)) return false;
                  final date = (x['createdAt'] as Timestamp?)?.toDate();
                  return (branchId == null || x['branchId'] == branchId) &&
                      (range == null || (date != null && !date.isBefore(movementReportBoundary(range!.start)) && date.isBefore(movementReportBoundary(range!.end,next:true))));
                }).toList()
                  ..sort((a, b) => ((a.data()['createdAt'] as Timestamp?)?.millisecondsSinceEpoch ?? 0)
                      .compareTo((b.data()['createdAt'] as Timestamp?)?.millisecondsSinceEpoch ?? 0));

                final incoming = rows.fold<num>(0, (sum, d) => sum + (((d.data()['quantity'] as num?) ?? 0).clamp(0, 999999999)));
                final outgoing = rows.fold<num>(0, (sum, d) => sum + ((-((d.data()['quantity'] as num?) ?? 0)).clamp(0, 999999999)));

                return FutureBuilder<List<dynamic>>(
                  future: Future.wait([
                    _movementCounterparties(rows),
                    branchId == null
                        ? db.collection('stock').where('productId', isEqualTo: productId).get(const GetOptions(source:Source.server))
                        : db.collection('stock').doc('${branchId}_$productId').get(const GetOptions(source:Source.server)),
                    db.collection('products').doc(productId).get(),
                  ]),
                  builder: (context, details) {
                    if(details.hasError)return Center(child:Text('تعذر تأكيد رصيد المنتج: ${details.error}'));
                    if (!details.hasData) return const Center(child: CircularProgressIndicator());

                    final parties = details.data![0] as Map<String, String>;
                    int currentQty = 0;
                    final stockResult = details.data![1];
                    if (stockResult is QuerySnapshot<Map<String, dynamic>>) {
                      currentQty = stockResult.docs.fold<int>(0, (sum, d) => sum + ((d.data()['quantity'] as num?)?.toInt() ?? 0));
                    } else if (stockResult is DocumentSnapshot<Map<String, dynamic>>) {
                      currentQty = (stockResult.data()?['quantity'] as num?)?.toInt() ?? 0;
                    }

                    final productSnap = details.data![2] as DocumentSnapshot<Map<String, dynamic>>;
                    final productName = '${productSnap.data()?['name'] ?? 'المنتج'}';

                    final ProductPeriodTotals totals;
                    try {totals=summarizeProductPeriod(snap.data!.docs.where((d)=>visibleAfterReset(d.data()) && (branchId==null || d.data()['branchId']==branchId)).map((d)=>d.data()).toList(),currentQty,range);}on StateError catch(e){return Center(child:Text('${e.message}'));}
                    final productCode=(productSnap.data()?['code'] ??
                      productSnap.data()?['sku'] ?? productSnap.data()?['barcode'] ?? productSnap.id).toString();
                    final List<VibProductLedgerLine> ledger;
                    try {
                      ledger=buildVibProductLedger(
                        rows.map((r)=><String,dynamic>{...r.data(),'id':r.id}).toList(),
                        parties,totals.opening);
                    } on StateError catch(e) {
                      return Center(child:Text(e.message.toString()));
                    }
                    return Column(children: [
                      Padding(
                        padding:const EdgeInsets.symmetric(horizontal:8,vertical:2),
                        child:_vibInvoicePanel(
                          padding:const EdgeInsets.symmetric(horizontal:8,vertical:4),
                          child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
                            Row(children:[
                              Expanded(child:Text(productName,
                                style:const TextStyle(fontSize:13,fontWeight:FontWeight.bold),
                                maxLines:1,overflow:TextOverflow.ellipsis)),
                              OutlinedButton.icon(
                                style:OutlinedButton.styleFrom(
                                  visualDensity:VisualDensity.compact,
                                  minimumSize:const Size(0,30),
                                  padding:const EdgeInsets.symmetric(horizontal:8)),
                                onPressed:snap.data!.metadata.isFromCache ||
                                    snap.data!.metadata.hasPendingWrites
                                  ? null :()=>_printMovementReport(
                                    context,productName,productCode,rows,parties,totals),
                                icon:const Icon(Icons.picture_as_pdf,size:16),
                                label:const Text('PDF',style:TextStyle(fontSize:12,fontWeight:FontWeight.w700))),
                              const SizedBox(width:4),
                              Tooltip(
                                message:'إرسال تقرير حركة الصنف PDF على واتساب',
                                child:OutlinedButton.icon(
                                  key:const ValueKey('product-ledger-share-whatsapp-pdf'),
                                  style:OutlinedButton.styleFrom(
                                    visualDensity:VisualDensity.compact,
                                    minimumSize:const Size(0,30),
                                    padding:const EdgeInsets.symmetric(horizontal:6)),
                                  onPressed:snap.data!.metadata.isFromCache ||
                                      snap.data!.metadata.hasPendingWrites
                                    ? null :()=>_shareMovementReportWhatsApp(
                                      context,productName,productCode,rows,parties,totals),
                                  icon:const Icon(Icons.chat,size:16,color:homeGold),
                                  label:const Text('واتساب PDF',
                                    style:TextStyle(fontSize:11,fontWeight:FontWeight.w700)),
                                ),
                              ),
                            ]),
                            Text('كود: $productCode • الحركات: ${ledger.length}',
                              style:const TextStyle(fontSize:10,color:homeGold,fontWeight:FontWeight.w700),
                              maxLines:1,overflow:TextOverflow.ellipsis),
                            Text('وارد: ${totals.incoming}  •  صادر: ${totals.outgoing}  •  آخر الرصيد: ${totals.closing}',
                              style:const TextStyle(fontSize:11,fontWeight:FontWeight.w700),
                              maxLines:1,overflow:TextOverflow.ellipsis),
                            Text('أول المدة: ${totals.opening} • الموجود الآن: $currentQty',
                              style:const TextStyle(fontSize:10,fontWeight:FontWeight.w700),
                              maxLines:1,overflow:TextOverflow.ellipsis),
                            if(totals.gap!=0) Text(
                              'تنبيه: فرق جرد ${totals.gap} بين الموجود وآخر الحركات',
                              style:const TextStyle(fontSize:10,color:homeGold,fontWeight:FontWeight.w700)),
                          ]),
                        ),
                      ),
                      Expanded(child:ListView.builder(
                          key:const ValueKey('product-ledger-all-movements'),
                          itemCount:ledger.length+2,
                          itemBuilder:(context,index) {
                            if(index==0) return _ledgerTableRow(
                              date:'التاريخ',incoming:'وارد',outgoing:'صادر',
                              balance:'الرصيد',description:'البيان',heading:true);
                            if(index==1) return _ledgerTableRow(
                              date:range==null?'بداية السجل':
                                DateFormat('yyyy/MM/dd').format(range!.start),
                              incoming:'',outgoing:'',balance:'${totals.opening}',
                              description:'رصيد أول المدة',opening:true,alternate:true);
                            final line=ledger[index-2];
                            return _ledgerTableRow(
                              date:DateFormat('yyyy/MM/dd').format(line.date),
                              incoming:line.incoming==0?'':'${line.incoming}',
                              outgoing:line.outgoing==0?'':'${line.outgoing}',
                              balance:'${line.balance}',description:line.description,
                              alternate:index.isOdd);
                          },
                        )),
                    ]);
                  },
                );
              },
            ),
    ),
  ]);
}


class InvoiceCustomerChoiceRow extends StatelessWidget {
  final String name;
  final num balance;
  final VoidCallback onTap;
  const InvoiceCustomerChoiceRow({super.key, required this.name,
    required this.balance, required this.onTap});

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
      child: Row(textDirection: TextDirection.rtl, children: [
        CircleAvatar(radius:16,backgroundColor:vibBlue.withValues(alpha:.14),child:const Icon(Icons.person_outline,color:vibBlue,size:19)),
        const SizedBox(width: 8),
        Expanded(child: Text(name, textDirection: TextDirection.rtl,
          textAlign:TextAlign.right,style:TextStyle(color:staffApp ? homeGold : null,fontWeight:FontWeight.w700))),
        const SizedBox(width: 8),
        Text('${balance.toStringAsFixed(2)} ج.م', textDirection: TextDirection.rtl,
          style:TextStyle(color:staffApp ? homeGold : homeGold,fontWeight:FontWeight.bold)),
      ]),
    ),
  );
}

double invoiceCustomerChoicesHeight(BuildContext context) =>
  (MediaQuery.sizeOf(context).height - MediaQuery.viewInsetsOf(context).bottom - 240)
    .clamp(100.0, 360.0).toDouble();

Future<String?> selectRegisteredCustomer(BuildContext context) async {
  String query = '';
  return showDialog<String>(context: context, builder: (dialog) => StatefulBuilder(
    builder: (dialog, update) => AlertDialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      contentPadding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      title: const Text('اختيار عميل مسجل'),
      content: SizedBox(width: 500, height: invoiceCustomerChoicesHeight(dialog), child: Column(children: [
        TextField(autofocus: true, decoration: const InputDecoration(labelText: 'بحث بالاسم أو رقم الهاتف', prefixIcon: Icon(Icons.search)),
          onChanged: (value) => update(() => query = value.trim().toLowerCase())),
        Expanded(child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: db.collection('customers').snapshots(),
          builder: (context, snapshot) {
            if (snapshot.hasError) return const Center(child: Text('تعذر تحميل العملاء؛ راجع صلاحيات الحساب'));
            if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
            final rows = snapshot.data!.docs.where((d) => d.data()['active'] != false &&
              '${d.data()['name'] ?? ''} ${d.data()['phone'] ?? ''}'.toLowerCase().contains(query)).toList()
              ..sort((a, b) => '${a.data()['name']}'.compareTo('${b.data()['name']}'));
            if (rows.isEmpty) return const Center(child: Text('لا يوجد عملاء مطابقون'));
            return ListView.builder(itemCount: rows.length, itemBuilder: (context, index) {
              final row = rows[index];
              return InvoiceCustomerChoiceRow(
                name: '${row.data()['name'] ?? ''}', balance: (row.data()['balance'] as num?) ?? 0,
                onTap: () => Navigator.pop(dialog, row.id));
            });
          },
        )),
      ])),
      actions: [TextButton(onPressed: () => Navigator.pop(dialog), child: const Text('إلغاء'))],
    ),
  ));
}

Future<String?> selectSaleProduct(BuildContext context, List<QueryDocumentSnapshot<Map<String, dynamic>>> products, Set<String> added) =>
  showInvoiceProductChoices(context,saleScreen:true,
    products:[for(final p in products) (id:p.id,name:'${p.data()['name'] ?? ''}')],
    excluded:added,productCodes:{for(final p in products) p.id:catalogProductCodes(p.data())},
    unitCosts:{for(final p in products) p.id:p.data()['purchasePrice'] as num?},
    stockStreamFor:invoiceMainStock,
  );

class StaffCustomers extends StatefulWidget {
  final bool canViewBalance,canViewStatement,canAddCustomer;
  const StaffCustomers({super.key,this.canViewBalance=true,this.canViewStatement=false,this.canAddCustomer=false});
  @override
  State<StaffCustomers> createState() => _StaffCustomersState();
}
class _StaffCustomersState extends State<StaffCustomers> {
  String query = '';
  Future<void> addCustomer() async {
    final created = await createInvoiceParty(context, 'customers', false);
    if (created != null && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تم إضافة العميل')));
    }
  }
  @override
  Widget build(BuildContext context) => Column(children: [
    if (!widget.canViewBalance) const Padding(
      padding:EdgeInsets.symmetric(horizontal:12,vertical:5),
      child:Text('أرصدة حسابات العملاء مخفية بصلاحيات المدير لهذا الموظف. تفعيلها من صلاحيات الموظف عند المدير.',
        style:TextStyle(color:homeGold,fontSize:12,fontWeight:FontWeight.w700))),
    if (widget.canAddCustomer) Padding(padding: const EdgeInsets.fromLTRB(12, 12, 12, 0), child: SizedBox(width: double.infinity,
      child: FilledButton.icon(onPressed: addCustomer, icon: const Icon(Icons.person_add), label: const Text('إضافة عميل جديد')))),
    Padding(padding: const EdgeInsets.all(12), child: TextField(decoration: const InputDecoration(labelText: 'بحث عن عميل بالاسم أو الهاتف', prefixIcon: Icon(Icons.search)),
      onChanged: (value) => setState(() => query = value.trim().toLowerCase()))),
    Expanded(child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(stream: db.collection('customers').snapshots(), builder: (context, snapshot) {
      if (snapshot.hasError) return const Center(child: Text('تعذر تحميل العملاء'));
      if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
      final rows = snapshot.data!.docs.where((d) => d.data()['active'] != false && '${d.data()['name'] ?? ''} ${d.data()['phone'] ?? ''}'.toLowerCase().contains(query)).toList();
      if (rows.isEmpty) return const Center(child: Text('لا يوجد عملاء مطابقون'));
      return ListView.builder(itemCount: rows.length, itemBuilder: (context, index) {
        final data = rows[index].data();
        final balance=(data['balance'] as num?) ?? 0;
        return ListTile(leading:CircleAvatar(backgroundColor:vibBlue.withValues(alpha:.14),child:const Icon(Icons.person_outline,color:vibBlue)),
          title: Text('${data['name'] ?? ''}',style:const TextStyle(color:homeGold,fontWeight:FontWeight.bold)),
          trailing: Wrap(crossAxisAlignment:WrapCrossAlignment.center,children:[
            if(widget.canViewBalance)Text('${balance.toStringAsFixed(2)} ج.م',style:const TextStyle(color:homeGold,fontWeight:FontWeight.bold)),
            if(widget.canViewStatement)IconButton(tooltip:'كشف حساب من تاريخ إلى تاريخ',icon:const Icon(Icons.summarize_outlined),
              onPressed:()=>openVibReport(context,'كشف حساب العميل ${data['name'] ?? ''}',
                AccountStatementPage(collection:'customers',id:rows[index].id))),
          ]));
      });
    })),
  ]);
}

void openStaffChat(BuildContext context, {required bool owner, String initialDraft = ''}) {
  final uid = FirebaseAuth.instance.currentUser!.uid;
  Navigator.push(context, MaterialPageRoute(builder: (_) => Directionality(
    textDirection: TextDirection.rtl,
    child: owner ? const StaffChatInbox() : VibStaffAccessGate(uid:uid,section:'staff.chat',child:StaffChatPage(employeeId: uid, owner: false, title: 'محادثة المدير', initialDraft: initialDraft)),
  )));
}

class ChatShortcut extends StatelessWidget {
  final bool owner;
  final bool showLabel;
  final String initialDraft;
  const ChatShortcut({super.key, required this.owner, this.showLabel = false, this.initialDraft = ''});
  @override
  Widget build(BuildContext context) {
    final uid = FirebaseAuth.instance.currentUser!.uid;
    Widget button(bool unread) {
      final icon = Stack(clipBehavior:Clip.none,children:[
        const Icon(Icons.chat_bubble_outline,color:gold),
        if(unread)const Positioned(top:-7,right:-8,child:Icon(Icons.notifications_active,size:16,color:homeGold)),
      ]);
      return showLabel
          ? TextButton.icon(onPressed: () => openStaffChat(context, owner: owner, initialDraft: initialDraft), icon: icon,
              label: Text(owner ? 'محادثات الموظفين' : 'محادثة المدير'))
          : IconButton(tooltip: owner ? 'محادثات الموظفين' : 'محادثة المدير', icon: icon,
              onPressed: () => openStaffChat(context, owner: owner));
    }
    bool unread(Map<String, dynamic>? data) {
      if (data == null || data['lastSenderRole'] == (owner ? 'owner' : 'employee')) return false;
      final sent = data['lastMessageAt'] as Timestamp?;
      final seen = data[owner ? 'ownerReadAt' : 'employeeReadAt'] as Timestamp?;
      return sent != null && (seen == null || sent.compareTo(seen) > 0);
    }
    if (owner) return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(stream: db.collection('staffChats').snapshots(),
      builder: (context, snapshot) => button(snapshot.data?.docs.any((d) => unread(d.data())) ?? false));
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(stream: db.collection('staffChats').doc(uid).snapshots(),
      builder: (context, snapshot) => button(unread(snapshot.data?.data())));
  }
}

class StaffChatInbox extends StatelessWidget {
  const StaffChatInbox({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('محادثات الموظفين'),actions:const [ChatAlertsButton()]),
    body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(stream: db.collection('users').where('role', isEqualTo: 'employee').snapshots(),
      builder: (context, employees) {
        if (employees.hasError) return const Center(child: Text('تعذر تحميل الموظفين'));
        if (!employees.hasData) return const Center(child: CircularProgressIndicator());
        return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(stream: db.collection('staffChats').snapshots(), builder: (context, chats) {
          if (chats.hasError) return const Center(child: Text('تعذر تحميل المحادثات؛ راجع صلاحيات المحادثة'));
          if (!chats.hasData) return const Center(child: CircularProgressIndicator());
          final threads = {for (final d in chats.data!.docs) d.id: d.data()};
          final rows = employees.data!.docs.where((d) => d.data()['active'] == true).toList()
            ..sort((a, b) => ((threads[b.id]?['lastMessageAt'] as Timestamp?)?.millisecondsSinceEpoch ?? 0)
              .compareTo((threads[a.id]?['lastMessageAt'] as Timestamp?)?.millisecondsSinceEpoch ?? 0));
          if (rows.isEmpty) return const Center(child: Text('لا يوجد موظفون مفعلون بعد'));
          return ListView.builder(itemCount: rows.length, itemBuilder: (context, index) {
            final employee = rows[index], thread = threads[employee.id];
            final sent = thread?['lastMessageAt'] as Timestamp?, seen = thread?['ownerReadAt'] as Timestamp?;
            final unread = thread?['lastSenderRole'] == 'employee' && sent != null && (seen == null || sent.compareTo(seen) > 0);
            final name = '${employee.data()['name'] ?? employee.data()['phone'] ?? employee.id}';
            final phone='${employee.data()['phone']??''}'.trim();
            return Card(child: ListTile(
              leading: Stack(clipBehavior:Clip.none,children:[
                CircleAvatar(backgroundColor:vibBlue.withValues(alpha:.14),child:const Icon(Icons.person_outline,color:vibBlue)),
                if(unread)const Positioned(top:-7,right:-8,child:Icon(Icons.notifications_active,size:16,color:homeGold)),
              ]),
              title: Text(name), subtitle: Text('${thread?['lastText'] ?? 'ابدأ محادثة مع الموظف'}', maxLines: 2, overflow: TextOverflow.ellipsis),
              trailing: Row(mainAxisSize:MainAxisSize.min,children:[
                IconButton(tooltip:'اتصال بالموظف',icon:const Icon(Icons.call,color:vibBlue),onPressed:()=>callStaffEmployee(context,phone)),
                const Icon(Icons.chevron_left),
              ]),
              onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => Directionality(textDirection: TextDirection.rtl,
                child: StaffChatPage(employeeId: employee.id, owner: true, title: name)))),
            ));
          });
        });
      },
    ),
  );
}

Future<void> callStaffEmployee(BuildContext context,String phone) async {
  final cleaned=phone.replaceAll(RegExp(r'[^0-9+]'),'');
  if(cleaned.isEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('رقم الهاتف غير مسجل لهذا الموظف')));
    return;
  }
  final uri=Uri(scheme:'tel',path:cleaned);
  try {
    if(!await launchUrl(uri,mode:LaunchMode.externalApplication) && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('تعذر فتح تطبيق الاتصال')));
    }
  } catch(e) {
    if(context.mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('تعذر بدء الاتصال: $e')));
  }
}

String chatProblem(Object? error) {
  if (error is FirebaseException) {
    if (error.code == 'permission-denied') return 'Firebase رفض صلاحيات المحادثة (permission-denied). يلزم نشر قواعد المحادثة والتأكد من تفعيل الحساب.';
    if (error.code == 'unavailable') return 'خدمة المحادثة غير متاحة حاليًا؛ راجع الإنترنت وحاول مرة أخرى (unavailable).';
    if (error.code == 'unauthenticated') return 'جلسة الدخول انتهت؛ سجّل الدخول مرة أخرى (unauthenticated).';
    return 'تعذر الاتصال بالمحادثة: ${error.code}';
  }
  return 'تعذر إكمال المحادثة: $error';
}

class ChatVoicePlayer extends StatefulWidget {
  final String encoded;
  final int seconds;
  const ChatVoicePlayer({super.key,required this.encoded,required this.seconds});
  @override State<ChatVoicePlayer> createState() => _ChatVoicePlayerState();
}
class _ChatVoicePlayerState extends State<ChatVoicePlayer> {
  AudioPlayer? player;
  File? audioFile;
  StreamSubscription<void>? completed;
  bool playing = false, busy = false;
  @override void dispose() { completed?.cancel(); player?.dispose(); final file = audioFile; if(file != null) file.exists().then((exists) { if(exists) file.delete(); }); super.dispose(); }
  Future<void> toggle() async {
    if (busy) return;
    setState(() => busy = true);
    try {
      if (playing) { await player!.pause(); if(mounted) setState(() => playing = false); }
      else {
        if (player == null) {
          player = AudioPlayer();
          completed = player!.onPlayerComplete.listen((_) { if(mounted) setState(() => playing = false); });
          final dir = await getTemporaryDirectory();
          audioFile = File('${dir.path}/vib-play-${DateTime.now().microsecondsSinceEpoch}.m4a');
          await audioFile!.writeAsBytes(base64Decode(widget.encoded));
        }
        await player!.play(DeviceFileSource(audioFile!.path));
        if(mounted) setState(() => playing = true);
      }
    } catch(e) { if(mounted) await showInvoiceSaveProblem(context,'تعذر تشغيل الصوت: $e',title:'تشغيل الصوت',button:'تمام'); }
    finally { if(mounted) setState(() => busy = false); }
  }
  @override Widget build(BuildContext context) => Row(mainAxisSize:MainAxisSize.min,children:[
    IconButton(tooltip:playing ? 'إيقاف الصوت' : 'تشغيل الرسالة الصوتية',onPressed:busy ? null : toggle,icon:Icon(playing ? Icons.pause_circle : Icons.play_circle,color:gold)),
    Flexible(child:Text('رسالة صوتية • ${widget.seconds} ثانية')),
  ]);
}

class StaffChatPage extends StatefulWidget {
  final String employeeId, title, initialDraft;
  final bool owner;
  const StaffChatPage({super.key, required this.employeeId, required this.owner, required this.title, this.initialDraft = ''});
  @override
  State<StaffChatPage> createState() => _StaffChatPageState();
}
class _StaffChatPageState extends State<StaffChatPage> with WidgetsBindingObserver {
  AudioRecorder? recorder;
  Timer? recordingTimer;
  bool recording = false, recordingBusy = false;
  int recordingSeconds = 0;
  String? audioDraft;
  int audioSeconds = 0;

  Future<void> toggleRecording() async {
    if (sending || recordingBusy) return;
    setState(() => recordingBusy = true);
    try {
      if (recording) {
        recordingTimer?.cancel();
        final path = await recorder!.stop();
        final duration = recordingSeconds.clamp(1,60).toInt();
        if (path == null) throw StateError('لم يتم تسجيل الصوت');
        final file = File(path), bytes = await File(path).readAsBytes();
        await file.delete();
        if (bytes.isEmpty || bytes.length > 600000) throw StateError('حجم التسجيل غير مناسب؛ سجل مرة أخرى');
        if (mounted) setState(() { recording = false; audioDraft = base64Encode(bytes); audioSeconds = duration; });
      } else {
        recorder ??= AudioRecorder();
        if (!await recorder!.hasPermission()) throw StateError('اسمح للتطبيق باستخدام الميكروفون من إعدادات الهاتف');
        final dir = await getTemporaryDirectory();
        await recorder!.start(const RecordConfig(encoder: AudioEncoder.aacLc, bitRate: 32000, sampleRate: 16000, numChannels: 1), path: '${dir.path}/vib-record-${DateTime.now().microsecondsSinceEpoch}.m4a');
        if (!mounted) { await recorder!.cancel(); return; }
        setState(() { recording = true; recordingSeconds = 0; });
        recordingTimer = Timer.periodic(const Duration(seconds:1), (_) {
          if (!mounted) return;
          setState(() => recordingSeconds++);
          if (recordingSeconds >= 60) toggleRecording();
        });
      }
    } catch(e) {
      recordingTimer?.cancel();
      await recorder?.cancel();
      if (mounted) { setState(() => recording = false); await showInvoiceSaveProblem(context,'تعذر التسجيل: $e',title:'تسجيل الصوت',button:'تمام'); }
    } finally { if (mounted) setState(() => recordingBusy = false); }
  }


  late final TextEditingController message;
  bool sending = false;
  Timestamp? lastMarked;
  DocumentReference<Map<String, dynamic>>? pendingRef;
  String? pendingText;
  DocumentReference<Map<String, dynamic>> get thread => db.collection('staffChats').doc(widget.employeeId);
  @override
  void initState() { super.initState(); WidgetsBinding.instance.addObserver(this); message = TextEditingController(text: widget.initialDraft); }
  @override void didChangeAppLifecycleState(AppLifecycleState state) { if(state != AppLifecycleState.resumed && recording && !recordingBusy) toggleRecording(); }
  @override
  void dispose() { WidgetsBinding.instance.removeObserver(this); recordingTimer?.cancel(); recorder?.dispose(); message.dispose(); super.dispose(); }

  Future<void> markRead(Timestamp? date) async {
    if (date == null || lastMarked == date) return;
    lastMarked = date;
    try { await thread.set({widget.owner ? 'ownerReadAt' : 'employeeReadAt': date}, SetOptions(merge: true)); }
    catch (_) { if (lastMarked == date) lastMarked = null; }
  }

  Future<void> send() async {
    final audio = audioDraft;
    final text = audio == null ? message.text.trim() : 'رسالة صوتية';
    if (sending || recording || recordingBusy || text.isEmpty) return;
    if (text.length > 2000) { ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('الرسالة بحد أقصى 2000 حرف'))); return; }
    if (pendingRef == null || pendingText != (audio ?? text)) { pendingRef = thread.collection('messages').doc(); pendingText = audio ?? text; }
    final ref = pendingRef!;
    setState(() => sending = true);
    try {
      final uid = FirebaseAuth.instance.currentUser!.uid;
      await db.runTransaction((tx) async {
        final prior = await tx.get(ref);
        if (prior.exists) {
          if (prior.data()?['senderId'] != uid || prior.data()?['text'] != text || prior.data()?['audioBase64'] != audio) throw Exception('راجع الرسالة قبل إعادة الإرسال');
          return;
        }
        final sender = (await tx.get(db.collection('users').doc(uid))).data();
        final employee = (await tx.get(db.collection('users').doc(widget.employeeId))).data();
        if (sender?['active'] != true || employee?['active'] != true || employee?['role'] != 'employee') throw Exception('الحساب غير مفعل');
        final role = '${sender?['role'] ?? ''}';
        if (role != 'owner' && (role != 'employee' || uid != widget.employeeId)) throw Exception('المحادثة غير مسموحة لهذا الحساب');
        final now = FieldValue.serverTimestamp();
        tx.set(ref, {'senderId': uid, 'senderName': '${sender?['name'] ?? ''}', 'senderRole': role, 'text': text, if(audio != null) 'audioBase64': audio, if(audio != null) 'audioSeconds': audioSeconds, if(audio != null) 'audioMime': 'audio/mp4', 'createdAt': now});
        tx.set(thread, {'employeeId': widget.employeeId, 'employeeName': '${employee?['name'] ?? ''}', 'branchId': '${employee?['branchId'] ?? ''}',
          'lastMessageId': ref.id, 'lastText': text, 'lastSenderId': uid, 'lastSenderRole': role, 'lastMessageAt': now}, SetOptions(merge: true));
      });
      if (!mounted) return;
      if(audio == null) message.clear(); setState(() { audioDraft = null; audioSeconds = 0; }); pendingRef = null; pendingText = null;
    } catch (e) {
      if (mounted) await showInvoiceSaveProblem(context,chatProblem(e),title:'المحادثة',button:'تمام');
    } finally { if (mounted) setState(() => sending = false); }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.title),actions:const [ChatAlertsButton()]),
    body: Column(children: [
      Expanded(child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(stream: thread.collection('messages').orderBy('createdAt', descending: true).limit(50).snapshots(),
        builder: (context, snapshot) {
          if (snapshot.hasError) return Center(child: Padding(padding: const EdgeInsets.all(20), child: Column(mainAxisSize: MainAxisSize.min, children: [Text(chatProblem(snapshot.error), textAlign: TextAlign.center), const SizedBox(height: 12), OutlinedButton(onPressed: () async { await FirebaseAuth.instance.currentUser?.getIdToken(true); if(mounted) setState(() {}); }, child: const Text('إعادة المحاولة'))])));
          if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
          final rows = snapshot.data!.docs;
          if (rows.isEmpty) return const Center(child: Text('اكتب رسالتك لبدء المحادثة'));
          final latest = rows.first.data()['createdAt'] as Timestamp?;
          WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted && ModalRoute.of(context)?.isCurrent == true) markRead(latest); });
          return ListView.builder(reverse: true, padding: const EdgeInsets.all(12), itemCount: rows.length, itemBuilder: (context, index) {
            final data = rows[index].data();
            final mine = data['senderId'] == FirebaseAuth.instance.currentUser!.uid;
            return Align(alignment: mine ? Alignment.centerRight : Alignment.centerLeft, child: Container(
              constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * .85),
              margin: const EdgeInsets.symmetric(vertical: 5), padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: mine ? const Color(0xFF463A20) : const Color(0xFF222222), borderRadius: BorderRadius.circular(14)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                Text('${data['senderName'] ?? ''}${data['senderRole'] == 'owner' ? ' • المدير' : ''}', style: const TextStyle(color: homeGold, fontSize: 12,fontWeight:FontWeight.w700)),
                const SizedBox(height: 5), if(data['audioBase64'] is String) ChatVoicePlayer(key: ValueKey(rows[index].id), encoded:data['audioBase64'], seconds:(data['audioSeconds'] as num?)?.toInt() ?? 0) else SelectableText('${data['text'] ?? ''}'),
                const SizedBox(height: 5), Text(formatDate(data['createdAt']), style: const TextStyle(fontSize: 10, color: Colors.white,fontWeight:FontWeight.w700)),
              ]),
            ));
          });
        },
      )),
      if(recording) Row(mainAxisAlignment:MainAxisAlignment.center,children:[Text('جارٍ التسجيل: $recordingSeconds / 60 ثانية',style:const TextStyle(color:homeGold,fontWeight:FontWeight.w700)),TextButton(onPressed:recordingBusy ? null : () async { recordingTimer?.cancel(); await recorder?.cancel(); if(mounted) setState(() => recording=false); },child:const Text('إلغاء التسجيل'))]),
      if(audioDraft != null) Row(children:[Expanded(child:ChatVoicePlayer(key:ValueKey(audioDraft),encoded:audioDraft!,seconds:audioSeconds)),IconButton(tooltip:'حذف التسجيل',onPressed:sending ? null : () => setState(() {audioDraft=null;audioSeconds=0;}),icon:const Icon(Icons.delete_outline))]),
      SafeArea(top: false, child: Padding(padding: const EdgeInsets.all(10), child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        Expanded(child: TextField(controller: message, enabled: !sending && !recording && audioDraft == null, minLines: 1, maxLines: 5, maxLength: 2000,
          decoration: const InputDecoration(hintText: 'اكتب رسالتك هنا…', border: OutlineInputBorder(), counterText: ''))),
        const SizedBox(width: 4), IconButton(tooltip: recording ? 'إيقاف التسجيل' : 'تسجيل رسالة صوتية', onPressed:sending || recordingBusy || audioDraft != null ? null : toggleRecording, icon:Icon(recording ? Icons.stop_circle : Icons.mic,color:recording ? Colors.red : gold)),
        IconButton.filled(tooltip: 'إرسال الرسالة', onPressed: sending || recording || recordingBusy ? null : send,
          icon: sending ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.send)),
      ]))),
    ]),
  );
}

List<Map<String, dynamic>> saleItems(Map<String, dynamic> sale) =>
  sale['items'] is List && (sale['items'] as List).isNotEmpty
    ? (sale['items'] as List).map((x) => Map<String, dynamic>.from(x as Map)).toList()
    : [{'productId': sale['productId'], 'productName': sale['productName'], 'quantity': sale['quantity'],
        'unitPrice': sale['unitPrice'], 'lineTotal': sale['total'], if(sale['purchasePriceAtSale']!=null) 'purchasePriceAtSale': sale['purchasePriceAtSale']}];

Future<void> editSaleByNumber(BuildContext context) => findInvoiceForEdit(context, 'sales');

Future<void> assertSaleEditable(Map<String, dynamic> data) async {
  if(data['onlinePaymentEver']==true)throw StateError('الفاتورة لها سداد بالكارت؛ أنشئ فاتورة جديدة');
  if (invoiceHasLinkedVoucher(data)) throw Exception('الفاتورة مرتبطة بسند قبض ولا يمكن تعديلها');
  final customerId = '${data['customerId'] ?? ''}';
  if (customerId.isEmpty) return;
  final receipts = await db.collection('receipts').where('customerId', isEqualTo: customerId).get(const GetOptions(source:Source.server));
  final cancellations = await db.collection('voucherCancellations').where('type',isEqualTo:'receipt').get(const GetOptions(source:Source.server));
  final cancelledIds = cancellations.docs.map((d) => '${d.data()['originalId'] ?? ''}').toSet();
  for (final receipt in receipts.docs) {
    if (saleReceiptBlocksEdit(data, receipt.id, receipt.data(), cancelledReceiptIds: cancelledIds)) {
      throw Exception('الفاتورة مرتبطة بسند قبض؛ السندات القديمة غير المحددة لفاتورة تحتاج مراجعة المدير');
    }
  }
}

// Amounts are integer cents. Remove only this invoice's old debt, then apply its new debt.
Map<String,int> saleCorrectionAccountDeltas(String oldCustomer,String newCustomer,int oldDue,int newDue) {
  if(oldDue<0 || newDue<0 || (oldDue>0 && oldCustomer.isEmpty) || (newDue>0 && newCustomer.isEmpty))
    throw StateError('الفاتورة الآجلة تحتاج حساب عميل');
  final result=<String,int>{};
  if(oldCustomer.isNotEmpty) result[oldCustomer]=-oldDue;
  if(newCustomer.isNotEmpty) result[newCustomer]=(result[newCustomer] ?? 0)+newDue;
  return result;
}

Future<void> replaceSaleLocally(String id, int revision, String requestId,
    List<Map<String, dynamic>> replacements, double payment, {String? correctedCustomerId}) async {
  int cents(num value) => (value * 100).round();
  final actor = FirebaseAuth.instance.currentUser!.uid;
  final ref = db.collection('sales').doc(id), edit = db.collection('invoiceEdits').doc(requestId);
  final key = jsonEncode({'id': id, 'revision': revision, 'items': replacements, 'paid': payment, 'customerId':correctedCustomerId});
  final preflight = (await ref.get()).data();
  if (preflight == null) throw Exception('رقم الفاتورة غير موجود');
  await assertSaleEditable({...preflight, 'id': id});
  // Keep the cost actually recorded at sale; missing historic costs stay unknown.
  await db.runTransaction((tx) async {
    final profile = (await tx.get(db.collection('users').doc(actor))).data();
    if (profile?['role'] != 'owner' || profile?['active'] != true) throw Exception('تعديل الفاتورة متاح للمدير فقط');
    final saved = (await tx.get(edit)).data();
    if (saved != null) {
      if (saved['requestKey'] != key || saved['actorId'] != actor) throw Exception('طلب تعديل مختلف');
      return;
    }
    final old = (await tx.get(ref)).data();
    if (old == null || old['status'] != 'completed' || (old['revision'] ?? 0) != revision) throw Exception('الفاتورة غير متاحة أو اتعدلت؛ افتحها من جديد');
    if(old['onlinePaymentEver']==true)throw StateError('الفاتورة لها سداد بالكارت؛ أنشئ فاتورة جديدة');
    if (invoiceHasLinkedVoucher(old)) throw Exception('الفاتورة مرتبطة بسند قبض');
    if(hasPostedPartialReturn(old))throw StateError('الفاتورة عليها مرتجع جزئي؛ أنشئ فاتورة جديدة بدل تعديل البنود');
    if (old['paid'] is! num || old['due'] is! num || cents(old['total']) - cents(old['paid']) != cents(old['due'])) throw Exception('الفاتورة القديمة تحتاج مراجعة المدفوع والباقي');
    final oldCustomerId = '${old['customerId'] ?? ''}';
    final customerId=correctedCustomerId ?? oldCustomerId;
    final partyChanged=customerId!=oldCustomerId;
    final oldCustomerRef=oldCustomerId.isEmpty ? null : db.collection('customers').doc(oldCustomerId);
    final oldCustomer=oldCustomerRef==null ? null : (await tx.get(oldCustomerRef)).data();
    final customerRef = customerId.isEmpty ? null : db.collection('customers').doc(customerId);
    final customer = partyChanged ? (customerRef == null ? null : (await tx.get(customerRef)).data()) : oldCustomer;
    if(partyChanged && (customer==null || customer['active']==false)) throw StateError('اختر عميلًا مسجلًا ونشطًا');
    final latestReceiptId = '${oldCustomer?['lastReceiptId'] ?? ''}';
    if (latestReceiptId.isNotEmpty) {
      final receipt = (await tx.get(db.collection('receipts').doc(latestReceiptId))).data();
      final cancellation = await tx.get(db.collection('voucherCancellations').doc('receipt_$latestReceiptId'));
      if (!cancellation.exists && receipt != null &&
          saleReceiptBlocksEdit({...old, 'id': id}, latestReceiptId, receipt)) {
        throw Exception('يوجد سند قبض مرتبط بالفاتورة أو برصيد العميل قبل تحديد الفواتير');
      }
    }
    final cashRef = db.collection('settings').doc('cash');
    final cash = (await tx.get(cashRef)).data();
    final original = saleItems(old), oldQuantities = <String, int>{};
    for (final item in original) {
      final p = '${item['productId']}'; oldQuantities[p] = (oldQuantities[p] ?? 0) + (item['quantity'] as num).toInt();
    }
    final ids = {...oldQuantities.keys, ...replacements.map((x) => '${x['productId']}')};
    final stockBranch = '${old['stockBranchId'] ?? old['branchId']}';
    final stocks = <String, DocumentSnapshot<Map<String, dynamic>>>{};
    final products = <String, DocumentSnapshot<Map<String, dynamic>>>{};
    for (final p in ids) {
      stocks[p] = await tx.get(db.collection('stock').doc('${stockBranch}_$p'));
      products[p] = await tx.get(db.collection('products').doc(p));
    }
    final items = <Map<String, dynamic>>[], newQuantities = <String, int>{};
    var total = 0;
    for (final line in replacements) {
      final p = '${line['productId']}', product = products[p]!.data();
      final rawPrice=line['unitPrice'];
      if(rawPrice is! num || !rawPrice.isFinite || rawPrice<0)throw StateError('راجع سعر البيع');
      final q = line['quantity'] as int, price = cents(rawPrice);
      if (product == null || q <= 0 || q > 1000000 || price < 0 || newQuantities.containsKey(p)) throw Exception('راجع الأصناف والأسعار والكميات');
      if (product['active'] != true && !oldQuantities.containsKey(p)) throw Exception('الصنف غير نشط');
      final prior = original.where((x) => x['productId'] == p).toList();
      final unchangedPrice=prior.isNotEmpty && prior.every((x)=>cents(x['unitPrice'])==price);
      final oldQuantity=oldQuantities[p]??0, previousCost=weightedReturnedUnitCost(prior);
      final currentCost=validRecordedCost(product['purchasePrice']);
      if(q>oldQuantity || !unchangedPrice) {
        requireReviewedWeightedCost(product);
        final problem=belowCostSaleMessage(productName:'${product['name']}',unitPrice:price/100,unitCost:currentCost);
        if(problem!=null)throw StateError(problem);
      }
      final savedCost=editedSaleUnitCost(oldQuantity:oldQuantity,oldCost:previousCost,newQuantity:q,currentCost:currentCost);
      if(q>oldQuantity && savedCost==null)throw StateError('تكلفة تاريخية غير مسجلة؛ أضف الصنف في فاتورة جديدة');
      newQuantities[p] = q; total += q * price;
      items.add({'productId': p, 'productName': product['name'], 'quantity': q, 'unitPrice': price / 100,
        'lineTotal': q * price / 100, if(savedCost!=null) 'purchasePriceAtSale':savedCost});
    }
    final paid = cents(payment), due = total - paid;
    if (items.isEmpty || items.length > 50 || total > 1000000000000 || !payment.isFinite || paid < 0 || due < 0) throw Exception('راجع المدفوع وبنود الفاتورة');
    if (due > 0 && (customer == null || customer['active'] == false)) throw Exception('الفاتورة الآجلة تحتاج عميلًا نشطًا');
    final deltas=saleCorrectionAccountDeltas(oldCustomerId,customerId,cents(old['due']),due);
    final debtDelta = deltas[customerId] ?? 0, cashDelta = paid - cents(old['paid']);
    final cashBefore = cents((cash?['balance'] as num?) ?? 0), balanceBefore = cents((customer?['balance'] as num?) ?? 0);
    if(cents(old['due'])>0 && oldCustomer==null) throw StateError('حساب العميل السابق غير موجود؛ راجع الفاتورة');
    if(cashDelta<0 && cashBefore+cashDelta<0)throw StateError('رصيد الصندوق لا يكفي لرد فرق المدفوع');
    for (final p in ids) {
      final before = (stocks[p]!.data()?['quantity'] as num?)?.toInt() ?? 0;
      final delta = (oldQuantities[p] ?? 0) - (newQuantities[p] ?? 0), after = before + delta;
      if (delta < 0 && after < 0) throw Exception('المخزون غير كافٍ للصنف ${products[p]!.data()?['name']}');
      if (delta == 0) continue;
      tx.set(stocks[p]!.reference, {'branchId': stockBranch, 'productId': p, 'quantity': after, 'lastSaleId': id}, SetOptions(merge: true));
      final product=products[p]!.data();
      if(delta>0 && stockBranch=='main' && product!=null && usesMovingAverage(product)) {
        tx.update(products[p]!.reference,{...weightedSaleReturnFields(product,before,delta,
          weightedReturnedUnitCost(original.where((row)=>row['productId']==p))), 'updatedAt':FieldValue.serverTimestamp()});
      }
      tx.set(db.collection('stockMovements').doc('${requestId}_$p'), {'productId': p, 'productName': products[p]!.data()?['name'],
        'branchId': stockBranch, 'kind': 'saleCorrection', 'quantity': delta, 'balanceAfter': after,
        'referenceId': id, 'editId': requestId, 'actorId': actor, 'createdAt': FieldValue.serverTimestamp()});
    }
    for(final entry in deltas.entries) {
      if(entry.value==0) continue;
      final account=entry.key==customerId ? customer : oldCustomer;
      final before=cents((account?['balance'] as num?) ?? 0);
      tx.update(db.collection('customers').doc(entry.key), {'balance':(before+entry.value)/100,'updatedAt':FieldValue.serverTimestamp()});
      tx.set(db.collection('accountMovements').doc('${requestId}_${entry.key==customerId ? 'customer' : 'previousCustomer'}'), {
        'accountType':'customers','accountId':entry.key,'accountName':account?['name'] ?? '',
        'kind':'saleCorrection','amount':entry.value/100,'balanceBefore':before/100,'balanceAfter':(before+entry.value)/100,
        'referenceId':id,'editId':requestId,'reason':partyChanged ? 'تصحيح عميل فاتورة المبيعات' : 'تصحيح فاتورة مبيعات',
        'actorId':actor,'createdAt':FieldValue.serverTimestamp()});
    }
    if (cashDelta != 0) {
      tx.set(cashRef, {'balance': (cashBefore + cashDelta) / 100, 'updatedAt': FieldValue.serverTimestamp()}, SetOptions(merge: true));
      tx.set(db.collection('accountMovements').doc('${requestId}_cash'), {'accountType': 'cash', 'accountId': customerId,
        'accountName': customer?['name'] ?? '', 'kind': 'saleCorrection', 'amount': cashDelta.abs() / 100, 'delta': cashDelta / 100,
        'balanceBefore': cashBefore / 100, 'balanceAfter': (cashBefore + cashDelta) / 100,
        'referenceId': id, 'editId': requestId, 'actorId': actor, 'createdAt': FieldValue.serverTimestamp()});
    }
    tx.update(ref, {'items': items, 'itemCount': items.length, 'stockIndex': {for (var i = 0; i < items.length; i++) '${items[i]['productId']}': i},
      'total': total / 100, 'paid': paid / 100, 'due': due / 100, 'paymentStatus': due > 0 ? 'credit' : 'cash',
      'paymentBreakdown':adjustSalePaymentBreakdown(old['paymentBreakdown'],(old['paid'] as num).toDouble(),paid/100),
      'revision': revision + 1, 'updatedAt': FieldValue.serverTimestamp(), 'lastEditedBy': actor,
      if(partyChanged) 'customerId':customerId,
      if(partyChanged) 'customerName':customer?['name'] ?? '',
      if(partyChanged) 'customerPhone':customer?['phone'] ?? '',
      if(partyChanged) 'customerPreviousBalance':balanceBefore/100,
      'customerBalanceAfter': customer == null ? 0 : (balanceBefore + debtDelta) / 100,
      'productId': items.length == 1 ? items.first['productId'] : '', 'productName': items.length == 1 ? items.first['productName'] : '',
      'quantity': items.length == 1 ? items.first['quantity'] : 0, 'unitPrice': items.length == 1 ? items.first['unitPrice'] : 0});
    tx.set(edit, {'invoiceId': id, 'invoiceType': 'sales', 'beforeItems': original, 'afterItems': items,
      'customerIdBefore':oldCustomerId,'customerIdAfter':customerId,
      'customerNameBefore':old['customerName'] ?? '', 'customerNameAfter':customer?['name'] ?? '',
      'totalBefore': old['total'], 'totalAfter': total / 100, 'paidBefore': old['paid'], 'paidAfter': paid / 100,
      'costVerifiedByPurchaseHistory': false,
      'costChanges': [for (final item in items) if (original.any((x)=>x['productId']==item['productId'] &&
          x['purchasePriceAtSale'] is num && item['purchasePriceAtSale'] is num && (x['purchasePriceAtSale'] as num).toDouble() != (item['purchasePriceAtSale'] as num).toDouble()))
        {'productId':item['productId'],'oldCost':original.firstWhere((x)=>x['productId']==item['productId'])['purchasePriceAtSale'],
         'newCost':item['purchasePriceAtSale']}],
      'revision': revision + 1, 'requestKey': key, 'actorId': actor, 'createdAt': FieldValue.serverTimestamp()});
  });
}

bool unallocatedReceiptAfter(Map<String, dynamic> invoice, Map<String, dynamic> receipt) {
  if ('${receipt['invoiceId'] ?? ''}'.isNotEmpty) return false;
  final created = invoice['createdAt'] as Timestamp?, at = receipt['createdAt'] as Timestamp?;
  return created == null || at == null || at.compareTo(created) >= 0;
}

Future<void> assertNoUnallocatedReceipt(Map<String, dynamic> invoice) async {
  final customerId = '${invoice['customerId'] ?? ''}';
  if (customerId.isEmpty) return;
  final receipts = await db.collection('receipts').where('customerId', isEqualTo: customerId).get();
  final cancellations = await db.collection('voucherCancellations').where('type',isEqualTo:'receipt').get();
  final cancelledIds = cancellations.docs.map((d) => '${d.data()['originalId'] ?? ''}').toSet();
  if (receipts.docs.any((r) => !cancelledIds.contains(r.id) && unallocatedReceiptAfter(invoice, r.data()))) {
    throw Exception('يوجد سند قبض عام بعد الفاتورة؛ حدد الفواتير الخاصة به قبل المرتجع');
  }
}

 
// Durable, account-scoped outbox for corrections of existing manager sales.
// Never create a replacement sale or change accounting outside the original transaction.
class ManagerSaleEditQueue {
  ManagerSaleEditQueue._();
  static final instance=ManagerSaleEditQueue._();
  final ValueNotifier<int> count=ValueNotifier<int>(0);
  final ValueNotifier<String> status=ValueNotifier<String>('');
  Future<void> _tail=Future<void>.value();
  bool _syncing=false;

  Future<T> _locked<T>(Future<T> Function() work) {
    final previous=_tail;
    final done=Completer<void>();
    _tail=done.future;
    return () async {
      await previous;
      try { return await work(); } finally { done.complete(); }
    }();
  }

  Future<File> _file(String uid) async {
    final directory=await getApplicationSupportDirectory();
    final suffix=base64Url.encode(utf8.encode(uid));
    return File('${directory.path}/vib_sale_edit_queue_v1_$suffix.json');
  }
  Future<List<Map<String,dynamic>>> _read(String uid) async {
    final file=await _file(uid);
    if(!await file.exists()) return <Map<String,dynamic>>[];
    final value=jsonDecode(await file.readAsString());
    if(value is! List) throw const FormatException('ملف التعديلات المحلية غير صحيح');
    return value.map((row)=>Map<String,dynamic>.from(row as Map)).toList();
  }
  Future<void> _write(String uid,List<Map<String,dynamic>> rows) async {
    final file=await _file(uid);
    final temp=File('${file.path}.tmp');
    await temp.writeAsString(jsonEncode(rows),flush:true);
    await temp.rename(file.path);
    if(FirebaseAuth.instance.currentUser?.uid==uid) count.value=rows.length;
  }
  Future<List<Map<String,dynamic>>> rows() async {
    final uid=FirebaseAuth.instance.currentUser?.uid;
    if(uid==null) return [];
    return _locked(()=>_read(uid));
  }
  Future<bool> hasPending(String id) async => (await rows()).any((row)=>row['id']==id);
  Future<void> preserve({required String id,required int revision,required String requestId,
    required List<Map<String,dynamic>> items,required double paid,required String customerId,
    required String number,required String customerName,Map<String,dynamic>? preview}) async {
    final uid=FirebaseAuth.instance.currentUser?.uid;
    if(uid==null) throw StateError('لا يوجد حساب مدير مسجل');
    final key=jsonEncode({'id':id,'revision':revision,'items':items,'paid':paid,'customerId':customerId});
    await _locked(() async {
      final pending=await _read(uid);
      final existing=pending.indexWhere((row)=>row['id']==id);
      if(existing>=0) {
        if(pending[existing]['requestId']!=requestId || pending[existing]['requestKey']!=key) {
          throw StateError('يوجد تعديل آخر محفوظ لنفس الفاتورة');
        }
        return;
      }
      pending.add({'id':id,'revision':revision,'requestId':requestId,'requestKey':key,
        'items':items,'paid':paid,'customerId':customerId,'number':number,'customerName':customerName,'preview':preview,
        'storedAtMs':DateTime.now().millisecondsSinceEpoch});
      await _write(uid,pending);
      status.value='التعديلات محفوظة على هذا الجهاز ولم تُرحّل ماليًا بعد.';
    });
  }

  Future<void> syncPending() async {
    final uid=FirebaseAuth.instance.currentUser?.uid;
    if(uid==null||_syncing) return;
    _syncing=true;
    try {
      final pending=await _locked(()=>_read(uid));
      count.value=pending.length;
      if(pending.isEmpty) {status.value='';return;}
      status.value='جارٍ التحقق من التعديلات المعلقة…';
      for(final row in pending) {
        if(FirebaseAuth.instance.currentUser?.uid!=uid) return;
        final requestId=row['requestId'] as String;
        try {
          // A timed-out transaction can have committed. Check the original
          // immutable edit request before replaying it; never allocate a new ID.
          final saved=await db.collection('invoiceEdits').doc(requestId)
            .get(const GetOptions(source:Source.server)).timeout(const Duration(seconds:8));
          if(saved.exists) {
            if(saved.data()?['requestKey']!=row['requestKey']||saved.data()?['actorId']!=uid) {
              throw StateError('تعارض في رقم طلب التعديل');
            }
          } else {
            await replaceSaleLocally(row['id'] as String,row['revision'] as int,requestId,
              (row['items'] as List).map((item)=>Map<String,dynamic>.from(item as Map)).toList(),
              (row['paid'] as num).toDouble(),correctedCustomerId:row['customerId'] as String)
              .timeout(const Duration(seconds:20));
          }
          await _locked(() async {
            final latest=await _read(uid);
            latest.removeWhere((item)=>item['requestId']==requestId);
            await _write(uid,latest);
          });
        } catch(e) {
          // Retain the draft even on a conflict/permission error for review.
          status.value=shouldQueueEmployeeSaleFailure(e)
            ? 'Firebase غير متاح الآن. التعديلات محفوظة على الجهاز.'
            : 'التعديل رقم ${row['number']} يحتاج مراجعة: $e';
          return;
        }
      }
      status.value=count.value==0?'تم تأكيد كل التعديلات على السيرفر.':'توجد تعديلات أخرى محفوظة.';
    } catch(e) {
      status.value='تعذر فحص التعديلات المحفوظة: $e';
    } finally {_syncing=false;}
  }
}

class ManagerSaleEditQueueNotice extends StatelessWidget {
  const ManagerSaleEditQueueNotice({super.key});
  @override Widget build(BuildContext context)=>ValueListenableBuilder<int>(
    valueListenable:ManagerSaleEditQueue.instance.count,
    builder:(context,count,_)=>ValueListenableBuilder<String>(
      valueListenable:ManagerSaleEditQueue.instance.status,
      builder:(context,status,_) {
        if(count==0&&status.isEmpty)return const SizedBox.shrink();
        return Padding(padding:const EdgeInsets.symmetric(horizontal:8),
          child:Column(mainAxisSize:MainAxisSize.min,children:[
            if(count>0) Text('$count تعديل فاتورة محفوظ محليًا — لم يُرحّل بعد',
              style:const TextStyle(color:homeGold,fontSize:12,fontWeight:FontWeight.w700)),
            if(status.isNotEmpty)Text(status,maxLines:3,overflow:TextOverflow.ellipsis,
              style:const TextStyle(color:homeGold,fontSize:11,fontWeight:FontWeight.w700)),
            if(count>0)Row(mainAxisAlignment:MainAxisAlignment.center,children:[
              TextButton.icon(onPressed:()=>unawaited(ManagerSaleEditQueue.instance.syncPending()),
                icon:const Icon(Icons.sync),label:const Text('مزامنة التعديلات')),
              TextButton(onPressed:() async {
                try {
                  final rows=await ManagerSaleEditQueue.instance.rows();
                  if(!context.mounted)return;
                  await showDialog<void>(context:context,builder:(dialog)=>AlertDialog(
                    title:const Text('تعديلات المبيعات المحفوظة على الجهاز'),
                    content:SizedBox(width:double.maxFinite,child:SingleChildScrollView(child:Column(
                      mainAxisSize:MainAxisSize.min,children:[
                        for(final row in rows) ListTile(title:Text('فاتورة ${row['number']} — ${row['customerName']}'),
                          subtitle:Text('${(row['items'] as List).length} بند • مدفوع ${vibVoucherMoney(row['paid'])} ج.م'),
                          trailing:row['preview'] is Map ? IconButton(icon:const Icon(Icons.share),tooltip:'إرسال PDF',onPressed:() async {
                            Navigator.pop(dialog);
                            if(context.mounted)await showLocalSaleOutputActions(context,'${row['id']}',Map<String,dynamic>.from(row['preview'] as Map));
                          }):null),
                      ]))),
                    actions:[TextButton(onPressed:()=>Navigator.pop(dialog),child:const Text('رجوع'))]));
                } catch(e) {
                  if(context.mounted) await showInvoiceSaveProblem(context,'تعذر عرض التعديلات: $e');
                }
              },child:const Text('عرض المحفوظ'))
            ])
          ]));
      }));
}

 
// Output uses a locally stored invoice snapshot, not a Firestore write or read.
Map<String,dynamic> localSalePdfData(String id,Map<String,dynamic> source) {
  final data=Map<String,dynamic>.from(source);
  data['localUnconfirmed']=true;
  data['invoiceNumber'] ??= 'L-$id';
  final timestamp=data['createdAtMs'] ?? data['draftStoredAtMs'];
  data['createdAt']=Timestamp.fromMillisecondsSinceEpoch(
    timestamp is num ? timestamp.toInt() : DateTime.now().millisecondsSinceEpoch);
  data['due']=(data['total'] as num)-(data['paid'] as num);
  data['status']='pending';
  data.remove('customerPreviousBalance');
  data.remove('customerBalanceAfter');
  data.remove('receiptPaid');
  return data;
}

Future<void> showLocalSaleOutputActions(BuildContext context,String id,Map<String,dynamic> source) async {
  if(!context.mounted)return;
  final data=localSalePdfData(id,source);
  final action=await showDialog<String>(context:context,builder:(dialog)=>AlertDialog(
    title:const Text('الفاتورة محفوظة على الجهاز'),
    content:const Text('يمكن إرسالها للزبون أو طباعتها الآن. هذه نسخة مؤقتة لحين تأكيد Firebase. لن تُرحّل الحسابات والمخزون إلا بعد نجاح المزامنة.'),
    actions:[
      TextButton(onPressed:()=>Navigator.pop(dialog,'print'),child:const Text('طباعة')),
      FilledButton.icon(onPressed:()=>Navigator.pop(dialog,'share'),icon:const Icon(Icons.share),label:const Text('إرسال PDF واتساب')),
      TextButton(onPressed:()=>Navigator.pop(dialog),child:const Text('تم')),
    ]));
  if(!context.mounted)return;
  if(action=='share')await shareInvoicePdfForWhatsApp(context,'sales',id,data);
  if(action=='print')await selectInvoicePaper(context,'sales',id,data);
}
