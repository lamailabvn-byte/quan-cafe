import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../auth/auth_service.dart';
import '../data/database.dart';
import '../data/ingredient_store.dart';
import '../printing/money.dart';
import 'recipe_dialog.dart';

/// Nhập món: cây danh mục cha/con, thêm/sửa/xóa danh mục và món.
class MenuScreen extends StatelessWidget {
  const MenuScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final db = context.read<AppDatabase>();
    final canEdit = context.read<AuthService>().can(Permission.manageMenu);
    return Scaffold(
      appBar: AppBar(
        title: Text(canEdit ? 'Nhập món' : 'Thực đơn & công thức (chỉ xem)'),
      ),
      floatingActionButton: !canEdit
          ? null
          : FloatingActionButton.extended(
              icon: const Icon(Icons.create_new_folder),
              label: const Text('Thêm mục Cha'),
              onPressed: () async {
                final name = await askText(
                  context,
                  'Thêm mục Cha',
                  'VD: Bánh ngọt',
                );
                if (name != null) await db.addCategory(name);
              },
            ),
      body: StreamBuilder<List<Category>>(
        stream: db.watchCategories(),
        builder: (context, catSnap) => StreamBuilder<List<Product>>(
          stream: db.watchProducts(),
          builder: (context, prodSnap) => StreamBuilder<Set<String>>(
            stream: db.watchRecipeProductIds(),
            builder: (context, recipeSnap) {
              if (!catSnap.hasData || !prodSnap.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              final cats = catSnap.data!;
              final prods = prodSnap.data!;
              return ListView(
                padding: const EdgeInsets.only(bottom: 96),
                children: [
                  for (final c in cats.where((c) => c.parentId == null))
                    _CategoryNode(
                      category: c,
                      all: cats,
                      products: prods,
                      depth: 0,
                      withRecipe: recipeSnap.data ?? const {},
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _CategoryNode extends StatelessWidget {
  const _CategoryNode({
    required this.category,
    required this.all,
    required this.products,
    required this.depth,
    this.withRecipe = const {},
  });
  final Category category;
  final List<Category> all;
  final List<Product> products;
  final int depth;
  final Set<String> withRecipe;

  @override
  Widget build(BuildContext context) {
    final canEdit = context.read<AuthService>().can(Permission.manageMenu);
    final db = context.read<AppDatabase>();
    final children = all.where((c) => c.parentId == category.id).toList();
    final items = products.where((p) => p.categoryId == category.id).toList();
    return Padding(
      padding: EdgeInsets.only(left: depth * 16.0),
      child: ExpansionTile(
        key: PageStorageKey(category.id),
        initiallyExpanded: depth == 0,
        leading: Icon(depth == 0 ? Icons.folder : Icons.folder_open),
        title: Text(
          category.name,
          style: TextStyle(
            fontWeight: depth == 0 ? FontWeight.bold : FontWeight.w500,
          ),
        ),
        subtitle: Text('${children.length} danh mục con, ${items.length} món'),
        trailing: !context.read<AuthService>().can(Permission.manageMenu)
            ? null
            : PopupMenuButton<String>(
                onSelected: (v) async {
                  switch (v) {
                    case 'product':
                      await showProductDialog(context, categoryId: category.id);
                    case 'sub':
                      final n = await askText(
                        context,
                        'Thêm danh mục con trong "${category.name}"',
                        'Tên danh mục (VD: Cà phê, Trà)',
                      );
                      if (n != null)
                        await db.addCategory(n, parentId: category.id);
                    case 'rename':
                      final n = await askText(
                        context,
                        'Đổi tên',
                        'Tên mới',
                        initial: category.name,
                      );
                      if (n != null) await db.renameCategory(category.id, n);
                    case 'delete':
                      final err = await db.deleteCategory(category.id);
                      if (err != null && context.mounted) {
                        ScaffoldMessenger.of(context)
                            .showSnackBar(SnackBar(content: Text(err)));
                      }
                  }
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'product', child: Text('Thêm món')),
                  PopupMenuItem(value: 'sub', child: Text('Thêm danh mục con')),
                  PopupMenuItem(value: 'rename', child: Text('Đổi tên')),
                  PopupMenuItem(value: 'delete', child: Text('Xóa')),
                ],
              ),
        children: [
          for (final c in children)
            _CategoryNode(
              category: c,
              all: all,
              products: products,
              depth: depth + 1,
              withRecipe: withRecipe,
            ),
          for (final p in items)
            ListTile(
              contentPadding: EdgeInsets.only(
                left: 32.0 + depth * 16,
                right: 16,
              ),
              title: Text(
                p.name,
                style: TextStyle(
                  decoration: p.active ? null : TextDecoration.lineThrough,
                ),
              ),
              subtitle: Text(
                [
                  if (p.isTopping)
                    'TOPPING +${formatMoney(p.price)}đ'
                  else
                    '${formatMoney(p.price)}đ / ${p.unit}',
                  if (p.priceM != null) 'M ${formatMoney(p.priceM!)}đ',
                  if (p.priceL != null) 'L ${formatMoney(p.priceL!)}đ',
                  if (p.trackStock)
                    'kho cũ: ${p.stockQty.toStringAsFixed(p.stockQty % 1 == 0 ? 0 : 1)}',
                  if (withRecipe.contains(p.id)) 'có công thức ✓',
                  if (!p.active) 'đang ẩn',
                ].join(' · '),
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: 'Công thức (trừ nguyên liệu)',
                    icon: Icon(
                      Icons.science_outlined,
                      color: withRecipe.contains(p.id)
                          ? Colors.green.shade700
                          : null,
                    ),
                    onPressed: () =>
                        showRecipeDialog(context, p, readOnly: !canEdit),
                  ),
                  if (canEdit) const Icon(Icons.edit),
                ],
              ),
              onTap: canEdit
                  ? () => showProductDialog(
                      context,
                      categoryId: category.id,
                      product: p,
                    )
                  : () => showRecipeDialog(context, p, readOnly: true),
            ),
          if (children.isEmpty && items.isEmpty)
            const ListTile(
              dense: true,
              title: Text('Trống. Bấm ⋮ để thêm món hoặc danh mục con.'),
            ),
        ],
      ),
    );
  }
}

Future<String?> askText(
  BuildContext context,
  String title,
  String hint, {
  String initial = '',
}) {
  final c = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: TextField(
        controller: c,
        autofocus: true,
        decoration: InputDecoration(labelText: 'Tên', hintText: hint),
        onSubmitted: (v) =>
            Navigator.pop(ctx, v.trim().isEmpty ? null : v.trim()),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Hủy'),
        ),
        FilledButton(
          onPressed: () =>
              Navigator.pop(ctx, c.text.trim().isEmpty ? null : c.text.trim()),
          child: const Text('Lưu'),
        ),
      ],
    ),
  );
}

Future<void> showProductDialog(
  BuildContext context, {
  required String categoryId,
  Product? product,
}) {
  return showDialog(
    context: context,
    builder: (_) => Provider.value(
      value: context.read<AppDatabase>(),
      child: _ProductDialog(categoryId: categoryId, product: product),
    ),
  );
}

class _ProductDialog extends StatefulWidget {
  const _ProductDialog({required this.categoryId, this.product});
  final String categoryId;
  final Product? product;

  @override
  State<_ProductDialog> createState() => _ProductDialogState();
}

class _ProductDialogState extends State<_ProductDialog> {
  final _form = GlobalKey<FormState>();
  late final p = widget.product;
  late final _name = TextEditingController(text: p?.name);
  late final _price = TextEditingController(text: p?.price.toString());
  late final _unit = TextEditingController(text: p?.unit ?? 'ly');
  late final _stock = TextEditingController(
    text: p == null ? '0' : _fmt(p!.stockQty),
  );
  late final _threshold = TextEditingController(
    text: _fmt(p?.lowStockThreshold ?? 5),
  );
  late final _priceM = TextEditingController(text: p?.priceM?.toString());
  late final _priceL = TextEditingController(text: p?.priceL?.toString());
  late bool _track = p?.trackStock ?? false;
  late bool _active = p?.active ?? true;
  late bool _topping = p?.isTopping ?? false;

  static String _fmt(double v) =>
      v % 1 == 0 ? v.toInt().toString() : v.toString();

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    await context.read<AppDatabase>().saveProduct(
      id: p?.id,
      categoryId: widget.categoryId,
      name: _name.text,
      price: int.parse(_price.text),
      unit: _unit.text,
      trackStock: _track,
      // Món mới: lấy số tồn ban đầu. Món cũ: số tồn chỉ đổi qua Nhập kho / bán hàng.
      stockQty: p == null ? double.tryParse(_stock.text) ?? 0 : null,
      lowStockThreshold: double.tryParse(_threshold.text) ?? 5,
      active: _active,
      priceM: _topping ? null : int.tryParse(_priceM.text),
      priceL: _topping ? null : int.tryParse(_priceL.text),
      isTopping: _topping,
    );
    if (mounted) Navigator.pop(context);
  }

  Future<void> _delete() async {
    await context.read<AppDatabase>().deleteProduct(p!.id);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(p == null ? 'Thêm món' : 'Sửa món'),
      content: SizedBox(
        width: 400,
        child: Form(
          key: _form,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  controller: _name,
                  autofocus: p == null,
                  decoration: const InputDecoration(labelText: 'Tên món'),
                  validator: (v) =>
                      (v ?? '').trim().isEmpty ? 'Nhập tên món' : null,
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      flex: 2,
                      child: TextFormField(
                        controller: _price,
                        keyboardType: TextInputType.number,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                        ],
                        decoration: InputDecoration(
                          labelText: _topping
                              ? 'Giá topping (đ)'
                              : 'Giá tại chỗ (đ)',
                        ),
                        validator: (v) =>
                            int.tryParse(v ?? '') == null ? 'Nhập giá' : null,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextFormField(
                        controller: _unit,
                        decoration: const InputDecoration(labelText: 'Đơn vị'),
                      ),
                    ),
                  ],
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Đây là topping'),
                  subtitle: const Text(
                    'Trân châu, thạch, kem cheese... thêm vào món khác, '
                    'không hiện trong thực đơn',
                  ),
                  value: _topping,
                  onChanged: (v) => setState(() => _topping = v),
                ),
                if (!_topping) ...[
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      for (final (c, label) in [
                        (_priceM, 'Mang về size M'),
                        (_priceL, 'Mang về size L'),
                      ]) ...[
                        Expanded(
                          child: TextFormField(
                            controller: c,
                            keyboardType: TextInputType.number,
                            inputFormatters: [
                              FilteringTextInputFormatter.digitsOnly,
                            ],
                            decoration: InputDecoration(
                              labelText: label,
                              hintText: 'Bỏ trống = không size',
                            ),
                          ),
                        ),
                        if (c == _priceM) const SizedBox(width: 12),
                      ],
                    ],
                  ),
                ],
                if (p != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.science_outlined),
                      label: const Text('Công thức (trừ nguyên liệu khi bán)'),
                      onPressed: () => showRecipeDialog(context, p!),
                    ),
                  )
                else
                  const Padding(
                    padding: EdgeInsets.only(top: 8),
                    child: Text(
                      'Lưu món xong bấm biểu tượng 🧪 cạnh món để nhập công thức.',
                    ),
                  ),
                if (_track)
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Theo dõi kho kiểu cũ (đếm theo món)'),
                    subtitle: const Text(
                      'Trừ số lượng khi bán, cảnh báo khi sắp hết',
                    ),
                    value: _track,
                    onChanged: (v) => setState(() => _track = v),
                  ),
                if (_track) const SizedBox(height: 4),
                if (_track)
                  Row(
                    children: [
                      if (p == null)
                        Expanded(
                          child: TextFormField(
                            controller: _stock,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            decoration: const InputDecoration(
                              labelText: 'Tồn kho ban đầu',
                            ),
                          ),
                        ),
                      if (p == null) const SizedBox(width: 12),
                      Expanded(
                        child: TextFormField(
                          controller: _threshold,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          decoration: const InputDecoration(
                            labelText: 'Cảnh báo khi còn ≤',
                          ),
                        ),
                      ),
                    ],
                  ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Đang bán'),
                  value: _active,
                  onChanged: (v) => setState(() => _active = v),
                ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        if (p != null)
          TextButton(
            onPressed: _delete,
            child: const Text('Xóa món', style: TextStyle(color: Colors.red)),
          ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Hủy'),
        ),
        FilledButton(onPressed: _save, child: const Text('Lưu')),
      ],
    );
  }
}
