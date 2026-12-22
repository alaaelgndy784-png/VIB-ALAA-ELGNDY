part of 'main.dart';

// These modules group the current accounting screens; they do not write data
// or change permissions, costs or invoice posting.
class VibManagerAction {
  final String title;
  final IconData icon;
  final void Function(BuildContext) run;
  const VibManagerAction(this.title, this.icon, this.run);
}

class VibManagerSection {
  final String id, title;
  final IconData icon;
  final List<VibManagerAction> actions;
  const VibManagerSection(this.id, this.title, this.icon, this.actions);
}

List<VibManagerSection> vibManagerSections(String uid, String branchId,
    void Function(String, Widget) openPage) {
  VibManagerAction page(String title, IconData icon, Widget Function() build) =>
    VibManagerAction(title, icon, (_) => openPage(title, build()));
  return [
    VibManagerSection('sales', 'المبيعات', Icons.point_of_sale, [
      VibManagerAction('فاتورة مبيعات جديدة', Icons.add_shopping_cart, (c) => newSaleDialog(c, true, branchId)),
      page('فواتير المبيعات', Icons.receipt_long, () => Sales(owner: true, branchId: branchId)),
      page('أرشيف المبيعات', Icons.history, () => const InvoiceHistoryPage(type: 'sales')),
      VibManagerAction('تعديل فاتورة مبيعات', Icons.edit_note, (c) => editSaleByNumber(c)),
      page('مرتجع مبيعات', Icons.assignment_return, () => const InvoiceReturnPage(type: 'sales')),
      page('فواتير المرتجع', Icons.receipt, () => const ReturnInvoicesPage()),
      page('اعتماد فواتير الموظفين', Icons.fact_check_outlined, () => const PendingSalesPage(owner: true)),
      page('تقرير حركة المبيعات', Icons.analytics_outlined, () => const InvoiceMovementReportPage(type: 'sales')),
      page('مسحوبات العملاء', Icons.groups_outlined, () => const CustomerSalesReportPage()),
      page('مبيعات الأصناف', Icons.bar_chart, () => const ProductInvoiceMovementPage(type: 'sales')),
    ]),
    VibManagerSection('purchases', 'المشتريات', Icons.shopping_basket_outlined, [
      VibManagerAction('فاتورة مشتريات جديدة', Icons.add_shopping_cart, (c) => purchaseDialog(c, owner: true)),
      VibManagerAction('مسح فاتورة مشتريات', Icons.document_scanner_outlined, (c) => scannedPurchaseDialog(c)),
      page('فواتير المشتريات', Icons.receipt_long, () => const Purchases()),
      page('أرشيف المشتريات', Icons.history, () => const InvoiceHistoryPage(type: 'purchases')),
      VibManagerAction('تعديل فاتورة مشتريات', Icons.edit_note, (c) => findInvoiceForEdit(c, 'purchases')),
      page('مرتجع مشتريات', Icons.assignment_return, () => const InvoiceReturnPage(type: 'purchases')),
      page('نواقص المخزون وطلبات الشراء', Icons.playlist_add_check, () => const StockReorderPage()),
      page('تقرير حركة المشتريات', Icons.analytics_outlined, () => const InvoiceMovementReportPage(type: 'purchases')),
      page('مشتريات الأصناف', Icons.bar_chart, () => const ProductInvoiceMovementPage(type: 'purchases')),
    ]),
    VibManagerSection('stock', 'المخزون والأصناف', Icons.inventory_2_outlined, [
      page('الأصناف والمخزون', Icons.inventory, () => Products(owner: true, uid: uid, branchId: branchId)),
      VibManagerAction('إضافة صنف', Icons.add_box_outlined, (c) => productDialog(c)),
      VibManagerAction('استيراد الأصناف من ملف', Icons.upload_file, (c) => openProductImport(c)),
      VibManagerAction('تعديل الأسعار', Icons.price_change, (c) => openInventoryPrices(c)),
      page('جرد المخزون', Icons.fact_check, () => const InventoryAudit()),
      page('مراجعة سعر البيع والشراء', Icons.price_check, () => const PurchaseSalePriceAudit()),
      page('نواقص المخزون', Icons.playlist_add_check, () => const StockReorderPage()),
      page('حركة المنتجات', Icons.sync_alt, () => const ItemMovementReport()),
      page('الفروع والمخزون', Icons.storefront_outlined, () => const Branches()),
    ]),
    VibManagerSection('customers', 'العملاء', Icons.groups_outlined, [
      page('بيانات العملاء وكشوف الحساب', Icons.contacts_outlined, () => const Accounts()),
      page('ذمم العملاء', Icons.account_balance_outlined, () => const DebtReportPage(suppliers: false)),
      page('سندات القبض', Icons.receipt_long, () => ReceiptVouchers(owner: true, branchId: branchId)),
      page('حركة سداد العملاء', Icons.payments_outlined, () => const CustomerPaymentReport(owner: true)),
      page('مسحوبات العملاء', Icons.shopping_cart_outlined, () => const CustomerSalesReportPage()),
      page('اعتماد سندات القبض', Icons.fact_check_outlined, () => const PendingReceiptPage(owner: true)),
    ]),
    VibManagerSection('suppliers', 'الموردون', Icons.local_shipping_outlined, [
      page('بيانات الموردين وكشوف الحساب', Icons.contacts_outlined, () => const Accounts(startWithSuppliers: true)),
      page('ذمم الموردين', Icons.account_balance_outlined, () => const DebtReportPage(suppliers: true)),
      page('سندات صرف الموردين', Icons.receipt, () => const SupplierPaymentVouchers()),
      page('حركة سداد الموردين', Icons.payments_outlined, () => const CustomerPaymentReport(owner: true, suppliers: true)),
      page('فواتير المشتريات', Icons.receipt_long, () => const Purchases()),
    ]),
    VibManagerSection('cash', 'الصندوق والحسابات', Icons.account_balance_wallet_outlined, [
      page('الصندوق', Icons.account_balance_wallet_outlined, () => const CashBox()),
      page('سندات القبض', Icons.receipt_long, () => ReceiptVouchers(owner: true, branchId: branchId)),
      page('سندات صرف الموردين', Icons.receipt, () => const SupplierPaymentVouchers()),
      page('سجل حركات الحسابات', Icons.history, () => const AccountMovements()),
      page('مواعيد الشيكات', Icons.event_note, () => ChequeAgenda(uid: uid)),
      page('روابط الدفع بالكارت – جيديا', Icons.credit_card, () => const GeideaPayments()),
    ]),
    VibManagerSection('expenses', 'المصروفات', Icons.payments_outlined, [
      page('المصروفات وتسجيلها', Icons.receipt_long, () => const Expenses()),
      page('الأرباح والمصروفات', Icons.bar_chart, () => const ProfitBreakdownReport()),
    ]),
    VibManagerSection('reports', 'التقارير والاستعلامات', Icons.analytics_outlined, [
      page('تقارير الأرباح', Icons.bar_chart, () => const ProfitBreakdownReport()),
      page('حركة المبيعات', Icons.point_of_sale, () => const InvoiceMovementReportPage(type: 'sales')),
      page('حركة المشتريات', Icons.shopping_basket_outlined, () => const InvoiceMovementReportPage(type: 'purchases')),
      page('حركة المنتجات', Icons.sync_alt, () => const ItemMovementReport()),
      page('مبيعات الأصناف', Icons.bar_chart, () => const ProductInvoiceMovementPage(type: 'sales')),
      page('مشتريات الأصناف', Icons.bar_chart, () => const ProductInvoiceMovementPage(type: 'purchases')),
      page('مسحوبات العملاء', Icons.groups_outlined, () => const CustomerSalesReportPage()),
      page('ذمم العملاء', Icons.account_balance_outlined, () => const DebtReportPage(suppliers: false)),
      page('ذمم الموردين', Icons.account_balance_outlined, () => const DebtReportPage(suppliers: true)),
      page('حركة سداد العملاء', Icons.payments_outlined, () => const CustomerPaymentReport(owner: true)),
      page('حركة سداد الموردين', Icons.payments_outlined, () => const CustomerPaymentReport(owner: true, suppliers: true)),
      page('جرد المخزون', Icons.inventory_2_outlined, () => const InventoryAudit()),
      page('فواتير المرتجع', Icons.assignment_return, () => const ReturnInvoicesPage()),
      page('سجل حركات الحسابات', Icons.history, () => const AccountMovements()),
      page('مراجعة سلامة الحسابات والمخزون', Icons.fact_check_outlined, () => const ManagerIntegrityPage()),
    ]),
    VibManagerSection('staff', 'الموظفون والتوزيع', Icons.badge_outlined, [
      page('الموظفون والصلاحيات', Icons.groups_outlined, () => const Staff()),
      page('تحصيلات الموظفين', Icons.account_balance_wallet_outlined, () => const EmployeeCollections()),
      page('زيارات الموظفين', Icons.location_on_outlined, () => const EmployeeVisitReport()),
      VibManagerAction('تجميع النواقص', Icons.inventory_2_outlined, (c) =>
        Navigator.of(c).push(MaterialPageRoute(builder: (_) => const EmployeeVisitShortagesPage()))),
      page('اعتماد فواتير المبيعات', Icons.fact_check_outlined, () => const PendingSalesPage(owner: true)),
      page('اعتماد سندات القبض', Icons.fact_check_outlined, () => const PendingReceiptPage(owner: true)),
      VibManagerAction('المحادثة مع الموظفين', Icons.forum_outlined, (c) => openStaffChat(c, owner: true)),
    ]),
    VibManagerSection('settings', 'الإعدادات والإدارة', Icons.settings_outlined, [
      page('الإعدادات والطباعة والنسخ الاحتياطي', Icons.settings_outlined, () => const AppSettings()),
      page('الموظفون والصلاحيات', Icons.groups_outlined, () => const Staff()),
      page('الفروع', Icons.storefront_outlined, () => const Branches()),
      page('مراجعة سلامة الحسابات والمخزون', Icons.fact_check_outlined, () => const ManagerIntegrityPage()),
      page('معالجة البيانات', Icons.cleaning_services_outlined, () => const DataMaintenancePage()),
      page('الإدارة المتقدمة', Icons.admin_panel_settings_outlined, () => const Management()),
    ]),
  ];
}

class VibManagerModuleHub extends StatelessWidget {
  final String uid, branchId;
  final void Function(String, Widget) openPage;
  const VibManagerModuleHub({super.key, required this.uid, required this.branchId, required this.openPage});

  @override
  Widget build(BuildContext context) {
    final sections = vibManagerSections(uid, branchId, openPage);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: LayoutBuilder(builder: (context, limits) {
        final columns = limits.maxWidth >= 700 ? 3 : limits.maxWidth >= 300 ? 2 : 1;
        return GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: sections.length,
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns, mainAxisExtent: 105,
            crossAxisSpacing: 8, mainAxisSpacing: 8),
          itemBuilder: (context, index) {
            final section = sections[index];
            return KeyedSubtree(
              key: ValueKey('vib-section-${section.id}'),
              child: Card(
                margin: EdgeInsets.zero,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14),
                  side: BorderSide(color: gold.withValues(alpha: .5))),
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () => openPage(section.title, VibManagerSectionPage(section: section)),
                  child: Padding(padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 7),
                    child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                      Icon(section.icon, size: 28, color: gold),
                      const SizedBox(height: 7),
                      Flexible(child: Text(section.title, textAlign: TextAlign.center,
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                        maxLines: 2, overflow: TextOverflow.ellipsis)),
                    ])),
                ),
              ),
            );
          },
        );
      }),
    );
  }
}

class VibManagerSectionPage extends StatelessWidget {
  final VibManagerSection section;
  const VibManagerSectionPage({super.key, required this.section});
  @override
  Widget build(BuildContext context) => ListView.separated(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
    itemCount: section.actions.length,
    separatorBuilder: (_, __) => const SizedBox(height: 6),
    itemBuilder: (context, index) {
      final action = section.actions[index];
      return Card(
        margin: EdgeInsets.zero,
        child: ListTile(
          key: ValueKey('vib-action-${section.id}-$index'),
          leading: Icon(action.icon, color: gold),
          title: Text(action.title),
          trailing: const Icon(Icons.chevron_left),
          onTap: () => action.run(context),
        ),
      );
    },
  );
}
