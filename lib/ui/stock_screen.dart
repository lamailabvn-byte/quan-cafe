import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../auth/auth_service.dart';
import '../data/database.dart';
import '../printing/money.dart';
import 'blink.dart';
import 'common.dart';
import 'theme.dart';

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
          bottom: TabBar(
            tabs: [
              Tab(
                child: StreamBuilder<List<Product>>(
                  stream: db.watchLowStock(),
                  builder: (context, snap) {
                    final n = snap.data?.length ?? 0;
                    return Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Flexible(
                          child: Text(
                            'Hết hàng',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (n > 0) ...[
                          const SizedBox(width: 6),
                          Badge(label: Text('$n')),
                        ],
                      ],
                    );
                  },
                ),
              ),
              const Tab(text: 'Lịch sử nhập'),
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
                final out = list.where((p) => p.stockQty <= 0).length;
                return ListView(
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 96),
                  children: [
                    Container(
                      padding: const EdgeInsets.all(12),
                      margin: const EdgeInsets.only(bottom: 8),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFEBEE),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.warning_amber,
                            color: Color(0xFFC62828),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              [
                                if (out > 0) '$out món ĐÃ HẾT',
                                if (list.length - out > 0)
                                  '${list.length - out} món sắp hết',
                              ].join(' · '),
                              style: const TextStyle(
                                color: Color(0xFFC62828),
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    for (final p in list)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: BlinkRed(
                          enabled: p.stockQty <= 0,
                          child: ListTile(
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                            tileColor: p.stockQty <= 0
                                ? null
                                : const Color(0xFFFFF3E0),
                            leading: Icon(
                              p.stockQty <= 0
                                  ? Icons.error
                                  : Icons.warning_amber,
                              color: p.stockQty <= 0
                                  ? const Color(0xFFB71C1C)
                                  : Colors.orange,
                            ),
                            title: Text(
                              p.stockQty <= 0 ? '${p.name} - HẾT HÀNG' : p.name,
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                color: p.stockQty <= 0
                                    ? const Color(0xFFB71C1C)
                                    : null,
                              ),
                            ),
                            subtitle: Text(
                              'Còn ${fmtQty(p.stockQty)} ${p.unit} (cảnh báo khi ≤ ${fmtQty(p.lowStockThreshold)})',
                            ),
                            trailing: FilledButton.tonal(
                              onPressed: () =>
                                  showStockEntryDialog(context, product: p),
                              child: const Text('Nhập'),
                            ),
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
            StreamBuilder<List<StaffData>>(
              stream: db.watchAllStaff(),
              builder: (context, staffSnap) {
                final names = {
                  for (final s in staffSnap.data ?? const <StaffData>[])
                    s.id: s.name,
                };
                return StreamBuilder<List<(StockEntry, Product)>>(
                  stream: db.watchStockHistory(),
                  builder: (context, snap) {
                    final canEdit = context.read<AuthService>().isOwner;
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
                                  '${formatMoney(e.unitCost)}đ/${p.unit}',
                                if (e.supplier != null &&
                                    e.supplier!.isNotEmpty)
                                  e.supplier!,
                                if (e.note != null && e.note!.isNotEmpty)
                                  e.note!,
                                'Người nhập: ${names[e.staffId] ?? 'không rõ'}',
                              ].join(' · '),
                            ),
                            trailing: e.unitCost > 0
                                ? Text(
                                    '${formatMoney((e.unitCost * e.quantity).round())}đ',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                    ),
                                  )
                                : null,
                            onTap: canEdit
                                ? () => showStockEntryDialog(context, entry: e)
                                : null,
                          ),
                      ],
                    );
                  },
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
  StockEntry? entry,
}) async {
  final db = context.read<AppDatabase>();
  final staffId = context.read<AuthService>().current?.id;
  final products = await db.stockProducts();
  if (!context.mounted) return;
  if (products.isEmpty && entry == null) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'Chưa có món nào bật "Theo dõi kho". Bật trong mục Nhập món trước.',
        ),
      ),
    );
    return;
  }
  String? selected = entry?.productId ?? product?.id;
  final qty = TextEditingController(
    text: entry == null ? '' : fmtQty(entry.quantity),
  );
  final total = TextEditingController(
    text: entry == null || entry.unitCost == 0
        ? ''
        : '${(entry.unitCost * entry.quantity).round()}',
  );
  final supplier = TextEditingController(text: entry?.supplier);
  final note = TextEditingController(text: entry?.note);
  final form = GlobalKey<FormState>();
  final unitName = {for (final p in products) p.id: p.unit};
  await showDialog(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) {
        final q = double.tryParse(qty.text.replaceAll(',', '.')) ?? 0;
        final t = int.tryParse(total.text) ?? 0;
        final unitCost = q > 0 ? (t / q).round() : 0;
        final unit = unitName[selected] ?? product?.unit ?? 'đơn vị';
        return AlertDialog(
          title: Text(entry == null ? 'Nhập hàng' : 'Sửa phiếu nhập'),
          content: SizedBox(
            width: 400,
            child: Form(
              key: form,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (entry == null)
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
                              child: Text(
                                '${p.name} (còn ${fmtQty(p.stockQty)})',
                              ),
                            ),
                        ],
                        onChanged: (v) => setState(() => selected = v),
                        validator: (v) => v == null ? 'Chọn món' : null,
                      ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: qty,
                      autofocus: entry == null,
                      onChanged: (_) => setState(() {}),
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: InputDecoration(
                        labelText: 'Số lượng nhập',
                        suffixText: unit,
                      ),
                      validator: (v) =>
                          (double.tryParse((v ?? '').replaceAll(',', '.')) ??
                                  0) <=
                              0
                          ? 'Nhập số lượng lớn hơn 0'
                          : null,
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: total,
                      onChanged: (_) => setState(() {}),
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: InputDecoration(
                        labelText: 'Tổng tiền cả lô hàng (đ)',
                        hintText: 'VD: 1 thùng 24 lon hết 270000',
                        helperText: t > 0 && q > 0
                            ? '= ${formatMoney(unitCost)}đ / 1 $unit'
                            : 'Không bắt buộc',
                        helperStyle: t > 0 && q > 0
                            ? const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 14,
                                color: AppColors.primary,
                              )
                            : null,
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
            if (entry != null)
              TextButton(
                style: TextButton.styleFrom(foregroundColor: AppColors.danger),
                onPressed: () async {
                  final ok = await showDialog<bool>(
                    context: ctx,
                    builder: (c2) => AlertDialog(
                      title: const Text('Xóa phiếu nhập này?'),
                      content: const Text(
                        'Tồn kho và lời lỗ sẽ tính lại như chưa từng nhập phiếu này.',
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(c2, false),
                          child: const Text('Không'),
                        ),
                        FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: AppColors.danger,
                          ),
                          onPressed: () => Navigator.pop(c2, true),
                          child: const Text('Xóa'),
                        ),
                      ],
                    ),
                  );
                  if (ok != true) return;
                  await db.deleteStockEntry(entry.id);
                  if (ctx.mounted) Navigator.pop(ctx);
                },
                child: const Text('Xóa phiếu'),
              ),
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Hủy'),
            ),
            FilledButton(
              onPressed: () async {
                if (!form.currentState!.validate()) return;
                final sup = supplier.text.trim().isEmpty
                    ? null
                    : supplier.text.trim();
                final nt = note.text.trim().isEmpty ? null : note.text.trim();
                if (entry == null) {
                  await db.addStock(
                    productId: selected!,
                    quantity: q,
                    unitCost: unitCost,
                    supplier: sup,
                    note: nt,
                    staffId: staffId,
                  );
                } else {
                  await db.updateStockEntry(
                    entry.id,
                    quantity: q,
                    unitCost: unitCost,
                    supplier: sup,
                    note: nt,
                  );
                }
                if (ctx.mounted) Navigator.pop(ctx);
              },
              child: const Text('Lưu'),
            ),
          ],
        );
      },
    ),
  );
}
