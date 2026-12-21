import 'package:flutter_test/flutter_test.dart';
import '../lib/manager_integrity_data.dart';

void main() {
  test('audit identifies broken references, negative stock and missing historical cost without rewriting', () {
    final data=<String,Map<String,Map<String,dynamic>>>{
      'products':{'p':{'name':'P','purchasePrice':100,'price':120}},
      'stock':{'main_p':{'branchId':'main','productId':'p','quantity':-2}},
      'stockMovements':{'m':{'branchId':'main','productId':'p','balanceAfter':0,'_auditTime':1}},
      'sales':{'s':{'status':'completed','total':120,'paid':100,'due':10,'items':[
        {'productId':'p','productName':'P','quantity':1,'unitPrice':120,'lineTotal':120},
      ]}},
      'customers':{'a':{'name':'A','balance':25}},
      'accountMovements':{'m':{'accountType':'customers','accountId':'a','balanceAfter':30,'_auditTime':1}},
      'settings':{'cash':{'balance':10}},
    };
    final result=auditManagerIntegrity(data);
    expect(result.issues.any((x)=>x.detail.contains('بالسالب')),true);
    expect(result.issues.any((x)=>x.detail.contains('تكلفة البيع التاريخية')),true);
    expect(result.issues.any((x)=>x.detail.contains('المدفوع والمتبقي')),true);
    expect(result.issues.where((x)=>x.section=='العملاء').length,1);
    expect(data['stock']!['main_p']!['quantity'],-2);
    expect(data['sales']!['s']!['items'][0]['purchasePriceAtSale'],isNull);
  });
  test('valid data and ambiguous same-time movement do not create false discrepancy', () {
    final result=auditManagerIntegrity({
      'products':{'p':{'name':'P','purchasePrice':100,'price':120}},
      'stock':{'main_p':{'branchId':'main','productId':'p','quantity':1}},
      'stockMovements':{
        'a':{'branchId':'main','productId':'p','balanceAfter':0,'_auditTime':1},
        'b':{'branchId':'main','productId':'p','balanceAfter':1,'_auditTime':1},
      },
      'sales':{'s':{'status':'completed','total':120,'paid':100,'due':20,'items':[
        {'productId':'p','quantity':1,'unitPrice':120,'lineTotal':120,'purchasePriceAtSale':100},
      ]}},
      'settings':{'cash':{'balance':10}},
    });
    expect(result.issues,isEmpty);
  });
}
