import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data/database.dart';
import '../printing/money.dart';
import '../sales/cart.dart' show descendantIds;
import 'common.dart';
import 'order_actions.dart';
import 'order_screen.dart' show showPayment;
import 'theme.dart';

/// Màu nền và nút kiểu máy tính tiền (giống phần mềm cũ của quán, tông xanh).
class PosColors {
  static const background = LinearGradient(
    colors: [Color(0xFF1E5BB8), Color(0xFF5FA8F0)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );
  static const tile = LinearGradient(
    colors: [Color(0xFF2A4E7A), Color(0xFF1B3557)],
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
  );
  static const tileSelected = LinearGradient(
    colors: [Color(0xFFE8683A), Color(0xFFC0392B)],
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
  );
  static const busyTable = LinearGradient(
    colors: [Color(0xFFF0645A), Color(0xFFD63A3A)],
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
  );
  static const freeTable = LinearGradient(
    colors: [Color(0xFF5A7FA8), Color(0xFF8DB5E0)],
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
  );
  static const navy = Color(0xFF0D2B52);
  static const totalRed = Color(0xFFB71C1C);
}

/// Nút vuông to có icon + chữ, dễ bấm trên màn hình cảm ứng.
class PosButton extends StatelessWidget {
  const PosButton({
    super.key,
    required this.icon,
    required this.label,
    required this.color,
    this.onTap,
  });
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    return Opacity(
      opacity: enabled ? 1 : 0.45,
      child: Material(
        color: color,
        elevation: 2,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: onTap,
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: Colors.white38),
            ),
            padding: const EdgeInsets.all(4),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, color: Colors.white, size: 34),
                  const SizedBox(height: 4),
                  Text(
                    label,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                      fontSize: 14,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Màn hình gọi món trên máy tính tiền / máy tính bảng ngang:
/// [nút thao tác] [hóa đơn] [nhóm món] [lưới món].
class PosOrderLayout extends StatelessWidget {
  const PosOrderLayout({
    super.key,
    required this.order,
    required this.items,
    required this.extra,
  });
  final Order order;
  final List<OrderItem> items;
  final OrderExtra? extra;

  @override
  Widget build(BuildContext context) {
    final db = context.read<AppDatabase>();
    int qtyOf(String pid) => items
        .where((i) => i.productId == pid)
        .fold(0, (s, i) => s + i.quantity);
    return Container(
      decoration: const BoxDecoration(gradient: PosColors.background),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(6),
          child: LayoutBuilder(
            builder: (context, c) {
              final billW = (c.maxWidth * 0.34).clamp(320.0, 420.0);
              return Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(width: 104, child: _actions(context)),
                  const SizedBox(width: 6),
                  SizedBox(
                    width: billW,
                    child: PosBill(order: order, items: items, extra: extra),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: PosMenu(
                      quantityOf: qtyOf,
                      onPick: (p) => db.addItem(order.id, p),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _actions(BuildContext context) {
    final has = items.isNotEmpty;
    final buttons = <Widget>[
      PosButton(
        icon: Icons.close,
        label: 'Hủy hóa đơn',
        color: const Color(0xFFB0302A),
        onTap: () => cancelOrderAction(context, order, items),
      ),
      PosButton(
        icon: Icons.remove_circle_outline,
        label: 'Giảm giá',
        color: const Color(0xFF34495E),
        onTap: has ? () => discountAction(context, order, extra) : null,
      ),
      PosButton(
        icon: Icons.login,
        label: 'Chuyển bàn',
        color: const Color(0xFF34495E),
        onTap: order.tableLabel?.startsWith('Bàn') ?? false
            ? () => moveTableAction(context, order)
            : null,
      ),
      PosButton(
        icon: Icons.merge_type,
        label: 'Gộp bàn',
        color: const Color(0xFF34495E),
        onTap: () => mergeTableAction(context, order),
      ),
      PosButton(
        icon: Icons.print,
        label: 'In tem dán',
        color: const Color(0xFF6A3D9A),
        onTap: has ? () => printLabelsAction(context, order, items) : null,
      ),
      PosButton(
        icon: Icons.payments,
        label: 'Thanh toán',
        color: const Color(0xFF2E9E4F),
        onTap: has ? () => showPayment(context, order) : null,
      ),
      PosButton(
        icon: Icons.exit_to_app,
        label: 'Đóng cửa sổ',
        color: const Color(0xFFE07B39),
        onTap: () => Navigator.pop(context),
      ),
    ];
    return LayoutBuilder(
      builder: (context, c) {
        final h = ((c.maxHeight - 40) / 7).clamp(56.0, 96.0);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(height: h, child: buttons.first),
            const Spacer(),
            for (final b in buttons.skip(1))
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: SizedBox(height: h, child: b),
              ),
          ],
        );
      },
    );
  }
}

/// Hóa đơn giữa màn hình: ngày, số, bàn, số khách, khách hàng, món, tổng.
class PosBill extends StatelessWidget {
  const PosBill({
    super.key,
    required this.order,
    required this.items,
    required this.extra,
  });
  final Order order;
  final List<OrderItem> items;
  final OrderExtra? extra;

  static const _label = TextStyle(
    fontWeight: FontWeight.bold,
    color: PosColors.navy,
    fontSize: 15,
  );

  @override
  Widget build(BuildContext context) {
    final db = context.read<AppDatabase>();
    final pct = extra?.discountPercent ?? 0;
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFFF4F7FB),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
            child: Column(
              children: [
                Row(
                  children: [
                    const SizedBox(width: 70, child: Text('NGÀY', style: _label)),
                    Expanded(child: Text(fmtDate(order.createdAt))),
                    const Text('SỐ  ', style: _label),
                    Flexible(
                      child: Text(
                        order.code,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    const SizedBox(width: 70, child: Text('BÀN', style: _label)),
                    Expanded(
                      child: Text(
                        order.tableLabel ?? '',
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 16,
                          color: AppColors.primary,
                        ),
                      ),
                    ),
                    const Text('SỐ KHÁCH  ', style: _label),
                    _pill(
                      '${extra?.guests ?? 1}',
                      width: 64,
                      onTap: () => guestsAction(context, order, extra),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    const SizedBox(
                      width: 108,
                      child: Text('KHÁCH HÀNG', style: _label),
                    ),
                    Expanded(
                      child: _pill(
                        extra?.customer ?? '',
                        onTap: () => customerAction(context, order, extra),
                        alignLeft: true,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const Divider(height: 1, indent: 10, endIndent: 10),
          Expanded(
            child: items.isEmpty
                ? const Center(
                    child: Text(
                      'Chạm vào món bên phải để gọi',
                      style: TextStyle(color: Colors.grey),
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    itemCount: items.length,
                    itemBuilder: (context, i) => _row(db, items[i]),
                  ),
          ),
          const Divider(height: 1, indent: 10, endIndent: 10),
          Padding(
            padding: const EdgeInsets.all(10),
            child: Column(
              children: [
                _totalRow(
                  'TIỀN HÀNG',
                  _box(formatMoney(order.subtotal), const Color(0xFF9AA7B8)),
                ),
                const SizedBox(height: 6),
                _totalRow(
                  'GIẢM GIÁ',
                  InkWell(
                    onTap: items.isEmpty
                        ? null
                        : () => discountAction(context, order, extra),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 64,
                          child: _box('$pct%', const Color(0xFF5B8FD6)),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: _box(
                            formatMoney(order.discount),
                            const Color(0xFF3F7BD0),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                _totalRow(
                  'TỔNG CỘNG',
                  _box(
                    formatMoney(order.total),
                    PosColors.totalRed,
                    fontSize: 26,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _pill(
    String text, {
    double? width,
    VoidCallback? onTap,
    bool alignLeft = false,
  }) => Material(
    color: const Color(0xFF3F6FC4),
    borderRadius: BorderRadius.circular(8),
    child: InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: onTap,
      child: Container(
        width: width,
        height: 36,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        alignment: alignLeft ? Alignment.centerLeft : Alignment.centerRight,
        child: Text(
          text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.bold,
            fontSize: 18,
          ),
        ),
      ),
    ),
  );

  Widget _totalRow(String label, Widget value) => Row(
    children: [
      SizedBox(width: 108, child: Text(label, style: _label)),
      Expanded(child: value),
    ],
  );

  Widget _box(String text, Color color, {double fontSize = 20}) => Container(
    height: fontSize > 22 ? 46 : 38,
    padding: const EdgeInsets.symmetric(horizontal: 10),
    alignment: Alignment.centerRight,
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(8),
    ),
    child: FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(
        text,
        style: TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.bold,
          fontSize: fontSize,
        ),
      ),
    ),
  );

  Widget _row(AppDatabase db, OrderItem it) {
    Future<void> setQty(int q) async {
      final p = await (db.select(
        db.products,
      )..where((t) => t.id.equals(it.productId))).getSingle();
      await db.setItemQuantity(order.id, p, q);
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 8, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  it.productName,
                  style: const TextStyle(
                    color: AppColors.primary,
                    fontWeight: FontWeight.bold,
                    fontSize: 16,
                  ),
                ),
              ),
              Text(
                formatMoney(it.unitPrice * it.quantity),
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 16,
                ),
              ),
            ],
          ),
          Row(
            children: [
              const SizedBox(width: 12),
              Text(
                '${it.quantity} x ${formatMoney(it.unitPrice)}',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              const Spacer(),
              _qtyBtn(Icons.remove, () => setQty(it.quantity - 1)),
              const SizedBox(width: 8),
              _qtyBtn(Icons.add, () => setQty(it.quantity + 1)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _qtyBtn(IconData icon, VoidCallback onTap) => Material(
    color: const Color(0xFFDDE7F5),
    shape: const CircleBorder(),
    child: InkWell(
      customBorder: const CircleBorder(),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(6),
        child: Icon(icon, size: 22, color: AppColors.primary),
      ),
    ),
  );
}

/// Cột nhóm món dọc + nút Tìm kiếm, bên phải là lưới món.
class PosMenu extends StatefulWidget {
  const PosMenu({super.key, required this.onPick, required this.quantityOf});
  final void Function(Product) onPick;
  final int Function(String productId) quantityOf;

  @override
  State<PosMenu> createState() => _PosMenuState();
}

class _PosMenuState extends State<PosMenu> {
  String? _catId;
  bool _searching = false;
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final db = context.read<AppDatabase>();
    return StreamBuilder<List<Category>>(
      stream: db.watchCategories(),
      builder: (context, catSnap) => StreamBuilder<List<Product>>(
        stream: db.watchProducts(onlyActive: true),
        builder: (context, prodSnap) {
          if (!catSnap.hasData || !prodSnap.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          return _build(catSnap.data!, prodSnap.data!);
        },
      ),
    );
  }

  /// Danh mục theo cây (Cha rồi tới các mục con), bỏ mục không có món nào.
  List<(Category, int)> _flatten(List<Category> cats, List<Product> prods) {
    final out = <(Category, int)>[];
    void walk(String? parent, int depth) {
      for (final c in cats.where((c) => c.parentId == parent)) {
        final ids = descendantIds(c.id, cats);
        if (prods.any((p) => ids.contains(p.categoryId))) {
          out.add((c, depth));
          walk(c.id, depth + 1);
        }
      }
    }

    walk(null, 0);
    return out;
  }

  Widget _build(List<Category> cats, List<Product> prods) {
    final list = _flatten(cats, prods);
    final catId = list.any((e) => e.$1.id == _catId)
        ? _catId
        : (list.isEmpty ? null : list.first.$1.id);
    final q = _search.text.trim().toLowerCase();
    final List<Product> shown;
    if (_searching && q.isNotEmpty) {
      shown = prods.where((p) => p.name.toLowerCase().contains(q)).toList();
    } else if (catId == null) {
      shown = const [];
    } else {
      final ids = descendantIds(catId, cats);
      shown = prods.where((p) => ids.contains(p.categoryId)).toList();
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          width: 136,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: ListView(
                  children: [
                    for (final (c, depth) in list)
                      Padding(
                        padding: EdgeInsets.only(bottom: 6, left: depth * 8.0),
                        child: _tile(
                          c.name,
                          height: depth == 0 ? 66 : 56,
                          selected: !_searching && c.id == catId,
                          fontSize: depth == 0 ? 16 : 15,
                          onTap: () => setState(() {
                            _catId = c.id;
                            _searching = false;
                          }),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 6),
              SizedBox(
                height: 66,
                child: PosButton(
                  icon: Icons.search,
                  label: 'TÌM KIẾM',
                  color: _searching
                      ? const Color(0xFFC0392B)
                      : const Color(0xFF2A4E7A),
                  onTap: () => setState(() {
                    _searching = !_searching;
                    if (!_searching) _search.clear();
                  }),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Column(
            children: [
              if (_searching)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: TextField(
                    controller: _search,
                    autofocus: true,
                    style: const TextStyle(fontSize: 18),
                    decoration: InputDecoration(
                      isDense: true,
                      prefixIcon: const Icon(Icons.search),
                      hintText: 'Gõ tên món...',
                      suffixIcon: IconButton(
                        icon: const Icon(Icons.clear),
                        onPressed: () => setState(_search.clear),
                      ),
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
              Expanded(
                child: shown.isEmpty
                    ? Center(
                        child: Text(
                          _searching
                              ? 'Không tìm thấy món'
                              : 'Chưa có món. Chủ quán thêm món ở mục "Nhập món".',
                          style: const TextStyle(color: Colors.white),
                        ),
                      )
                    : GridView.extent(
                        maxCrossAxisExtent: 190,
                        mainAxisExtent: 92,
                        mainAxisSpacing: 6,
                        crossAxisSpacing: 6,
                        children: [for (final p in shown) _product(p)],
                      ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _tile(
    String text, {
    required double height,
    required bool selected,
    required VoidCallback onTap,
    double fontSize = 16,
  }) => SizedBox(
    height: height,
    child: Material(
      color: Colors.transparent,
      child: Ink(
        decoration: BoxDecoration(
          gradient: selected ? PosColors.tileSelected : PosColors.tile,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: Colors.white30),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: onTap,
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(4),
              child: Text(
                text,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                  fontSize: fontSize,
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );

  Widget _product(Product p) {
    final inOrder = widget.quantityOf(p.id);
    final soldOut = p.trackStock && p.stockQty - inOrder <= 0;
    return Opacity(
      opacity: soldOut ? 0.5 : 1,
      child: Material(
        color: Colors.transparent,
        child: Ink(
          decoration: BoxDecoration(
            gradient: PosColors.tile,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: inOrder > 0 ? const Color(0xFFFFC857) : Colors.white30,
              width: inOrder > 0 ? 2 : 1,
            ),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: soldOut ? null : () => widget.onPick(p),
            child: Stack(
              children: [
                Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          p.name.toUpperCase(),
                          textAlign: TextAlign.center,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                            fontSize: 15,
                            height: 1.15,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          soldOut ? 'HẾT HÀNG' : formatMoney(p.price),
                          style: TextStyle(
                            color: soldOut
                                ? const Color(0xFFFF8A80)
                                : const Color(0xFFB3D4FF),
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                if (inOrder > 0)
                  Positioned(
                    right: 4,
                    bottom: 4,
                    child: CircleAvatar(
                      radius: 12,
                      backgroundColor: const Color(0xFFFFC857),
                      child: Text(
                        '$inOrder',
                        style: const TextStyle(
                          color: PosColors.navy,
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
