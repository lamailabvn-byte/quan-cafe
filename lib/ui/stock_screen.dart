import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../auth/auth_service.dart';
import '../data/database.dart';
import '../data/ingredient_store.dart';
import '../printing/money.dart';
import 'blink.dart';
import 'common.dart';
import 'theme.dart';

/// Nhập kho theo nguyên liệu (bản 1.26): tồn từng nguyên liệu + lịch sử nhập / kiểm kho.
class StockScreen extends StatelessWidget {
  const StockScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final db = context.read<AppDatabase>();
    final owner = context.read<AuthService>().isOwner;
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Nhập kho'),
          actions: [
            if (owner)
              TextButton.icon(
                style: TextButton.styleFrom(foregroundColor: Colors.white),
                icon: const Icon(Icons.fact_check),
                label: const Text('Kiểm kho'),
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const StockCountScreen()),
                ),
              ),
            IconButton(
              tooltip: 'Thêm nguyên liệu',
              icon: const Icon(Icons.add_box),
              onPressed: () => showIngredientDialog(context),
            ),
          ],
          bottom: TabBar(
            tabs: [
              Tab(
                child: StreamBuilder<List<Ingredient>>(
                  stream: db.watchLowIngredients(),
                  builder: (context, snap) {
                    final n = snap.data?.length ?? 0;
                    return Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Flexible(
                          child: Text(
                            'Nguyên liệu',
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
        floatingActionButton: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            FloatingActionButton.extended(
              heroTag: 'add_ingredient',
              backgroundColor: Colors.white,
              foregroundColor: AppColors.primary,
              icon: const Icon(Icons.add_box),
              label: const Text('Thêm nguyên liệu'),
              onPressed: () => showIngredientDialog(context),
            ),
            const SizedBox(height: 12),
            FloatingActionButton.extended(
              heroTag: 'stock_in',
              icon: const Icon(Icons.add_shopping_cart),
              label: const Text('Nhập hàng'),
              onPressed: () => showStockEntryDialog(context),
            ),
          ],
        ),
        body: const TabBarView(children: [_IngredientList(), _History()]),
      ),
    );
  }
}

class _IngredientList extends StatefulWidget {
  const _IngredientList();

  @override
  State<_IngredientList> createState() => _IngredientListState();
}

class _IngredientListState extends State<_IngredientList> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final db = context.read<AppDatabase>();
    final owner = context.read<AuthService>().isOwner;
    return StreamBuilder<Set<String>>(
      stream: db.watchTrackedIngredientIds(),
      builder: (context, trackedSnap) => StreamBuilder<List<Ingredient>>(
        stream: db.watchIngredients(),
        builder: (context, snap) {
          final tracked = trackedSnap.data ?? const <String>{};
          final all = snap.data ?? const <Ingredient>[];
          int rank(Ingredient i) {
            if (!i.active) return 4;
            if (!tracked.contains(i.id)) return 3;
            if (i.stockQty <= 0) return 0;
            if (i.stockQty <= i.lowThreshold) return 1;
            return 2;
          }

          final q = _q.trim().toLowerCase();
          final list =
              all
                  .where((i) => q.isEmpty || i.name.toLowerCase().contains(q))
                  .toList()
                ..sort((a, b) {
                  final r = rank(a).compareTo(rank(b));
                  return r != 0 ? r : a.name.compareTo(b.name);
                });
          final out = all.where((i) => rank(i) == 0).length;
          final low = all.where((i) => rank(i) == 1).length;
          return ListView(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 96),
            children: [
              if (owner) const _MadeFromProductsBanner(),
              if (all.length > 8)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: TextField(
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.search),
                      hintText: 'Tìm nguyên liệu',
                      isDense: true,
                    ),
                    onChanged: (v) => setState(() => _q = v),
                  ),
                ),
              if (out + low > 0)
                Container(
                  padding: const EdgeInsets.all(12),
                  margin: const EdgeInsets.only(bottom: 8),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFEBEE),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.warning_amber, color: Color(0xFFC62828)),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          [
                            if (out > 0) '$out nguyên liệu ĐÃ HẾT',
                            if (low > 0) '$low nguyên liệu sắp hết',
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
              if (all.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    children: [
                      const Text(
                        'Chưa có nguyên liệu nào.\nThêm nguyên liệu rồi bấm "Nhập" để nhập số lượng '
                        '(VD: Cà phê - ml, Sữa đặc - hũ, Siro - chai).',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 16),
                      ),
                      const SizedBox(height: 16),
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(200, 52),
                        ),
                        icon: const Icon(Icons.add_box),
                        label: const Text('Thêm nguyên liệu'),
                        onPressed: () => showIngredientDialog(context),
                      ),
                    ],
                  ),
                ),
              for (final i in list)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: _IngredientTile(
                    ing: i,
                    rank: rank(i),
                    onTap: owner
                        ? () => showIngredientDialog(context, ingredient: i)
                        : null,
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _IngredientTile extends StatelessWidget {
  const _IngredientTile({required this.ing, required this.rank, this.onTap});
  final Ingredient ing;
  final int rank;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final out = rank == 0;
    final low = rank == 1;
    final sub = switch (rank) {
      3 => 'Chưa nhập kho',
      4 => 'Đang tắt',
      _ =>
        'Còn ${fmtAmount(ing.stockQty)} ${ing.unit}'
            '${ing.packName != null && ing.packSize != null && ing.packSize! > 0 ? ' (≈ ${fmtAmount(ing.stockQty / ing.packSize!)} ${ing.packName})' : ''}'
            ' · báo khi ≤ ${fmtAmount(ing.lowThreshold)}',
    };
    return BlinkRed(
      enabled: out,
      child: ListTile(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        tileColor: out
            ? null
            : low
            ? const Color(0xFFFFF3E0)
            : Colors.white,
        leading: Icon(
          out
              ? Icons.error
              : low
              ? Icons.warning_amber
              : Icons.inventory_2_outlined,
          color: out
              ? const Color(0xFFB71C1C)
              : low
              ? Colors.orange
              : AppColors.primary,
        ),
        title: Text(
          out ? '${ing.name} - HẾT' : ing.name,
          style: TextStyle(
            fontWeight: FontWeight.w700,
            color: out ? const Color(0xFFB71C1C) : null,
            decoration: ing.active ? null : TextDecoration.lineThrough,
          ),
        ),
        subtitle: Text(sub),
        onTap: onTap,
        trailing: FilledButton.tonal(
          onPressed: () => showStockEntryDialog(context, ingredient: ing),
          child: const Text('Nhập'),
        ),
      ),
    );
  }
}

/// Bản 1.26 lỡ chuyển các món thành nguyên liệu: nút xóa hết 1 lần.
class _MadeFromProductsBanner extends StatelessWidget {
  const _MadeFromProductsBanner();

  @override
  Widget build(BuildContext context) {
    final db = context.read<AppDatabase>();
    return StreamBuilder<List<Ingredient>>(
      stream: db.watchIngredients(),
      builder: (context, _) => FutureBuilder<List<Ingredient>>(
        future: db.ingredientsMadeFromProducts(),
        builder: (context, snap) {
          final n = snap.data?.length ?? 0;
          if (n == 0) return const SizedBox.shrink();
          return Card(
            color: const Color(0xFFFFF8E1),
            margin: const EdgeInsets.only(bottom: 10),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Có $n nguyên liệu bị tạo từ tên món (Bạc xỉu, Cơm...)',
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'Đây không phải nguyên liệu thật. Bấm nút dưới để xóa hết 1 lần, '
                    'nguyên liệu tự thêm vẫn giữ nguyên. Món bên Nhập món không bị ảnh hưởng.',
                  ),
                  const SizedBox(height: 8),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.danger,
                    ),
                    icon: const Icon(Icons.delete_sweep),
                    label: Text('Xóa $n nguyên liệu này'),
                    onPressed: () async {
                      final ok = await showDialog<bool>(
                        context: context,
                        builder: (c) => AlertDialog(
                          title: Text('Xóa $n nguyên liệu tạo từ món?'),
                          content: const Text(
                            'Xóa luôn trên mọi máy. Món trong Nhập món vẫn còn.',
                          ),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.pop(c, false),
                              child: const Text('Không'),
                            ),
                            FilledButton(
                              style: FilledButton.styleFrom(
                                backgroundColor: AppColors.danger,
                              ),
                              onPressed: () => Navigator.pop(c, true),
                              child: const Text('Xóa'),
                            ),
                          ],
                        ),
                      );
                      if (ok != true) return;
                      final d = await db.deleteIngredientsMadeFromProducts();
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text('Đã xóa $d nguyên liệu')),
                        );
                      }
                    },
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _History extends StatelessWidget {
  const _History();

  @override
  Widget build(BuildContext context) {
    final db = context.read<AppDatabase>();
    return StreamBuilder<List<StaffData>>(
      stream: db.watchAllStaff(),
      builder: (context, staffSnap) {
        final names = {
          for (final s in staffSnap.data ?? const <StaffData>[]) s.id: s.name,
        };
        return StreamBuilder<List<(IngredientEntry, Ingredient)>>(
          stream: db.watchIngredientHistory(),
          builder: (context, snap) {
            final canEdit = context.read<AuthService>().isOwner;
            final list = snap.data ?? [];
            if (list.isEmpty) {
              return const Center(child: Text('Chưa có phiếu nhập'));
            }
            return ListView(
              padding: const EdgeInsets.only(bottom: 96),
              children: [
                for (final (e, i) in list)
                  ListTile(
                    leading: Icon(
                      e.kind == 'count' ? Icons.fact_check : Icons.add_box,
                      color: e.kind == 'count'
                          ? AppColors.secondary
                          : AppColors.primary,
                    ),
                    title: Text(
                      e.kind == 'count'
                          ? '${i.name}: kiểm kho còn ${fmtAmount(e.quantity)} ${i.unit}'
                          : '${i.name}  +${fmtAmount(e.quantity)} ${i.unit}',
                    ),
                    subtitle: Text(
                      [
                        '${fmtDate(e.createdAt)} ${fmtTime(e.createdAt)}',
                        if (e.totalCost > 0 && e.quantity > 0)
                          '${formatMoney((e.totalCost / e.quantity).round())}đ/${i.unit}',
                        if (e.supplier != null && e.supplier!.isNotEmpty)
                          e.supplier!,
                        if (e.note != null && e.note!.isNotEmpty) e.note!,
                        'Người nhập: ${names[e.staffId] ?? 'không rõ'}',
                      ].join(' · '),
                    ),
                    trailing: e.totalCost > 0
                        ? Text(
                            '${formatMoney(e.totalCost)}đ',
                            style: const TextStyle(fontWeight: FontWeight.bold),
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
    );
  }
}

double? _num(String s) => double.tryParse(s.trim().replaceAll(',', '.'));

/// Thêm / sửa nguyên liệu.
Future<String?> showIngredientDialog(
  BuildContext context, {
  Ingredient? ingredient,
  String? initialName,
}) async {
  final db = context.read<AppDatabase>();
  final i = ingredient;
  final name = TextEditingController(text: i?.name ?? initialName);
  final unit = TextEditingController(text: i?.unit ?? 'ml');
  final low = TextEditingController(
    text: i == null ? '' : fmtAmount(i.lowThreshold),
  );
  final packName = TextEditingController(text: i?.packName);
  final packSize = TextEditingController(
    text: i?.packSize == null ? '' : fmtAmount(i!.packSize!),
  );
  var active = i?.active ?? true;
  final form = GlobalKey<FormState>();
  final owner = context.read<AuthService>().isOwner;
  var units = await db.ingredientUnitChoices();
  if (!context.mounted) return null;
  return showDialog<String>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) => AlertDialog(
        title: Text(i == null ? 'Thêm nguyên liệu' : 'Sửa nguyên liệu'),
        content: SizedBox(
          width: 420,
          child: Form(
            key: form,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextFormField(
                    controller: name,
                    autofocus: i == null,
                    decoration: const InputDecoration(
                      labelText: 'Tên nguyên liệu',
                      hintText: 'VD: Sữa đặc, Cà phê pha sẵn, Dâu tây',
                    ),
                    validator: (v) =>
                        (v ?? '').trim().isEmpty ? 'Nhập tên' : null,
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: unit,
                    readOnly: !owner,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      labelText: 'Đơn vị tính (dùng trong công thức)',
                      helperText: owner ? null : 'Chọn một đơn vị bên dưới',
                    ),
                    validator: (v) =>
                        (v ?? '').trim().isEmpty ? 'Chọn đơn vị' : null,
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      for (final u in units)
                        GestureDetector(
                          onLongPress:
                              owner && !presetIngredientUnits.contains(u)
                              ? () async {
                                  final ok = await showDialog<bool>(
                                    context: ctx,
                                    builder: (c2) => AlertDialog(
                                      title: Text('Bỏ đơn vị "$u"?'),
                                      content: const Text(
                                        'Chỉ bỏ khỏi danh sách chọn nhanh, '
                                        'nguyên liệu đang dùng đơn vị này không đổi.',
                                      ),
                                      actions: [
                                        TextButton(
                                          onPressed: () =>
                                              Navigator.pop(c2, false),
                                          child: const Text('Không'),
                                        ),
                                        FilledButton(
                                          onPressed: () =>
                                              Navigator.pop(c2, true),
                                          child: const Text('Bỏ'),
                                        ),
                                      ],
                                    ),
                                  );
                                  if (ok != true) return;
                                  await db.removeIngredientUnit(u);
                                  final next = await db.ingredientUnitChoices();
                                  setState(() => units = next);
                                }
                              : null,
                          child: ChoiceChip(
                            label: Text(u),
                            selected: unit.text.trim() == u,
                            onSelected: (_) => setState(() => unit.text = u),
                          ),
                        ),
                      if (owner)
                        ActionChip(
                          avatar: const Icon(Icons.add, size: 18),
                          label: const Text('Đơn vị khác'),
                          onPressed: () async {
                            final c = TextEditingController();
                            final v = await showDialog<String>(
                              context: ctx,
                              builder: (c2) => AlertDialog(
                                title: const Text('Thêm đơn vị'),
                                content: TextField(
                                  controller: c,
                                  autofocus: true,
                                  decoration: const InputDecoration(
                                    hintText: 'VD: gam, lít, gói, trái, miếng',
                                  ),
                                  onSubmitted: (x) => Navigator.pop(c2, x),
                                ),
                                actions: [
                                  TextButton(
                                    onPressed: () => Navigator.pop(c2),
                                    child: const Text('Hủy'),
                                  ),
                                  FilledButton(
                                    onPressed: () => Navigator.pop(c2, c.text),
                                    child: const Text('Thêm'),
                                  ),
                                ],
                              ),
                            );
                            if (v == null || v.trim().isEmpty) return;
                            await db.addIngredientUnit(v);
                            final next = await db.ingredientUnitChoices();
                            setState(() {
                              units = next;
                              unit.text = v.trim().replaceAll(',', ' ');
                            });
                          },
                        ),
                    ],
                  ),
                  if (owner && units.length > presetIngredientUnits.length)
                    const Padding(
                      padding: EdgeInsets.only(top: 4),
                      child: Text(
                        'Giữ lâu vào đơn vị tự thêm để bỏ khỏi danh sách.',
                        style: TextStyle(fontSize: 12, color: Colors.black54),
                      ),
                    ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: low,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(
                      labelText: 'Cảnh báo khi còn ≤',
                      suffixText: unit.text,
                      hintText: 'VD: 500',
                    ),
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'Quy cách khi mua (không bắt buộc)',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      const Text('1 '),
                      Expanded(
                        child: TextFormField(
                          controller: packName,
                          decoration: const InputDecoration(
                            hintText: 'hộp / bịch / thùng',
                            isDense: true,
                          ),
                        ),
                      ),
                      const Text('  =  '),
                      Expanded(
                        child: TextFormField(
                          controller: packSize,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          decoration: InputDecoration(
                            hintText: '380',
                            suffixText: unit.text,
                            isDense: true,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (i != null)
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Đang dùng'),
                      value: active,
                      onChanged: (v) => setState(() => active = v),
                    ),
                ],
              ),
            ),
          ),
        ),
        actions: [
          if (i != null)
            TextButton(
              style: TextButton.styleFrom(foregroundColor: AppColors.danger),
              onPressed: () async {
                final ok = await showDialog<bool>(
                  context: ctx,
                  builder: (c2) => AlertDialog(
                    title: Text('Xóa ${i.name}?'),
                    content: const Text(
                      'Nguyên liệu này sẽ bị bỏ khỏi công thức của mọi món.',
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
                await db.deleteIngredient(i.id);
                if (ctx.mounted) Navigator.pop(ctx);
              },
              child: const Text('Xóa'),
            ),
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Hủy'),
          ),
          FilledButton(
            onPressed: () async {
              if (!form.currentState!.validate()) return;
              final id = await db.saveIngredient(
                id: i?.id,
                name: name.text,
                unit: unit.text,
                lowThreshold: _num(low.text) ?? 0,
                packName: packName.text,
                packSize: _num(packSize.text),
                active: active,
              );
              if (ctx.mounted) Navigator.pop(ctx, id);
            },
            child: const Text('Lưu'),
          ),
        ],
      ),
    ),
  );
}

/// Nhập hàng (phiếu mới) hoặc sửa / xóa phiếu nhập, phiếu kiểm kho.
Future<void> showStockEntryDialog(
  BuildContext context, {
  Ingredient? ingredient,
  IngredientEntry? entry,
}) async {
  final db = context.read<AppDatabase>();
  final staffId = context.read<AuthService>().current?.id;
  final all = (await db.allIngredients()).where((i) => i.active).toList();
  if (!context.mounted) return;
  if (all.isEmpty && entry == null) {
    final id = await showIngredientDialog(context);
    if (id == null || !context.mounted) return;
    return showStockEntryDialog(
      context,
      ingredient: (await db.allIngredients()).where((i) => i.id == id).first,
    );
  }
  final byId = {for (final i in await db.allIngredients()) i.id: i};
  if (!context.mounted) return;
  String? selected = entry?.ingredientId ?? ingredient?.id;
  final isCount = entry?.kind == 'count';
  var usePack = false;
  final qty = TextEditingController(
    text: entry == null ? '' : fmtAmount(entry.quantity),
  );
  final total = TextEditingController(
    text: entry == null || entry.totalCost == 0 ? '' : '${entry.totalCost}',
  );
  final supplier = TextEditingController(text: entry?.supplier);
  final note = TextEditingController(text: entry?.note);
  final form = GlobalKey<FormState>();
  await showDialog(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) {
        final ing = byId[selected];
        final hasPack =
            entry == null && ing?.packName != null && (ing?.packSize ?? 0) > 0;
        if (!hasPack) usePack = false;
        final q = _num(qty.text) ?? 0;
        final base = usePack ? q * ing!.packSize! : q;
        final t = int.tryParse(total.text) ?? 0;
        final unit = ing?.unit ?? 'đơn vị';
        return AlertDialog(
          title: Text(
            entry == null
                ? 'Nhập hàng'
                : isCount
                ? 'Sửa phiếu kiểm kho'
                : 'Sửa phiếu nhập',
          ),
          content: SizedBox(
            width: 420,
            child: Form(
              key: form,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (entry == null)
                      DropdownButtonFormField<String>(
                        key: ValueKey('ing-$selected-${all.length}'),
                        initialValue: selected,
                        isExpanded: true,
                        menuMaxHeight: 420,
                        decoration: const InputDecoration(
                          labelText: 'Nguyên liệu',
                        ),
                        items: [
                          for (final i in all)
                            DropdownMenuItem(
                              value: i.id,
                              child: Text(
                                '${i.name} (còn ${fmtAmount(i.stockQty)} ${i.unit})',
                              ),
                            ),
                        ],
                        onChanged: (v) => setState(() => selected = v),
                        validator: (v) => v == null ? 'Chọn nguyên liệu' : null,
                      ),
                    if (entry == null)
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton.icon(
                          icon: const Icon(Icons.add_box),
                          label: const Text('Nguyên liệu mới'),
                          onPressed: () async {
                            final id = await showIngredientDialog(ctx);
                            if (id == null) return;
                            final fresh = await db.allIngredients();
                            setState(() {
                              all
                                ..clear()
                                ..addAll(fresh.where((i) => i.active));
                              byId
                                ..clear()
                                ..addAll({for (final i in fresh) i.id: i});
                              selected = id;
                            });
                          },
                        ),
                      )
                    else
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          ing?.name ?? '?',
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                      ),
                    if (hasPack) ...[
                      const SizedBox(height: 10),
                      SegmentedButton<bool>(
                        segments: [
                          ButtonSegment(value: false, label: Text(unit)),
                          ButtonSegment(
                            value: true,
                            label: Text(
                              '${ing!.packName} (${fmtAmount(ing.packSize!)} $unit)',
                            ),
                          ),
                        ],
                        selected: {usePack},
                        onSelectionChanged: (v) =>
                            setState(() => usePack = v.first),
                      ),
                    ],
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: qty,
                      autofocus: entry == null && selected != null,
                      onChanged: (_) => setState(() {}),
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: InputDecoration(
                        labelText: isCount ? 'Số đếm thực tế' : 'Số lượng nhập',
                        suffixText: usePack ? ing!.packName : unit,
                        helperText: usePack && q > 0
                            ? '= ${fmtAmount(base)} $unit'
                            : null,
                      ),
                      validator: (v) {
                        final n = _num(v ?? '');
                        if (n == null) return 'Nhập số lượng';
                        if (isCount ? n < 0 : n <= 0) {
                          return 'Nhập số lượng lớn hơn 0';
                        }
                        return null;
                      },
                    ),
                    if (!isCount) ...[
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: total,
                        onChanged: (_) => setState(() {}),
                        keyboardType: TextInputType.number,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                        ],
                        decoration: InputDecoration(
                          labelText: 'Tổng tiền cả lô hàng (đ)',
                          hintText: 'VD: 5 hộp sữa hết 125000',
                          helperText: t > 0 && base > 0
                              ? '= ${formatMoney((t / base).round())}đ / 1 $unit'
                                    '${usePack ? ' · ${formatMoney((t / q).round())}đ / 1 ${ing!.packName}' : ''}'
                              : 'Không bắt buộc (cần để tính lời lỗ)',
                          helperStyle: t > 0 && base > 0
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
                    ],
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
                      title: const Text('Xóa phiếu này?'),
                      content: const Text(
                        'Tồn kho và lời lỗ sẽ tính lại như chưa từng có phiếu này.',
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
                  await db.deleteIngredientEntry(entry.id);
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
                var nt = note.text.trim();
                if (usePack) {
                  final packNote = '${fmtAmount(q)} ${ing!.packName}';
                  nt = nt.isEmpty ? packNote : '$packNote · $nt';
                }
                if (entry == null) {
                  await db.addIngredientStock(
                    ingredientId: selected!,
                    quantity: base,
                    totalCost: t,
                    supplier: sup,
                    note: nt.isEmpty ? null : nt,
                    staffId: staffId,
                  );
                } else {
                  await db.updateIngredientEntry(
                    entry.id,
                    quantity: base,
                    totalCost: isCount ? 0 : t,
                    supplier: sup,
                    note: nt.isEmpty ? null : nt,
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

/// Kiểm kho: đếm thực tế từng nguyên liệu, app ghi lại phần hao hụt / dư.
class StockCountScreen extends StatefulWidget {
  const StockCountScreen({super.key});

  @override
  State<StockCountScreen> createState() => _StockCountScreenState();
}

class _StockCountScreenState extends State<StockCountScreen> {
  final _ctrl = <String, TextEditingController>{};
  List<Ingredient>? _list;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final db = context.read<AppDatabase>();
    await db.recomputeIngredients();
    final list = (await db.allIngredients()).where((i) => i.active).toList();
    if (mounted) setState(() => _list = list);
  }

  @override
  void dispose() {
    for (final c in _ctrl.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final actual = <String, double>{
      for (final e in _ctrl.entries)
        if (_num(e.value.text) != null && _num(e.value.text)! >= 0)
          e.key: _num(e.value.text)!,
    };
    if (actual.isEmpty) {
      Navigator.pop(context);
      return;
    }
    final db = context.read<AppDatabase>();
    final n = await db.countIngredients(
      actual,
      staffId: context.read<AuthService>().current?.id,
    );
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('Đã lưu kiểm kho $n nguyên liệu')));
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final list = _list;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Kiểm kho'),
        actions: [
          TextButton.icon(
            style: TextButton.styleFrom(foregroundColor: Colors.white),
            onPressed: _save,
            icon: const Icon(Icons.save),
            label: const Text('Lưu'),
          ),
        ],
      ),
      body: list == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 40),
              children: [
                const Padding(
                  padding: EdgeInsets.only(bottom: 8),
                  child: Text(
                    'Đếm thực tế rồi nhập số còn lại. Ô nào bỏ trống thì giữ nguyên. '
                    'App ghi lại phần hao hụt so với số app tính.',
                  ),
                ),
                for (final i in list) _row(i),
              ],
            ),
    );
  }

  Widget _row(Ingredient i) {
    final c = _ctrl.putIfAbsent(i.id, TextEditingController.new);
    final v = _num(c.text);
    final diff = v == null ? null : v - i.stockQty;
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    i.name,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 16,
                    ),
                  ),
                  Text('App tính: ${fmtAmount(i.stockQty)} ${i.unit}'),
                  if (diff != null && diff.abs() > 1e-9)
                    Text(
                      '${diff < 0 ? 'Hao hụt' : 'Dư'} ${fmtAmount(diff.abs())} ${i.unit}',
                      style: TextStyle(
                        color: diff < 0 ? AppColors.danger : AppColors.primary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                ],
              ),
            ),
            SizedBox(
              width: 130,
              child: TextField(
                controller: c,
                onChanged: (_) => setState(() {}),
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  labelText: 'Thực tế',
                  suffixText: i.unit,
                  isDense: true,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
