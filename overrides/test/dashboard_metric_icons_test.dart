import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import '../lib/main.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('sales, purchases, receipts and profit use unambiguous symbols', () {
    final icons = <IconData>[
      dashboardSalesIcon,
      dashboardPurchasesIcon,
      dashboardPaymentsIcon,
      dashboardProfitsIcon,
    ];
    expect(icons.toSet().length, 4);
    expect(dashboardSalesIcon, Icons.point_of_sale_rounded);
    expect(dashboardPurchasesIcon, Icons.shopping_cart_rounded);
    expect(dashboardPaymentsIcon, Icons.payments_rounded);
    expect(dashboardProfitsIcon, Icons.trending_up_rounded);
  });

  testWidgets('dashboard financial symbol appears in its own outlined tile',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: Center(
        child: vibDashboardMetricIcon(dashboardSalesIcon, Colors.green),
      )),
    ));
    expect(find.byIcon(Icons.point_of_sale_rounded), findsOneWidget);
    final widgets = tester.widgetList<Container>(find.byType(Container));
    expect(widgets.any((container) =>
      container.constraints?.maxWidth == 34 ||
      container.decoration is BoxDecoration), isTrue);
  });

  testWidgets('four financial readouts stay level when warning visibility changes',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    const labels = ['المبيعات','المشتريات','السداد','صافي الربح'];
    const values = ['2592342.50','2807473.06','2576620.96','292388.83'];
    const icons = [dashboardSalesIcon,dashboardPurchasesIcon,dashboardPaymentsIcon,dashboardProfitsIcon];
    for (final width in [320.0, 360.0, 564.0]) {
      tester.view.physicalSize = Size(width, 800);
      for (final scale in [1.0, 1.25]) {
        final positions = <double>[];
        for (final warning in [false, true]) {
          await tester.pumpWidget(MaterialApp(
            builder:(context,child)=>MediaQuery(
              data:MediaQuery.of(context).copyWith(textScaler:TextScaler.linear(scale)),
              child:child!),
            home:Scaffold(body:Directionality(textDirection:TextDirection.rtl,
              child:Padding(padding:const EdgeInsets.symmetric(horizontal:20),
                child:Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
                  for(var i=0;i<4;i++) Expanded(child:VibDashboardMetricReadout(
                    label:labels[i],value:values[i],icon:icons[i],accent:homeGold,
                    warning:warning && i==2?'بيانات تنتظر المزامنة':null,
                    amountTooltip:i==3?'تفاصيل الربح':null)),
                ])))),
          ));
          await tester.pump();
          final tiles = find.byType(VibDashboardMetricReadout);
          final top = tester.getTopLeft(find.byIcon(icons.first)).dy;
          final bottom = tester.getBottomLeft(find.text(values.first)).dy;
          for(var i=0;i<4;i++){
            expect(tester.getSize(tiles.at(i)),tester.getSize(tiles.first));
            expect(tester.getTopLeft(find.byIcon(icons[i])).dy,closeTo(top,0.01));
            expect(tester.getBottomLeft(find.text(values[i])).dy,closeTo(bottom,0.01));
            expect(tester.getCenter(find.text(labels[i])).dy,
              closeTo(tester.getCenter(find.text(labels.first)).dy,0.01));
            expect(tester.widget<Text>(find.text(values[i])).style!.fontWeight,FontWeight.w900);
          }
          if(warning){
            expect(top,closeTo(positions.first,0.01));
            expect(bottom,closeTo(positions.last,0.01));
          }else{
            positions.addAll([top,bottom]);
          }
          expect(tester.takeException(),isNull);
        }
      }
    }
  });
}
