import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../auth/auth_service.dart';
import '../data/database.dart';
import '../printing/escpos.dart';
import '../printing/money.dart';
import '../printing/printer_service.dart';
import '../sales/cart.dart';

class SalesScreen extends StatefulWidget {
  const SalesScreen({super.key});

  @override
  State<SalesScreen> createState() => _SalesScreenState();
}

class _SalesScreenState extends State<SalesScreen> {
  final _cart = Cart();
  String? _rootId; // mục Cha đang chọn
  String? _subId; // danh mục con đang chọn (null = tất cả)
  bool _paying = false;

  @override
  void dispose() {
    _cart.dispose();
    super.dispose();
  }

  Future<void> _pay() async {
    if (_cart.isEmpty || _paying) return;
    setState(() => _paying = true);
    final db = context.read<AppDatabase>();
    final auth = context.read<AuthService>();
    final messenger = ScaffoldMessenger.of(context);
    try {
      final orderId = await db.checkout(
        lines: _cart.toCheckoutLines(),
        staffId: auth.current!.id,
        tableLabel: _cart.tableLabel,
        discount: _cart.discount,
        paymentMethod: _cart.paymentMethod,
      );
      final total = _cart.total;
      _cart.clear();
      var msg = 'Đã thanh toán ${formatMoney(total)}đ';
      final printer = PrinterService(db);
      final printerName = await db.getSetting('printer_name');
      if (printer.supported && (printerName?.isNotEmpty ?? false)) {
        try {
          await printer.printReceipt(orderId);
        } catch (e) {
          msg += '. Không in được: $e';
        }
      }
      messenger.showSnackBar(SnackBar(content: Text(msg)));
      final low = await db.lowStockProducts();
      if (low.isNotEmpty) {
        messenger.showSnackBar(
          SnackBar(
            backgroundColor: Colors.orange.shade800,
            duration: const Duration(seconds: 6),
            content: Text(
              'Sắp hết hàng: ${low.map((p) => '${p.name} (còn ${_qty(p.stockQty)})').join(', ')}',
            ),
          ),
        );
      }
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Lỗi: $e')));
    } finally {
      if (mounted) setState(() => _paying = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final db = context.read<AppDatabase>();
    return Scaffold(
      appBar: AppBar(title: const Text('Bán hàng')),
      body: StreamBuilder<List<Category>>(
        stream: db.watchCategories(),
        builder: (context, catSnap) => StreamBuilder<List<Product>>(
          stream: db.watchProducts(onlyActive: true),
          builder: (context, prodSnap) {
            if (!catSnap.hasData || !prodSnap.hasData) {
              return const Center(child: CircularProgressIndicator());
            }
            final menu = _buildMenu(catSnap.data!, prodSnap.data!);
            return LayoutBuilder(
              builder: (context, c) {
                if (c.maxWidth >= 800) {
                  return Row(
                    children: [
                      Expanded(child: menu),
                      const VerticalDivider(width: 1),
                      SizedBox(
                        width: 360,
                        child: _CartPanel(
                          cart: _cart,
                          onPay: _pay,
                          paying: _paying,
                        ),
                      ),
                    ],
                  );
                }
                return Column(
                  children: [
                    Expanded(child: menu),
                    ListenableBuilder(
                      listenable: _cart,
                      builder: (context, _) => Material(
                        elevation: 8,
                        child: ListTile(
                          leading: Badge(
                            label: Text('${_cart.itemCount}'),
                            isLabelVisible: !_cart.isEmpty,
                            child: const Icon(Icons.shopping_cart),
                          ),
                          title: Text('Tổng: ${formatMoney(_cart.total)}đ'),
                          trailing: const Icon(Icons.expand_less),
                          onTap: () => showModalBottomSheet(
                            context: context,
                            isScrollControlled: true,
                            builder: (_) => SizedBox(
                              height: MediaQuery.sizeOf(context).height * 0.85,
                              child: _CartPanel(
                                cart: _cart,
                                paying: _paying,
                                onPay: () {
                                  Navigator.pop(context);
                                  _pay();
                                },
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              },
            );
          },
        ),
      ),
    );
  }

  Widget _buildMenu(List<Category> cats, List<Product> prods) {
    final roots = cats.where((c) => c.parentId == null).toList();
    if (roots.isEmpty) return const Center(child: Text('Chưa có danh mục'));
    final rootId = roots.any((c) => c.id == _rootId)
        ? _rootId!
        : roots.first.id;
    final subs = cats.where((c) => c.parentId == rootId).toList();
    final subId = subs.any((c) => c.id == _subId) ? _subId : null;
    final ids = descendantIds(subId ?? rootId, cats);
    final shown = prods.where((p) => ids.contains(p.categoryId)).toList();

    return Column(
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.all(8),
          child: SegmentedButton<String>(
            segments: [
              for (final r in roots)
                ButtonSegment(value: r.id, label: Text(r.name)),
            ],
            selected: {rootId},
            onSelectionChanged: (s) => setState(() {
              _rootId = s.first;
              _subId = null;
            }),
          ),
        ),
        if (subs.isNotEmpty)
          SizedBox(
            height: 48,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              children: [
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(
                    label: const Text('Tất cả'),
                    selected: subId == null,
                    onSelected: (_) => setState(() => _subId = null),
                  ),
                ),
                for (final s in subs)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: Text(s.name),
                      selected: subId == s.id,
                      onSelected: (_) => setState(() => _subId = s.id),
                    ),
                  ),
              ],
            ),
          ),
        Expanded(
          child: shown.isEmpty
              ? const Center(
                  child: Text(
                    'Chưa có món. Chủ quán thêm món ở mục "Nhập món".',
                  ),
                )
              : ListenableBuilder(
                  listenable: _cart,
                  builder: (context, _) => GridView.extent(
                    maxCrossAxisExtent: 170,
                    childAspectRatio: 1.15,
                    padding: const EdgeInsets.all(8),
                    mainAxisSpacing: 8,
                    crossAxisSpacing: 8,
                    children: [for (final p in shown) _productCard(p)],
                  ),
                ),
        ),
      ],
    );
  }

  Widget _productCard(Product p) {
    final inCart = _cart.quantityOf(p.id);
    final soldOut = p.trackStock && p.stockQty - inCart <= 0;
    final low = p.trackStock && p.stockQty <= p.lowStockThreshold;
    return Card(
      color: inCart > 0 ? Theme.of(context).colorScheme.primaryContainer : null,
      child: InkWell(
        onTap: soldOut ? null : () => _cart.add(p),
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  p.name,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: soldOut ? Colors.grey : null,
                  ),
                ),
              ),
              Text('${formatMoney(p.price)}đ'),
              Row(
                children: [
                  if (p.trackStock)
                    Text(
                      soldOut ? 'Hết hàng' : 'Còn ${_qty(p.stockQty)}',
                      style: TextStyle(
                        fontSize: 12,
                        color: soldOut || low ? Colors.red : Colors.grey,
                      ),
                    ),
                  const Spacer(),
                  if (inCart > 0)
                    CircleAvatar(
                      radius: 12,
                      child: Text(
                        '$inCart',
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

String _qty(double v) =>
    v == v.roundToDouble() ? v.toInt().toString() : v.toString();

class _CartPanel extends StatefulWidget {
  const _CartPanel({
    required this.cart,
    required this.onPay,
    required this.paying,
  });
  final Cart cart;
  final VoidCallback onPay;
  final bool paying;

  @override
  State<_CartPanel> createState() => _CartPanelState();
}

class _CartPanelState extends State<_CartPanel> {
  late final _table = TextEditingController(text: widget.cart.tableLabel);
  late final _discount = TextEditingController(
    text: widget.cart.discount == 0 ? '' : widget.cart.discount.toString(),
  );

  @override
  void initState() {
    super.initState();
    widget.cart.addListener(_syncFields);
  }

  void _syncFields() {
    // Sau khi thanh toán giỏ được xóa: làm trống ô nhập.
    if (widget.cart.isEmpty && widget.cart.tableLabel.isEmpty) {
      if (_table.text.isNotEmpty) _table.clear();
      if (widget.cart.discount == 0 && _discount.text.isNotEmpty)
        _discount.clear();
    }
  }

  @override
  void dispose() {
    widget.cart.removeListener(_syncFields);
    _table.dispose();
    _discount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cart = widget.cart;
    return ListenableBuilder(
      listenable: cart,
      builder: (context, _) => Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
            child: TextField(
              controller: _table,
              decoration: const InputDecoration(
                labelText: 'Bàn / tên khách',
                isDense: true,
                prefixIcon: Icon(Icons.table_restaurant),
              ),
              onChanged: (v) => cart.tableLabel = v,
            ),
          ),
          Expanded(
            child: cart.isEmpty
                ? const Center(child: Text('Chạm vào món để thêm'))
                : ListView(
                    children: [
                      for (final l in cart.lines)
                        ListTile(
                          dense: true,
                          title: Text(l.product.name),
                          subtitle: Text('${formatMoney(l.product.price)}đ'),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                icon: const Icon(Icons.remove_circle_outline),
                                onPressed: () => cart.setQuantity(
                                  l.product.id,
                                  l.quantity - 1,
                                ),
                              ),
                              Text(
                                '${l.quantity}',
                                style: const TextStyle(fontSize: 16),
                              ),
                              IconButton(
                                icon: const Icon(Icons.add_circle_outline),
                                onPressed:
                                    l.product.trackStock &&
                                        l.quantity >= l.product.stockQty
                                    ? null
                                    : () => cart.setQuantity(
                                        l.product.id,
                                        l.quantity + 1,
                                      ),
                              ),
                              SizedBox(
                                width: 72,
                                child: Text(
                                  formatMoney(l.amount),
                                  textAlign: TextAlign.right,
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
          ),
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              children: [
                _line('Tạm tính', cart.subtotal),
                TextField(
                  controller: _discount,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(
                    labelText: 'Giảm giá (đ)',
                    isDense: true,
                  ),
                  onChanged: (v) => cart.setDiscount(int.tryParse(v) ?? 0),
                ),
                const SizedBox(height: 8),
                _line('TỔNG', cart.total, big: true),
                const SizedBox(height: 8),
                SegmentedButton<String>(
                  segments: [
                    for (final e in paymentLabels.entries.take(2))
                      ButtonSegment(value: e.key, label: Text(e.value)),
                  ],
                  selected: {cart.paymentMethod},
                  onSelectionChanged: (s) => cart.setPayment(s.first),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    OutlinedButton(
                      onPressed: cart.isEmpty ? null : cart.clear,
                      child: const Text('Hủy'),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: FilledButton.icon(
                        icon: const Icon(Icons.print),
                        label: const Text('Thanh toán & in'),
                        onPressed: cart.isEmpty || widget.paying
                            ? null
                            : widget.onPay,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _line(String label, int v, {bool big = false}) {
    final style = big
        ? Theme.of(context).textTheme.titleLarge!
              .copyWith(fontWeight: FontWeight.bold)
        : null;
    return Row(
      children: [
        Text(label, style: style),
        const Spacer(),
        Text('${formatMoney(v)}đ', style: style),
      ],
    );
  }
}
