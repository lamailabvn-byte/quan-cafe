import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../data/database.dart';
import '../printing/escpos.dart' show CupLabel;
import '../printing/money.dart';
import '../printing/printer_service.dart';
import 'theme.dart';

/// Các thao tác trong màn hình gọi món (dùng chung cho máy tính tiền và điện thoại):
/// hủy hóa đơn, giảm giá, chuyển bàn, gộp bàn, in tạm tính, số khách, khách hàng.

Future<void> cancelOrderAction(
  BuildContext context,
  Order order,
  List<OrderItem> items,
) async {
  final db = context.read<AppDatabase>();
  final nav = Navigator.of(context);
  if (items.isNotEmpty) {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Hủy hóa đơn ${order.tableLabel ?? ''}?'),
        content: const Text('Tất cả món đã gọi của bàn này sẽ bị xóa.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Không'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Hủy hóa đơn'),
          ),
        ],
      ),
    );
    if (ok != true) return;
  }
  await db.cancelOrder(order.id);
  nav.pop();
}

/// Chuyển bàn: chọn một bàn trống, cả hóa đơn chuyển sang đó.
Future<void> moveTableAction(BuildContext context, Order order) async {
  final db = context.read<AppDatabase>();
  final count = int.tryParse(await db.getSetting('table_count') ?? '') ?? 40;
  final open = {for (final o in await db.watchOpenOrders().first) o.tableLabel};
  if (!context.mounted) return;
  final free = [
    for (var i = 1; i <= count; i++)
      if (!open.contains('Bàn $i')) 'Bàn $i',
  ];
  final target = await _pickTable(
    context,
    title: 'Chuyển ${order.tableLabel ?? ''} sang bàn',
    labels: free,
    busy: false,
    empty: 'Không còn bàn trống',
  );
  if (target == null) return;
  await db.moveOrder(order.id, target);
}

/// Gộp bàn: chọn một bàn đang có khách, món của bàn đó gộp vào bàn này.
Future<void> mergeTableAction(BuildContext context, Order order) async {
  final db = context.read<AppDatabase>();
  final messenger = ScaffoldMessenger.of(context);
  final others = [
    for (final o in await db.watchOpenOrders().first)
      if (o.id != order.id && o.tableLabel != null) o,
  ];
  if (!context.mounted) return;
  final labels = [for (final o in others) o.tableLabel!]..sort(_byTableNumber);
  final pick = await _pickTable(
    context,
    title: 'Gộp bàn nào vào ${order.tableLabel ?? ''}?',
    labels: labels,
    busy: true,
    empty: 'Không có bàn nào khác đang có khách',
  );
  if (pick == null) return;
  final from = others.firstWhere((o) => o.tableLabel == pick);
  await db.moveOrder(from.id, order.tableLabel!);
  messenger.showSnackBar(
    SnackBar(content: Text('Đã gộp $pick vào ${order.tableLabel}')),
  );
}

int _byTableNumber(String a, String b) {
  int n(String s) => int.tryParse(s.replaceAll(RegExp(r'\D'), '')) ?? 0;
  final pa = a.startsWith('Bàn'), pb = b.startsWith('Bàn');
  if (pa != pb) return pa ? -1 : 1;
  return n(a).compareTo(n(b));
}

Future<String?> _pickTable(
  BuildContext context, {
  required String title,
  required List<String> labels,
  required bool busy,
  required String empty,
}) => showDialog<String>(
  context: context,
  builder: (ctx) => AlertDialog(
    title: Text(title),
    content: SizedBox(
      width: 520,
      child: labels.isEmpty
          ? Text(empty)
          : GridView.extent(
              shrinkWrap: true,
              maxCrossAxisExtent: 96,
              mainAxisSpacing: 8,
              crossAxisSpacing: 8,
              childAspectRatio: 1.2,
              children: [
                for (final l in labels)
                  Material(
                    color: busy ? AppColors.tableBusy : AppColors.primary,
                    borderRadius: BorderRadius.circular(10),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: () => Navigator.pop(ctx, l),
                      child: Center(
                        child: Padding(
                          padding: const EdgeInsets.all(4),
                          child: Text(
                            l.replaceFirst('Bàn ', ''),
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                              fontSize: l.startsWith('Bàn') ? 22 : 14,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(ctx),
        child: const Text('Đóng'),
      ),
    ],
  ),
);

/// Giảm giá: chọn nhanh theo % hoặc nhập số tiền.
Future<void> discountAction(
  BuildContext context,
  Order order,
  OrderExtra? extra,
) async {
  final db = context.read<AppDatabase>();
  final result = await showDialog<(int, int)>(
    context: context,
    builder: (_) => _DiscountDialog(
      subtotal: order.subtotal,
      percent: extra?.discountPercent ?? 0,
      amount: (extra?.discountPercent ?? 0) > 0 ? 0 : order.discount,
    ),
  );
  if (result == null) return;
  await db.setOrderDiscount(order.id, percent: result.$1, amount: result.$2);
}

class _DiscountDialog extends StatefulWidget {
  const _DiscountDialog({
    required this.subtotal,
    required this.percent,
    required this.amount,
  });
  final int subtotal;
  final int percent;
  final int amount;

  @override
  State<_DiscountDialog> createState() => _DiscountDialogState();
}

class _DiscountDialogState extends State<_DiscountDialog> {
  late int _pct = widget.percent;
  late final _amount = TextEditingController(
    text: widget.amount > 0 ? '${widget.amount}' : '',
  );

  int get _value => _pct > 0
      ? widget.subtotal * _pct ~/ 100
      : (int.tryParse(_amount.text) ?? 0).clamp(0, widget.subtotal);

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Giảm giá'),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Giảm theo %'),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final p in [5, 10, 15, 20, 30, 50, 100])
                  ChoiceChip(
                    label: Text(
                      '$p%',
                      style: const TextStyle(fontSize: 16),
                    ),
                    selected: _pct == p,
                    showCheckmark: false,
                    onSelected: (_) => setState(() {
                      _pct = _pct == p ? 0 : p;
                      _amount.clear();
                    }),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _amount,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: const InputDecoration(
                labelText: 'Hoặc giảm số tiền (đ)',
                isDense: true,
              ),
              onChanged: (_) => setState(() => _pct = 0),
            ),
            const SizedBox(height: 14),
            Text(
              'Giảm ${formatMoney(_value)}đ, còn ${formatMoney(widget.subtotal - _value)}đ',
              style: const TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 16,
                color: AppColors.primary,
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, (0, 0)),
          child: const Text('Bỏ giảm giá'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Đóng'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(
            context,
            (_pct, _pct > 0 ? 0 : int.tryParse(_amount.text) ?? 0),
          ),
          child: const Text('Áp dụng'),
        ),
      ],
    );
  }
}

/// Số khách: nút - / + to cho màn hình cảm ứng.
Future<void> guestsAction(
  BuildContext context,
  Order order,
  OrderExtra? extra,
) async {
  final db = context.read<AppDatabase>();
  var n = extra?.guests ?? 1;
  final result = await showDialog<int>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) => AlertDialog(
        title: const Text('Số khách'),
        content: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton.filledTonal(
              iconSize: 36,
              onPressed: n > 1 ? () => setState(() => n--) : null,
              icon: const Icon(Icons.remove),
            ),
            SizedBox(
              width: 90,
              child: Text(
                '$n',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 40,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            IconButton.filledTonal(
              iconSize: 36,
              onPressed: () => setState(() => n++),
              icon: const Icon(Icons.add),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Đóng'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, n),
            child: const Text('Lưu'),
          ),
        ],
      ),
    ),
  );
  if (result != null) await db.setOrderGuests(order.id, result);
}

/// Tên khách hàng (khách quen, ghi chú) cho hóa đơn.
Future<void> customerAction(
  BuildContext context,
  Order order,
  OrderExtra? extra,
) async {
  final db = context.read<AppDatabase>();
  final ctrl = TextEditingController(text: extra?.customer ?? '');
  final result = await showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Khách hàng'),
      content: SizedBox(
        width: 380,
        child: TextField(
          controller: ctrl,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(hintText: 'Tên khách / ghi chú'),
          onSubmitted: (v) => Navigator.pop(ctx, v),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Đóng'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, ctrl.text),
          child: const Text('Lưu'),
        ),
      ],
    ),
  );
  if (result != null) await db.setOrderCustomer(order.id, result);
}

/// In phiếu tạm tính bằng máy in hóa đơn (khách xem trước khi trả tiền).
Future<void> printProvisionalAction(BuildContext context, Order order) async {
  final db = context.read<AppDatabase>();
  final messenger = ScaffoldMessenger.of(context);
  final printer = PrinterService(db);
  try {
    if (!printer.supported) {
      throw UnsupportedError('Máy này không in được, hãy in ở máy tính tiền');
    }
    await printer.printReceipt(order.id, provisional: true);
    messenger.showSnackBar(const SnackBar(content: Text('Đã in phiếu tạm tính')));
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text('Không in được: $e')));
  }
}

/// In tem dán ly (chọn món cần dán tem) và phiếu tạm tính.
Future<void> printLabelsAction(
  BuildContext context,
  Order order,
  List<OrderItem> items,
) async {
  final db = context.read<AppDatabase>();
  final messenger = ScaffoldMessenger.of(context);
  final printer = PrinterService(db);
  if (!printer.supported) {
    messenger.showSnackBar(
      const SnackBar(
        content: Text('Máy này không in được, hãy in ở máy tính tiền'),
      ),
    );
    return;
  }
  if (items.isEmpty) return;
  final picked = {for (final i in items) i.id};
  var receipt = true;
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) => AlertDialog(
        title: const Text('In tem dán & phiếu'),
        content: SizedBox(
          width: 420,
          child: ListView(
            shrinkWrap: true,
            children: [
              for (final i in items)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: picked.contains(i.id),
                  title: Text(i.productName),
                  secondary: Text(
                    '${i.quantity} tem',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  onChanged: (v) => setState(
                    () => v! ? picked.add(i.id) : picked.remove(i.id),
                  ),
                ),
              const Divider(),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: receipt,
                title: const Text('In kèm phiếu tạm tính'),
                onChanged: (v) => setState(() => receipt = v!),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Đóng'),
          ),
          FilledButton.icon(
            icon: const Icon(Icons.print),
            onPressed: () => Navigator.pop(ctx, true),
            label: const Text('In'),
          ),
        ],
      ),
    ),
  );
  if (ok != true) return;
  final chosen = items.where((i) => picked.contains(i.id)).toList();
  final count = chosen.fold<int>(0, (s, i) => s + i.quantity);
  final now = DateTime.now();
  var n = 0;
  final labels = [
    for (final i in chosen)
      for (var k = 0; k < i.quantity; k++)
        CupLabel(
          product: i.productName,
          table: order.tableLabel ?? '',
          index: ++n,
          count: count,
          time: now,
          note: i.note,
        ),
  ];
  try {
    await printer.printCupLabels(labels);
    if (receipt) await printer.printReceipt(order.id, provisional: true);
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          'Đã in ${labels.length} tem${receipt ? ' và phiếu tạm tính' : ''}',
        ),
      ),
    );
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text('Không in được: $e')));
  }
}
