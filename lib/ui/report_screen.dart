import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data/database.dart';
import '../printing/escpos.dart' show paymentLabels;
import '../printing/money.dart';
import 'common.dart';

/// Báo cáo doanh thu, món bán chạy, giờ công và tiền công (chỉ chủ quán).
class ReportScreen extends StatefulWidget {
  const ReportScreen({super.key});

  @override
  State<ReportScreen> createState() => _ReportScreenState();
}

class _ReportScreenState extends State<ReportScreen> {
  String _preset = 'today';
  late DateTimeRange _range = _rangeFor('today');
  late Future<(SalesReport, List<StaffHours>)> _data = _load();

  DateTimeRange _rangeFor(String p) {
    final today = dayOnly(DateTime.now());
    final tomorrow = today.add(const Duration(days: 1));
    return switch (p) {
      'week' => DateTimeRange(start: startOfWeek(today), end: tomorrow),
      'month' => DateTimeRange(
        start: DateTime(today.year, today.month),
        end: tomorrow,
      ),
      'lastMonth' => DateTimeRange(
        start: DateTime(today.year, today.month - 1),
        end: DateTime(today.year, today.month),
      ),
      _ => DateTimeRange(start: today, end: tomorrow),
    };
  }

  Future<(SalesReport, List<StaffHours>)> _load() async {
    final db = context.read<AppDatabase>();
    return (
      await db.salesReport(_range.start, _range.end),
      await db.staffHours(_range.start, _range.end),
    );
  }

  void _select(String p) => setState(() {
    _preset = p;
    _range = _rangeFor(p);
    _data = _load();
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
      _data = _load();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Báo cáo')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final (k, label) in const [
                ('today', 'Hôm nay'),
                ('week', 'Tuần này'),
                ('month', 'Tháng này'),
                ('lastMonth', 'Tháng trước'),
              ])
                ChoiceChip(
                  label: Text(label),
                  selected: _preset == k,
                  onSelected: (_) => _select(k),
                ),
              ActionChip(
                avatar: const Icon(Icons.date_range, size: 16),
                label: Text(
                  _preset == 'custom'
                      ? '${fmtDate(_range.start)} - ${fmtDate(_range.end.subtract(const Duration(days: 1)))}'
                      : 'Chọn ngày',
                ),
                onPressed: _pickCustom,
              ),
            ],
          ),
          const SizedBox(height: 16),
          FutureBuilder<(SalesReport, List<StaffHours>)>(
            future: _data,
            builder: (context, snap) {
              if (!snap.hasData) {
                return const Padding(
                  padding: EdgeInsets.all(32),
                  child: Center(child: CircularProgressIndicator()),
                );
              }
              final (sales, hours) = snap.data!;
              final t = Theme.of(context).textTheme;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    children: [
                      _stat(
                        context,
                        'Doanh thu',
                        '${formatMoney(sales.revenue)}đ',
                      ),
                      _stat(context, 'Số đơn', '${sales.orderCount}'),
                      _stat(
                        context,
                        'Trung bình/đơn',
                        sales.orderCount == 0
                            ? '0đ'
                            : '${formatMoney(sales.revenue ~/ sales.orderCount)}đ',
                      ),
                      _stat(
                        context,
                        'Đã giảm giá',
                        '${formatMoney(sales.discount)}đ',
                      ),
                      for (final e in sales.byMethod.entries)
                        _stat(
                          context,
                          paymentLabels[e.key] ?? e.key,
                          '${formatMoney(e.value)}đ',
                        ),
                    ],
                  ),
                  const SizedBox(height: 24),
                  Text('Món bán chạy', style: t.titleMedium),
                  if (sales.topProducts.isEmpty)
                    const Text('Chưa có đơn nào trong khoảng này'),
                  for (final (i, (name, qty, amount))
                      in sales.topProducts.indexed)
                    ListTile(
                      dense: true,
                      leading: CircleAvatar(
                        radius: 14,
                        child: Text('${i + 1}'),
                      ),
                      title: Text(name),
                      subtitle: Text('Đã bán $qty'),
                      trailing: Text('${formatMoney(amount)}đ'),
                    ),
                  const SizedBox(height: 24),
                  Text('Giờ công nhân viên', style: t.titleMedium),
                  if (hours.isEmpty)
                    const Text('Chưa có lượt chấm công nào đã ra ca'),
                  for (final h in hours)
                    ListTile(
                      dense: true,
                      title: Text(h.staff.name),
                      subtitle: Text(
                        '${h.sessions} lượt · ${fmtHours(h.hours)}'
                        '${h.staff.hourlyRate > 0 ? ' × ${formatMoney(h.staff.hourlyRate)}đ' : ''}',
                      ),
                      trailing: Text(
                        h.staff.hourlyRate > 0 ? '${formatMoney(h.pay)}đ' : '-',
                      ),
                    ),
                  if (hours.isNotEmpty)
                    ListTile(
                      dense: true,
                      title: const Text(
                        'Tổng tiền công',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                      trailing: Text(
                        '${formatMoney(hours.fold(0, (s, h) => s + h.pay))}đ',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _stat(BuildContext context, String label, String value) => SizedBox(
    width: 170,
    child: Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 4),
            Text(
              value,
              style: Theme.of(context).textTheme.titleLarge!
                  .copyWith(fontWeight: FontWeight.bold),
            ),
          ],
        ),
      ),
    ),
  );
}
