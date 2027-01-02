import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/widgets.dart' as pw;
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import '../lib/main.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('latest account debt after receipts is fetched on every output', () async {
    final invoice = <String,dynamic>{
      'customerId':'customer-1','customerName':'Test','status':'completed',
      'total':4000,'paid':500,'due':3500,'customerBalanceAfter':12500,
    };
    final original = Map<String,dynamic>.of(invoice);
    num balance=9500;
    var reads=0;
    Future<num?> read(String id) async {
      expect(id, 'customer-1');
      reads++;
      return balance;
    }
    final first=await invoiceCurrentCustomerBalanceSummary(
      isSale:true,data:invoice,readBalance:read);
    expect(first?.amount,9500);
    expect(first?.label,'إجمالي مديونية العميل الحالية');
    balance=0;
    final settled=await invoiceCurrentCustomerBalanceSummary(
      isSale:true,data:invoice,readBalance:read);
    expect(settled?.amount,0);
    balance=-25.50;
    final credit=await invoiceCurrentCustomerBalanceSummary(
      isSale:true,data:invoice,readBalance:read);
    expect(credit?.amount,25.50);
    expect(credit?.label,'رصيد لصالح العميل حاليًا');
    expect(reads,3);
    expect(invoice,original);
  });

  test('no stale balance, no fabricated zero when server cannot verify', () async {
    final invoice=<String,dynamic>{
      'customerId':'c','customerName':'Test','customerBalanceAfter':9000,
    };
    final offline=await invoiceCurrentCustomerBalanceSummary(
      isSale:true,data:invoice,readBalance:(_) async => throw StateError('offline'));
    expect(offline?.label,'رصيد العميل الحالي');
    expect(offline?.amount,isNull);
    final missing=await invoiceCurrentCustomerBalanceSummary(
      isSale:true,data:invoice,readBalance:(_) async => null);
    expect(missing?.amount,isNull);
    final invalid=await invoiceCurrentCustomerBalanceSummary(
      isSale:true,data:invoice,readBalance:(_) async => double.nan);
    expect(invalid?.amount,isNull);
  });

  test('cash, purchases, legacy customers and local drafts never trigger customer read', () async {
    var calls=0;
    Future<num?> read(String _) async {calls++; return 900;}
    expect(await invoiceCurrentCustomerBalanceSummary(
      isSale:false,data:{'customerId':'c'},readBalance:read),isNull);
    expect(await invoiceCurrentCustomerBalanceSummary(
      isSale:true,data:{'customerId':'','customerName':''},readBalance:read),isNull);
    expect((await invoiceCurrentCustomerBalanceSummary(
      isSale:true,data:{'customerName':'Legacy'},readBalance:read))?.amount,isNull);
    expect((await invoiceCurrentCustomerBalanceSummary(
      isSale:true,data:{'customerId':'c','localUnconfirmed':true},readBalance:read))?.amount,isNull);
    expect((await invoiceCurrentCustomerBalanceSummary(
      isSale:true,data:{'customerId':'c','status':'pending'},readBalance:read))?.amount,isNull);
    expect(calls,0);
  });
  test('A4 and both thermal PDFs load the latest balance and preserve invoice data', () async {
    final font=pw.Font.ttf(await rootBundle.load('assets/fonts/DejaVuSans.ttf'));
    final bold=pw.Font.ttf(await rootBundle.load('assets/fonts/DejaVuSans-Bold.ttf'));
    final logo=pw.MemoryImage((await rootBundle.load('assets/vip-logo.png')).buffer.asUint8List());
    final data=<String,dynamic>{
      'customerId':'c','customerName':'عميل',
      'status':'completed','createdAt':Timestamp.fromDate(DateTime(2026,12,27)),
      'total':4000,'paid':500,'due':3500,
      'customerPreviousBalance':9000,'customerBalanceAfter':12500,
      'receiptPaid':500,
    };
    final original=Map<String,dynamic>.of(data);
    final items=<Map<String,dynamic>>[
      {'productName':'صنف','quantity':4,'unitPrice':1000,'lineTotal':4000},
    ];
    var reads=0;
    for (final paper in ['a4','58','80']) {
      final bytes=await createStyledA4InvoicePdf(font:font,boldFont:bold,logo:logo,
        isSale:true,number:'123',barcode:'',data:data,items:items,company:'VIB',
        address:'',taxNumber:'',commercialRegister:'',phones:[],footer:'',
        supplierBalance:null,liveSupplierBalance:false,paper:paper,
        readCustomerBalance:(id) async {expect(id,'c');reads++;return 9500;});
      expect(String.fromCharCodes(bytes.take(4)),'%PDF');
      expect(bytes.length,greaterThan(1000));
      expect(data,original);
    }
    expect(reads,3);
  });
}
