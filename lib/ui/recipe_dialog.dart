import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data/database.dart';
import '../data/ingredient_store.dart';
import '../printing/money.dart';
import 'stock_screen.dart';

/// Nhập công thức một món: 1 ly dùng bao nhiêu của từng nguyên liệu.
/// Món có size: Tại chỗ, Mang về M, Mang về L nhập riêng (bỏ trống = dùng công thức
/// tại chỗ; L bỏ trống thì dùng M).
/// [readOnly]: chỉ xem (nhân viên chưa được cấp quyền "Nhập món").
Future<void> showRecipeDialog(
  BuildContext context,
  Product product, {
  bool readOnly = false,
}) {
  return showDialog(
    context: context,
    builder: (_) => Provider.value(
      value: context.read<AppDatabase>(),
      child: _RecipeDialog(product: product, readOnly: readOnly),
    ),
  );
}

class _Line {
  _Line(this.ingredientId, double amount)
    : amount = TextEditingController(text: amount > 0 ? fmtAmount(amount) : '');
  String? ingredientId;
  final TextEditingController amount;
}

class _RecipeDialog extends StatefulWidget {
  const _RecipeDialog({required this.product, this.readOnly = false});
  final Product product;
  final bool readOnly;

  @override
  State<_RecipeDialog> createState() => _RecipeDialogState();
}

class _RecipeDialogState extends State<_RecipeDialog> {
  late final bool _sized =
      !widget.product.isTopping &&
      (widget.product.priceM != null || widget.product.priceL != null);
  late final List<String> _sizes = _sized ? const ['', 'M', 'L'] : const [''];
  final _lines = <String, List<_Line>>{};
  String _size = '';
  List<Ingredient> _ings = [];
  Map<String, List<(DateTime, double)>> _costs = {};
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final db = context.read<AppDatabase>();
    final ings = await db.allIngredients();
    final costs = await db.ingredientCostHistory();
    final recipe = await db.recipeOf(widget.product.id);
    for (final s in _sizes) {
      _lines[s] = [
        for (final r in recipe.where((r) => r.size == s))
          _Line(r.ingredientId, r.amount),
      ];
    }
    if (!mounted) return;
    setState(() {
      _ings = ings;
      _costs = costs;
      _loaded = true;
      for (final s in _sizes) {
        if (_lines[s]!.isEmpty && s == '' && !widget.readOnly) {
          _lines[s]!.add(_Line(null, 0));
        }
      }
    });
  }

  @override
  void dispose() {
    for (final l in _lines.values.expand((e) => e)) {
      l.amount.dispose();
    }
    super.dispose();
  }

  static double? _num(String s) =>
      double.tryParse(s.trim().replaceAll(',', '.'));

  bool _narrow = false;

  String _label(String s) => switch (s) {
    'M' => _narrow ? 'M' : 'Mang về M',
    'L' => _narrow ? 'L' : 'Mang về L',
    _ => _sized ? 'Tại chỗ' : 'Công thức',
  };

  int _cost(String s) {
    var c = 0.0;
    for (final l in _lines[s] ?? const <_Line>[]) {
      final a = _num(l.amount.text) ?? 0;
      if (l.ingredientId == null || a <= 0) continue;
      c += a * IngredientStore.unitCostAt(_costs[l.ingredientId], null);
    }
    return c.round();
  }

  int get _price => switch (_size) {
    'M' => widget.product.priceM ?? widget.product.price,
    'L' =>
      widget.product.priceL ?? widget.product.priceM ?? widget.product.price,
    _ => widget.product.price,
  };

  Future<void> _newIngredient(_Line line) async {
    final id = await showIngredientDialog(context);
    if (id == null || !mounted) return;
    final ings = await context.read<AppDatabase>().allIngredients();
    setState(() {
      _ings = ings;
      line.ingredientId = id;
    });
  }

  void _copyFrom(String from) {
    setState(() {
      for (final l in _lines[_size]!) {
        l.amount.dispose();
      }
      _lines[_size] = [
        for (final l in _lines[from]!)
          if (l.ingredientId != null)
            _Line(l.ingredientId, _num(l.amount.text) ?? 0),
      ];
    });
  }

  Future<void> _save() async {
    final out = <String, List<(String, double)>>{};
    for (final s in _sizes) {
      final seen = <String>{};
      out[s] = [
        for (final l in _lines[s]!)
          if (l.ingredientId != null &&
              (_num(l.amount.text) ?? 0) > 0 &&
              seen.add(l.ingredientId!))
            (l.ingredientId!, _num(l.amount.text)!),
      ];
    }
    await context.read<AppDatabase>().saveRecipe(widget.product.id, out);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final lines = _lines[_size] ?? const <_Line>[];
    final byId = {for (final i in _ings) i.id: i};
    final active = _ings.where((i) => i.active).toList();
    final cost = _cost(_size);
    final emptyHere = lines.every(
      (l) => l.ingredientId == null || (_num(l.amount.text) ?? 0) <= 0,
    );
    final ro = widget.readOnly;
    _narrow = MediaQuery.sizeOf(context).width < 600;
    return AlertDialog(
      insetPadding: _narrow
          ? const EdgeInsets.symmetric(horizontal: 12, vertical: 24)
          : const EdgeInsets.symmetric(horizontal: 40, vertical: 24),
      contentPadding: _narrow
          ? const EdgeInsets.fromLTRB(16, 12, 16, 8)
          : const EdgeInsets.fromLTRB(24, 16, 24, 8),
      title: Text(
        'Công thức: ${widget.product.name}',
        style: TextStyle(
          fontSize: _narrow ? 19 : 22,
          fontWeight: FontWeight.w700,
        ),
      ),
      content: SizedBox(
        width: 520,
        child: !_loaded
            ? const SizedBox(
                height: 120,
                child: Center(child: CircularProgressIndicator()),
              )
            : SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      widget.product.isTopping
                          ? '1 phần topping dùng:'
                          : '1 ${widget.product.unit} dùng:',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    if (_sized) ...[
                      const SizedBox(height: 8),
                      SegmentedButton<String>(
                        segments: [
                          for (final s in _sizes)
                            ButtonSegment(value: s, label: Text(_label(s))),
                        ],
                        selected: {_size},
                        onSelectionChanged: (v) =>
                            setState(() => _size = v.first),
                      ),
                    ],
                    if (_size != '' && emptyHere)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          'Đang bỏ trống: bán ${_label(_size)} sẽ trừ theo công thức '
                          '${_size == 'L' && (_lines['M']?.isNotEmpty ?? false) ? 'Mang về M' : 'Tại chỗ'}.',
                          style: const TextStyle(color: Colors.black54),
                        ),
                      ),
                    if (_size != '' && !ro)
                      Wrap(
                        spacing: 8,
                        children: [
                          for (final from in _sizes.where(
                            (x) =>
                                x != _size &&
                                (_lines[x]?.any(
                                      (l) => l.ingredientId != null,
                                    ) ??
                                    false),
                          ))
                            TextButton.icon(
                              icon: const Icon(Icons.copy, size: 18),
                              label: Text('Chép từ ${_label(from)}'),
                              onPressed: () => _copyFrom(from),
                            ),
                        ],
                      ),
                    const SizedBox(height: 8),
                    if (ro && emptyHere && _size == '')
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 8),
                        child: Text('Món này chưa có công thức.'),
                      ),
                    if (ro)
                      for (final l in lines)
                        if (l.ingredientId != null)
                          Container(
                            margin: const EdgeInsets.only(bottom: 6),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 10,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: const Color(0xFFCFD8E8),
                              ),
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    byId[l.ingredientId]?.name ?? '?',
                                    style: const TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                                Text(
                                  '${l.amount.text} ${byId[l.ingredientId]?.unit ?? ''}',
                                  style: const TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ],
                            ),
                          ),
                    if (active.isEmpty && !ro)
                      const Padding(
                        padding: EdgeInsets.only(bottom: 8),
                        child: Text(
                          'Chưa có nguyên liệu nào. Bấm "Nguyên liệu mới" để thêm.',
                        ),
                      ),
                    if (!ro)
                      for (final l in lines)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Builder(
                            builder: (context) {
                              final dd = DropdownButtonFormField<String>(
                                key: ValueKey(
                                  '${identityHashCode(l)}-${l.ingredientId}',
                                ),
                                initialValue: byId.containsKey(l.ingredientId)
                                    ? l.ingredientId
                                    : null,
                                isExpanded: true,
                                menuMaxHeight: 420,
                                decoration: const InputDecoration(
                                  labelText: 'Nguyên liệu',
                                  isDense: true,
                                ),
                                items: [
                                  for (final i in _ings)
                                    if (i.active || i.id == l.ingredientId)
                                      DropdownMenuItem(
                                        value: i.id,
                                        child: Text(
                                          i.name,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                ],
                                onChanged: (v) =>
                                    setState(() => l.ingredientId = v),
                              );
                              final amt = TextField(
                                controller: l.amount,
                                onChanged: (_) => setState(() {}),
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                      decimal: true,
                                    ),
                                decoration: InputDecoration(
                                  labelText: 'Lượng',
                                  suffixText: byId[l.ingredientId]?.unit,
                                  isDense: true,
                                ),
                              );
                              final x = IconButton(
                                tooltip: 'Bỏ dòng này',
                                icon: const Icon(Icons.close),
                                onPressed: () => setState(() {
                                  lines.remove(l);
                                }),
                              );
                              if (_narrow) {
                                return Column(
                                  children: [
                                    dd,
                                    const SizedBox(height: 6),
                                    Row(
                                      children: [
                                        Expanded(child: amt),
                                        x,
                                      ],
                                    ),
                                  ],
                                );
                              }
                              return Row(
                                children: [
                                  Expanded(flex: 3, child: dd),
                                  const SizedBox(width: 8),
                                  Expanded(flex: 2, child: amt),
                                  x,
                                ],
                              );
                            },
                          ),
                        ),
                    if (!ro)
                      Wrap(
                        spacing: 8,
                        children: [
                          OutlinedButton.icon(
                            icon: const Icon(Icons.add),
                            label: const Text('Thêm nguyên liệu'),
                            onPressed: () =>
                                setState(() => lines.add(_Line(null, 0))),
                          ),
                          TextButton.icon(
                            icon: const Icon(Icons.add_box),
                            label: const Text('Nguyên liệu mới'),
                            onPressed: () {
                              final empty = lines
                                  .where((x) => x.ingredientId == null)
                                  .firstOrNull;
                              final line = empty ?? _Line(null, 0);
                              if (empty == null)
                                setState(() => lines.add(line));
                              _newIngredient(line);
                            },
                          ),
                        ],
                      ),
                    const SizedBox(height: 12),
                    if (!ro)
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: const Color(0xFFE8F5E9),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          cost > 0
                              ? 'Giá vốn 1 ${widget.product.isTopping ? 'phần' : widget.product.unit}: '
                                    '${formatMoney(cost)}đ · bán ${formatMoney(_price)}đ'
                                    ' · lời ${formatMoney(_price - cost)}đ'
                              : 'Giá vốn: nhập kho có "Tổng tiền cả lô" thì app tự tính.',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                  ],
                ),
              ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(ro ? 'Đóng' : 'Hủy'),
        ),
        if (!ro)
          FilledButton(
            onPressed: _loaded ? _save : null,
            child: const Text('Lưu công thức'),
          ),
      ],
    );
  }
}
