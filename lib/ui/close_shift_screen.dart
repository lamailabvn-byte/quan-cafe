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
    final expected = _v(_opening) + d.cash;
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
                  final diff = c.counted - (c.openingCash + c.cashSales);
                  return Card(
                    child: ListTile(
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
                        'Tiền mặt ${formatMoney(c.cashSales)}đ · CK ${formatMoney(c.transferSales)}đ · '
                        'đếm ${formatMoney(c.counted)}đ · rút ${formatMoney(c.withdrawn)}đ'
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
