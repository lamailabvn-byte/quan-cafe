import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../data/database.dart';
import '../printing/escpos.dart' show paymentLabels;
import '../printing/money.dart';
import '../printing/printer_service.dart';
import '../alerts/stock_alert.dart';
import 'menu_picker.dart';
import 'theme.dart';

/// Gọi món cho một bàn: bên trái chọn món, bên phải hóa đơn của bàn.
class OrderScreen extends StatelessWidget {
  const OrderScreen({super.key, required this.orderId});
  final String orderId;

  static const routeName = 'order';

  static Route<void> route(String orderId) => MaterialPageRoute(
    settings: const RouteSettings(name: routeName),
    builder: (_) => OrderScreen(orderId: orderId),
  );

  @override
  Widget build(BuildContext context) {
    final db = context.read<AppDatabase>();
    return StreamBuilder<Order?>(
      stream: db.watchOrder(orderId),
      builder: (context, oSnap) {
        final order = oSnap.data;
        if (order == null) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        return StreamBuilder<List<OrderItem>>(
          stream: db.watchOrderItems(orderId),
          builder: (context, iSnap) {
            final items = iSnap.data ?? [];
            int qtyOf(String pid) => items
                .where((i) => i.productId == pid)
                .fold(0, (s, i) => s + i.quantity);
            final picker = MenuPicker(
              quantityOf: qtyOf,
              onPick: (p) => db.addItem(orderId, p),
            );
            final bill = _BillPanel(order: order, items: items);
            return Scaffold(
              appBar: AppBar(
                title: Text(order.tableLabel ?? 'Đơn hàng'),
                actions: [
                  IconButton(
                    tooltip: 'Chuyển / gộp bàn',
                    icon: const Icon(Icons.swap_horiz),
                    onPressed: () => _moveTable(context, order),
                  ),
                  IconButton(
                    tooltip: 'Hủy đơn',
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () => _cancel(context, order, items),
                  ),
                ],
              ),
              body: LayoutBuilder(
                builder: (context, c) {
                  if (c.maxWidth >= 800) {
                    return Row(
                      children: [
                        Expanded(child: picker),
                        SizedBox(width: 400, child: bill),
                      ],
                    );
                  }
                  return Column(
                    children: [
                      Expanded(child: picker),
                      _MiniBill(order: order, items: items),
                    ],
                  );
                },
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _cancel(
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
          title: Text('Hủy đơn ${order.tableLabel}?'),
          content: const Text('Tất cả món đã gọi của bàn này sẽ bị xóa.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Không'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Hủy đơn'),
            ),
          ],
        ),
      );
      if (ok != true) return;
    }
    await db.cancelOrder(order.id);
    nav.pop();
  }

  Future<void> _moveTable(BuildContext context, Order order) async {
    final db = context.read<AppDatabase>();
    final nav = Navigator.of(context);
    final count = int.tryParse(await db.getSetting('table_count') ?? '') ?? 40;
    final open = {
      for (final o in await db.watchOpenOrders().first) o.tableLabel,
    };
    if (!context.mounted) return;
    final target = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Chuyển ${order.tableLabel} sang'),
        content: SizedBox(
          width: 420,
          child: GridView.extent(
            shrinkWrap: true,
            maxCrossAxisExtent: 76,
            mainAxisSpacing: 6,
            crossAxisSpacing: 6,
            children: [
              for (var i = 1; i <= count; i++)
                if ('Bàn $i' != order.tableLabel)
                  Material(
                    color: open.contains('Bàn $i')
                        ? AppColors.tableBusy
                        : AppColors.tableFree,
                    borderRadius: BorderRadius.circular(10),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: () => Navigator.pop(ctx, 'Bàn $i'),
                      child: Center(
                        child: Text(
                          '$i',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            color: open.contains('Bàn $i')
                                ? Colors.white
                                : AppColors.primary,
                          ),
                        ),
                      ),
                    ),
                  ),
            ],
          ),
        ),
        actions: [
          const Text(
            'Bàn xanh đậm đang có khách: món sẽ được gộp vào.  ',
            style: TextStyle(fontSize: 12),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Đóng'),
          ),
        ],
      ),
    );
    if (target == null) return;
    final newId = await db.moveOrder(order.id, target);
    nav.pushReplacement(OrderScreen.route(newId));
  }
}

/// Hóa đơn của bàn: mỗi món một dòng ngang, tổng bill và 2 nút Lưu món / Tính tiền.
class _BillPanel extends StatelessWidget {
  const _BillPanel({required this.order, required this.items});
  final Order order;
  final List<OrderItem> items;

  @override
  Widget build(BuildContext context) {
    final db = context.read<AppDatabase>();
    return Material(
      color: Colors.white,
      elevation: 4,
      child: Column(
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: const BoxDecoration(gradient: AppColors.headerGradient),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Hóa đơn ${order.tableLabel ?? ''}',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Text(
                  'Số ${order.code} · ${items.fold(0, (s, i) => s + i.quantity)} món',
                  style: const TextStyle(color: Colors.white70),
                ),
              ],
            ),
          ),
          Container(
            color: const Color(0xFFE3F2FD),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: const Row(
              children: [
                Expanded(
                  flex: 5,
                  child: Text(
                    'Món',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
                SizedBox(
                  width: 104,
                  child: Center(
                    child: Text(
                      'SL',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                ),
                SizedBox(
                  width: 84,
                  child: Text(
                    'Thành tiền',
                    textAlign: TextAlign.right,
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: items.isEmpty
                ? const Center(child: Text('Chạm vào món bên trái để gọi'))
                : ListView.separated(
                    itemCount: items.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (context, i) => _row(context, db, items[i]),
                  ),
          ),
          _Totals(order: order),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            child: Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.save_outlined),
                    label: const Text('Lưu món'),
                    onPressed: () => Navigator.pop(context),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 2,
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.secondary,
                    ),
                    icon: const Icon(Icons.payments),
                    label: const Text(
                      'Tính tiền',
                      style: TextStyle(fontSize: 16),
                    ),
                    onPressed: items.isEmpty
                        ? null
                        : () => showPayment(context, order),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _row(BuildContext context, AppDatabase db, OrderItem it) {
    Future<void> setQty(int q) async {
      final p = await (db.select(
        db.products,
      )..where((t) => t.id.equals(it.productId))).getSingle();
      await db.setItemQuantity(order.id, p, q);
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: Row(
        children: [
          Expanded(
            flex: 5,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  it.productName,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                Text(
                  '${formatMoney(it.unitPrice)}đ',
                  style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                ),
              ],
            ),
          ),
          SizedBox(
            width: 104,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                _qtyBtn(Icons.remove, () => setQty(it.quantity - 1)),
                SizedBox(
                  width: 28,
                  child: Text(
                    '${it.quantity}',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                _qtyBtn(Icons.add, () => setQty(it.quantity + 1)),
              ],
            ),
          ),
          SizedBox(
            width: 84,
            child: Text(
              formatMoney(it.unitPrice * it.quantity),
              textAlign: TextAlign.right,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }

  Widget _qtyBtn(IconData icon, VoidCallback onTap) => InkWell(
    borderRadius: BorderRadius.circular(20),
    onTap: onTap,
    child: Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: AppColors.primary),
      ),
      child: Icon(icon, size: 16, color: AppColors.primary),
    ),
  );
}

class _Totals extends StatelessWidget {
  const _Totals({required this.order});
  final Order order;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.all(12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFF2F6FC),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          const Text(
            'TỔNG BILL',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.bold,
              color: Color(0xFF0D2B52),
            ),
          ),
          const Spacer(),
          Text(
            '${formatMoney(order.subtotal)}đ',
            style: const TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.bold,
              color: AppColors.primary,
            ),
          ),
        ],
      ),
    );
  }
}

/// Thanh hóa đơn thu gọn trên điện thoại, chạm để mở đầy đủ.
class _MiniBill extends StatelessWidget {
  const _MiniBill({required this.order, required this.items});
  final Order order;
  final List<OrderItem> items;

  @override
  Widget build(BuildContext context) {
    final count = items.fold(0, (s, i) => s + i.quantity);
    return Material(
      elevation: 8,
      color: Colors.white,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(
            children: [
              Expanded(
                child: InkWell(
                  onTap: () => showModalBottomSheet(
                    context: context,
                    isScrollControlled: true,
                    builder: (_) => Provider.value(
                      value: context.read<AppDatabase>(),
                      child: SizedBox(
                        height: MediaQuery.sizeOf(context).height * 0.85,
                        child: StreamBuilder<List<OrderItem>>(
                          stream: context.read<AppDatabase>().watchOrderItems(
                            order.id,
                          ),
                          builder: (_, s) => StreamBuilder<Order?>(
                            stream: context.read<AppDatabase>().watchOrder(
                              order.id,
                            ),
                            builder: (_, o) => _BillPanel(
                              order: o.data ?? order,
                              items: s.data ?? items,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  child: Row(
                    children: [
                      Badge(
                        label: Text('$count'),
                        isLabelVisible: count > 0,
                        child: const Icon(
                          Icons.receipt_long,
                          color: AppColors.primary,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Xem hóa đơn',
                            style: TextStyle(fontSize: 12),
                          ),
                          Text(
                            '${formatMoney(order.subtotal)}đ',
                            style: const TextStyle(
                              fontSize: 18,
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
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.secondary,
                ),
                onPressed: items.isEmpty
                    ? null
                    : () => showPayment(context, order),
                child: const Text('Tính tiền'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Hộp thoại tính tiền: giảm giá, hình thức, tiền khách đưa, tiền thối.
Future<void> showPayment(BuildContext context, Order order) async {
  final db = context.read<AppDatabase>();
  final nav = Navigator.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final alert = context.read<StockAlert?>();
  final paid = await showDialog<bool>(
    context: context,
    builder: (_) => _PaymentDialog(order: order),
  );
  if (paid != true) return;
  // Đóng màn hình gọi món (và bảng hóa đơn nếu đang mở trên điện thoại), về sơ đồ bàn.
  var passedOrder = false;
  nav.popUntil((r) {
    if (passedOrder || r.isFirst) return true;
    if (r.settings.name == OrderScreen.routeName) passedOrder = true;
    return false;
  });
  var msg = '';
  final printer = PrinterService(db);
  final printerName = await db.getSetting('printer_name');
  if (printer.supported && (printerName?.isNotEmpty ?? false)) {
    try {
      await printer.printReceipt(order.id);
    } catch (e) {
      msg = '. Không in được: $e';
    }
  }
  final o = await db.watchOrder(order.id).first;
  msg = 'Đã thu ${formatMoney(o?.total ?? 0)}đ - ${order.tableLabel ?? ''}$msg';
  messenger.showSnackBar(SnackBar(content: Text(msg)));
  await alert?.checkNow();
}

class _PaymentDialog extends StatefulWidget {
  const _PaymentDialog({required this.order});
  final Order order;

  @override
  State<_PaymentDialog> createState() => _PaymentDialogState();
}

class _PaymentDialogState extends State<_PaymentDialog> {
  final _discount = TextEditingController();
  final _given = TextEditingController();
  String _method = 'cash';
  bool _busy = false;

  int get _disc =>
      (int.tryParse(_discount.text) ?? 0).clamp(0, widget.order.subtotal);
  int get _total => widget.order.subtotal - _disc;
  int get _givenAmount => int.tryParse(_given.text) ?? 0;

  /// Gợi ý tiền khách đưa: đúng số tiền và các mệnh giá tròn lớn hơn.
  List<int> get _suggestions {
    final t = _total;
    final s = <int>{t};
    for (final step in [10000, 50000, 100000, 200000, 500000]) {
      final v = ((t + step - 1) ~/ step) * step;
      if (v >= t) s.add(v);
    }
    return (s.toList()..sort()).take(5).toList();
  }

  @override
  Widget build(BuildContext context) {
    final change = _givenAmount - _total;
    return AlertDialog(
      title: Text('Tính tiền ${widget.order.tableLabel ?? ''}'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _line('Tạm tính', widget.order.subtotal),
              const SizedBox(height: 12),
              TextField(
                controller: _discount,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: const InputDecoration(
                  labelText: 'Giảm giá (đ)',
                  isDense: true,
                ),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  gradient: AppColors.headerGradient,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    const Text(
                      'KHÁCH CẦN TRẢ',
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: FittedBox(
                        alignment: Alignment.centerRight,
                        fit: BoxFit.scaleDown,
                        child: Text(
                          '${formatMoney(_total)}đ',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 24,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              SegmentedButton<String>(
                showSelectedIcon: false,
                segments: [
                  for (final e in paymentLabels.entries.take(2))
                    ButtonSegment(
                      value: e.key,
                      label: Text(e.value),
                      icon: Icon(
                        e.key == 'cash' ? Icons.payments : Icons.qr_code,
                      ),
                    ),
                ],
                selected: {_method},
                onSelectionChanged: (s) => setState(() => _method = s.first),
              ),
              if (_method == 'cash') ...[
                const SizedBox(height: 12),
                TextField(
                  controller: _given,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(
                    labelText: 'Khách đưa (đ)',
                    isDense: true,
                  ),
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final v in _suggestions)
                      ActionChip(
                        label: Text(formatMoney(v)),
                        onPressed: () => setState(() => _given.text = '$v'),
                      ),
                  ],
                ),
                if (_given.text.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Row(
                      children: [
                        Text(
                          change >= 0 ? 'Tiền thối lại' : 'Còn thiếu',
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                        const Spacer(),
                        Text(
                          '${formatMoney(change.abs())}đ',
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.bold,
                            color: change >= 0
                                ? AppColors.success
                                : AppColors.danger,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Quay lại'),
        ),
        FilledButton.icon(
          style: FilledButton.styleFrom(backgroundColor: AppColors.secondary),
          icon: const Icon(Icons.print),
          label: const Text('Thu tiền & in'),
          onPressed:
              _busy ||
                  (_method == 'cash' && _given.text.isNotEmpty && change < 0)
              ? null
              : () async {
                  setState(() => _busy = true);
                  final nav = Navigator.of(context);
                  await context.read<AppDatabase>().payOrder(
                    widget.order.id,
                    discount: _disc,
                    paymentMethod: _method,
                  );
                  nav.pop(true);
                },
        ),
      ],
    );
  }

  Widget _line(String label, int v) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Row(
      children: [Text(label), const Spacer(), Text('${formatMoney(v)}đ')],
    ),
  );
}
