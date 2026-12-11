import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../auth/auth_service.dart';
import '../data/database.dart';
import '../printing/money.dart';
import '../printing/printer_service.dart';
import 'common.dart';
import 'theme.dart';

/// Chốt ca / két tiền: đếm tiền trong két, so với tiền mặt bán được từ lần chốt trước.
class CloseShiftScreen extends StatefulWidget {
  const CloseShiftScreen({super.key});

  @override
  State<CloseShiftScreen> createState() => _CloseShiftScreenState();
}

class _CloseShiftScreenState extends State<CloseShiftScreen> {
  ShiftCash? _data;
  final _opening = TextEditingController();
  final _counted = TextEditingController();
  final _withdrawn = TextEditingController();
  final _note = TextEditingController();
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final d = await context.read<AppDatabase>().currentShiftCash();
    if (!mounted) return;
    setState(() {
      _data = d;
      _opening.text = d.openingCash > 0 ? '${d.openingCash}' : '';
    });
  }

  int _v(TextEditingController c) => int.tryParse(c.text) ?? 0;

  Future<void> _close() async {
    final d = _data!;
    if (_counted.text.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Nhập số tiền đếm được trong két')),
      );
      return;
    }
    final db = context.read<AppDatabase>();
    final me = context.read<AuthService>().current!;
    final messenger = ScaffoldMessenger.of(context);
    final nav = Navigator.of(context);
    setState(() => _busy = true);
    final c = await db.closeShift(
      staffId: me.id,
      data: d,
      openingCash: _v(_opening),
      counted: _v(_counted),
      withdrawn: _v(_withdrawn).clamp(0, _v(_counted)),
      note: _note.text,
    );
    var msg = 'Đã chốt ca';
    final printer = PrinterService(db);
    if (await printer.ready()) {
      try {
        final r = await printer.printShiftClosing(c, me.name);
        msg += r == 'Đã in' ? ', đã in phiếu' : '. $r';
      } catch (e) {
        msg += '. Không in được: $e';
      }
    }
    messenger.showSnackBar(SnackBar(content: Text(msg)));
    nav.pop();
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthService>();
    final d = _data;
    return DefaultTabController(
      length: auth.can(Permission.viewReports) ? 2 : 1,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Chốt ca'),
          bottom: auth.can(Permission.viewReports)
              ? const TabBar(
                  tabs: [
                    Tab(text: 'Chốt ca bây giờ'),
                    Tab(text: 'Lịch sử chốt ca'),
                  ],
                )
              : null,
        ),
        body: d == null
            ? const Center(child: CircularProgressIndicator())
            : TabBarView(
                children: [
                  _form(d),
                  if (auth.can(Permission.viewReports)) const _History(),
                ],
              ),
      ),
    );
  }

  Widget _form(ShiftCash d) {
    final expected = _v(_opening) + d.cash + d.otherIncome - d.expense;
    final hasCount = _counted.text.isNotEmpty;
    final diff = _v(_counted) - expected;
    Widget money(String label, TextEditingController c, {String? hint}) =>
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: TextField(
            controller: c,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            onChanged: (_) => setState(() {}),
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
            decoration: InputDecoration(
              labelText: label,
              hintText: hint,
              suffixText: 'đ',
            ),
          ),
        );
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  children: [
                    _row('Từ lúc', '${fmtDate(d.from)} ${fmtTime(d.from)}'),
                    _row('Số đơn đã thu', '${d.count}'),
                    _row('Bán tiền mặt', '${formatMoney(d.cash)}đ'),
                    _row(
                      'CK ngân hàng',
                      '${formatMoney(d.transfer - d.momo)}đ',
                    ),
                    _row('MoMo', '${formatMoney(d.momo)}đ'),
                    const Divider(),
                    _row(
                      'Tổng doanh thu',
                      '${formatMoney(d.cash + d.transfer)}đ',
                      bold: true,
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
            ExpenseCard(
              title: 'Chi trong ca (lấy từ két)',
              items: d.items,
              dayExpense: d.dayExpense,
            ),
            const SizedBox(height: 8),
            const TodayClosings(),
            const SizedBox(height: 12),
            money(
              'Tiền đầu ca (có sẵn trong két)',
              _opening,
              hint: 'Tiền lẻ để thối',
            ),
            money('Tiền đếm được trong két', _counted),
            Container(
              padding: const EdgeInsets.all(14),
              margin: const EdgeInsets.only(bottom: 12),
              decoration: BoxDecoration(
                color: !hasCount
                    ? const Color(0xFFDFE5EF)
                    : diff == 0
                    ? const Color(0xFFE8F5E9)
                    : const Color(0xFFFFEBEE),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                children: [
                  if (d.expense > 0 || d.otherIncome > 0)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Text(
                        'Đầu ca ${formatMoney(_v(_opening))} + bán TM ${formatMoney(d.cash)}'
                        '${d.otherIncome > 0 ? ' + thu khác ${formatMoney(d.otherIncome)}' : ''}'
                        '${d.expense > 0 ? ' − chi ${formatMoney(d.expense)}' : ''}',
                        style: const TextStyle(fontSize: 13),
                      ),
                    ),
                  _row('Két phải có', '${formatMoney(expected)}đ'),
                  if (hasCount)
                    _row(
                      diff == 0
                          ? 'Khớp'
                          : diff > 0
                          ? 'Dư'
                          : 'Thiếu',
                      '${formatMoney(diff.abs())}đ',
                      bold: true,
                      color: diff == 0 ? AppColors.success : AppColors.danger,
                    ),
                ],
              ),
            ),
            _summary(d, hasCount ? _v(_counted) : expected, hasCount),
            money('Rút ra nộp chủ quán', _withdrawn, hint: 'Không bắt buộc'),
            if (hasCount)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(
                  'Để lại két cho ca sau: ${formatMoney((_v(_counted) - _v(_withdrawn)).clamp(0, _v(_counted)))}đ',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
            TextField(
              controller: _note,
              decoration: const InputDecoration(
                labelText: 'Ghi chú (VD: lý do thiếu tiền)',
              ),
            ),
            const SizedBox(height: 20),
            SizedBox(
              height: 54,
              child: FilledButton.icon(
                icon: const Icon(Icons.lock_clock),
                label: Text(_busy ? 'Đang chốt...' : 'Chốt ca và in phiếu'),
                onPressed: _busy ? null : _close,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Tổng kết ca: tiền mặt trong két + CK ngân hàng + MoMo = Tổng tiền ca.
  Widget _summary(ShiftCash d, int cashInDrawer, bool counted) => Container(
    padding: const EdgeInsets.all(14),
    margin: const EdgeInsets.only(bottom: 12),
    decoration: BoxDecoration(
      color: Colors.white,
      border: Border.all(color: AppColors.primary, width: 2),
      borderRadius: BorderRadius.circular(12),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Tổng kết ca',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 4),
        _row(
          counted ? 'Tiền mặt trong két (đếm)' : 'Tiền mặt trong két (phải có)',
          '${formatMoney(cashInDrawer)}đ',
        ),
        _row('CK ngân hàng', '${formatMoney(d.transfer - d.momo)}đ'),
        _row('MoMo', '${formatMoney(d.momo)}đ'),
        const Divider(),
        Row(
          children: [
            const Text(
              'TỔNG TIỀN CA',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900),
            ),
            const Spacer(),
            Text(
              '${formatMoney(cashInDrawer + d.transfer)}đ',
              style: const TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w900,
                color: AppColors.primary,
              ),
            ),
          ],
        ),
      ],
    ),
  );

  Widget _row(String l, String r, {bool bold = false, Color? color}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      children: [
        Text(l, style: const TextStyle(fontSize: 15)),
        const Spacer(),
        Text(
          r,
          style: TextStyle(
            fontSize: bold ? 18 : 15,
            fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
            color: color,
          ),
        ),
      ],
    ),
  );
}

class _History extends StatelessWidget {
  const _History();

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<(CashClosing, String)>>(
      stream: context.read<AppDatabase>().watchClosings(),
      builder: (context, snap) {
        final list = snap.data ?? const [];
        if (list.isEmpty) {
          return const Center(child: Text('Chưa có lần chốt ca nào'));
        }
        return ListView(
          padding: const EdgeInsets.all(12),
          children: [
            for (final (c, name) in list)
              Builder(
                builder: (context) {
                  final diff = c.diff;
                  return Card(
                    child: ListTile(
                      onTap: () => showClosingDetail(context, c, name),
                      leading: CircleAvatar(
                        backgroundColor: diff == 0
                            ? AppColors.success
                            : AppColors.danger,
                        foregroundColor: Colors.white,
                        child: Icon(
                          diff == 0 ? Icons.check : Icons.priority_high,
                        ),
                      ),
                      title: Text(
                        '${fmtDate(c.closedAt)} ${fmtTime(c.closedAt)} · $name',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: Text(
                        'Tiền mặt ${formatMoney(c.cashSales)}đ · CK + MoMo ${formatMoney(c.transferSales)}đ · '
                        'tổng tiền ca ${formatMoney(c.totalMoney)}đ · '
                        'chi ${formatMoney(c.expenseTotal)}đ'
                        '${c.otherIncome > 0 ? ' · thu khác ${formatMoney(c.otherIncome)}đ' : ''}'
                        ' · đếm ${formatMoney(c.counted)}đ · rút ${formatMoney(c.withdrawn)}đ'
                        '${(c.note ?? '').isNotEmpty ? '\n${c.note}' : ''}',
                      ),
                      trailing: Text(
                        diff == 0
                            ? 'Khớp'
                            : '${diff > 0 ? 'Dư' : 'Thiếu'} ${formatMoney(diff.abs())}',
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          color: diff == 0
                              ? AppColors.success
                              : AppColors.danger,
                        ),
                      ),
                    ),
                  );
                },
              ),
          ],
        );
      },
    );
  }
}

Widget _line(String l, String r, {bool bold = false, Color? color}) => Padding(
  padding: const EdgeInsets.symmetric(vertical: 3),
  child: Row(
    children: [
      Expanded(child: Text(l, style: const TextStyle(fontSize: 15))),
      Text(
        r,
        style: TextStyle(
          fontSize: bold ? 17 : 15,
          fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
          color: color,
        ),
      ),
    ],
  ),
);

/// Khung các khoản chi (và thu khác) trong ca, mỗi dòng có người nhập.
class ExpenseCard extends StatelessWidget {
  const ExpenseCard({
    super.key,
    required this.title,
    required this.items,
    this.dayExpense,
  });
  final String title;
  final List<(Expense, String)> items;
  final int? dayExpense;

  @override
  Widget build(BuildContext context) {
    final chi = items.where((x) => x.$1.kind == 'chi').toList();
    final thu = items.where((x) => x.$1.kind == 'thu').toList();
    int sum(List<(Expense, String)> l) => l.fold(0, (a, x) => a + x.$1.amount);
    Widget item((Expense, String) x) {
      final e = x.$1;
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 48,
              child: Text(
                fmtTime(e.at),
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${e.category}${(e.note ?? '').isNotEmpty ? ' · ${e.note}' : ''}',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  Text(
                    'Người nhập: ${x.$2}',
                    style: const TextStyle(fontSize: 13),
                  ),
                ],
              ),
            ),
            Text(
              '${e.kind == 'thu' ? '+' : '−'}${formatMoney(e.amount)}đ',
              style: TextStyle(
                fontWeight: FontWeight.w700,
                color: e.kind == 'thu' ? AppColors.success : AppColors.danger,
              ),
            ),
          ],
        ),
      );
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              title,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 6),
            if (chi.isEmpty) const Text('Không có khoản chi nào'),
            for (final x in chi) item(x),
            if (thu.isNotEmpty) ...[
              const Divider(),
              const Text(
                'Thu khác (bỏ vào két)',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              for (final x in thu) item(x),
            ],
            const Divider(),
            _line(
              'Tổng chi trong ca',
              '${formatMoney(sum(chi))}đ',
              bold: true,
              color: AppColors.danger,
            ),
            if (thu.isNotEmpty)
              _line('Tổng thu khác', '${formatMoney(sum(thu))}đ', bold: true),
            if (dayExpense != null)
              _line('Tổng chi cả ngày hôm nay', '${formatMoney(dayExpense!)}đ'),
          ],
        ),
      ),
    );
  }
}

/// Các ca đã chốt hôm nay: ai mở màn chốt ca cũng thấy.
class TodayClosings extends StatelessWidget {
  const TodayClosings({super.key});

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    return StreamBuilder<List<(CashClosing, String)>>(
      stream: context.read<AppDatabase>().watchClosings(
        since: DateTime(now.year, now.month, now.day),
      ),
      builder: (context, snap) {
        final list = (snap.data ?? const <(CashClosing, String)>[]).reversed
            .toList();
        final db = context.read<AppDatabase>();
        return FutureBuilder<Map<String, int>>(
          future: _momo(db, list),
          builder: (context, momoSnap) =>
              _card(context, list, momoSnap.data ?? const {}),
        );
      },
    );
  }

  static Future<Map<String, int>> _momo(
    AppDatabase db,
    List<(CashClosing, String)> list,
  ) async => {for (final (c, _) in list) c.id: await db.closingMomo(c)};

  Widget _card(
    BuildContext context,
    List<(CashClosing, String)> list,
    Map<String, int> momoOf,
  ) {
    var cash = 0, bank = 0, momo = 0, chi = 0, thu = 0, total = 0;
    for (final (c, _) in list) {
      final m = momoOf[c.id] ?? 0;
      cash += c.cashSales;
      bank += c.transferSales - m;
      momo += m;
      chi += c.expenseTotal;
      thu += c.otherIncome;
      total += c.totalMoney;
    }
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Các ca đã chốt hôm nay',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 4),
            if (list.isEmpty) const Text('Hôm nay chưa chốt ca nào'),
            for (final (c, name) in list)
              InkWell(
                onTap: () => showClosingDetail(context, c, name),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${fmtTime(c.fromTime)} - ${fmtTime(c.closedAt)} · $name',
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              'Bán TM ${formatMoney(c.cashSales)} · CK NH ${formatMoney(c.transferSales - (momoOf[c.id] ?? 0))}'
                              ' · MoMo ${formatMoney(momoOf[c.id] ?? 0)}'
                              ' · chi ${formatMoney(c.expenseTotal)}'
                              '${c.otherIncome > 0 ? ' · thu khác ${formatMoney(c.otherIncome)}' : ''}'
                              ' · két đếm ${formatMoney(c.counted)}',
                              style: const TextStyle(fontSize: 13),
                            ),
                            Text(
                              'Tổng tiền ca: ${formatMoney(c.totalMoney)}đ',
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                                color: AppColors.primary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Text(
                        c.diff == 0
                            ? 'Khớp'
                            : '${c.diff > 0 ? 'Dư' : 'Thiếu'} ${formatMoney(c.diff.abs())}',
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          color: c.diff == 0
                              ? AppColors.success
                              : AppColors.danger,
                        ),
                      ),
                      const Icon(Icons.chevron_right),
                    ],
                  ),
                ),
              ),
            if (list.length > 1) ...[
              const Divider(),
              _line('Cả ngày: bán tiền mặt', '${formatMoney(cash)}đ'),
              _line('Cả ngày: CK ngân hàng', '${formatMoney(bank)}đ'),
              _line('Cả ngày: MoMo', '${formatMoney(momo)}đ'),
              if (thu > 0) _line('Cả ngày: thu khác', '${formatMoney(thu)}đ'),
              _line('Cả ngày: tổng chi', '${formatMoney(chi)}đ'),
              _line(
                'Cả ngày: tổng tiền các ca',
                '${formatMoney(total)}đ',
                bold: true,
                color: AppColors.primary,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Chi tiết một lần chốt ca, kèm từng khoản chi trong ca đó.
Future<void> showClosingDetail(
  BuildContext context,
  CashClosing c,
  String name,
) async {
  final db = context.read<AppDatabase>();
  final items = await db.closingExpenses(c);
  final momo = await db.closingMomo(c);
  if (!context.mounted) return;
  final nowChi = items
      .where((x) => x.$1.kind == 'chi')
      .fold(0, (a, x) => a + x.$1.amount);
  await showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text('Ca ${fmtTime(c.fromTime)} - ${fmtTime(c.closedAt)} · $name'),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _line('Ngày', fmtDate(c.closedAt)),
              _line('Số đơn', '${c.orderCount}'),
              _line('Tiền đầu ca', '${formatMoney(c.openingCash)}đ'),
              _line('Bán tiền mặt', '${formatMoney(c.cashSales)}đ'),
              _line('CK ngân hàng', '${formatMoney(c.transferSales - momo)}đ'),
              _line('MoMo', '${formatMoney(momo)}đ'),
              if (c.otherIncome > 0)
                _line('Thu khác', '${formatMoney(c.otherIncome)}đ'),
              _line('Chi trong ca', '${formatMoney(c.expenseTotal)}đ'),
              _line('Két phải có', '${formatMoney(c.expected)}đ'),
              _line('Đếm được', '${formatMoney(c.counted)}đ'),
              _line(
                c.diff == 0 ? 'Khớp' : (c.diff > 0 ? 'Dư' : 'Thiếu'),
                '${formatMoney(c.diff.abs())}đ',
                bold: true,
                color: c.diff == 0 ? AppColors.success : AppColors.danger,
              ),
              _line('Rút nộp chủ quán', '${formatMoney(c.withdrawn)}đ'),
              const Divider(),
              _line(
                'Tổng tiền ca (két + CK + MoMo)',
                '${formatMoney(c.totalMoney)}đ',
                bold: true,
                color: AppColors.primary,
              ),
              if ((c.note ?? '').isNotEmpty) Text('Ghi chú: ${c.note}'),
              const SizedBox(height: 8),
              ExpenseCard(title: 'Các khoản chi trong ca', items: items),
              if (nowChi != c.expenseTotal)
                Text(
                  'Lưu ý: sổ thu chi hiện tại có tổng chi ${formatMoney(nowChi)}đ, '
                  'khác lúc chốt (${formatMoney(c.expenseTotal)}đ) vì có khoản được sửa / xóa sau khi chốt.',
                  style: const TextStyle(color: AppColors.danger),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Đóng'),
        ),
      ],
    ),
  );
}
