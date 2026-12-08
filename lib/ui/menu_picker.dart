import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data/database.dart';
import '../printing/money.dart';
import '../sales/cart.dart' show descendantIds;
import 'common.dart';
import 'theme.dart';

/// Chọn món theo mục Cha (Đồ uống / Cơm / Đồ ăn vặt) và danh mục con.
class MenuPicker extends StatefulWidget {
  const MenuPicker({super.key, required this.onPick, this.quantityOf});

  final void Function(Product) onPick;
  final int Function(String productId)? quantityOf;

  @override
  State<MenuPicker> createState() => _MenuPickerState();
}

class _MenuPickerState extends State<MenuPicker> {
  String? _rootId;
  String? _subId;
  String _search = '';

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
    final roots = cats.where((c) => c.parentId == null).toList();
    if (roots.isEmpty) return const Center(child: Text('Chưa có danh mục'));
    final rootId = roots.any((c) => c.id == _rootId)
        ? _rootId!
        : roots.first.id;
    final subs = cats.where((c) => c.parentId == rootId).toList();
    final subId = subs.any((c) => c.id == _subId) ? _subId : null;
    final List<Product> shown;
    if (_search.isNotEmpty) {
      final q = _search.toLowerCase();
      shown = prods.where((p) => p.name.toLowerCase().contains(q)).toList();
    } else {
      final ids = descendantIds(subId ?? rootId, cats);
      shown = prods.where((p) => ids.contains(p.categoryId)).toList();
    }
    final scheme = Theme.of(context).colorScheme;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
          child: TextField(
            decoration: const InputDecoration(
              isDense: true,
              prefixIcon: Icon(Icons.search),
              hintText: 'Tìm món...',
            ),
            onChanged: (v) => setState(() => _search = v.trim()),
          ),
        ),
        SizedBox(
          height: 56,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.all(8),
            children: [
              for (final r in roots)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(
                      r.name,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    selected: r.id == rootId && _search.isEmpty,
                    selectedColor: AppColors.primary,
                    labelStyle: TextStyle(
                      color: r.id == rootId && _search.isEmpty
                          ? Colors.white
                          : AppColors.primary,
                    ),
                    showCheckmark: false,
                    onSelected: (_) => setState(() {
                      _rootId = r.id;
                      _subId = null;
                    }),
                  ),
                ),
            ],
          ),
        ),
        if (subs.isNotEmpty && _search.isEmpty)
          SizedBox(
            height: 44,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              children: [
                for (final s in [null, ...subs])
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: Text(s?.name ?? 'Tất cả'),
                      selected: subId == s?.id,
                      selectedColor: AppColors.secondary.withValues(alpha: 0.2),
                      showCheckmark: false,
                      onSelected: (_) => setState(() => _subId = s?.id),
                    ),
                  ),
              ],
            ),
          ),
        Expanded(
          child: shown.isEmpty
              ? const Center(
                  child: Text(
                    'Không có món. Chủ quán thêm món ở mục "Nhập món".',
                  ),
                )
              : GridView.extent(
                  maxCrossAxisExtent: 160,
                  childAspectRatio: 1.05,
                  padding: const EdgeInsets.all(8),
                  mainAxisSpacing: 8,
                  crossAxisSpacing: 8,
                  children: [for (final p in shown) _card(p, scheme)],
                ),
        ),
      ],
    );
  }

  Widget _card(Product p, ColorScheme scheme) {
    final inOrder = widget.quantityOf?.call(p.id) ?? 0;
    final soldOut = p.trackStock && p.stockQty - inOrder <= 0;
    final low = p.trackStock && p.stockQty - inOrder <= p.lowStockThreshold;
    return Material(
      color: low
          ? const Color(0xFFFFEBEE)
          : (inOrder > 0 ? const Color(0xFFE9EEF8) : Colors.white),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: low
            ? const BorderSide(color: AppColors.danger, width: 2)
            : BorderSide.none,
      ),
      elevation: 1,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => widget.onPick(p),
        child: Stack(
          children: [
            Padding(
              padding: const EdgeInsets.all(10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Padding(
                      padding: EdgeInsets.only(right: inOrder > 0 ? 24 : 0),
                      child: Text(
                        p.name,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 15,
                          color: soldOut
                              ? Colors.grey
                              : const Color(0xFF0B2260),
                        ),
                      ),
                    ),
                  ),
                  Text(
                    '${formatMoney(p.price)}đ',
                    style: const TextStyle(
                      color: AppColors.primary,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  if (p.trackStock)
                    Text(
                      soldOut
                          ? 'Hết hàng'
                          : 'Còn ${fmtQty(p.stockQty - inOrder)}',
                      style: TextStyle(
                        fontSize: 12,
                        color: soldOut || low
                            ? AppColors.danger
                            : Colors.grey.shade600,
                      ),
                    ),
                ],
              ),
            ),
            if (inOrder > 0)
              Positioned(
                right: 6,
                top: 6,
                child: CircleAvatar(
                  radius: 13,
                  backgroundColor: AppColors.primary,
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
