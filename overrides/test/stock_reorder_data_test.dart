import 'package:flutter_test/flutter_test.dart';
import 'package:vib_sales/stock_reorder_data.dart';

void main() {
  test('sales net of partial returns; cancelled sales and cancellation reversals excluded', () {
    final rows = reorderNetQuantities([
      {'status':'completed','items':[{'productId':'p','quantity':10},{'productId':'p','quantity':4}]},
      {'status':'cancelled','productId':'p','quantity':20},
      {'status':'returned','productId':'q','quantity':3},
      {'status':'pending','productId':'p','quantity':100},
    ],[
      {'returnType':'cancellation','productId':'p','quantity':20},
      {'returnType':'partial','items':[{'productId':'p','quantity':2}]},
      {'productId':'q','quantity':3},
    ]);
    expect(rows, {'p':12,'q':0});
  });
  test('reorder coverage, zero demand and negative stock review', () {
    expect(reorderSuggestion(12,5),7);
    expect(reorderSuggestion(12,0),12);
    expect(reorderSuggestion(12,20),0);
    expect(reorderSuggestion(12,-1),0);
    expect(reorderSuggestion(-3,0),0);
  });
  test('cancellation is not a second return deduction', () {
    expect(isCancellationReturn({'returnType':'cancellation'}),isTrue);
    expect(isCancellationReturn({'returnType':'partial'}),isFalse);
    expect(isCancellationReturn({}),isFalse);
  });
}
