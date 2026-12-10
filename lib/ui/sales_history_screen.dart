import 'wipe_test_data.dart';
import '../auth/auth_service.dart';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data/database.dart';
import '../printing/escpos.dart' show paymentLabels;
import '../printing/money.dart';
import '../printing/printer_service.dart';
import '../reports/excel_export.dart';
import 'common.dart';
import 'theme.dart';

/// Lịch sử bán hàng: từng đơn với bàn, giờ, nhân viên, món, số lượng, giá, tổng, cách trả.
class SalesHistoryScreen extends StatefulWidget {
  const SalesHistoryScreen({super.key});

  @override
  State<SalesHistoryScreen> createState() => _SalesHistoryScreenState();
}

class _SalesHistoryScreenState extends State<SalesHistoryScreen> {
  String _preset = 'today';
  late DateTimeRange _range = _rangeFor('today');
  bool _showCancelled = false;
  String _query = '';
  bool _exporting = false;
  Future<List<SaleRecord>>? _future;

  DateTimeRange _rangeFor(String p) {
    final today = dayOnly(DateTime.now());
    final tomorrow = today.add(const Duration(days: 1));
    return switch (p) {
      'yesterday' => DateTimeRange(
        start: today.subtract(const Duration(days: 1)),
        end: today,
      ),
      'week' => DateTimeRange(start: startOfWeek(today), end: tomorrow),
      'month' => DateTimeRange(
        start: DateTime(today.year, today.month),
        end: tomorrow,
      ),
      _ => DateTimeRange(start: today, end: tomorrow),
    };
  }

  void _reload() {
    _future = context.read<AppDatabase>().salesHistory(
      _range.start,
      _range.end,
      includeCancelled: _showCancelled,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_future == null) _reload();
  }

  void _setPreset(String p) => setState(() {
    _preset = p;
    _range = _rangeFor(p);
    _reload();
  });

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
      _reload();
    });
  }

  Future<void> _export() async {
    final db = context.read<AppDatabase>();
    final m = ScaffoldMessenger.of(context);
    setState(() => _exporting = true);
    try {
      final bytes = await ExcelExport(db).salesHistory(
        _range.start,
        _range.end,
        includeCancelled: _showCancelled,
      );
      String d(DateTime x) => '${x.year}${two(x.month)}${two(x.day)}';
      final name =
          'LichSuBanHang_${d(_range.start)}-${d(_range.end.subtract(const Duration(days: 1)))}.xlsx';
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

  bool _matches(SaleRecord r) {
    if (_query.isEmpty) return true;
    final q = _query.toLowerCase();
    return (r.order.tableLabel ?? '').toLowerCase().contains(q) ||
        r.order.code.toLowerCase().contains(q) ||
        r.staffName.toLowerCase().contains(q) ||
        r.items.any((i) => i.productName.toLowerCase().contains(q));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Lịch sử bán hàng'),
        actions: [
          IconButton(
            tooltip: 'Xuất Excel',
            onPressed: _exporting ? null : _export,
            icon: const Icon(Icons.table_view),
          ),
        ],
      ),
      body: Column(
        children: [
          SizedBox(
            height: 52,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(8, 8, 8, 4),
              children: [
                for (final (k, label) in const [
                  ('today', 'Hôm nay'),
                  ('yesterday', 'Hôm qua'),
                  ('week', 'Tuần này'),
                  ('month', 'Tháng này'),
                ])
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: Text(label),
                      selected: _preset == k,
                      onSelected: (_) => _setPreset(k),
                    ),
                  ),
                ActionChip(
                  avatar: const Icon(Icons.date_range, size: 18),
                  label: Text(
                    _preset == 'custom'
                        ? ExcelExport.period(_range.start, _range.end)
                        : 'Chọn ngày',
                  ),
                  onPressed: _pickCustom,
                ),
                const SizedBox(width: 6),
                FilterChip(
                  label: const Text('Hiện đơn huỷ'),
                  selected: _showCancelled,
                  onSelected: (v) => setState(() {
                    _showCancelled = v;
                    _reload();
                  }),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
            child: TextField(
              decoration: const InputDecoration(
                isDense: true,
                prefixIcon: Icon(Icons.search),
                hintText: 'Tìm bàn, món, nhân viên, mã đơn',
              ),
              onChanged: (v) => setState(() => _query = v.trim()),
            ),
          ),
          Expanded(
            child: FutureBuilder<List<SaleRecord>>(
              future: _future,
              builder: (context, snap) {
                if (!snap.hasData)
                  return const Center(child: CircularProgressIndicator());
                final list = snap.data!.where(_matches).toList();
                final paid = list.where((r) => !r.cancelled);
                final revenue = paid.fold(0, (a, r) => a + r.order.total);
                final cash = paid
                    .where((r) => r.order.paymentMethod == 'cash')
                    .fold(0, (a, r) => a + r.order.total);
                final momo = paid
                    .where((r) => r.order.paymentMethod == 'momo')
                    .fold(0, (a, r) => a + r.order.total);
                return Column(
                  children: [
                    _Summary(
                      orders: paid.length,
                      items: paid.fold(0, (a, r) => a + r.itemCount),
                      revenue: revenue,
                      cash: cash,
                      momo: momo,
                    ),
                    Expanded(
                      child: list.isEmpty
                          ? const Center(
                              child: Text('Chưa có đơn nào trong khoảng này'),
                            )
                          : ListView.builder(
                              padding: const EdgeInsets.only(bottom: 24),
                              itemCount: list.length,
                              itemBuilder: (_, i) {
                                final r = list[i];
                                final newDay =
                                    i == 0 ||
                                    dayOnly(list[i - 1].time) !=
                                        dayOnly(r.time);
                                return Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    if (newDay)
                                      _DayHeader(
                                        day: dayOnly(r.time),
                                        records: list,
                                      ),
                                    _SaleTile(
                                      record: r,
                                      onDeleted: () => setState(_reload),
                                    ),
                                  ],
                                );
                              },
                            ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _Summary extends StatelessWidget {
  const _Summary({
    required this.orders,
    required this.items,
    required this.revenue,
    required this.cash,
    this.momo = 0,
  });
  final int orders, items, revenue, cash, momo;

  @override
  Widget build(BuildContext context) {
    Widget cell(String label, String value) => Expanded(
      child: Column(
        children: [
          FittedBox(
            child: Text(
              value,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          FittedBox(
            child: Text(
              label,
              style: const TextStyle(color: Colors.white70, fontSize: 12),
            ),
          ),
        ],
      ),
    );
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 6, 12, 6),
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
      decoration: BoxDecoration(
        gradient: AppColors.headerGradient,
        borderRadius: BorderRadius.circular(14),
      ),
      child: LayoutBuilder(
        builder: (context, c) {
          final top = [
            cell('Doanh thu', '${formatMoney(revenue)}đ'),
            cell('Số đơn', '$orders'),
            cell('Số món', '$items'),
          ];
          final bottom = [
            cell('Tiền mặt', '${formatMoney(cash)}đ'),
            cell('CK ngân hàng', '${formatMoney(revenue - cash - momo)}đ'),
            cell('MoMo', '${formatMoney(momo)}đ'),
          ];
          if (c.maxWidth >= 640) return Row(children: [...top, ...bottom]);
          return Column(
            children: [
              Row(children: top),
              const SizedBox(height: 10),
              Row(children: bottom),
            ],
          );
        },
      ),
    );
  }
}

class _DayHeader extends StatelessWidget {
  const _DayHeader({required this.day, required this.records});
  final DateTime day;
  final List<SaleRecord> records;

  @override
  Widget build(BuildContext context) {
    final sum = records
        .where((r) => !r.cancelled && dayOnly(r.time) == day)
        .fold(0, (a, r) => a + r.order.total);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Row(
        children: [
          Text(
            '${weekdayNames[day.weekday - 1]}, ${fmtDate(day)}',
            style: const TextStyle(
              fontWeight: FontWeight.bold,
              color: AppColors.primary,
            ),
          ),
          const Spacer(),
          Text(
            '${formatMoney(sum)}đ',
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
        ],
      ),
    );
  }
}

class _SaleTile extends StatelessWidget {
  const _SaleTile({required this.record, this.onDeleted});
  final SaleRecord record;
  final VoidCallback? onDeleted;

  @override
  Widget build(BuildContext context) {
    final o = record.order;
    final itemsText = record.items
        .map((i) => '${i.quantity} ${i.productName}')
        .join(', ');
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () async {
          if (await showSaleDetail(context, record) == true) onDeleted?.call();
        },
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 88,
                child: Column(
                  children: [
                    Text(
                      fmtTime(record.time),
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: record.cancelled
                            ? AppColors.danger
                            : AppColors.tableFree,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: FittedBox(
                        child: Text(
                          record.cancelled
                              ? 'Huỷ'
                              : (paymentLabels[o.paymentMethod] ?? 'Đã thu'),
                          style: TextStyle(
                            fontSize: 11,
                            color: record.cancelled
                                ? Colors.white
                                : AppColors.primary,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${o.tableLabel ?? 'Bán nhanh'}  ·  ${record.staffName}',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      itemsText,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: Colors.grey.shade700),
                    ),
                    if (record.voided > 0)
                      Text(
                        'Đã bớt ${record.voided} món (bấm xem lý do)',
                        style: const TextStyle(
                          color: AppColors.danger,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    if (record.cancelled)
                      Text(
                        'Lý do hủy: ${o.cancelReason ?? 'không ghi'}'
                        '${record.cancelledByName != null ? ' · ${record.cancelledByName}' : ''}',
                        style: const TextStyle(
                          color: AppColors.danger,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '${formatMoney(o.total)}đ',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 16,
                  color: record.cancelled ? Colors.grey : AppColors.primary,
                  decoration: record.cancelled
                      ? TextDecoration.lineThrough
                      : null,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Chi tiết một đơn: món, số lượng, đơn giá, thành tiền, giảm giá, cách trả; in lại hoá đơn.
Future<bool?> showSaleDetail(BuildContext context, SaleRecord r) {
  final o = r.order;
  return showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) {
      final db = ctx.read<AppDatabase>();
      final printer = PrinterService(db);
      TableRow row(List<String> c, {bool bold = false}) => TableRow(
        children: [
          for (var i = 0; i < c.length; i++)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Text(
                c[i],
                textAlign: i == 0 ? TextAlign.left : TextAlign.right,
                style: TextStyle(fontWeight: bold ? FontWeight.bold : null),
              ),
            ),
        ],
      );
      Widget line(String a, String b, {bool big = false}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          children: [
            Text(
              a,
              style: TextStyle(
                fontSize: big ? 18 : 14,
                fontWeight: big ? FontWeight.bold : null,
              ),
            ),
            const Spacer(),
            Text(
              b,
              style: TextStyle(
                fontSize: big ? 20 : 14,
                fontWeight: big ? FontWeight.bold : null,
                color: big ? AppColors.primary : null,
              ),
            ),
          ],
        ),
      );
      return SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(ctx).size.height * 0.85,
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '${o.tableLabel ?? 'Bán nhanh'}${r.cancelled ? ' (đã huỷ)' : ''}',
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Text(
                  'Mã đơn ${o.code}',
                  style: TextStyle(color: Colors.grey.shade700),
                ),
                const SizedBox(height: 8),
                line('Nhân viên', r.staffName),
                line(
                  'Mở bàn',
                  '${fmtTime(o.createdAt)} ${fmtDate(o.createdAt)}',
                ),
                if (o.paidAt != null)
                  line(
                    'Thu tiền',
                    '${fmtTime(o.paidAt!)} ${fmtDate(o.paidAt!)}',
                  ),
                if (r.cancelled) ...[
                  line('Lý do hủy', o.cancelReason ?? 'không ghi'),
                  if (r.cancelledByName != null)
                    line('Người hủy', r.cancelledByName!),
                ],
                if (o.paymentMethod != null)
                  line(
                    'Thanh toán',
                    paymentLabels[o.paymentMethod] ?? o.paymentMethod!,
                  ),
                const Divider(height: 24),
                Table(
                  columnWidths: const {
                    0: FlexColumnWidth(3),
                    1: FlexColumnWidth(1),
                    2: FlexColumnWidth(2),
                    3: FlexColumnWidth(2),
                  },
                  children: [
                    row(['Món', 'SL', 'Đơn giá', 'Thành tiền'], bold: true),
                    for (final i in r.items)
                      row([
                        i.productName,
                        '${i.quantity}',
                        formatMoney(i.unitPrice),
                        formatMoney(i.unitPrice * i.quantity),
                      ]),
                  ],
                ),
                FutureBuilder(
                  future: db.voidsOf(o.id),
                  builder: (_, snap) {
                    final v = snap.data ?? const [];
                    if (v.isEmpty) return const SizedBox.shrink();
                    return Container(
                      margin: const EdgeInsets.only(top: 12),
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFEBEE),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: AppColors.danger, width: 2),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Món đã bớt / xóa',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              color: AppColors.danger,
                            ),
                          ),
                          for (final (x, who) in v)
                            Padding(
                              padding: const EdgeInsets.only(top: 6),
                              child: Text(
                                '${fmtTime(x.at)}  -${x.quantity} ${x.productName}'
                                ' (${formatMoney(x.unitPrice * x.quantity)}đ)\n'
                                'Người bớt: $who · Lý do: ${x.reason}',
                              ),
                            ),
                        ],
                      ),
                    );
                  },
                ),
                const Divider(height: 24),
                line('Tạm tính', '${formatMoney(o.subtotal)}đ'),
                if (o.discount > 0)
                  line('Giảm giá', '-${formatMoney(o.discount)}đ'),
                line('TỔNG', '${formatMoney(o.total)}đ', big: true),
                const SizedBox(height: 16),
                if (!r.cancelled)
                  FilledButton.icon(
                    icon: const Icon(Icons.print),
                    label: const Text('In lại hoá đơn'),
                    onPressed: () async {
                      final m = ScaffoldMessenger.of(ctx);
                      if (!await printer.ready()) {
                        m.showSnackBar(
                          const SnackBar(
                            content: Text('Chưa chọn máy in trong Cài đặt'),
                          ),
                        );
                        return;
                      }
                      try {
                        final r = await printer.printReceipt(o.id);
                        m.showSnackBar(
                          SnackBar(
                            content: Text(r == 'Đã in' ? 'Đã gửi lệnh in' : r),
                          ),
                        );
                      } catch (e) {
                        m.showSnackBar(
                          SnackBar(content: Text('Không in được: $e')),
                        );
                      }
                    },
                  ),
                if (ctx.read<AuthService?>()?.isOwner ?? false) ...[
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.danger,
                      side: const BorderSide(color: AppColors.danger),
                    ),
                    icon: const Icon(Icons.delete_outline),
                    label: const Text('Xóa đơn này'),
                    onPressed: () async {
                      if (await deleteOrderAction(ctx, o) && ctx.mounted) {
                        Navigator.pop(ctx, true);
                      }
                    },
                  ),
                ],
              ],
            ),
          ),
        ),
      );
    },
  );
}
