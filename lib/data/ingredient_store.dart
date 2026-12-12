import 'package:drift/drift.dart';

import '../printing/money.dart';
import 'database.dart';

/// Kho theo nguyên liệu (bản 1.26).
///
/// - Mỗi món có công thức: 1 ly dùng bao nhiêu ml / gam / miếng của từng nguyên liệu.
///   Món có size thì size M, L có công thức riêng (bỏ trống thì dùng công thức tại chỗ).
/// - Tồn nguyên liệu = (lần kiểm kho gần nhất, nếu có) + nhập sau đó − đã dùng cho các
///   đơn đã thu tiền sau đó. Mỗi máy tự tính nên nhiều máy cùng bán không bị lệch.
extension IngredientStore on AppDatabase {
  // ---------- Nguyên liệu ----------
  Stream<List<Ingredient>> watchIngredients() =>
      (select(ingredients)
            ..where((i) => i.deleted.equals(false))
            ..orderBy([
              (i) =>
                  OrderingTerm(expression: i.active, mode: OrderingMode.desc),
              (i) => OrderingTerm(expression: i.name),
            ]))
          .watch();

  Future<List<Ingredient>> allIngredients() =>
      (select(ingredients)
            ..where((i) => i.deleted.equals(false))
            ..orderBy([(i) => OrderingTerm(expression: i.name)]))
          .get();

  /// Id các nguyên liệu đã từng nhập / kiểm kho (chưa nhập thì không cảnh báo).
  Stream<Set<String>> watchTrackedIngredientIds() => customSelect(
    'SELECT DISTINCT ingredient_id AS id FROM ingredient_entries WHERE deleted = 0',
    readsFrom: {ingredientEntries},
  ).watch().map((rows) => {for (final r in rows) r.read<String>('id')});

  static const _lowSql =
      'SELECT i.* FROM ingredients i WHERE i.deleted = 0 AND i.active = 1 '
      'AND i.stock_qty <= i.low_threshold AND EXISTS (SELECT 1 FROM '
      'ingredient_entries e WHERE e.ingredient_id = i.id AND e.deleted = 0) '
      'ORDER BY i.stock_qty / MAX(i.low_threshold, 1), i.name';

  /// Nguyên liệu đã nhập kho mà còn ≤ mức cảnh báo (hoặc đã hết).
  Stream<List<Ingredient>> watchLowIngredients() => customSelect(
    _lowSql,
    readsFrom: {ingredients, ingredientEntries},
  ).watch().map((rows) => [for (final r in rows) ingredients.map(r.data)]);

  Future<List<Ingredient>> lowIngredients() => customSelect(
    _lowSql,
    readsFrom: {ingredients, ingredientEntries},
  ).get().then((rows) => [for (final r in rows) ingredients.map(r.data)]);

  /// Thêm (id = null) hoặc sửa nguyên liệu. Trả về id.
  Future<String> saveIngredient({
    String? id,
    required String name,
    required String unit,
    double lowThreshold = 0,
    String? packName,
    double? packSize,
    bool active = true,
  }) async {
    final iid = id ?? newId();
    final hasPack = (packName ?? '').trim().isNotEmpty && (packSize ?? 0) > 0;
    final c = IngredientsCompanion(
      id: Value(iid),
      name: Value(name.trim()),
      unit: Value(unit.trim().isEmpty ? 'gam' : unit.trim()),
      lowThreshold: Value(lowThreshold < 0 ? 0 : lowThreshold),
      packName: Value(hasPack ? packName!.trim() : null),
      packSize: Value(hasPack ? packSize : null),
      active: Value(active),
      updatedAt: Value(DateTime.now()),
      synced: const Value(false),
    );
    if (id == null) {
      await into(ingredients).insert(c);
      await log('ingredient', 'Thêm nguyên liệu ${name.trim()}');
    } else {
      await (update(ingredients)..where((i) => i.id.equals(id))).write(c);
      await log('ingredient', 'Sửa nguyên liệu ${name.trim()}');
    }
    return iid;
  }

  /// Xóa nguyên liệu (và bỏ nó khỏi mọi công thức).
  Future<void> deleteIngredient(String id) => transaction(() async {
    final now = DateTime.now();
    final ing = await (select(
      ingredients,
    )..where((i) => i.id.equals(id))).getSingle();
    await (update(ingredients)..where((i) => i.id.equals(id))).write(
      IngredientsCompanion(
        deleted: const Value(true),
        updatedAt: Value(now),
        synced: const Value(false),
      ),
    );
    await (update(
      recipeItems,
    )..where((r) => r.ingredientId.equals(id) & r.deleted.equals(false))).write(
      RecipeItemsCompanion(
        deleted: const Value(true),
        updatedAt: Value(now),
        synced: const Value(false),
      ),
    );
    await log('ingredient', 'Xóa nguyên liệu ${ing.name}');
  });

  // ---------- Công thức ----------
  Future<List<RecipeItem>> recipeOf(String productId) =>
      (select(recipeItems)..where(
            (r) => r.productId.equals(productId) & r.deleted.equals(false),
          ))
          .get();

  /// Id các món đã có công thức.
  Stream<Set<String>> watchRecipeProductIds() => customSelect(
    'SELECT DISTINCT product_id AS id FROM recipe_items WHERE deleted = 0',
    readsFrom: {recipeItems},
  ).watch().map((rows) => {for (final r in rows) r.read<String>('id')});

  /// Lưu công thức của một món: [bySize] size -> danh sách (id nguyên liệu, lượng).
  /// Size không có trong [bySize] giữ nguyên; danh sách rỗng = xóa công thức size đó.
  Future<void> saveRecipe(
    String productId,
    Map<String, List<(String, double)>> bySize,
  ) => transaction(() async {
    final now = DateTime.now();
    final old = await recipeOf(productId);
    for (final size in bySize.keys) {
      final want = {
        for (final (ing, amt) in bySize[size]!)
          if (amt > 0) ing: amt,
      };
      final have = {
        for (final r in old.where((r) => r.size == size)) r.ingredientId: r,
      };
      for (final r in have.values) {
        final w = want[r.ingredientId];
        if (w == null) {
          await (update(recipeItems)..where((x) => x.id.equals(r.id))).write(
            RecipeItemsCompanion(
              deleted: const Value(true),
              updatedAt: Value(now),
              synced: const Value(false),
            ),
          );
        } else if (w != r.amount) {
          await (update(recipeItems)..where((x) => x.id.equals(r.id))).write(
            RecipeItemsCompanion(
              amount: Value(w),
              updatedAt: Value(now),
              synced: const Value(false),
            ),
          );
        }
      }
      for (final e in want.entries) {
        if (have.containsKey(e.key)) continue;
        await into(recipeItems).insert(
          RecipeItemsCompanion.insert(
            id: newId(),
            productId: productId,
            size: Value(size),
            ingredientId: e.key,
            amount: e.value,
            updatedAt: Value(now),
          ),
        );
      }
    }
    final p = await (select(
      products,
    )..where((x) => x.id.equals(productId))).getSingleOrNull();
    await log('recipe', 'Sửa công thức ${p?.name ?? '?'}');
    await recomputeIngredients();
  });

  // ---------- Nhập kho / kiểm kho ----------
  Future<void> addIngredientStock({
    required String ingredientId,
    required double quantity,
    int totalCost = 0,
    String? supplier,
    String? note,
    String? staffId,
    DateTime? at,
  }) => transaction(() async {
    final now = at ?? DateTime.now();
    await into(ingredientEntries).insert(
      IngredientEntriesCompanion.insert(
        id: newId(),
        ingredientId: ingredientId,
        quantity: quantity,
        totalCost: Value(totalCost),
        supplier: Value(supplier),
        note: Value(note),
        staffId: Value(staffId ?? actorId),
        createdAt: Value(now),
        updatedAt: Value(DateTime.now()),
      ),
    );
    final ing = await _ingredient(ingredientId);
    await log(
      'stock',
      'Nhập ${fmtAmount(quantity)} ${ing?.unit ?? ''} ${ing?.name ?? '?'}'
          '${supplier == null || supplier.isEmpty ? '' : ' · $supplier'}',
      amount: totalCost,
      staffId: staffId,
    );
    await recomputeIngredients();
  });

  Future<Ingredient?> _ingredient(String id) =>
      (select(ingredients)..where((i) => i.id.equals(id))).getSingleOrNull();

  Future<void> updateIngredientEntry(
    String id, {
    required double quantity,
    required int totalCost,
    String? supplier,
    String? note,
  }) => transaction(() async {
    final old = await (select(
      ingredientEntries,
    )..where((x) => x.id.equals(id))).getSingle();
    final ing = await _ingredient(old.ingredientId);
    await log(
      'stock_edit',
      'Sửa phiếu ${old.kind == 'count' ? 'kiểm kho' : 'nhập'} ${ing?.name ?? '?'}: '
          '${fmtAmount(old.quantity)} → ${fmtAmount(quantity)} ${ing?.unit ?? ''}'
          '${old.totalCost != totalCost ? ', tiền ${formatMoney(old.totalCost)} → ${formatMoney(totalCost)}' : ''}',
      amount: totalCost,
    );
    await (update(ingredientEntries)..where((e) => e.id.equals(id))).write(
      IngredientEntriesCompanion(
        quantity: Value(quantity),
        totalCost: Value(totalCost),
        supplier: Value(supplier),
        note: Value(note),
        updatedAt: Value(DateTime.now()),
        synced: const Value(false),
      ),
    );
    await recomputeIngredients();
  });

  Future<void> deleteIngredientEntry(String id) => transaction(() async {
    final e = await (select(
      ingredientEntries,
    )..where((x) => x.id.equals(id))).getSingle();
    final ing = await _ingredient(e.ingredientId);
    await log(
      'stock_delete',
      'Xóa phiếu ${e.kind == 'count' ? 'kiểm kho' : 'nhập'} '
          '${fmtAmount(e.quantity)} ${ing?.unit ?? ''} ${ing?.name ?? '?'}',
      amount: e.totalCost,
    );
    await (update(ingredientEntries)..where((x) => x.id.equals(id))).write(
      IngredientEntriesCompanion(
        deleted: const Value(true),
        updatedAt: Value(DateTime.now()),
        synced: const Value(false),
      ),
    );
    await recomputeIngredients();
  });

  /// Kiểm kho: [actual] id nguyên liệu -> số đếm thực tế. Ghi phiếu kiểm kho kèm
  /// số lệch so với app. Trả về số nguyên liệu đã ghi.
  Future<int> countIngredients(
    Map<String, double> actual, {
    String? staffId,
  }) => transaction(() async {
    await recomputeIngredients();
    final now = DateTime.now();
    var n = 0;
    for (final e in actual.entries) {
      final ing = await _ingredient(e.key);
      if (ing == null) continue;
      final diff = e.value - ing.stockQty;
      final note = diff.abs() < 1e-9
          ? 'Khớp với app'
          : '${diff < 0 ? 'Hao hụt' : 'Dư'} ${fmtAmount(diff.abs())} ${ing.unit} '
                '(app tính ${fmtAmount(ing.stockQty)})';
      await into(ingredientEntries).insert(
        IngredientEntriesCompanion.insert(
          id: newId(),
          ingredientId: e.key,
          kind: const Value('count'),
          quantity: e.value,
          note: Value(note),
          staffId: Value(staffId ?? actorId),
          createdAt: Value(now),
          updatedAt: Value(now),
        ),
      );
      await log(
        'stock_count',
        'Kiểm kho ${ing.name}: còn ${fmtAmount(e.value)} ${ing.unit} · $note',
        staffId: staffId,
      );
      n++;
    }
    await recomputeIngredients();
    return n;
  });

  Stream<List<(IngredientEntry, Ingredient)>> watchIngredientHistory({
    int limit = 150,
  }) {
    final q =
        select(ingredientEntries).join([
            innerJoin(
              ingredients,
              ingredients.id.equalsExp(ingredientEntries.ingredientId),
            ),
          ])
          ..where(ingredientEntries.deleted.equals(false))
          ..orderBy([OrderingTerm.desc(ingredientEntries.createdAt)])
          ..limit(limit);
    return q.watch().map(
      (rows) => [
        for (final r in rows)
          (r.readTable(ingredientEntries), r.readTable(ingredients)),
      ],
    );
  }

  /// Tổng tiền nhập nguyên liệu trong khoảng thời gian.
  Future<int> ingredientImportCost(DateTime from, DateTime to) async {
    final r = await customSelect(
      "SELECT COALESCE(SUM(total_cost), 0) AS c FROM ingredient_entries "
      "WHERE deleted = 0 AND kind = 'in' AND created_at >= ? AND created_at < ?",
      variables: [Variable.withDateTime(from), Variable.withDateTime(to)],
      readsFrom: {ingredientEntries},
    ).getSingle();
    return r.read<int>('c');
  }

  // ---------- Tính tồn ----------
  /// Tính lại tồn mọi nguyên liệu. Chỉ ghi trên máy (không đánh dấu cần đồng bộ).
  Future<void> recomputeIngredients() async {
    final rows = await customSelect(
      '''
WITH st AS (
  SELECT i.id AS ing,
    (SELECT MAX(e.created_at) FROM ingredient_entries e
       WHERE e.ingredient_id = i.id AND e.deleted = 0 AND e.kind = 'count') AS cnt_at,
    (SELECT MIN(e.created_at) FROM ingredient_entries e
       WHERE e.ingredient_id = i.id AND e.deleted = 0) AS first_at
  FROM ingredients i WHERE i.deleted = 0
),
base AS (
  SELECT st.ing, st.cnt_at, COALESCE(st.cnt_at, st.first_at) AS start_at,
    COALESCE((SELECT e.quantity FROM ingredient_entries e
       WHERE e.ingredient_id = st.ing AND e.deleted = 0 AND e.kind = 'count'
         AND e.created_at = st.cnt_at ORDER BY e.updated_at DESC LIMIT 1), 0)
    + COALESCE((SELECT SUM(e.quantity) FROM ingredient_entries e
       WHERE e.ingredient_id = st.ing AND e.deleted = 0 AND e.kind = 'in'
         AND (st.cnt_at IS NULL OR e.created_at > st.cnt_at)), 0) AS qty
  FROM st WHERE st.first_at IS NOT NULL
),
items AS (
  SELECT oi.product_id AS pid, oi.quantity AS q, COALESCE(oi.variant, '') AS v,
         COALESCE(o.paid_at, o.created_at) AS t
  FROM orders o JOIN order_items oi ON oi.order_id = o.id
  WHERE o.status = 'paid' AND o.deleted = 0 AND oi.deleted = 0
    AND COALESCE(o.paid_at, o.created_at) >= (SELECT MIN(start_at) FROM base)
),
sized AS (
  SELECT pid, q, t,
    CASE WHEN instr(v, '|') > 0 THEN substr(v, 1, instr(v, '|') - 1) ELSE '' END AS s,
    CASE WHEN instr(v, '|') > 0 THEN substr(v, instr(v, '|') + 1) ELSE '' END AS tops
  FROM items
),
eff AS (
  SELECT pid, q, t, tops,
    CASE
      WHEN s <> '' AND EXISTS (SELECT 1 FROM recipe_items r WHERE r.product_id = sized.pid
                               AND r.size = sized.s AND r.deleted = 0) THEN s
      WHEN s = 'L' AND EXISTS (SELECT 1 FROM recipe_items r WHERE r.product_id = sized.pid
                               AND r.size = 'M' AND r.deleted = 0) THEN 'M'
      ELSE '' END AS es
  FROM sized
),
used AS (
  SELECT r.ingredient_id AS ing, e.t AS t, e.q * r.amount AS amt
  FROM eff e JOIN recipe_items r
    ON r.product_id = e.pid AND r.size = e.es AND r.deleted = 0
  UNION ALL
  SELECT r.ingredient_id, e.t, e.q * r.amount
  FROM eff e JOIN recipe_items r
    ON e.tops <> '' AND r.size = '' AND r.deleted = 0 AND instr(e.tops, r.product_id) > 0
),
usage AS (
  SELECT u.ing, SUM(u.amt) AS amt FROM used u JOIN base b ON b.ing = u.ing
  WHERE (b.cnt_at IS NOT NULL AND u.t > b.start_at)
     OR (b.cnt_at IS NULL AND u.t >= b.start_at)
  GROUP BY u.ing
)
SELECT i.id AS id, i.stock_qty AS cur, b.ing AS tracked,
       COALESCE(b.qty, 0) - COALESCE(us.amt, 0) AS stock
FROM ingredients i
LEFT JOIN base b ON b.ing = i.id
LEFT JOIN usage us ON us.ing = i.id
WHERE i.deleted = 0
''',
      readsFrom: {
        ingredients,
        ingredientEntries,
        recipeItems,
        orders,
        orderItems,
      },
    ).get();
    final changes = <(String, double)>[];
    for (final r in rows) {
      final stock = r.read<double>('stock');
      final cur = r.read<double>('cur');
      // Làm tròn để tránh số lẻ kiểu 0.30000000004.
      final v = (stock * 1000).roundToDouble() / 1000;
      if ((v - cur).abs() > 1e-6) changes.add((r.read<String>('id'), v));
    }
    if (changes.isEmpty) return;
    await batch((b) {
      for (final (id, v) in changes) {
        b.customStatement('UPDATE ingredients SET stock_qty = ? WHERE id = ?', [
          v,
          id,
        ]);
      }
    });
    markTablesUpdated({ingredients});
  }

  // ---------- Giá vốn ----------
  /// id nguyên liệu -> các mốc (thời điểm, giá 1 đơn vị) từ phiếu nhập có tiền.
  Future<Map<String, List<(DateTime, double)>>> ingredientCostHistory() async {
    final list =
        await (select(ingredientEntries)
              ..where(
                (e) =>
                    e.deleted.equals(false) &
                    e.kind.equals('in') &
                    e.totalCost.isBiggerThanValue(0) &
                    e.quantity.isBiggerThanValue(0),
              )
              ..orderBy([(e) => OrderingTerm(expression: e.createdAt)]))
            .get();
    final out = <String, List<(DateTime, double)>>{};
    for (final e in list) {
      (out[e.ingredientId] ??= []).add((e.createdAt, e.totalCost / e.quantity));
    }
    return out;
  }

  /// Giá 1 đơn vị nguyên liệu tại thời điểm [t] (phiếu nhập gần nhất trước đó).
  static double unitCostAt(List<(DateTime, double)>? hist, DateTime? t) {
    if (hist == null || hist.isEmpty) return 0;
    var unit = hist.first.$2;
    if (t == null) return hist.last.$2;
    for (final (at, c) in hist) {
      if (at.isAfter(t)) break;
      unit = c;
    }
    return unit;
  }

  /// Toàn bộ công thức: id món -> size -> các dòng.
  Future<Map<String, Map<String, List<RecipeItem>>>> recipeIndex() async {
    final all = await (select(
      recipeItems,
    )..where((r) => r.deleted.equals(false))).get();
    final out = <String, Map<String, List<RecipeItem>>>{};
    for (final r in all) {
      ((out[r.productId] ??= {})[r.size] ??= []).add(r);
    }
    return out;
  }

  /// Công thức dùng cho một dòng món (theo size, có dự phòng L -> M -> tại chỗ),
  /// cộng thêm công thức các topping trong [variant].
  static List<RecipeItem> recipeForLine(
    Map<String, Map<String, List<RecipeItem>>> idx,
    String productId,
    String? variant,
  ) {
    final v = variant ?? '';
    final bar = v.indexOf('|');
    final size = bar < 0 ? '' : v.substring(0, bar);
    final tops = bar < 0
        ? const <String>[]
        : v.substring(bar + 1).split(',').where((e) => e.isNotEmpty);
    final mine = idx[productId] ?? const {};
    final main =
        (size.isNotEmpty ? mine[size] : null) ??
        (size == 'L' ? mine['M'] : null) ??
        mine[''] ??
        const <RecipeItem>[];
    return [...main, for (final t in tops) ...?idx[t]?['']];
  }

  // ---------- Chuyển kho cũ ----------
  /// Món đang theo dõi kho kiểu đếm cái (bản cũ) mà chưa có công thức.
  Future<List<Product>> legacyStockProducts() async {
    final withRecipe = (await recipeIndex()).keys.toSet();
    final list = await (select(
      products,
    )..where((p) => p.trackStock.equals(true) & p.deleted.equals(false))).get();
    return list.where((p) => !withRecipe.contains(p.id)).toList();
  }

  /// Chuyển các món theo dõi kho kiểu cũ thành nguyên liệu cùng tên (giữ tồn và
  /// phiếu nhập cũ), công thức 1 món = 1 đơn vị. Trả về số món đã chuyển.
  Future<int> migrateLegacyStock() => transaction(() async {
    await recomputeStock();
    final list = await legacyStockProducts();
    final byName = {
      for (final i in await allIngredients()) i.name.toLowerCase(): i,
    };
    final now = DateTime.now();
    var n = 0;
    for (final p in list) {
      var ing = byName[p.name.trim().toLowerCase()];
      if (ing == null) {
        final id = newId();
        await into(ingredients).insert(
          IngredientsCompanion.insert(
            id: id,
            name: p.name.trim(),
            unit: Value(p.unit),
            lowThreshold: Value(p.lowStockThreshold),
            updatedAt: Value(now),
          ),
        );
        ing = await _ingredient(id);
        final entries =
            await (select(stockEntries)
                  ..where(
                    (e) => e.productId.equals(p.id) & e.deleted.equals(false),
                  )
                  ..orderBy([(e) => OrderingTerm(expression: e.createdAt)]))
                .get();
        if (entries.isEmpty) {
          // Không có phiếu nhập: lấy số tồn đang hiện làm số kiểm kho.
          await into(ingredientEntries).insert(
            IngredientEntriesCompanion.insert(
              id: newId(),
              ingredientId: id,
              kind: const Value('count'),
              quantity: p.stockQty < 0 ? 0 : p.stockQty,
              note: const Value('Chuyển từ kho cũ'),
              createdAt: Value(now),
              updatedAt: Value(now),
            ),
          );
        }
        for (final e in entries) {
          await into(ingredientEntries).insert(
            IngredientEntriesCompanion.insert(
              id: newId(),
              ingredientId: id,
              quantity: e.quantity,
              totalCost: Value((e.unitCost * e.quantity).round()),
              supplier: Value(e.supplier),
              note: Value(e.note),
              staffId: Value(e.staffId),
              createdAt: Value(e.createdAt),
              updatedAt: Value(now),
            ),
          );
        }
      }
      await into(recipeItems).insert(
        RecipeItemsCompanion.insert(
          id: newId(),
          productId: p.id,
          ingredientId: ing!.id,
          amount: 1,
          updatedAt: Value(now),
        ),
      );
      await (update(products)..where((x) => x.id.equals(p.id))).write(
        ProductsCompanion(
          trackStock: const Value(false),
          updatedAt: Value(now),
          synced: const Value(false),
        ),
      );
      n++;
    }
    if (n > 0) {
      await log('ingredient', 'Chuyển $n món kho cũ sang nguyên liệu');
    }
    await recomputeIngredients();
    return n;
  });
}

/// Đơn vị có sẵn khi thêm nguyên liệu. Chủ quán / Admin thêm được đơn vị riêng
/// (lưu chung cả quán trong shop_config 'ingredient_units', cách nhau dấu phẩy).
const presetIngredientUnits = ['ml', 'hũ', 'chai', 'cây', 'kg'];

extension IngredientUnits on AppDatabase {
  Future<List<String>> customIngredientUnits() async {
    final v = await getConfig('ingredient_units') ?? '';
    return [
      for (final u in v.split(','))
        if (u.trim().isNotEmpty && !presetIngredientUnits.contains(u.trim()))
          u.trim(),
    ];
  }

  Future<List<String>> ingredientUnitChoices() async => [
    ...presetIngredientUnits,
    ...await customIngredientUnits(),
  ];

  Future<void> addIngredientUnit(String unit) async {
    final u = unit.trim().replaceAll(',', ' ');
    if (u.isEmpty || presetIngredientUnits.contains(u)) return;
    final cur = await customIngredientUnits();
    if (cur.contains(u)) return;
    await setConfig('ingredient_units', [...cur, u].join(','));
    await log('ingredient', 'Thêm đơn vị $u');
  }

  Future<void> removeIngredientUnit(String unit) async {
    final cur = await customIngredientUnits();
    if (!cur.remove(unit)) return;
    await setConfig('ingredient_units', cur.join(','));
    await log('ingredient', 'Xóa đơn vị $unit');
  }
}

extension IngredientCleanup on AppDatabase {
  /// Nguyên liệu do nút "Chuyển kho cũ" (bản 1.26) tạo ra từ món: trùng tên một món
  /// và chỉ nằm trong công thức của đúng món đó, lượng 1.
  Future<List<Ingredient>> ingredientsMadeFromProducts() async {
    final ings = await allIngredients();
    final prods = await (select(
      products,
    )..where((p) => p.deleted.equals(false))).get();
    final byId = {for (final p in prods) p.id: p};
    final recipes = await (select(
      recipeItems,
    )..where((r) => r.deleted.equals(false))).get();
    final uses = <String, List<RecipeItem>>{};
    for (final r in recipes) {
      (uses[r.ingredientId] ??= []).add(r);
    }
    return [
      for (final i in ings)
        if ((uses[i.id] ?? const []).isNotEmpty &&
            uses[i.id]!.every(
              (r) =>
                  r.amount == 1 &&
                  byId[r.productId]?.name.trim().toLowerCase() ==
                      i.name.trim().toLowerCase(),
            ))
          i,
    ];
  }

  /// Xóa các nguyên liệu tạo từ món (kèm công thức 1:1 và phiếu chép sang).
  /// Đồng bộ lên server nên máy khác cũng mất theo. Trả về số nguyên liệu đã xóa.
  Future<int> deleteIngredientsMadeFromProducts() => transaction(() async {
    final list = await ingredientsMadeFromProducts();
    if (list.isEmpty) return 0;
    final ids = [for (final i in list) i.id];
    final now = DateTime.now();
    const del = Value(true);
    await (update(
      recipeItems,
    )..where((r) => r.ingredientId.isIn(ids) & r.deleted.equals(false))).write(
      RecipeItemsCompanion(
        deleted: del,
        updatedAt: Value(now),
        synced: const Value(false),
      ),
    );
    await (update(
      ingredientEntries,
    )..where((e) => e.ingredientId.isIn(ids) & e.deleted.equals(false))).write(
      IngredientEntriesCompanion(
        deleted: del,
        updatedAt: Value(now),
        synced: const Value(false),
      ),
    );
    await (update(ingredients)..where((i) => i.id.isIn(ids))).write(
      IngredientsCompanion(
        deleted: del,
        updatedAt: Value(now),
        synced: const Value(false),
      ),
    );
    await log('ingredient', 'Xóa ${ids.length} nguyên liệu tạo từ món');
    await recomputeIngredients();
    return ids.length;
  });
}

/// Số lượng gọn: 40, 12.5, 0.25.
String fmtAmount(double v) {
  if (v == v.roundToDouble()) return v.toInt().toString();
  var s = v.toStringAsFixed(2);
  s = s.replaceFirst(RegExp(r'0+$'), '');
  return s.endsWith('.') ? s.substring(0, s.length - 1) : s;
}
