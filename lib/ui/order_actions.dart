import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../auth/auth_service.dart';
import '../data/database.dart';
import '../printing/escpos.dart' show CupLabel;
import '../printing/money.dart';
import '../printing/printer_service.dart';
import 'theme.dart';

/// Các thao tác trong màn hình gọi món (dùng chung cho máy tính tiền và điện thoại):
/// hủy hóa đơn, giảm giá, chuyển bàn, gộp bàn, in tạm tính, số khách, khách hàng.

/// Báo người đang dùng không có quyền làm thao tác này (Admin cấp quyền trong mục Nhân viên).
void noPermission(BuildContext context, String what) {
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      backgroundColor: AppColors.danger,
      content: Text(
        'Bạn không có quyền $what. Nhờ Admin cấp quyền trong mục Nhân viên.',
      ),
    ),
  );
}

Future<void> cancelOrderAction(
  BuildContext context,
  Order order,
  List<OrderItem> items,
) async {
  final db = context.read<AppDatabase>();
  final auth = context.read<AuthService>();
  final staffId = auth.current?.id;
  final nav = Navigator.of(context);
  String? reason;
  if (items.isNotEmpty && !auth.can(Permission.cancelOrder)) {
    noPermission(context, 'hủy hóa đơn');
    return;
  }
  if (items.isNotEmpty) {
    reason = await showDialog<String>(
      context: context,
      builder: (_) => _CancelDialog(order: order, items: items),
    );
    if (reason == null) return;
  }
  await db.cancelOrder(order.id, reason: reason, staffId: staffId);
  nav.pop();
}

/// Hủy hóa đơn bắt buộc chọn hoặc ghi lý do; lưu lại để chủ quán xem trong Lịch sử bán.
class _CancelDialog extends StatefulWidget {
  const _CancelDialog({required this.order, required this.items});
  final Order order;
  final List<OrderItem> items;

  @override
  State<_CancelDialog> createState() => _CancelDialogState();
}

class _CancelDialogState extends State<_CancelDialog> {
  static const presets = [
    'Khách đổi ý',
    'Gọi nhầm món',
    'Khách bỏ về',
    'Hết món',
    'Nhập trùng đơn',
  ];
  String? _preset;
  final _other = TextEditingController();

  String get _reason => [
    _preset,
    _other.text.trim(),
  ].whereType<String>().where((s) => s.isNotEmpty).join(' - ');

  @override
  Widget build(BuildContext context) {
    final count = widget.items.fold<int>(0, (s, i) => s + i.quantity);
    return AlertDialog(
      icon: const Icon(Icons.warning_amber, color: AppColors.danger, size: 36),
      title: Text('Hủy hóa đơn ${widget.order.tableLabel ?? ''}?'),
      content: SizedBox(
        width: 440,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '$count món, ${formatMoney(widget.order.total)}đ sẽ bị hủy. '
              'Lý do và người hủy được lưu lại trong Lịch sử bán.',
            ),
            const SizedBox(height: 14),
            const Text(
              'Lý do hủy (bắt buộc)',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final p in presets)
                  ChoiceChip(
                    label: Text(p),
                    selected: _preset == p,
                    showCheckmark: false,
                    onSelected: (_) =>
                        setState(() => _preset = _preset == p ? null : p),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _other,
              decoration: const InputDecoration(
                labelText: 'Ghi thêm lý do',
                isDense: true,
              ),
              onChanged: (_) => setState(() {}),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Không hủy'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
          onPressed: _reason.isEmpty
              ? null
              : () => Navigator.pop(context, _reason),
          child: const Text('Hủy hóa đơn'),
        ),
      ],
    );
  }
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
  if (!context.read<AuthService>().can(Permission.discount)) {
    noPermission(context, 'giảm giá');
    return;
  }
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
                    label: Text('$p%', style: const TextStyle(fontSize: 16)),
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
          onPressed: () => Navigator.pop(context, (
            _pct,
            _pct > 0 ? 0 : int.tryParse(_amount.text) ?? 0,
          )),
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
    if (!await printer.ready()) {
      throw StateError('Máy này chưa chọn máy in (Cài đặt > Máy in)');
    }
    final r = await printer.printReceipt(order.id, provisional: true);
    messenger.showSnackBar(
      SnackBar(content: Text(r == 'Đã in' ? 'Đã in phiếu tạm tính' : r)),
    );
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
  if (!await printer.ready()) {
    messenger.showSnackBar(
      const SnackBar(
        content: Text('Máy này chưa chọn máy in (Cài đặt > Máy in)'),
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
    var r = await printer.printCupLabels(labels);
    if (receipt) {
      final r2 = await printer.printReceipt(order.id, provisional: true);
      if (r.isEmpty || r == 'Đã in') r = r2;
    }
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          r.isEmpty || r == 'Đã in'
              ? 'Đã in ${labels.length} tem${receipt ? ' và phiếu tạm tính' : ''}'
              : r,
        ),
      ),
    );
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text('Không in được: $e')));
  }
}

/// Gọi món đang sắp hết / đã hết trong kho: cảnh báo đỏ, hỏi lại trước khi thêm.
/// Trả về true nếu vẫn gọi.
Future<bool> confirmLowStock(
  BuildContext context,
  Product p,
  int alreadyInOrder,
) async {
  if (!p.trackStock) return true;
  final left = p.stockQty - alreadyInOrder;
  if (left > p.lowStockThreshold) return true;
  final out = left <= 0;
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: const Color(0xFFFFEBEE),
      icon: Icon(
        out ? Icons.block : Icons.warning_amber_rounded,
        color: AppColors.danger,
        size: 44,
      ),
      title: Text(
        out ? '${p.name} đã HẾT HÀNG' : '${p.name} sắp hết',
        style: const TextStyle(
          color: AppColors.danger,
          fontWeight: FontWeight.bold,
        ),
      ),
      content: Text(
        out
            ? 'Trong kho không còn ${p.name}. Kiểm tra lại trước khi gọi.'
            : 'Chỉ còn ${_fmt(left)} ${p.unit} (mức cảnh báo ${_fmt(p.lowStockThreshold)}). '
                  'Nhớ báo chủ quán nhập thêm.',
        style: const TextStyle(fontSize: 16),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('Không gọi'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('Vẫn gọi'),
        ),
      ],
    ),
  );
  return ok ?? false;
}

String _fmt(double v) =>
    v % 1 == 0 ? v.toInt().toString() : v.toStringAsFixed(1);

/// Ghi chú nhanh cho món đang gọi.
const quickNotes = [
  'Ít đường',
  'Không đường',
  'Nhiều đường',
  'Ít đá',
  'Không đá',
  'Đá riêng',
  'Nhiều sữa',
  'Ít sữa',
  'Nóng',
  'Mang về',
];

Future<void> itemNoteAction(BuildContext context, OrderItem it) async {
  final db = context.read<AppDatabase>();
  final ctrl = TextEditingController(text: it.note ?? '');
  final allTops = await db.toppings();
  final before = {for (final t in await db.lineToppings(it)) t.id};
  final chosen = {...before};
  if (!context.mounted) return;
  final result = await showDialog<String>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) {
        final parts = ctrl.text
            .split(',')
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .toList();
        return AlertDialog(
          title: Text('Ghi chú / topping: ${it.productName}'),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (allTops.isNotEmpty) ...[
                  const Text(
                    'Thêm topping',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 6),
                  _ToppingChips(
                    tops: allTops,
                    chosen: chosen,
                    onChanged: () => setState(() {}),
                  ),
                  const SizedBox(height: 14),
                  const Text(
                    'Ghi chú',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 6),
                ],
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final n in quickNotes)
                      FilterChip(
                        label: Text(n),
                        selected: parts.contains(n),
                        onSelected: (on) => setState(() {
                          final next = [...parts]..remove(n);
                          if (on) next.add(n);
                          ctrl.text = next.join(', ');
                        }),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: ctrl,
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(
                    labelText: 'Ghi chú khác',
                    hintText: 'VD: 1 ly ít đường, 1 ly bình thường',
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, ''),
              child: const Text('Xóa ghi chú'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, ctrl.text),
              child: const Text('Lưu'),
            ),
          ],
        );
      },
    ),
  );
  if (result == null) return;
  await db.setItemNote(it.id, result);
  if (chosen.length != before.length || !chosen.containsAll(before)) {
    await db.setLineToppings(
      it.id,
      allTops.where((t) => chosen.contains(t.id)).toList(),
    );
  }
}

class _ToppingChips extends StatelessWidget {
  const _ToppingChips({
    required this.tops,
    required this.chosen,
    required this.onChanged,
  });
  final List<Product> tops;
  final Set<String> chosen;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [
      for (final t in tops)
        FilterChip(
          label: Text('${t.name} +${formatMoney(t.price)}'),
          selected: chosen.contains(t.id),
          onSelected: (on) {
            on ? chosen.add(t.id) : chosen.remove(t.id);
            onChanged();
          },
        ),
    ],
  );
}

bool isTakeawayOrder(Order o) => (o.tableLabel ?? '').startsWith('Mang về');

/// Bấm một món trong thực đơn: hỏi kho, rồi luôn hiện hộp xác nhận (số lượng, ghi chú,
/// size + topping với đơn mang về). Chỉ khi bấm "Thêm vào bàn" món mới vào đơn.
Future<void> pickProductAction(
  BuildContext context,
  Order order,
  Product p,
  int alreadyInOrder,
) async {
  final db = context.read<AppDatabase>();
  if (!await confirmLowStock(context, p, alreadyInOrder)) return;
  final tops = p.isTopping ? <Product>[] : await db.toppings();
  if (!context.mounted) return;
  final pick = await showAddDialog(
    context,
    p,
    tops,
    takeaway: isTakeawayOrder(order),
    tableLabel: order.tableLabel,
  );
  if (pick == null) return;
  await db.addVariant(
    order.id,
    p,
    size: pick.size,
    toppings: tops.where((t) => pick.toppings.contains(t.id)).toList(),
    quantity: pick.quantity,
    note: pick.note,
  );
}

/// Kết quả hộp xác nhận thêm món.
class AddPick {
  const AddPick(this.size, this.toppings, this.quantity, this.note);
  final String? size;
  final Set<String> toppings;
  final int quantity;
  final String note;
}

/// Hộp xác nhận thêm món: tên, giá, số lượng, ghi chú nhanh; đơn mang về có size M/L.
Future<AddPick?> showAddDialog(
  BuildContext context,
  Product p,
  List<Product> tops, {
  bool takeaway = false,
  String? tableLabel,
}) {
  final hasSize = takeaway && (p.priceM != null || p.priceL != null);
  String? size = hasSize ? (p.priceM != null ? 'M' : 'L') : null;
  final chosen = <String>{};
  final notes = <String>[];
  final other = TextEditingController();
  var qty = 1;
  return showDialog<AddPick>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) {
        final (name, price, _) = AppDatabase.variantOf(
          p,
          size: size,
          toppings: tops.where((t) => chosen.contains(t.id)).toList(),
        );
        String note() => [
          ...notes,
          if (other.text.trim().isNotEmpty) other.text.trim(),
        ].join(', ');
        Widget sizeBtn(String s, int? v) => Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: ChoiceChip(
              showCheckmark: false,
              padding: const EdgeInsets.symmetric(vertical: 12),
              label: SizedBox(
                width: double.infinity,
                child: Column(
                  children: [
                    Text(
                      'Size $s',
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Text(v == null ? 'Không có' : '${formatMoney(v)}đ'),
                  ],
                ),
              ),
              selected: size == s,
              onSelected: v == null ? null : (_) => setState(() => size = s),
            ),
          ),
        );
        final noteChoices = [
          for (final n in quickNotes)
            if (n != 'Mang về' || !takeaway) n,
        ];
        return AlertDialog(
          title: Text(
            takeaway ? 'Mang về: ${p.name}' : 'Thêm vào ${tableLabel ?? 'bàn'}',
          ),
          content: SizedBox(
            width: 460,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFEAF0FC),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: const Color(0xFF0F2C78),
                        width: 2,
                      ),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            name,
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        Text(
                          '${formatMoney(price)}đ',
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF163A96),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (hasSize) ...[
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        sizeBtn('M', p.priceM),
                        sizeBtn('L', p.priceL),
                      ],
                    ),
                  ],
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      const Text(
                        'Số lượng',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const Spacer(),
                      IconButton.filledTonal(
                        onPressed: qty > 1 ? () => setState(() => qty--) : null,
                        icon: const Icon(Icons.remove),
                      ),
                      SizedBox(
                        width: 44,
                        child: Text(
                          '$qty',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      IconButton.filledTonal(
                        onPressed: () => setState(() => qty++),
                        icon: const Icon(Icons.add),
                      ),
                    ],
                  ),
                  if (tops.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    const Text(
                      'Topping',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 6),
                    _ToppingChips(
                      tops: tops,
                      chosen: chosen,
                      onChanged: () => setState(() {}),
                    ),
                  ],
                  const SizedBox(height: 14),
                  const Text(
                    'Ghi chú',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final n in noteChoices)
                        FilterChip(
                          label: Text(n),
                          selected: notes.contains(n),
                          onSelected: (on) => setState(
                            () => on ? notes.add(n) : notes.remove(n),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: other,
                    onChanged: (_) => setState(() {}),
                    decoration: const InputDecoration(
                      labelText: 'Ghi chú khác',
                      isDense: true,
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Không thêm'),
            ),
            FilledButton.icon(
              onPressed: () =>
                  Navigator.pop(ctx, AddPick(size, chosen, qty, note())),
              icon: const Icon(Icons.add_shopping_cart),
              label: Text('Thêm vào bàn  ${formatMoney(price * qty)}đ'),
            ),
          ],
        );
      },
    ),
  );
}

/// Bấm +/− trên một dòng món đã gọi.
/// Thêm: hỏi xác nhận. Bớt / xóa: chỉ người có quyền (Admin, chủ quán) và phải ghi lý do.
Future<void> changeLineQtyAction(
  BuildContext context,
  OrderItem it,
  int quantity,
) async {
  final db = context.read<AppDatabase>();
  if (quantity > it.quantity) {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Thêm món?'),
        content: Text(
          'Thêm ${quantity - it.quantity} × ${it.productName} '
          '(${formatMoney(it.unitPrice)}đ)?\n'
          'Món đã thêm thì nhân viên không bớt được.',
          style: const TextStyle(fontSize: 16),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Không'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Thêm'),
          ),
        ],
      ),
    );
    if (ok == true) await db.setLineQuantity(it.id, quantity);
    return;
  }
  await reduceLineAction(context, it);
}

/// Bớt / xóa món đã gọi: chọn số món bớt + lý do. Lưu lại trong Lịch sử bán.
Future<void> reduceLineAction(BuildContext context, OrderItem it) async {
  final db = context.read<AppDatabase>();
  final auth = context.read<AuthService>();
  if (!auth.can(Permission.cancelOrder)) {
    noPermission(context, 'bớt / xóa món đã gọi');
    return;
  }
  final r = await showDialog<(int, String)>(
    context: context,
    builder: (_) => _VoidDialog(item: it),
  );
  if (r == null) return;
  await db.reduceLine(
    it.id,
    it.quantity - r.$1,
    reason: r.$2,
    staffId: auth.current?.id,
  );
}

class _VoidDialog extends StatefulWidget {
  const _VoidDialog({required this.item});
  final OrderItem item;

  @override
  State<_VoidDialog> createState() => _VoidDialogState();
}

class _VoidDialogState extends State<_VoidDialog> {
  static const presets = [
    'Gọi nhầm món',
    'Khách đổi ý',
    'Hết món',
    'Nhập trùng',
    'Làm hỏng / đổ',
  ];
  String? _preset;
  final _other = TextEditingController();
  int _n = 1;

  String get _reason => [
    _preset,
    _other.text.trim(),
  ].whereType<String>().where((s) => s.isNotEmpty).join(' - ');

  @override
  Widget build(BuildContext context) {
    final it = widget.item;
    final all = _n >= it.quantity;
    return AlertDialog(
      icon: const Icon(Icons.remove_circle, color: AppColors.danger, size: 36),
      title: Text('Bớt món: ${it.productName}'),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Đang có ${it.quantity} món. Người bớt và lý do được lưu lại.',
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  const Text(
                    'Số món bớt',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                  ),
                  const Spacer(),
                  IconButton.filledTonal(
                    onPressed: _n > 1 ? () => setState(() => _n--) : null,
                    icon: const Icon(Icons.remove),
                  ),
                  SizedBox(
                    width: 44,
                    child: Text(
                      '$_n',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  IconButton.filledTonal(
                    onPressed: _n < it.quantity
                        ? () => setState(() => _n++)
                        : null,
                    icon: const Icon(Icons.add),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              const Text(
                'Lý do (bắt buộc)',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final p in presets)
                    ChoiceChip(
                      label: Text(p),
                      selected: _preset == p,
                      showCheckmark: false,
                      onSelected: (_) =>
                          setState(() => _preset = _preset == p ? null : p),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _other,
                decoration: const InputDecoration(
                  labelText: 'Ghi thêm lý do',
                  isDense: true,
                ),
                onChanged: (_) => setState(() {}),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Không bớt'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
          onPressed: _reason.isEmpty
              ? null
              : () => Navigator.pop(context, (_n, _reason)),
          child: Text(all ? 'Xóa món này' : 'Bớt $_n món'),
        ),
      ],
    );
  }
}

/// Dưới tên món trong hóa đơn: ghi chú / topping và sửa giá riêng món này.
class LineTools extends StatelessWidget {
  const LineTools(this.it, {super.key});
  final OrderItem it;

  @override
  Widget build(BuildContext context) {
    final has = (it.note ?? '').isNotEmpty;
    // Màu đậm, chữ to để nhân viên nhìn thấy rõ (bản cũ xám nhạt bị chìm).
    const muted = Color(0xFF0F2C78);
    const hot = Color(0xFFD84315);
    Widget chip(
      IconData icon,
      String text,
      Color c,
      bool bold,
      VoidCallback f,
    ) => InkWell(
      onTap: f,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 19, color: c),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                text,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 14.5,
                  fontWeight: bold ? FontWeight.w800 : FontWeight.w700,
                  color: c,
                  decoration: TextDecoration.underline,
                  decorationColor: c,
                ),
              ),
            ),
          ],
        ),
      ),
    );
    return Wrap(
      spacing: 14,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        chip(
          has ? Icons.sticky_note_2 : Icons.edit_note,
          has ? it.note! : 'Ghi chú / topping',
          has ? hot : muted,
          has,
          () => itemNoteAction(context, it),
        ),
        chip(
          Icons.sell_outlined,
          'Giảm giá món',
          muted,
          false,
          () => linePriceAction(context, it),
        ),
      ],
    );
  }
}

/// Sửa giá riêng một dòng món (giảm %, giảm tiền, tặng, hoặc nhập giá mới).
/// Cần quyền giảm giá; mọi lần sửa đều ghi vào Nhật ký thao tác.
Future<void> linePriceAction(BuildContext context, OrderItem it) async {
  final db = context.read<AppDatabase>();
  if (!context.read<AuthService>().can(Permission.discount)) {
    noPermission(context, 'giảm giá món');
    return;
  }
  // Giá gốc theo menu (size + topping hiện tại) để giảm % không bị cộng dồn.
  var base = it.unitPrice;
  final p = await (db.select(
    db.products,
  )..where((t) => t.id.equals(it.productId))).getSingleOrNull();
  if (p != null) {
    final size = (it.variant ?? '').split('|').first;
    base = AppDatabase.variantOf(
      p,
      size: size.isEmpty ? null : size,
      toppings: await db.lineToppings(it),
    ).$2;
  }
  if (!context.mounted) return;
  final r = await showDialog<(int, String)>(
    context: context,
    builder: (_) => _LinePriceDialog(it: it, base: base),
  );
  if (r == null) return;
  await db.setLinePrice(it.id, r.$1, reason: r.$2);
}

class _LinePriceDialog extends StatefulWidget {
  const _LinePriceDialog({required this.it, required this.base});
  final OrderItem it;
  final int base;

  @override
  State<_LinePriceDialog> createState() => _LinePriceDialogState();
}

class _LinePriceDialogState extends State<_LinePriceDialog> {
  // Chỉ cho giảm (không gõ giá mới): số tiền giảm cho 1 món, tính từ giá menu.
  late final _off = TextEditingController(
    text: widget.it.unitPrice < widget.base
        ? '${widget.base - widget.it.unitPrice}'
        : '',
  );
  final _reason = TextEditingController();

  int get _discount {
    final t = _off.text.replaceAll('.', '').trim();
    if (t.isEmpty) return 0;
    return (int.tryParse(t) ?? -1);
  }

  void _setOff(int v) =>
      setState(() => _off.text = v <= 0 ? '' : '${v.clamp(0, widget.base)}');

  @override
  Widget build(BuildContext context) {
    final base = widget.base;
    final d = _discount;
    final ok = d >= 0 && d <= base;
    final price = ok ? base - d : base;
    return AlertDialog(
      title: Text('Giảm giá: ${widget.it.productName}'),
      content: SizedBox(
        width: 360,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Giá menu: ${formatMoney(base)}đ × ${widget.it.quantity}'),
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final pct in const [10, 20, 30, 50])
                    ActionChip(
                      label: Text('-$pct%'),
                      onPressed: () => _setOff((base * pct / 100).round()),
                    ),
                  for (final v in const [5000, 10000])
                    ActionChip(
                      label: Text('-${formatMoney(v)}'),
                      onPressed: () => _setOff(v),
                    ),
                  ActionChip(
                    label: const Text('Tặng (0đ)'),
                    onPressed: () => _setOff(base),
                  ),
                  ActionChip(
                    label: const Text('Bỏ giảm'),
                    onPressed: () => _setOff(0),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _off,
                autofocus: true,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: InputDecoration(
                  labelText: 'Số tiền giảm cho 1 món',
                  suffixText: 'đ',
                  errorText: ok ? null : 'Giảm tối đa ${formatMoney(base)}đ',
                ),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _reason,
                decoration: const InputDecoration(
                  labelText: 'Lý do (khách quen, khuyến mãi...)',
                ),
              ),
              const SizedBox(height: 10),
              Text(
                'Còn ${formatMoney(price)}đ/món · Thành tiền: '
                '${formatMoney(price * widget.it.quantity)}đ'
                '${d > 0 && ok ? ' (bớt ${formatMoney(d * widget.it.quantity)}đ)' : ''}',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Thôi'),
        ),
        FilledButton(
          onPressed: ok
              ? () => Navigator.pop(context, (price, _reason.text.trim()))
              : null,
          child: const Text('Lưu'),
        ),
      ],
    );
  }
}
