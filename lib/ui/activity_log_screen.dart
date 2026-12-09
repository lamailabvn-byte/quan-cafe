import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data/database.dart';
import '../printing/money.dart';
import '../reports/excel_export.dart';
import 'common.dart';
import 'theme.dart';

/// Nhật ký thao tác: ai thêm / bớt / xóa món, sửa giá, giảm giá, bán, hủy,
/// sửa menu, nhập kho, thu chi. Chỉ Admin và chủ quán xem.
class ActivityLogScreen extends StatefulWidget {
  const ActivityLogScreen({super.key});

  @override
  State<ActivityLogScreen> createState() => _ActivityLogScreenState();
}

class _ActivityLogScreenState extends State<ActivityLogScreen> {
  String _preset = 'today';
  late DateTimeRange _range = _rangeFor('today');
  String? _staffId;
  String? _action;
  String _query = '';
  Future<List<(ActivityLogData, String)>>? _future;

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
    _future = context.read<AppDatabase>().activities(
      _range.start,
      _range.end,
      staffId: _staffId,
      action: _action,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_future == null) _reload();
  }

  void _set(VoidCallback f) => setState(() {
    f();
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
    _set(() {
      _preset = 'custom';
      _range = DateTimeRange(
        start: r.start,
        end: dayOnly(r.end).add(const Duration(days: 1)),
      );
    });
  }

  static IconData _icon(String a) => switch (a) {
    'item_add' => Icons.add_circle_outline,
    'item_reduce' || 'item_delete' => Icons.remove_circle_outline,
    'item_price' || 'menu_price' => Icons.sell_outlined,
    'discount' => Icons.percent,
    'pay' => Icons.payments_outlined,
    'cancel' || 'order_delete' => Icons.cancel_outlined,
    'move' => Icons.swap_horiz,
    'menu_add' || 'menu_edit' => Icons.restaurant_menu,
    'stock' || 'stock_edit' || 'stock_delete' => Icons.inventory_2_outlined,
    'expense' => Icons.account_balance_wallet_outlined,
    _ => Icons.history,
  };

  static Color _color(String a) => switch (a) {
    'item_reduce' ||
    'item_delete' ||
    'cancel' ||
    'order_delete' ||
    'stock_delete' => AppColors.danger,
    'item_price' || 'discount' || 'menu_price' => AppColors.warning,
    'pay' => AppColors.secondary,
    _ => AppColors.primary,
  };

  @override
  Widget build(BuildContext context) {
    final db = context.read<AppDatabase>();
    return Scaffold(
      appBar: AppBar(title: const Text('Nhật ký thao tác')),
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
                      onSelected: (_) => _set(() {
                        _preset = k;
                        _range = _rangeFor(k);
                      }),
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
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
            child: Row(
              children: [
                Expanded(
                  child: StreamBuilder<List<StaffData>>(
                    stream: db.watchAllStaff(),
                    builder: (context, snap) {
                      final staff = snap.data ?? const <StaffData>[];
                      return DropdownButtonFormField<String?>(
                        isExpanded: true,
                        initialValue: _staffId,
                        decoration: const InputDecoration(
                          isDense: true,
                          labelText: 'Người làm',
                        ),
                        items: [
                          const DropdownMenuItem(
                            value: null,
                            child: Text('Tất cả'),
                          ),
                          for (final s in staff)
                            DropdownMenuItem(
                              value: s.id,
                              child: Text(
                                s.name,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                        ],
                        onChanged: (v) => _set(() => _staffId = v),
                      );
                    },
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: DropdownButtonFormField<String?>(
                    isExpanded: true,
                    initialValue: _action,
                    decoration: const InputDecoration(
                      isDense: true,
                      labelText: 'Loại thao tác',
                    ),
                    items: [
                      const DropdownMenuItem(
                        value: null,
                        child: Text('Tất cả'),
                      ),
                      for (final e in activityLabels.entries)
                        DropdownMenuItem(
                          value: e.key,
                          child: Text(e.value, overflow: TextOverflow.ellipsis),
                        ),
                    ],
                    onChanged: (v) => _set(() => _action = v),
                  ),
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
                hintText: 'Tìm bàn, món, nội dung',
              ),
              onChanged: (v) => setState(() => _query = v.trim().toLowerCase()),
            ),
          ),
          Expanded(
            child: RefreshIndicator(
              onRefresh: () async {
                setState(_reload);
                await _future;
              },
              child: FutureBuilder<List<(ActivityLogData, String)>>(
                future: _future,
                builder: (context, snap) {
                  if (!snap.hasData) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  final list = snap.data!
                      .where(
                        (r) =>
                            _query.isEmpty ||
                            r.$1.detail.toLowerCase().contains(_query) ||
                            (r.$1.tableLabel ?? '').toLowerCase().contains(
                              _query,
                            ),
                      )
                      .toList();
                  if (list.isEmpty) {
                    return ListView(
                      children: const [
                        SizedBox(height: 80),
                        Center(child: Text('Chưa có thao tác nào')),
                      ],
                    );
                  }
                  return ListView.separated(
                    padding: const EdgeInsets.only(bottom: 24),
                    itemCount: list.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (context, i) {
                      final (a, who) = list[i];
                      final c = _color(a.action);
                      return ListTile(
                        dense: true,
                        leading: Icon(_icon(a.action), color: c),
                        title: Text(
                          a.detail,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        subtitle: Text(
                          [
                            '${fmtDate(a.at)} ${fmtTime(a.at)}',
                            who,
                            activityLabels[a.action] ?? a.action,
                            if (a.tableLabel != null) a.tableLabel!,
                          ].join(' · '),
                        ),
                        trailing: a.amount == null
                            ? null
                            : Text(
                                formatMoney(a.amount!),
                                style: TextStyle(
                                  color: c,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                      );
                    },
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}
