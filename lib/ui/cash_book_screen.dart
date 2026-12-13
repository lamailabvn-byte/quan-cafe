import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../auth/auth_service.dart';
import '../data/database.dart';
import '../printing/money.dart';
import '../reports/excel_export.dart';
import 'common.dart';
import 'theme.dart';

const expenseCategories = [
  'Đá',
  'Sữa',
  'Cà phê hạt',
  'Đường',
  'Trái cây',
  'Ly, ống hút, túi',
  'Gas',
  'Điện',
  'Nước',
  'Internet',
  'Tiền mặt bằng',
  'Lương',
  'Sửa chữa',
  'Khác',
];
const incomeCategories = ['Bán ve chai', 'Khách gửi thêm', 'Thu khác'];

/// Sổ thu chi: ghi các khoản chi / thu ngoài bán hàng, xem lời lỗ theo ngày, tháng.
/// Lời / lỗ = Doanh thu bán + Thu khác − Chi − Giá vốn món đã bán (theo giá nhập).
class CashBookScreen extends StatefulWidget {
  const CashBookScreen({super.key, this.initialTab = 0});
  final int initialTab;

  @override
  State<CashBookScreen> createState() => _CashBookScreenState();
}

class _CashBookScreenState extends State<CashBookScreen> {
  DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);
  bool _year = false;
  bool _exporting = false;

  DateTime get _from => _year ? DateTime(_month.year) : _month;
  DateTime get _to => _year
      ? DateTime(_month.year + 1)
      : DateTime(_month.year, _month.month + 1);

  void _shift(int d) => setState(
    () => _month = _year
        ? DateTime(_month.year + d, _month.month)
        : DateTime(_month.year, _month.month + d),
  );

  Future<void> _export() async {
    final m = ScaffoldMessenger.of(context);
    setState(() => _exporting = true);
    try {
      final bytes = await ExcelExport(context.read<AppDatabase>())
          .cashBook(_from, _to);
      final name = _year
          ? 'SoThuChi_${_month.year}.xlsx'
          : 'SoThuChi_${_month.year}${two(_month.month)}.xlsx';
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
    final db = context.read<AppDatabase>();
    final auth = context.watch<AuthService?>();
    // Nhân viên (không phải chủ quán / Admin): chỉ xem khoản mình nhập,
    // không thấy Lời / lỗ, tổng tiền, Excel để khỏi lộ số liệu quán.
    if (!(auth?.isOwner ?? false)) return _ownOnly(db, auth?.current?.id);
    return DefaultTabController(
      length: 2,
      initialIndex: widget.initialTab,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Sổ thu chi'),
          bottom: const TabBar(
            tabs: [
              Tab(icon: Icon(Icons.trending_up), text: 'Lời / lỗ'),
              Tab(icon: Icon(Icons.list_alt), text: 'Các khoản thu chi'),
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
                label: Text(_exporting ? 'Đang xuất...' : 'Excel'),
              ),
            ),
          ],
        ),
        floatingActionButton: Builder(
          builder: (context) => FloatingActionButton.extended(
            onPressed: () => showExpenseDialog(context),
            icon: const Icon(Icons.add),
            label: const Text('Ghi thu / chi'),
          ),
        ),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
              child: Row(
                children: [
                  IconButton(
                    onPressed: () => _shift(-1),
                    icon: const Icon(Icons.chevron_left),
                  ),
                  Expanded(
                    child: Text(
                      _year
                          ? 'Năm ${_month.year}'
                          : 'Tháng ${_month.month}/${_month.year}',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () => _shift(1),
                    icon: const Icon(Icons.chevron_right),
                  ),
                  SegmentedButton<bool>(
                    showSelectedIcon: false,
                    segments: const [
                      ButtonSegment(value: false, label: Text('Tháng')),
                      ButtonSegment(value: true, label: Text('Năm')),
                    ],
                    selected: {_year},
                    onSelectionChanged: (v) => setState(() => _year = v.first),
                  ),
                ],
              ),
            ),
            Expanded(
              child: StreamBuilder<List<Expense>>(
                stream: db.watchExpenses(_from, _to),
                builder: (context, snap) {
                  final list = snap.data ?? const <Expense>[];
                  return TabBarView(
                    children: [
                      _ProfitTab(
                        key: ValueKey('$_from$_year${list.length}'),
                        from: _from,
                        to: _to,
                        monthly: _year,
                        stamp: list,
                      ),
                      _ExpenseList(list: list),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

extension on _CashBookScreenState {
  Widget _ownOnly(AppDatabase db, String? me) => Scaffold(
    appBar: AppBar(title: const Text('Sổ thu chi (khoản tôi nhập)')),
    floatingActionButton: Builder(
      builder: (context) => FloatingActionButton.extended(
        onPressed: () => showExpenseDialog(context),
        icon: const Icon(Icons.add),
        label: const Text('Ghi thu / chi'),
      ),
    ),
    body: Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
          child: Row(
            children: [
              IconButton(
                onPressed: () => _shift(-1),
                icon: const Icon(Icons.chevron_left),
              ),
              Expanded(
                child: Text(
                  'Tháng ${_month.month}/${_month.year}',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              IconButton(
                onPressed: () => _shift(1),
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          ),
        ),
        Expanded(
          child: StreamBuilder<List<Expense>>(
            stream: db.watchExpenses(
              _month,
              DateTime(_month.year, _month.month + 1),
            ),
            builder: (context, snap) => _ExpenseList(
              list: [
                for (final e in snap.data ?? const <Expense>[])
                  if (me != null && e.staffId == me) e,
              ],
              ownOnly: true,
            ),
          ),
        ),
      ],
    ),
  );
}

class _ProfitTab extends StatelessWidget {
  const _ProfitTab({
    super.key,
    required this.from,
    required this.to,
    required this.monthly,
    required this.stamp,
  });
  final DateTime from, to;
  final bool monthly;
  final List<Expense> stamp;

  @override
  Widget build(BuildContext context) {
    final db = context.read<AppDatabase>();
    return FutureBuilder<List<ProfitRow>>(
      future: db.profitByPeriod(from, to, monthly: monthly),
      builder: (context, snap) {
        if (!snap.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final rows = snap.data!;
        final t = ProfitRow(from);
        for (final r in rows) {
          t
            ..revenue += r.revenue
            ..otherIncome += r.otherIncome
            ..expense += r.expense
            ..stockCost += r.stockCost;
        }
        return ListView(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 90),
          children: [
            _Summary(t),
            const SizedBox(height: 12),
            Text(
              monthly ? 'Theo từng tháng' : 'Theo từng ngày',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 4),
            if (rows.isEmpty)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: Text('Chưa có số liệu')),
              ),
            for (final r in rows)
              Card(
                child: ListTile(
                  title: Text(
                    monthly
                        ? 'Tháng ${r.period.month}/${r.period.year}'
                        : fmtDate(r.period),
                  ),
                  subtitle: Text(
                    'Thu ${formatMoney(r.totalIn)}đ · '
                    'Chi ${formatMoney(r.totalOut)}đ',
                  ),
                  trailing: _ProfitText(r.profit, size: 16),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _ProfitText extends StatelessWidget {
  const _ProfitText(this.v, {this.size = 14});
  final int v;
  final double size;
  @override
  Widget build(BuildContext context) => Text(
    '${v >= 0 ? '+' : '−'}${formatMoney(v.abs())}đ',
    style: TextStyle(
      fontSize: size,
      fontWeight: FontWeight.bold,
      color: v >= 0 ? const Color(0xFF2E7D32) : AppColors.danger,
    ),
  );
}

class _Summary extends StatelessWidget {
  const _Summary(this.t);
  final ProfitRow t;

  @override
  Widget build(BuildContext context) {
    Widget line(String a, int v, {bool minus = false}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Expanded(child: Text(a, style: const TextStyle(fontSize: 15))),
          Text(
            '${minus ? '− ' : ''}${formatMoney(v)}đ',
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
    return Card(
      color: const Color(0xFFFFFBF5),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            line('Doanh thu bán hàng', t.revenue),
            line('Thu khác', t.otherIncome),
            line('Chi (đá, sữa, điện nước, lương...)', t.expense, minus: true),
            line('Giá vốn hàng đã bán', t.stockCost, minus: true),
            const Divider(height: 20),
            Row(
              children: [
                Expanded(
                  child: Text(
                    t.profit >= 0 ? 'LỜI' : 'LỖ',
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
                _ProfitText(t.profit, size: 24),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ExpenseList extends StatelessWidget {
  const _ExpenseList({required this.list, this.ownOnly = false});
  final List<Expense> list;

  /// Nhân viên xem khoản của chính mình: được sửa, không được xóa.
  final bool ownOnly;

  @override
  Widget build(BuildContext context) {
    if (list.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'Chưa ghi khoản nào.\nBấm "Ghi thu / chi" để thêm tiền đá, sữa, '
            'điện nước, lương...',
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    final db = context.read<AppDatabase>();
    final canDelete = context.watch<AuthService?>()?.isOwner ?? false;
    return StreamBuilder<DateTime?>(
      stream: db.watchLastClosedAt(),
      builder: (context, closedSnap) {
        final closedAt = closedSnap.data;
        // Nhân viên không sửa được khoản đã nằm trong ca đã chốt.
        bool canEdit(Expense e) =>
            canDelete ||
            (ownOnly && (closedAt == null || e.at.isAfter(closedAt)));
        return StreamBuilder<List<StaffData>>(
          stream: db.watchAllStaff(),
          builder: (context, snap) {
            final names = {
              for (final s in snap.data ?? const <StaffData>[]) s.id: s.name,
            };
            return _list(context, db, canEdit, canDelete, names);
          },
        );
      },
    );
  }

  Widget _list(
    BuildContext context,
    AppDatabase db,
    bool Function(Expense) canEdit,
    bool canDelete,
    Map<String, String> names,
  ) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 90),
      children: [
        for (final e in list)
          Card(
            child: ListTile(
              leading: CircleAvatar(
                backgroundColor: e.kind == 'thu'
                    ? const Color(0xFFE8F5E9)
                    : const Color(0xFFFDECEA),
                child: Icon(
                  e.kind == 'thu' ? Icons.south_west : Icons.north_east,
                  color: e.kind == 'thu'
                      ? const Color(0xFF2E7D32)
                      : AppColors.danger,
                ),
              ),
              title: Text(e.category),
              subtitle: Text(
                [
                  '${fmtDate(e.at)} ${fmtTime(e.at)}',
                  if (e.note != null) e.note!,
                  'Người nhập: ${names[e.staffId] ?? (e.staffId == null ? 'không rõ' : '?')}',
                ].join(' · '),
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _ProfitText(e.kind == 'thu' ? e.amount : -e.amount),
                  if (canEdit(e)) ...[
                    const SizedBox(width: 4),
                    IconButton(
                      tooltip: 'Sửa',
                      icon: const Icon(Icons.edit, color: AppColors.primary),
                      onPressed: () => showExpenseDialog(context, edit: e),
                    ),
                    if (canDelete)
                      IconButton(
                        tooltip: 'Xóa',
                        icon: const Icon(
                          Icons.delete_outline,
                          color: AppColors.danger,
                        ),
                        onPressed: () => _confirmDelete(context, db, e),
                      ),
                  ],
                ],
              ),
            ),
          ),
        if (!ownOnly)
          const Padding(
            padding: EdgeInsets.all(8),
            child: Text(
              'Giá vốn = số món đã bán × giá nhập 1 đơn vị (từ phiếu nhập kho có ghi tiền). '
              'Tiền nhập hàng đã ghi ở Nhập kho thì không cần ghi lại vào sổ chi.',
              style: TextStyle(color: Colors.grey),
            ),
          ),
      ],
    );
  }
}

Future<void> _confirmDelete(
  BuildContext context,
  AppDatabase db,
  Expense e,
) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Xóa khoản này?'),
      content: Text('${e.category}: ${formatMoney(e.amount)}đ'),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('Không'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('Xóa'),
        ),
      ],
    ),
  );
  if (ok == true) await db.deleteExpense(e.id);
}

Future<void> showExpenseDialog(BuildContext context, {Expense? edit}) {
  final db = context.read<AppDatabase>();
  final auth = context.read<AuthService?>();
  final staffId = auth?.current?.id;
  return showDialog(
    context: context,
    builder: (_) => _ExpenseDialog(
      db: db,
      staffId: staffId,
      edit: edit,
      isOwner: auth?.isOwner ?? false,
    ),
  );
}

class _ExpenseDialog extends StatefulWidget {
  const _ExpenseDialog({
    required this.db,
    this.staffId,
    this.edit,
    this.isOwner = false,
  });
  final AppDatabase db;
  final String? staffId;

  /// Chủ quán / Admin được ghi, sửa cả khoản thuộc ca đã chốt.
  final bool isOwner;
  final Expense? edit;
  @override
  State<_ExpenseDialog> createState() => _ExpenseDialogState();
}

class _ExpenseDialogState extends State<_ExpenseDialog> {
  late final Expense? e = widget.edit;
  late String _kind = e?.kind ?? 'chi';
  late String? _cat = e == null
      ? null
      : (e!.kind == 'chi' ? expenseCategories : incomeCategories).contains(
          e!.category,
        )
      ? e!.category
      : (e!.kind == 'chi' ? 'Khác' : 'Thu khác');
  late final _other = TextEditingController(
    text: e != null && _cat != e!.category ? e!.category : '',
  );
  late final _amount = TextEditingController(text: e?.amount.toString());
  late final _note = TextEditingController(text: e?.note);
  late DateTime _day = e?.at ?? DateTime.now();
  String? _error;

  List<String> get _cats =>
      _kind == 'chi' ? expenseCategories : incomeCategories;

  Future<void> _save() async {
    final amount = int.tryParse(_amount.text.replaceAll('.', '')) ?? 0;
    final cat = (_cat == null || _cat == 'Khác' || _cat == 'Thu khác')
        ? (_other.text.trim().isEmpty ? _cat : _other.text.trim())
        : _cat;
    if (cat == null) return setState(() => _error = 'Chọn khoản');
    if (amount <= 0) return setState(() => _error = 'Nhập số tiền');
    final now = DateTime.now();
    final old = e;
    if (!widget.isOwner) {
      final closedAt = (await widget.db.lastClosing())?.closedAt;
      final at = old != null && dayOnly(_day) == dayOnly(old.at)
          ? old.at
          : dayOnly(_day) == dayOnly(now)
          ? now
          : DateTime(_day.year, _day.month, _day.day, 12);
      if (closedAt != null && !at.isAfter(closedAt)) {
        return setState(
          () => _error =
              'Ca này đã chốt rồi, nhờ chủ quán ghi / sửa khoản này giùm',
        );
      }
    }
    if (old != null) {
      final at = dayOnly(_day) == dayOnly(old.at)
          ? old.at
          : DateTime(_day.year, _day.month, _day.day, 12);
      await widget.db.updateExpense(
        old.id,
        kind: _kind,
        category: cat,
        amount: amount,
        note: _note.text,
        at: at,
      );
      if (mounted) Navigator.pop(context);
      return;
    }
    final at = dayOnly(_day) == dayOnly(now)
        ? now
        : DateTime(_day.year, _day.month, _day.day, 12);
    await widget.db.addExpense(
      kind: _kind,
      category: cat,
      amount: amount,
      note: _note.text,
      staffId: widget.staffId,
      at: at,
    );
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final otherSel = _cat == 'Khác' || _cat == 'Thu khác';
    return AlertDialog(
      title: Text(e == null ? 'Ghi thu / chi' : 'Sửa khoản thu / chi'),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(
                    value: 'chi',
                    icon: Icon(Icons.north_east),
                    label: Text('Chi ra'),
                  ),
                  ButtonSegment(
                    value: 'thu',
                    icon: Icon(Icons.south_west),
                    label: Text('Thu vào'),
                  ),
                ],
                selected: {_kind},
                onSelectionChanged: (v) => setState(() {
                  _kind = v.first;
                  _cat = null;
                }),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final c in _cats)
                    ChoiceChip(
                      label: Text(c),
                      selected: _cat == c,
                      onSelected: (_) => setState(() => _cat = c),
                    ),
                ],
              ),
              if (otherSel) ...[
                const SizedBox(height: 8),
                TextField(
                  controller: _other,
                  decoration: const InputDecoration(labelText: 'Tên khoản'),
                ),
              ],
              const SizedBox(height: 12),
              TextField(
                controller: _amount,
                autofocus: true,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                style: const TextStyle(fontSize: 20),
                decoration: const InputDecoration(
                  labelText: 'Số tiền (đ)',
                  hintText: 'VD: 150000',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _note,
                decoration: const InputDecoration(
                  labelText: 'Ghi chú (không bắt buộc)',
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  const Icon(Icons.event, size: 18),
                  const SizedBox(width: 6),
                  Text('Ngày: ${fmtDate(_day)}'),
                  const Spacer(),
                  TextButton(
                    onPressed: () async {
                      final d = await showDatePicker(
                        context: context,
                        firstDate: DateTime(2024),
                        lastDate: DateTime.now(),
                        initialDate: _day,
                      );
                      if (d != null) setState(() => _day = d);
                    },
                    child: const Text('Đổi ngày'),
                  ),
                ],
              ),
              if (_error != null)
                Text(_error!, style: const TextStyle(color: AppColors.danger)),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Hủy'),
        ),
        FilledButton(onPressed: _save, child: const Text('Lưu')),
      ],
    );
  }
}
