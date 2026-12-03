import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../auth/auth_service.dart';
import '../data/database.dart';
import '../printing/money.dart';
import 'common.dart';

/// Nhập kho: danh sách sắp hết + lịch sử nhập hàng.
class StockScreen extends StatelessWidget {
  const StockScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final db = context.read<AppDatabase>();
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Nhập kho'),
          bottom: const TabBar(
            tabs: [
              Tab(text: 'Sắp hết hàng'),
              Tab(text: 'Lịch sử nhập'),
            ],
          ),
        ),
        floatingActionButton: FloatingActionButton.extended(
          icon: const Icon(Icons.add_shopping_cart),
          label: const Text('Nhập hàng'),
          onPressed: () => showStockEntryDialog(context),
        ),
        body: TabBarView(
          children: [
            StreamBuilder<List<Product>>(
              stream: db.watchLowStock(),
              builder: (context, snap) {
                final list = snap.data ?? [];
                if (list.isEmpty) {
                  return const Center(
                    child: Text('Không có món nào sắp hết 👍'),
                  );
                }
                return ListView(
                  padding: const EdgeInsets.only(bottom: 96),
                  children: [
                    for (final p in list)
                      ListTile(
                        leading: Icon(
                          Icons.warning_amber,
                          color: p.stockQty <= 0 ? Colors.red : Colors.orange,
                        ),
                        title: Text(p.name),
                        subtitle: Text(
                          'Còn ${fmtQty(p.stockQty)} ${p.unit} (cảnh báo khi ≤ ${fmtQty(p.lowStockThreshold)})',
                        ),
                        trailing: FilledButton.tonal(
                          onPressed: () =>
                              showStockEntryDialog(context, product: p),
                          child: const Text('Nhập'),
                        ),
                      ),
                  ],
                );
              },
            ),
            StreamBuilder<List<(StockEntry, Product)>>(
              stream: db.watchStockHistory(),
              builder: (context, snap) {
                final list = snap.data ?? [];
                if (list.isEmpty)
                  return const Center(child: Text('Chưa có phiếu nhập'));
                return ListView(
                  padding: const EdgeInsets.only(bottom: 96),
                  children: [
                    for (final (e, p) in list)
                      ListTile(
                        title: Text(
                          '${p.name}  +${fmtQty(e.quantity)} ${p.unit}',
                        ),
                        subtitle: Text(
                          [
                            '${fmtDate(e.createdAt)} ${fmtTime(e.createdAt)}',
                            if (e.unitCost > 0)
                              'giá nhập ${formatMoney(e.unitCost)}đ',
                            if (e.supplier != null && e.supplier!.isNotEmpty)
                              e.supplier!,
                            if (e.note != null && e.note!.isNotEmpty) e.note!,
                          ].join(' · '),
                        ),
                        trailing: e.unitCost > 0
                            ? Text(
                                '${formatMoney((e.unitCost * e.quantity).round())}đ',
                              )
                            : null,
                      ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

Future<void> showStockEntryDialog(
  BuildContext context, {
  Product? product,
}) async {
  final db = context.read<AppDatabase>();
  final staffId = context.read<AuthService>().current?.id;
  final products = await db.stockProducts();
  if (!context.mounted) return;
  if (products.isEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'Chưa có món nào bật "Theo dõi kho". Bật trong mục Nhập món trước.',
        ),
      ),
    );
    return;
  }
  String? selected = product?.id;
  final qty = TextEditingController();
  final cost = TextEditingController();
  final supplier = TextEditingController();
  final note = TextEditingController();
  final form = GlobalKey<FormState>();
  await showDialog(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Nhập hàng'),
      content: SizedBox(
        width: 400,
        child: Form(
          key: form,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: selected,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Món / hàng hóa',
                  ),
                  items: [
                    for (final p in products)
                      DropdownMenuItem(
                        value: p.id,
                        child: Text('${p.name} (còn ${fmtQty(p.stockQty)})'),
                      ),
                  ],
                  onChanged: (v) => selected = v,
                  validator: (v) => v == null ? 'Chọn món' : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: qty,
                  autofocus: true,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(labelText: 'Số lượng nhập'),
                  validator: (v) => (double.tryParse(v ?? '') ?? 0) <= 0
                      ? 'Nhập số lượng lớn hơn 0'
                      : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: cost,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(
                    labelText: 'Giá nhập / đơn vị (đ)',
                    hintText: 'Không bắt buộc',
                  ),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: supplier,
                  decoration: const InputDecoration(
                    labelText: 'Nhà cung cấp',
                    hintText: 'Không bắt buộc',
                  ),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: note,
                  decoration: const InputDecoration(labelText: 'Ghi chú'),
                ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Hủy'),
        ),
        FilledButton(
          onPressed: () async {
            if (!form.currentState!.validate()) return;
            await db.addStock(
              productId: selected!,
              quantity: double.parse(qty.text),
              unitCost: int.tryParse(cost.text) ?? 0,
              supplier: supplier.text.trim().isEmpty
                  ? null
                  : supplier.text.trim(),
              note: note.text.trim().isEmpty ? null : note.text.trim(),
              staffId: staffId,
            );
            if (ctx.mounted) Navigator.pop(ctx);
          },
          child: const Text('Lưu'),
        ),
      ],
    ),
  );
}
