import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data/database.dart';
import '../data/ingredient_store.dart';
import '../printing/escpos.dart' show paymentLabels;
import '../printing/money.dart';
import '../reports/excel_export.dart';
import 'common.dart';
import 'attendance_screen.dart' show staffHoursLine;
import 'theme.dart';

/// Báo cáo (chỉ chủ quán): tab Quán và tab Nhân viên, mỗi tab xuất được Excel.
class ReportScreen extends StatefulWidget {
  const ReportScreen({super.key});

  @override
  State<ReportScreen> createState() => _ReportScreenState();
}

class _ReportScreenState extends State<ReportScreen>
    with SingleTickerProviderStateMixin {
  late final _tabs = TabController(length: 2, vsync: this);
  String _preset = 'today';
  late DateTimeRange _range = _rangeFor('today');
  bool _exporting = false;

  DateTimeRange _rangeFor(String p) {
    final today = dayOnly(DateTime.now());
    final tomorrow = today.add(const Duration(days: 1));
    return switch (p) {
      'week' => DateTimeRange(start: startOfWeek(today), end: tomorrow),
      'month' => DateTimeRange(
        start: DateTime(today.year, today.month),
        end: tomorrow,
      ),
      'year' => DateTimeRange(start: DateTime(today.year), end: tomorrow),
      'lastMonth' => DateTimeRange(
        start: DateTime(today.year, today.month - 1),
        end: DateTime(today.year, today.month),
      ),
      _ => DateTimeRange(start: today, end: tomorrow),
    };
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  Future<void> _pickCustom() async {
    final r = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2024),
      lastDate: DateTime.now(),
      initialDateRange: DateTimeRange(
        start: _range.start,
        end: _range.end.subtract(const Duration(days: 1)),
      ),
    );
    if (r == null) return;
    setState(() {
      _preset = 'custom';
      _range = DateTimeRange(
        start: r.start,
        end: dayOnly(r.end).add(const Duration(days: 1)),
      );
    });
  }

  Future<void> _export() async {
    final db = context.read<AppDatabase>();
    final m = ScaffoldMessenger.of(context);
    final shop = _tabs.index == 0;
    setState(() => _exporting = true);
    try {
      final ex = ExcelExport(db);
      final bytes = shop
          ? await ex.shopReport(_range.start, _range.end)
          : await ex.staffReport(_range.start, _range.end);
      String d(DateTime x) => '${x.year}${two(x.month)}${two(x.day)}';
      final name =
          '${shop ? 'BaoCao_Quan' : 'BaoCao_NhanVien'}_${d(_range.start)}'
          '-${d(_range.end.subtract(const Duration(days: 1)))}.xlsx';
      final uri = await FilePicker.saveFile(
        fileName: name,
        bytes: bytes,
        mimeType:
            'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
        dialogTitle: 'Lưu file Excel',
      );
      if (uri != null) m.showSnackBar(SnackBar(content: Text('Đã lưu $name')));
    } catch (e) {
      m.showSnackBar(SnackBar(content: Text('Không xuất được Excel: $e')));
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Báo cáo'),
        bottom: TabBar(
          controller: _tabs,
          tabs: const [
            Tab(icon: Icon(Icons.storefront), text: 'Quán'),
            Tab(icon: Icon(Icons.groups), text: 'Nhân viên'),
          ],
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: Colors.white,
                foregroundColor: AppColors.primary,
              ),
              onPressed: _exporting ? null : _export,
              icon: const Icon(Icons.table_view),
              label: Text(_exporting ? 'Đang xuất...' : 'Xuất Excel'),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          SizedBox(
            height: 56,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.all(8),
              children: [
                for (final (k, label) in const [
                  ('today', 'Hôm nay'),
                  ('week', 'Tuần này'),
                  ('month', 'Tháng này'),
                  ('lastMonth', 'Tháng trước'),
                  ('year', 'Năm nay'),
                ])
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(label),
                      selected: _preset == k,
                      onSelected: (_) => setState(() {
                        _preset = k;
                        _range = _rangeFor(k);
                      }),
                    ),
                  ),
                ActionChip(
                  avatar: const Icon(Icons.date_range, size: 16),
                  label: Text(
                    _preset == 'custom'
                        ? ExcelExport.period(_range.start, _range.end)
                        : 'Chọn ngày',
                  ),
                  onPressed: _pickCustom,
                ),
              ],
            ),
          ),
          Expanded(
            child: TabBarView(
              controller: _tabs,
              children: [
                _ShopTab(key: ValueKey('shop$_range'), range: _range),
                _StaffTab(key: ValueKey('staff$_range'), range: _range),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

Widget _statCard(
  String label,
  String value,
  IconData icon, {
  Color color = AppColors.primary,
}) => SizedBox(
  width: 170,
  child: Card(
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color),
          const SizedBox(height: 6),
          Text(
            label,
            style: TextStyle(color: Colors.grey.shade600, fontSize: 12),
          ),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value,
              style: const TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
                color: Color(0xFF0B2260),
              ),
            ),
          ),
        ],
      ),
    ),
  ),
);

Widget _title(String t) => Padding(
  padding: const EdgeInsets.fromLTRB(0, 20, 0, 8),
  child: Text(
    t,
    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
  ),
);

class _ShopTab extends StatelessWidget {
  const _ShopTab({super.key, required this.range});
  final DateTimeRange range;

  @override
  Widget build(BuildContext context) {
    final db = context.read<AppDatabase>();
    return FutureBuilder<
      (
        SalesReport,
        List<(StockEntry, Product)>,
        List<Ingredient>,
        List<CashRow>,
        List<CashRow>,
        int,
      )
    >(
      future: (() async => (
        await db.salesReport(range.start, range.end),
        await db.stockEntriesBetween(range.start, range.end),
        await db.lowIngredients(),
        await db.revenueByPeriod(range.start, range.end),
        await db.revenueByPeriod(range.start, range.end, monthly: true),
        await db.ingredientImportCost(range.start, range.end),
      ))(),
      builder: (context, snap) {
        if (!snap.hasData)
          return const Center(child: CircularProgressIndicator());
        final (sales, entries, low, daily, monthly, ingCost) = snap.data!;
        final importCost =
            ingCost +
            entries.fold<int>(
              0,
              (s, e) => s + (e.$1.unitCost * e.$1.quantity).round(),
            );
        final maxAmount = sales.topProducts.isEmpty
            ? 1
            : sales.topProducts.first.$3;
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _statCard(
                  'Doanh thu',
                  '${formatMoney(sales.revenue)}đ',
                  Icons.trending_up,
                ),
                _statCard('Số đơn', '${sales.orderCount}', Icons.receipt_long),
                _statCard(
                  'Trung bình/đơn',
                  '${formatMoney(sales.orderCount == 0 ? 0 : sales.revenue ~/ sales.orderCount)}đ',
                  Icons.calculate,
                ),
                _statCard(
                  'Giảm giá',
                  '${formatMoney(sales.discount)}đ',
                  Icons.discount,
                  color: AppColors.warning,
                ),
                for (final e in sales.byMethod.entries)
                  _statCard(
                    paymentLabels[e.key] ?? e.key,
                    '${formatMoney(e.value)}đ',
                    e.key == 'cash' ? Icons.payments : Icons.qr_code,
                    color: AppColors.secondary,
                  ),
                _statCard(
                  'Tiền nhập hàng',
                  '${formatMoney(importCost)}đ',
                  Icons.inventory,
                  color: AppColors.warning,
                ),
              ],
            ),
            if (monthly.length > 1) ...[
              _title('Tiền thu theo tháng'),
              CashTable(rows: monthly, monthly: true),
            ],
            _title('Tiền thu theo ngày'),
            CashTable(rows: daily),
            _title('Món bán chạy'),
            if (sales.topProducts.isEmpty)
              const Card(child: ListTile(title: Text('Chưa có đơn nào'))),
            for (final (i, (name, qty, amount)) in sales.topProducts.indexed)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          CircleAvatar(
                            radius: 13,
                            child: Text(
                              '${i + 1}',
                              style: const TextStyle(fontSize: 12),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              name,
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          Text('$qty phần · ${formatMoney(amount)}đ'),
                        ],
                      ),
                      const SizedBox(height: 6),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(
                          value: amount / maxAmount,
                          minHeight: 6,
                          backgroundColor: AppColors.tableFree,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            _title('Nguyên liệu sắp hết'),
            if (low.isEmpty)
              const Card(child: ListTile(title: Text('Không có'))),
            for (final p in low)
              Card(
                child: ListTile(
                  leading: Icon(
                    Icons.warning_amber,
                    color: p.stockQty <= 0
                        ? AppColors.danger
                        : AppColors.warning,
                  ),
                  title: Text(p.name),
                  trailing: Text('còn ${fmtAmount(p.stockQty)} ${p.unit}'),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _StaffTab extends StatelessWidget {
  const _StaffTab({super.key, required this.range});
  final DateTimeRange range;

  @override
  Widget build(BuildContext context) {
    final db = context.read<AppDatabase>();
    return FutureBuilder<
      (List<StaffHours>, Map<String, (int, int)>, List<StaffData>)
    >(
      future: (() async => (
        await db.staffHours(range.start, range.end),
        await db.salesByStaff(range.start, range.end),
        await db.watchAllStaff().first,
      ))(),
      builder: (context, snap) {
        if (!snap.hasData)
          return const Center(child: CircularProgressIndicator());
        final (hours, sales, staff) = snap.data!;
        final byId = {for (final h in hours) h.staff.id: h};
        final shown = staff.where(
          (s) => s.active || byId.containsKey(s.id) || sales.containsKey(s.id),
        );
        final totalPay = hours.fold<int>(0, (s, h) => s + h.pay);
        final totalHours = hours.fold<double>(0, (s, h) => s + h.hours);
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _statCard(
                  'Tổng giờ công',
                  fmtHours(totalHours),
                  Icons.schedule,
                ),
                _statCard(
                  'Tổng tiền công',
                  '${formatMoney(totalPay)}đ',
                  Icons.payments,
                  color: AppColors.secondary,
                ),
                _statCard('Nhân viên đi làm', '${hours.length}', Icons.groups),
              ],
            ),
            _title('Từng nhân viên'),
            for (final s in shown)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    children: [
                      CircleAvatar(
                        backgroundColor: AppColors.tableFree,
                        child: Text(
                          s.name.characters.first.toUpperCase(),
                          style: const TextStyle(
                            color: AppColors.primary,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              s.name,
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            Text(
                              '${byId[s.id] == null ? '0 lượt' : staffHoursLine(byId[s.id]!)}'
                              '\nThu ${sales[s.id]?.$1 ?? 0} đơn (${formatMoney(sales[s.id]?.$2 ?? 0)}đ)',
                              style: TextStyle(
                                color: Colors.grey.shade700,
                                fontSize: 13,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          const Text(
                            'Tiền công',
                            style: TextStyle(fontSize: 12),
                          ),
                          Text(
                            '${formatMoney(byId[s.id]?.pay ?? 0)}đ',
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              color: AppColors.primary,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// Bảng kiểm két: mỗi dòng 1 ngày (hoặc 1 tháng), tách tiền mặt / chuyển khoản.
class CashTable extends StatelessWidget {
  const CashTable({super.key, required this.rows, this.monthly = false});
  final List<CashRow> rows;
  final bool monthly;

  @override
  Widget build(BuildContext context) {
    if (rows.isEmpty) {
      return const Card(child: ListTile(title: Text('Chưa có đơn nào')));
    }
    int sum(int Function(CashRow) f) => rows.fold(0, (a, r) => a + f(r));
    TableRow row(List<String> c, {bool head = false, bool total = false}) =>
        TableRow(
          decoration: BoxDecoration(
            color: head
                ? AppColors.primary
                : total
                ? const Color(0xFFE9EEF8)
                : null,
          ),
          children: [
            for (var i = 0; i < c.length; i++)
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 9,
                ),
                child: Text(
                  c[i],
                  textAlign: i == 0 ? TextAlign.left : TextAlign.right,
                  style: TextStyle(
                    color: head ? Colors.white : null,
                    fontWeight: head || total ? FontWeight.bold : null,
                  ),
                ),
              ),
          ],
        );
    return Card(
      clipBehavior: Clip.antiAlias,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 640),
          child: Table(
            border: TableBorder(
              horizontalInside: BorderSide(color: Colors.grey.shade200),
            ),
            columnWidths: const {0: FlexColumnWidth(1.3)},
            children: [
              row([
                monthly ? 'Tháng' : 'Ngày',
                'Đơn',
                'Tiền mặt',
                'CK ngân hàng',
                'MoMo',
                'Tổng thu',
              ], head: true),
              for (final r in rows.reversed)
                row([
                  monthly
                      ? '${two(r.period.month)}/${r.period.year}'
                      : '${weekdayNames[r.period.weekday - 1]} ${fmtDate(r.period)}',
                  '${r.count}',
                  formatMoney(r.cash),
                  formatMoney(r.transfer + r.other),
                  formatMoney(r.momo),
                  formatMoney(r.total),
                ]),
              row([
                'TỔNG',
                '${sum((r) => r.count)}',
                formatMoney(sum((r) => r.cash)),
                formatMoney(sum((r) => r.transfer + r.other)),
                formatMoney(sum((r) => r.momo)),
                formatMoney(sum((r) => r.total)),
              ], total: true),
            ],
          ),
        ),
      ),
    );
  }
}
