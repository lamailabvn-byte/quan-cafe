import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../payment/vietqr.dart';
import '../printing/escpos.dart' show removeDiacritics;

import '../data/database.dart';
import '../printing/money.dart';
import '../printing/printer_service.dart';
import 'menu_picker.dart';
import 'order_actions.dart';
import 'order_pos.dart' show PosOrderLayout;
import 'theme.dart';

/// Gọi món cho một bàn. Máy tính tiền / màn hình ngang: giao diện giống phần mềm
/// cũ của quán (nút thao tác, hóa đơn, nhóm món, lưới món). Điện thoại: gọn 1 cột.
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
        return StreamBuilder<OrderExtra?>(
          stream: db.watchOrderExtra(orderId),
          builder: (context, eSnap) => StreamBuilder<List<OrderItem>>(
            stream: db.watchOrderItems(orderId),
            builder: (context, iSnap) {
              final items = iSnap.data ?? [];
              final extra = eSnap.data;
              final wide = MediaQuery.sizeOf(context).width >= 900;
              if (wide) {
                return Scaffold(
                  body: PosOrderLayout(
                    order: order,
                    items: items,
                    extra: extra,
                  ),
                );
              }
              return _phone(context, db, order, items, extra);
            },
          ),
        );
      },
    );
  }

  Widget _phone(
    BuildContext context,
    AppDatabase db,
    Order order,
    List<OrderItem> items,
    OrderExtra? extra,
  ) {
    int qtyOf(String pid) => items
        .where((i) => i.productId == pid)
        .fold(0, (s, i) => s + i.quantity);
    final has = items.isNotEmpty;
    return Scaffold(
      appBar: AppBar(
        title: Text(order.tableLabel ?? 'Đơn hàng'),
        actions: [
          IconButton(
            tooltip: 'Số khách',
            icon: Badge(
              label: Text('${extra?.guests ?? 1}'),
              child: const Icon(Icons.people_alt_outlined),
            ),
            onPressed: () => guestsAction(context, order, extra),
          ),
          PopupMenuButton<String>(
            onSelected: (v) => switch (v) {
              'customer' => customerAction(context, order, extra),
              'discount' => discountAction(context, order, extra),
              'move' => moveTableAction(context, order),
              'merge' => mergeTableAction(context, order),
              'labels' => printLabelsAction(context, order, items),
              'cancel' => cancelOrderAction(context, order, items),
              _ => null,
            },
            itemBuilder: (_) => [
              const PopupMenuItem(value: 'customer', child: Text('Khách hàng')),
              PopupMenuItem(
                value: 'discount',
                enabled: has,
                child: const Text('Giảm giá'),
              ),
              PopupMenuItem(
                value: 'move',
                enabled: order.tableLabel?.startsWith('Bàn') ?? false,
                child: const Text('Chuyển bàn'),
              ),
              const PopupMenuItem(value: 'merge', child: Text('Gộp bàn')),
              PopupMenuItem(
                value: 'labels',
                enabled: has,
                child: const Text('In tem dán / phiếu'),
              ),
              const PopupMenuItem(value: 'cancel', child: Text('Hủy hóa đơn')),
            ],
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: MenuPicker(
              quantityOf: qtyOf,
              onPick: (p) async {
                await pickProductAction(context, order, p, qtyOf(p.id));
              },
            ),
          ),
          _MiniBill(order: order, items: items),
        ],
      ),
    );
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
            color: const Color(0xFFE9EEF8),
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
    Future<void> setQty(int q) => changeLineQtyAction(context, it, q);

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
                  style: TextStyle(
                    fontSize: 12,
                    color: const Color(0xFF3F4A66),
                  ),
                ),
                LineTools(it),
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
        color: const Color(0xFFDFE5EF),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          const Text(
            'TỔNG BILL',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.bold,
              color: Color(0xFF0B2260),
            ),
          ),
          const Spacer(),
          if (order.discount > 0)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Text(
                'giảm ${formatMoney(order.discount)}',
                style: const TextStyle(color: AppColors.danger),
              ),
            ),
          Text(
            '${formatMoney(order.total)}đ',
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
                            '${formatMoney(order.total)}đ',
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
  final printer = PrinterService(db);
  final paid = await showDialog<_Paid>(
    context: context,
    builder: (_) => _PaymentDialog(order: order, printer: printer),
  );
  if (paid == null) return;
  // Đóng màn hình gọi món (và bảng hóa đơn nếu đang mở trên điện thoại), về sơ đồ bàn.
  var passedOrder = false;
  nav.popUntil((r) {
    if (passedOrder || r.isFirst) return true;
    if (r.settings.name == OrderScreen.routeName) passedOrder = true;
    return false;
  });
  final o = await db.watchOrder(order.id).first;
  final head =
      'Đã thu ${formatMoney(o?.total ?? 0)}đ - ${order.tableLabel ?? ''}';
  if (paid == _Paid.noBill) {
    messenger.showSnackBar(SnackBar(content: Text(head)));
    return;
  }
  // Xóa các phiếu cũ đang kẹt trong máy (không đụng tới đơn bán).
  Future<bool> clearQueue() async {
    String msg;
    var ok = true;
    try {
      msg = await printer.clearQueue();
    } catch (e) {
      ok = false;
      msg = 'Không xóa được lệnh in cũ: ${_errText(e)}';
    }
    messenger.showSnackBar(SnackBar(content: Text(msg)));
    return ok;
  }

  // In ở luồng riêng: máy in kẹt thì báo lỗi + nút In lại, màn hình vẫn dùng được.
  Future<void> doPrint(String prefix) async {
    var msg = prefix;
    var failed = false;
    var stuck = false;
    try {
      final r = await printer.printReceipt(order.id);
      if (r != 'Đã in') msg = '$msg. $r';
    } catch (e) {
      failed = true;
      stuck = e is PrintQueueStuck;
      msg = '$msg. Không in được: ${_errText(e)}';
    }
    messenger.hideCurrentSnackBar();
    if (!failed) {
      // Windows nhận lệnh nhưng máy in không ra giấy: báo cho nhân viên biết sớm.
      unawaited(
        printer.stuckWarning().then((w) {
          if (w == null) return;
          messenger.showSnackBar(
            SnackBar(
              content: Text(w),
              duration: const Duration(seconds: 30),
              backgroundColor: const Color(0xFFC62828),
              action: SnackBarAction(
                label: 'Xóa lệnh chờ',
                textColor: Colors.white,
                onPressed: clearQueue,
              ),
            ),
          );
        }),
      );
    }
    messenger.showSnackBar(
      SnackBar(
        content: Text(msg),
        duration: Duration(seconds: failed ? 30 : 4),
        action: failed
            ? SnackBarAction(
                label: stuck ? 'Xóa lệnh cũ, in lại' : 'In lại',
                onPressed: () async {
                  if (stuck && !await clearQueue()) return;
                  await doPrint('In lại phiếu ${order.tableLabel ?? ''}');
                },
              )
            : null,
      ),
    );
  }

  await doPrint(head);
}

String _errText(Object e) {
  final s = '$e';
  return s.startsWith('Bad state: ') ? s.substring(11) : s;
}

/// Đã thu tiền: có in bill cho khách hay không.
enum _Paid { withBill, noBill }

class _PaymentDialog extends StatefulWidget {
  const _PaymentDialog({required this.order, required this.printer});
  final Order order;

  final PrinterService printer;

  @override
  State<_PaymentDialog> createState() => _PaymentDialogState();
}

class _PaymentDialogState extends State<_PaymentDialog> {
  late final _discount = TextEditingController(
    text: widget.order.discount > 0 ? '${widget.order.discount}' : '',
  );
  final _given = TextEditingController();
  String _method = 'cash';
  bool _busy = false;

  /// Máy này in được (có máy in, hoặc nhờ được máy tính tiền). Không in được
  /// thì chỉ hiện một nút THANH TOÁN.
  bool _canPrint = true;

  @override
  void initState() {
    super.initState();
    widget.printer.ready().then((v) {
      if (mounted && !v) setState(() => _canPrint = false);
    });
  }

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

  static const _momoColor = Color(0xFFA50064);

  Widget _methodCard(String key, String label, IconData icon, Color color) {
    // Ô CHUYỂN KHOẢN sáng khi chọn ngân hàng hoặc MoMo.
    final on = key == 'cash' ? _method == 'cash' : _method != 'cash';
    return Expanded(
      child: Material(
        color: on ? color : Colors.white,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () => setState(() {
            if (key == 'cash' || _method == 'cash') _method = key;
          }),
          child: Container(
            height: 96,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: on ? color : Colors.grey.shade300,
                width: 2,
              ),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: 34, color: on ? Colors.white : color),
                const SizedBox(height: 6),
                Text(
                  label,
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 16,
                    color: on ? Colors.white : color,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final change = _givenAmount - _total;
    return AlertDialog(
      title: Text('Thanh toán ${widget.order.tableLabel ?? ''}'),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _line('Tiền hàng', widget.order.subtotal),
              if (_disc > 0) _line('Giảm giá', -_disc),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: const Color(0xFFB71C1C),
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
                            fontSize: 28,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              const Text(
                'Khách trả bằng',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  _methodCard(
                    'cash',
                    'TIỀN MẶT',
                    Icons.payments,
                    AppColors.success,
                  ),
                  const SizedBox(width: 10),
                  _methodCard(
                    'transfer',
                    'CHUYỂN KHOẢN',
                    Icons.qr_code_2,
                    AppColors.primary,
                  ),
                ],
              ),
              if (_method == 'cash') ...[
                const SizedBox(height: 14),
                TextField(
                  controller: _given,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(
                    labelText: 'Khách đưa (đ) - không bắt buộc',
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
                            fontSize: 22,
                            fontWeight: FontWeight.bold,
                            color: change >= 0
                                ? AppColors.success
                                : AppColors.danger,
                          ),
                        ),
                      ],
                    ),
                  ),
              ] else ...[
                const SizedBox(height: 12),
                Row(
                  children: [
                    _accountButton(
                      'transfer',
                      'NGÂN HÀNG',
                      Icons.account_balance,
                      AppColors.primary,
                    ),
                    const SizedBox(width: 10),
                    _accountButton(
                      'momo',
                      'MOMO',
                      Icons.account_balance_wallet,
                      _momoColor,
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                TransferQr(
                  key: ValueKey(_method),
                  momo: _method == 'momo',
                  amount: _total,
                  info: '${widget.order.tableLabel ?? ''} ${widget.order.code}',
                ),
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    'Kiểm tra tiền đã vào tài khoản rồi mới bấm Đã nhận.',
                    style: TextStyle(color: Colors.grey.shade700),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      actions: [
        SizedBox(
          width: 440,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(switch (_method) {
                'cash' => 'Đã nhận tiền mặt, chọn:',
                'momo' => 'Đã nhận tiền MoMo, chọn:',
                _ => 'Đã nhận chuyển khoản, chọn:',
              }, style: const TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              if (_canPrint)
                Row(
                  children: [
                    Expanded(
                      child: _payButton(
                        'KHÔNG IN',
                        Icons.print_disabled,
                        _Paid.noBill,
                        outlined: true,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _payButton('IN BILL', Icons.print, _Paid.withBill),
                    ),
                  ],
                )
              else
                _payButton('THANH TOÁN', Icons.check_circle, _Paid.noBill),
              const SizedBox(height: 6),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Quay lại'),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _pay(_Paid result) async {
    setState(() => _busy = true);
    final nav = Navigator.of(context);
    await context.read<AppDatabase>().payOrder(
      widget.order.id,
      discount: _disc,
      paymentMethod: _method,
    );
    nav.pop(result);
  }

  /// Nút thu tiền xong rồi in / không in bill.
  Widget _payButton(
    String label,
    IconData icon,
    _Paid result, {
    bool outlined = false,
  }) {
    final color = switch (_method) {
      'cash' => AppColors.success,
      'momo' => _momoColor,
      _ => AppColors.primary,
    };
    final short =
        _method == 'cash' && _given.text.isNotEmpty && _givenAmount < _total;
    final onPressed = _busy || short ? null : () => _pay(result);
    final text = FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(
        label,
        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
      ),
    );
    return SizedBox(
      height: 60,
      child: outlined
          ? OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: color,
                side: BorderSide(color: color, width: 2),
              ),
              onPressed: onPressed,
              icon: Icon(icon),
              label: text,
            )
          : FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: color),
              onPressed: onPressed,
              icon: Icon(icon),
              label: text,
            ),
    );
  }

  /// Nút chọn tài khoản nhận: Ngân hàng hoặc MoMo, mỗi cái một mã QR.
  Widget _accountButton(String key, String label, IconData icon, Color color) {
    final on = _method == key;
    return Expanded(
      child: SizedBox(
        height: 52,
        child: on
            ? FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: color),
                onPressed: () {},
                icon: Icon(icon),
                label: Text(
                  label,
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              )
            : OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: color,
                  side: BorderSide(color: color, width: 2),
                ),
                onPressed: () => setState(() => _method = key),
                icon: Icon(icon),
                label: Text(
                  label,
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
      ),
    );
  }

  Widget _line(String label, int v) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Row(
      children: [Text(label), const Spacer(), Text('${formatMoney(v)}đ')],
    ),
  );
}

/// Mã QR chuyển khoản (VietQR) có sẵn số tiền, vào tài khoản ngân hàng hoặc ví MoMo
/// ([momo]). Chưa cài tài khoản thì nhắc vào Cài đặt.
class TransferQr extends StatelessWidget {
  const TransferQr({
    super.key,
    required this.amount,
    this.info,
    this.momo = false,
  });
  final int amount;
  final String? info;
  final bool momo;

  @override
  Widget build(BuildContext context) {
    final db = context.read<AppDatabase>();
    return FutureBuilder<Map<String, String>>(
      future: db.allSettings(),
      builder: (context, snap) {
        if (!snap.hasData) return const SizedBox(height: 40);
        final s = snap.data!;
        final p = momo ? 'momo' : 'bank';
        final bin = momo
            ? (s['momo_bin'] ?? VietQr.momoBin)
            : (s['bank_bin'] ?? '');
        final acc = s['${p}_account'] ?? '';
        final holder = s['${p}_holder'] ?? '';
        if (bin.isEmpty || acc.isEmpty) {
          return Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: const Color(0xFFFFF3E0),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              momo
                  ? 'Muốn hiện mã QR MoMo có sẵn số tiền: vào Cài đặt > '
                        'Tài khoản MoMo, nhập số tài khoản MoMo (99MM...).'
                  : 'Muốn hiện mã QR chuyển khoản có sẵn số tiền: vào Cài đặt > '
                        'Tài khoản ngân hàng, nhập ngân hàng và số tài khoản.',
            ),
          );
        }
        final data = VietQr.build(
          bin: bin,
          account: acc,
          amount: amount,
          info: removeDiacritics(info ?? ''),
        );
        return Center(
          child: Column(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.white,
                  border: Border.all(color: const Color(0xFFD9E0EE)),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: QrImageView(data: data, size: 200),
              ),
              const SizedBox(height: 6),
              Text(
                momo ? 'MoMo · $acc' : '${VietQr.bankName(bin)} · $acc',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              if (holder.isNotEmpty) Text(holder.toUpperCase()),
              if (momo)
                Text(
                  'Khách quét bằng app MoMo hoặc app ngân hàng',
                  style: TextStyle(color: Colors.grey.shade700, fontSize: 12),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// Dòng ghi chú dưới tên món: bấm để thêm / sửa ghi chú.
