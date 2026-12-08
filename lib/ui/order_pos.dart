import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data/database.dart';
import '../printing/money.dart';
import '../sales/cart.dart' show descendantIds;
import 'common.dart';
import 'order_actions.dart';
import 'order_screen.dart' show showPayment;
import 'theme.dart';

/// Bảng màu giao diện máy tính tiền: nền sáng, thanh nút xanh đậm, thẻ trắng.
class PosColors {
  static const page = Color(0xFFDFE5EF);
  static const rail = Color(0xFF0F2C78);
  static const navy = Color(0xFF0B2260);
  static const ink = Color(0xFF1E2A44);
  static const muted = Color(0xFF3F4A66);
  static const line = Color(0xFF5C6F9E);
  static const totalRed = Color(0xFFC62828);
  static const busyTable = LinearGradient(
    colors: [Color(0xFFEF5350), Color(0xFFC62828)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );
  static const takeaway = LinearGradient(
    colors: [Color(0xFFFFA726), Color(0xFFEF6C00)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );
  static const brand = LinearGradient(
    colors: [Color(0xFF163A96), Color(0xFF0F2C78)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  /// Màu nhận diện cho từng nhóm món (theo thứ tự).
  static const accents = [
    Color(0xFF4A6BB5),
    Color(0xFF8E24AA),
    Color(0xFF43A047),
    Color(0xFFF4511E),
    Color(0xFF1E8A3A),
    Color(0xFF2F4A8A),
    Color(0xFF3949AB),
    Color(0xFFD81B60),
  ];
}

/// Nút trên thanh bên: icon + chữ, cùng kích thước, dễ bấm trên màn cảm ứng.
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
      opacity: enabled ? 1 : 0.4,
      child: Material(
        color: color,
        elevation: 3,
        shadowColor: Colors.black54,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: const BorderSide(color: Colors.white, width: 2),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(4),
            child: Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(icon, color: Colors.white, size: 36),
                    const SizedBox(height: 6),
                    Text(
                      label,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                        fontSize: 16,
                        letterSpacing: 0.2,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Thẻ trắng bo góc có bóng nhẹ, dùng cho các khối trên màn hình máy tính tiền.
class PosCard extends StatelessWidget {
  const PosCard({super.key, required this.child, this.padding});
  final Widget child;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) => Container(
    padding: padding,
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: const Color(0xFF0F2C78), width: 3),
      boxShadow: const [
        BoxShadow(
          color: Color(0x33000000),
          blurRadius: 8,
          offset: Offset(0, 3),
        ),
      ],
    ),
    clipBehavior: Clip.antiAlias,
    child: child,
  );
}

/// Màn hình gọi món trên máy tính tiền / máy tính bảng ngang:
/// [thanh nút] [hóa đơn] [nhóm món] [lưới món].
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
    int qtyOf(String pid) => items
        .where((i) => i.productId == pid)
        .fold(0, (s, i) => s + i.quantity);
    return ColoredBox(
      color: PosColors.page,
      child: SafeArea(
        child: LayoutBuilder(
          builder: (context, c) {
            final billW = (c.maxWidth * 0.33).clamp(320.0, 420.0);
            return Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  width: 140,
                  color: PosColors.rail,
                  padding: const EdgeInsets.all(8),
                  child: _actions(context),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 10, 0, 10),
                  child: SizedBox(
                    width: billW,
                    child: PosBill(order: order, items: items, extra: extra),
                  ),
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.all(10),
                    child: PosMenu(
                      quantityOf: qtyOf,
                      onPick: (p) async {
                        await pickProductAction(context, order, p, qtyOf(p.id));
                      },
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _actions(BuildContext context) {
    final has = items.isNotEmpty;
    final buttons = <Widget>[
      PosButton(
        icon: Icons.delete_forever_outlined,
        label: 'Hủy hóa đơn',
        color: const Color(0xFFC62828),
        onTap: () => cancelOrderAction(context, order, items),
      ),
      PosButton(
        icon: Icons.percent,
        label: 'Giảm giá',
        color: const Color(0xFF2F4A8A),
        onTap: has ? () => discountAction(context, order, extra) : null,
      ),
      PosButton(
        icon: Icons.swap_horiz,
        label: 'Chuyển bàn',
        color: const Color(0xFF2F4A8A),
        onTap: order.tableLabel?.startsWith('Bàn') ?? false
            ? () => moveTableAction(context, order)
            : null,
      ),
      PosButton(
        icon: Icons.call_merge,
        label: 'Gộp bàn',
        color: const Color(0xFF2F4A8A),
        onTap: () => mergeTableAction(context, order),
      ),
      PosButton(
        icon: Icons.local_printshop_outlined,
        label: 'In tem dán',
        color: const Color(0xFF6A3FA0),
        onTap: has ? () => printLabelsAction(context, order, items) : null,
      ),
      PosButton(
        icon: Icons.payments_outlined,
        label: 'Thanh toán',
        color: const Color(0xFF2E9E4F),
        onTap: has ? () => showPayment(context, order) : null,
      ),
      PosButton(
        icon: Icons.arrow_back,
        label: 'Về sơ đồ bàn',
        color: const Color(0xFFE07B39),
        onTap: () => Navigator.pop(context),
      ),
      PosButton(
        icon: Icons.home,
        label: 'Trang chính',
        color: const Color(0xFF163A96),
        onTap: () => Navigator.popUntil(context, (r) => r.isFirst),
      ),
    ];
    return LayoutBuilder(
      builder: (context, c) {
        final h = ((c.maxHeight - 80) / buttons.length).clamp(52.0, 100.0);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(height: h, child: buttons.first),
            const Spacer(),
            for (final b in buttons.skip(1))
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: SizedBox(height: h, child: b),
              ),
          ],
        );
      },
    );
  }
}

/// Hóa đơn: ngày, số, bàn, số khách, khách hàng, món, tổng tiền.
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
    fontWeight: FontWeight.w600,
    color: PosColors.muted,
    fontSize: 12,
    letterSpacing: 0.6,
  );

  @override
  Widget build(BuildContext context) {
    final db = context.read<AppDatabase>();
    final pct = extra?.discountPercent ?? 0;
    final count = items.fold<int>(0, (s, i) => s + i.quantity);
    final hasCustomer = extra?.customer?.isNotEmpty ?? false;
    return PosCard(
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
            decoration: BoxDecoration(
              gradient: isTakeawayOrder(order)
                  ? PosColors.takeaway
                  : PosColors.brand,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        order.tableLabel ?? 'Đơn hàng',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 24,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        'Số ${order.code}  ·  ${fmtDate(order.createdAt)} ${fmtTime(order.createdAt)}',
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
                _chip(
                  Icons.people_alt,
                  '${extra?.guests ?? 1}',
                  'khách',
                  () => guestsAction(context, order, extra),
                ),
              ],
            ),
          ),
          InkWell(
            onTap: () => customerAction(context, order, extra),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
              child: Row(
                children: [
                  const Icon(
                    Icons.person_outline,
                    size: 20,
                    color: PosColors.muted,
                  ),
                  const SizedBox(width: 8),
                  const Text('KHÁCH HÀNG', style: _label),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      hasCustomer ? extra!.customer! : 'Chạm để nhập',
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 15,
                        color: hasCustomer
                            ? PosColors.ink
                            : Colors.grey.shade400,
                      ),
                    ),
                  ),
                  const Icon(Icons.edit, size: 16, color: PosColors.muted),
                ],
              ),
            ),
          ),
          Container(
            decoration: const BoxDecoration(
              color: Color(0xFFDFE5EF),
              border: Border.symmetric(
                horizontal: BorderSide(color: Color(0xFF0F2C78), width: 2),
              ),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: Row(
              children: [
                const Expanded(child: Text('MÓN ĐÃ GỌI', style: _label)),
                Text('$count món', style: _label),
              ],
            ),
          ),
          Expanded(
            child: items.isEmpty
                ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.restaurant_menu,
                          size: 48,
                          color: Colors.grey.shade300,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Chạm vào món bên phải để gọi',
                          style: TextStyle(color: Colors.grey.shade500),
                        ),
                      ],
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    itemCount: items.length,
                    separatorBuilder: (_, _) => const Divider(
                      height: 2,
                      thickness: 1.5,
                      indent: 16,
                      endIndent: 12,
                      color: PosColors.line,
                    ),
                    itemBuilder: (context, i) => _row(context, db, items[i]),
                  ),
          ),
          Container(
            padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
            decoration: const BoxDecoration(
              color: Color(0xFFDFE5EF),
              border: Border(
                top: BorderSide(color: Color(0xFF0F2C78), width: 2),
              ),
            ),
            child: Column(
              children: [
                Row(
                  children: [
                    const Text(
                      'Tiền hàng',
                      style: TextStyle(color: PosColors.muted, fontSize: 15),
                    ),
                    const Spacer(),
                    Text(
                      formatMoney(order.subtotal),
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: PosColors.ink,
                      ),
                    ),
                    const SizedBox(width: 22),
                  ],
                ),
                const SizedBox(height: 6),
                InkWell(
                  onTap: items.isEmpty
                      ? null
                      : () => discountAction(context, order, extra),
                  child: Row(
                    children: [
                      const Text(
                        'Giảm giá',
                        style: TextStyle(color: PosColors.muted, fontSize: 15),
                      ),
                      const SizedBox(width: 8),
                      if (pct > 0)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFFF3E0),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(
                            '$pct%',
                            style: const TextStyle(
                              color: Color(0xFFEF6C00),
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      const Spacer(),
                      Text(
                        order.discount > 0
                            ? '-${formatMoney(order.discount)}'
                            : '0',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          color: order.discount > 0
                              ? const Color(0xFFEF6C00)
                              : PosColors.ink,
                        ),
                      ),
                      const SizedBox(width: 4),
                      const Icon(
                        Icons.chevron_right,
                        size: 18,
                        color: PosColors.muted,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: PosColors.totalRed,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      const Text(
                        'TỔNG CỘNG',
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.5,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: FittedBox(
                          alignment: Alignment.centerRight,
                          fit: BoxFit.scaleDown,
                          child: Text(
                            '${formatMoney(order.total)}đ',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 28,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _chip(IconData icon, String value, String label, VoidCallback onTap) =>
      Material(
        color: Colors.white.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: Column(
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(icon, color: Colors.white, size: 18),
                    const SizedBox(width: 4),
                    Text(
                      value,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
                Text(
                  label,
                  style: const TextStyle(color: Colors.white70, fontSize: 11),
                ),
              ],
            ),
          ),
        ),
      );

  Widget _row(BuildContext context, AppDatabase db, OrderItem it) {
    Future<void> setQty(int q) => changeLineQtyAction(context, it, q);

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 10, 8),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  it.productName,
                  style: const TextStyle(
                    color: PosColors.ink,
                    fontWeight: FontWeight.w700,
                    fontSize: 15,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${formatMoney(it.unitPrice)} × ${it.quantity}',
                  style: const TextStyle(color: PosColors.muted, fontSize: 13),
                ),
                _NoteLine(it),
              ],
            ),
          ),
          _qtyBtn(Icons.remove, () => setQty(it.quantity - 1)),
          SizedBox(
            width: 32,
            child: Text(
              '${it.quantity}',
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.bold,
                color: PosColors.ink,
              ),
            ),
          ),
          _qtyBtn(Icons.add, () => setQty(it.quantity + 1)),
          SizedBox(
            width: 80,
            child: Text(
              formatMoney(it.unitPrice * it.quantity),
              textAlign: TextAlign.right,
              style: const TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 15,
                color: PosColors.ink,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _qtyBtn(IconData icon, VoidCallback onTap) => Material(
    color: const Color(0xFFC9D6F2),
    borderRadius: BorderRadius.circular(10),
    child: InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: SizedBox(
        width: 36,
        height: 36,
        child: Icon(icon, size: 20, color: AppColors.primary),
      ),
    ),
  );
}

/// Cột nhóm món + thanh nhóm con + lưới món đều nhau.
class PosMenu extends StatefulWidget {
  const PosMenu({super.key, required this.onPick, required this.quantityOf});
  final void Function(Product) onPick;
  final int Function(String productId) quantityOf;

  @override
  State<PosMenu> createState() => _PosMenuState();
}

class _PosMenuState extends State<PosMenu> {
  String? _rootId;
  String? _subId;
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
        stream: db.watchProducts(onlyActive: true, forSale: true),
        builder: (context, prodSnap) {
          if (!catSnap.hasData || !prodSnap.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          return _build(catSnap.data!, prodSnap.data!);
        },
      ),
    );
  }

  Widget _build(List<Category> cats, List<Product> prods) {
    bool hasProducts(String id) {
      final ids = descendantIds(id, cats);
      return prods.any((p) => ids.contains(p.categoryId));
    }

    final roots = cats
        .where((c) => c.parentId == null && hasProducts(c.id))
        .toList();
    final rootId = roots.any((c) => c.id == _rootId)
        ? _rootId
        : (roots.isEmpty ? null : roots.first.id);
    final subs = rootId == null
        ? <Category>[]
        : cats.where((c) => c.parentId == rootId && hasProducts(c.id)).toList();
    final subId = subs.any((c) => c.id == _subId) ? _subId : null;
    final accentOf = {
      for (final (i, r) in roots.indexed)
        r.id: PosColors.accents[i % PosColors.accents.length],
    };
    final byId = {for (final c in cats) c.id: c};
    String rootOf(String catId) {
      var id = catId;
      for (var guard = 0; guard < 20; guard++) {
        final parent = byId[id]?.parentId;
        if (parent == null) break;
        id = parent;
      }
      return id;
    }

    final q = _search.text.trim().toLowerCase();
    final List<Product> shown;
    if (_searching && q.isNotEmpty) {
      shown = prods.where((p) => p.name.toLowerCase().contains(q)).toList();
    } else if (rootId == null) {
      shown = const [];
    } else {
      final ids = descendantIds(subId ?? rootId, cats);
      shown = prods.where((p) => ids.contains(p.categoryId)).toList();
    }

    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          width: 132,
          child: PosCard(
            padding: const EdgeInsets.all(6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: ListView(
                    children: [
                      for (final r in roots)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: _catTile(
                            r.name,
                            accentOf[r.id]!,
                            selected: !_searching && r.id == rootId,
                            onTap: () => setState(() {
                              _rootId = r.id;
                              _subId = null;
                              _searching = false;
                              _search.clear();
                            }),
                          ),
                        ),
                    ],
                  ),
                ),
                SizedBox(
                  height: 60,
                  child: PosButton(
                    icon: _searching ? Icons.close : Icons.search,
                    label: _searching ? 'ĐÓNG TÌM' : 'TÌM KIẾM',
                    color: _searching ? PosColors.totalRed : PosColors.rail,
                    onTap: () => setState(() {
                      _searching = !_searching;
                      if (!_searching) _search.clear();
                    }),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_searching)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: TextField(
                    controller: _search,
                    autofocus: true,
                    style: const TextStyle(fontSize: 18),
                    decoration: InputDecoration(
                      prefixIcon: const Icon(Icons.search),
                      hintText: 'Gõ tên món...',
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide.none,
                      ),
                      suffixIcon: IconButton(
                        icon: const Icon(Icons.clear),
                        onPressed: () => setState(_search.clear),
                      ),
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                )
              else if (subs.isNotEmpty)
                SizedBox(
                  height: 48,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.only(bottom: 8),
                    children: [
                      for (final s in [null, ...subs])
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: _subChip(
                            s?.name ?? 'Tất cả',
                            accentOf[rootId]!,
                            selected: subId == s?.id,
                            onTap: () => setState(() => _subId = s?.id),
                          ),
                        ),
                    ],
                  ),
                ),
              Expanded(
                child: shown.isEmpty
                    ? Center(
                        child: Text(
                          _searching ? 'Không tìm thấy món' : 'Chưa có món. Chủ quán thêm món ở mục "Nhập món".',
                          style: const TextStyle(color: PosColors.muted),
                        ),
                      )
                    : LayoutBuilder(
                        builder: (context, c) {
                          final cols = (c.maxWidth / 170).floor().clamp(2, 6);
                          return GridView.count(
                            crossAxisCount: cols,
                            mainAxisSpacing: 10,
                            crossAxisSpacing: 10,
                            childAspectRatio:
                                ((c.maxWidth - (cols - 1) * 10) / cols) / 104,
                            children: [
                              for (final p in shown)
                                _product(
                                  p,
                                  accentOf[rootOf(p.categoryId)] ??
                                      AppColors.primary,
                                ),
                            ],
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _catTile(
    String text,
    Color accent, {
    required bool selected,
    required VoidCallback onTap,
  }) => Material(
    color: selected ? accent : Colors.white,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(10),
      side: BorderSide(
        color: selected ? accent : const Color(0xFF0F2C78),
        width: 2.5,
      ),
    ),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: Container(
        height: 62,
        decoration: BoxDecoration(
          border: Border(left: BorderSide(color: accent, width: 5)),
        ),
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: Text(
          text,
          textAlign: TextAlign.center,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: selected ? Colors.white : PosColors.ink,
            fontWeight: FontWeight.w700,
            fontSize: 15,
          ),
        ),
      ),
    ),
  );

  Widget _subChip(
    String text,
    Color accent, {
    required bool selected,
    required VoidCallback onTap,
  }) => Material(
    color: selected ? accent : Colors.white,
    borderRadius: BorderRadius.circular(20),
    child: InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 18),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: selected ? accent : const Color(0xFF0F2C78),
            width: 2,
          ),
        ),
        child: Text(
          text,
          style: TextStyle(
            color: selected ? Colors.white : PosColors.ink,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    ),
  );

  Widget _product(Product p, Color accent) {
    final inOrder = widget.quantityOf(p.id);
    final left = p.stockQty - inOrder;
    final out = p.trackStock && left <= 0;
    final low = p.trackStock && left <= p.lowStockThreshold;
    final bar = low ? PosColors.totalRed : accent;
    return Material(
      color: low ? const Color(0xFFFFEBEE) : Colors.white,
      elevation: 2.5,
      shadowColor: const Color(0x55000000),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: low
            ? const BorderSide(color: PosColors.totalRed, width: 2)
            : inOrder > 0
            ? BorderSide(color: accent, width: 3.5)
            : const BorderSide(color: Color(0xFF0F2C78), width: 2.5),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => widget.onPick(p),
        child: Stack(
          children: [
            Positioned(
              left: 0,
              top: 0,
              bottom: 0,
              child: Container(width: 5, color: bar),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Padding(
                      padding: EdgeInsets.only(right: inOrder > 0 ? 26 : 0),
                      child: Text(
                        p.name,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: out ? const Color(0xFF8A8A8A) : PosColors.ink,
                          fontWeight: FontWeight.w700,
                          fontSize: 15,
                          height: 1.2,
                        ),
                      ),
                    ),
                  ),
                  Row(
                    children: [
                      Text(
                        formatMoney(p.price),
                        style: TextStyle(
                          color: accent,
                          fontWeight: FontWeight.w800,
                          fontSize: 15,
                        ),
                      ),
                      const Spacer(),
                      if (low)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: PosColors.totalRed,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            out ? 'HẾT' : 'Còn ${fmtQty(left)}',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            if (inOrder > 0)
              Positioned(
                right: 6,
                top: 6,
                child: CircleAvatar(
                  radius: 12,
                  backgroundColor: accent,
                  child: Text(
                    '$inOrder',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Dòng ghi chú dưới tên món: bấm để thêm / sửa ghi chú.
class _NoteLine extends StatelessWidget {
  const _NoteLine(this.it);
  final OrderItem it;

  @override
  Widget build(BuildContext context) {
    final has = (it.note ?? '').isNotEmpty;
    return InkWell(
      onTap: () => itemNoteAction(context, it),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              has ? Icons.sticky_note_2 : Icons.edit_note,
              size: 16,
              color: has ? const Color(0xFFE65100) : const Color(0xFF4A5470),
            ),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                has ? it.note! : 'Ghi chú / topping',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: has ? FontWeight.w600 : FontWeight.normal,
                  color: has
                      ? const Color(0xFFE65100)
                      : const Color(0xFF4A5470),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
