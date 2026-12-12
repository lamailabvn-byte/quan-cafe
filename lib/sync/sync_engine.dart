import 'package:drift/drift.dart';

import '../data/database.dart';
import 'remote.dart';

/// Đồng bộ 2 chiều giữa SQLite trên máy và server.
/// - Đẩy: các dòng synced = 0 được upsert lên server, xong đánh dấu synced = 1.
/// - Kéo: lấy các dòng server_updated_at mới hơn lần kéo trước, ghi vào máy nếu mới hơn bản đang có.
/// - Tồn kho được tính lại từ phiếu nhập và đơn đã bán, nên nhiều máy cùng bán không bị lệch.
class SyncEngine {
  SyncEngine(
    this.db,
    this.remote,
    this.shopId, {
    this.cursorPrefix = 'sync_cursor_',
    this.inclusiveCursor = true,
  });

  final AppDatabase db;
  final SyncRemote remote;
  final String shopId;

  /// Khóa lưu mốc kéo về của từng bảng. Máy chủ trong quán (POS) dùng mốc riêng
  /// ('hub_cursor_') để không lẫn với mốc của Supabase.
  final String cursorPrefix;

  /// Supabase trả các dòng có mốc >= since (trùng dòng cuối); máy chủ POS trả > since.
  final bool inclusiveCursor;

  static const pageSize = 500;

  /// Cột mới thêm sau này. Nếu server chưa chạy file nâng cấp (supabase/migrations)
  /// thì đẩy lên không kèm các cột này để đồng bộ không bị dừng.
  static const optionalColumns = {
    'orders': {'cancel_reason', 'cancelled_by'},
    'staff': {
      'permissions',
      'username',
      'password_hash',
      'pay_mode',
      'shift_rate',
    },
    'attendance': {'paid_from', 'edit_log'},
    'products': {'price_m', 'price_l', 'is_topping'},
    'order_items': {'variant'},
    'shifts': {'days'},
    'cash_closings': {'expense_total', 'other_income'},
  };
  static final _serverMissing = <String>{};

  /// Server chưa chạy file nâng cấp Admin (ràng buộc role chỉ cho owner/staff):
  /// tạm giữ tài khoản Admin trên máy, các dòng khác vẫn đồng bộ bình thường.
  static bool _serverNoAdmin = false;

  /// Thứ tự bảng theo khóa ngoại: bảng cha trước.
  List<TableInfo<Table, dynamic>> get tables => [
    db.categories,
    db.staff,
    db.shifts,
    db.products,
    db.ingredients,
    db.recipeItems,
    db.ingredientEntries,
    db.stockEntries,
    db.shiftRegistrations,
    db.attendance,
    db.orders,
    db.orderItems,
    db.cashClosings,
    db.expenses,
    db.itemVoids,
    db.shopConfig,
    db.payAdjustments,
    db.activityLog,
  ];

  /// Bảng mới thêm sau: server chưa chạy file nâng cấp thì tạm bỏ qua, không làm dừng đồng bộ.
  static const optionalTables = {
    'cash_closings',
    'expenses',
    'item_voids',
    'shop_config',
    'pay_adjustments',
    'activity_log',
    'ingredients',
    'recipe_items',
    'ingredient_entries',
  };

  /// Cột chỉ có trên máy (mỗi máy tự tính), không gửi lên / không nhận từ server.
  static const localOnlyColumns = {
    'ingredients': {'stock_qty'},
  };

  /// Bảng mà khi đổi thì phải tính lại tồn kho.
  static const stockTables = {
    'products',
    'stock_entries',
    'orders',
    'order_items',
    'ingredients',
    'recipe_items',
    'ingredient_entries',
  };
  static final _serverMissingTables = <String>{};

  static bool _isMissingTable(Object e, String name) {
    final m = e.toString();
    return m.contains(name) &&
        (m.contains('does not exist') ||
            m.contains('PGRST205') ||
            m.contains('schema cache'));
  }

  /// [pullOnly]: chỉ kéo các bảng này (đồng bộ nhanh khi máy khác vừa đổi).
  /// [pushOnly]: chỉ đẩy thay đổi trên máy lên, không kéo.
  /// Lần đầu nối máy vào quán thì luôn đồng bộ đầy đủ.
  Future<SyncResult> run({Set<String>? pullOnly, bool pushOnly = false}) async {
    if (await db.getSetting('sync_shop_id') != shopId) return _full();
    var pushed = 0, pulled = 0;
    for (final t in tables) {
      pushed += await _optional(t, () => _push(t));
    }
    if (pushOnly) return SyncResult(pushed, 0);
    final want = pullOnly == null
        ? tables
        : tables.where((t) => pullOnly.contains(t.actualTableName)).toList();
    for (final t in want) {
      pulled += await _optional(t, () => _pull(t));
    }
    if (pullOnly == null ||
        pullOnly.any(stockTables.contains)) {
      await db.recomputeStock();
    }
    return SyncResult(pushed, pulled);
  }

  /// Ghi thẳng một dòng Supabase vừa báo về (kênh thời gian thực) để màn hình
  /// đổi ngay, không đợi kéo cả bảng. Lỗi (VD đơn chưa về mà món đã về) thì bỏ qua,
  /// lượt kéo ngay sau đó sẽ lấy đủ.
  Future<bool> applyRow(String table, Map<String, dynamic> row) async {
    if (row.isEmpty || row['id'] == null) return false;
    if (row['shop_id'] != null && row['shop_id'] != shopId) return false;
    final t = tables.where((x) => x.actualTableName == table).firstOrNull;
    if (t == null) return false;
    try {
      await _upsertLocal(t, [_toLocal(t, row)]);
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<SyncResult> _full() async {
    var pushed = 0, pulled = 0;
    // Lần đầu nối máy vào quán: kéo dữ liệu quán về trước, bỏ danh mục/ca mặc định bị trùng.
    if (await db.getSetting('sync_shop_id') != shopId) {
      for (final t in tables) {
        pulled += await _optional(t, () => _pull(t));
      }
      await _dropDuplicateDefaults();
      await db.setSetting('sync_shop_id', shopId);
    }
    for (final t in tables) {
      pushed += await _optional(t, () => _push(t));
    }
    for (final t in tables) {
      pulled += await _optional(t, () => _pull(t));
    }
    await db.recomputeStock();
    return SyncResult(pushed, pulled);
  }

  Future<int> _optional(
    TableInfo<Table, dynamic> t,
    Future<int> Function() run,
  ) async {
    final name = t.actualTableName;
    if (_serverMissingTables.contains(name)) return 0;
    try {
      return await run();
    } catch (e) {
      if (optionalTables.contains(name) && _isMissingTable(e, name)) {
        _serverMissingTables.add(name);
        return 0;
      }
      rethrow;
    }
  }

  /// Máy mới tự tạo sẵn 3 mục Cha và 3 ca. Nếu quán trên server đã có mục/ca cùng tên
  /// thì xóa bản của máy (khi chưa đồng bộ và chưa được dùng).
  Future<void> _dropDuplicateDefaults() async {
    await db.customStatement(
      '''
DELETE FROM categories WHERE synced = 0 AND parent_id IS NULL
  AND EXISTS (SELECT 1 FROM categories c2 WHERE c2.synced = 1 AND c2.parent_id IS NULL
              AND c2.deleted = 0 AND c2.name = categories.name)
  AND NOT EXISTS (SELECT 1 FROM categories ch WHERE ch.parent_id = categories.id)
  AND NOT EXISTS (SELECT 1 FROM products p WHERE p.category_id = categories.id)''',
    );
    await db.customStatement('''
DELETE FROM shifts WHERE synced = 0
  AND EXISTS (SELECT 1 FROM shifts s2 WHERE s2.synced = 1 AND s2.deleted = 0 AND s2.name = shifts.name)
  AND NOT EXISTS (SELECT 1 FROM shift_registrations r WHERE r.shift_id = shifts.id)
  AND NOT EXISTS (SELECT 1 FROM attendance a WHERE a.shift_id = shifts.id)''');
    db.markTablesUpdated({db.categories, db.shifts});
  }

  // ---------- Đẩy lên ----------
  Future<int> _push(TableInfo<Table, dynamic> t) async {
    final name = t.actualTableName;
    var rows = await db
        .customSelect('SELECT * FROM $name WHERE synced = 0', readsFrom: {t})
        .get();
    if (rows.isEmpty) return 0;
    var data = rows.map((r) => r.data).toList();
    if (name == 'categories') data = _parentsFirst(data);
    final payload = [for (final r in data) _toRemote(t, r)];
    final optional = optionalColumns[name] ?? const <String>{};
    bool held(Map<String, dynamic> r) =>
        name == 'staff' &&
        _serverNoAdmin &&
        (r['role'] == 'admin' || r['role'] == 'pos');
    final heldIds = <Object?>{};
    for (var i = 0; i < payload.length; i += pageSize) {
      final page = payload.sublist(i, (i + pageSize).clamp(0, payload.length));
      List<Map<String, dynamic>> strip() => [
        for (final r in page)
          if (!held(r))
            {
              for (final e in r.entries)
                if (!_serverMissing.contains('$name.${e.key}')) e.key: e.value,
            },
      ];
      for (var attempt = 0; ; attempt++) {
        try {
          final out = strip();
          if (out.isNotEmpty) await remote.upsert(name, out);
          break;
        } catch (e) {
          final msg = e.toString();
          if (attempt >= optional.length + 2) rethrow;
          final missing = optional
              .where(
                (c) => msg.contains(c) && !_serverMissing.contains('$name.$c'),
              )
              .toList();
          if (missing.isNotEmpty) {
            _serverMissing.addAll(missing.map((c) => '$name.$c'));
            continue;
          }
          if (name == 'staff' &&
              !_serverNoAdmin &&
              msg.contains('role') &&
              msg.contains('check')) {
            _serverNoAdmin = true;
            continue;
          }
          rethrow;
        }
      }
      heldIds.addAll([
        for (final r in page)
          if (held(r)) r['id'],
      ]);
    }
    // Chỉ đánh dấu đã đồng bộ nếu dòng không bị sửa trong lúc đang đẩy.
    await db.batch((b) {
      for (final r in data) {
        if (heldIds.contains(r['id'])) continue;
        b.customStatement(
          'UPDATE $name SET synced = 1 WHERE id = ? AND updated_at = ?',
          [r['id'], r['updated_at']],
        );
      }
    });
    return data.length - heldIds.length;
  }

  /// Bảng đồng bộ theo tên (null nếu không phải bảng đồng bộ).
  TableInfo<Table, dynamic>? tableByName(String name) =>
      tables.where((x) => x.actualTableName == name).firstOrNull;

  /// Dòng trên máy -> dạng gửi lên server (ngày giờ ISO, true/false).
  Map<String, dynamic> toRemote(
    TableInfo<Table, dynamic> t,
    Map<String, dynamic> row,
  ) => _toRemote(t, row);

  /// Dòng dạng server -> dòng trên máy. [synced] = false: máy chủ POS nhận từ
  /// máy trong quán, còn phải đẩy tiếp lên Supabase.
  Map<String, dynamic> toLocal(
    TableInfo<Table, dynamic> t,
    Map<String, dynamic> row, {
    bool synced = true,
  }) {
    final out = _toLocal(t, row);
    if (!synced) out['synced'] = 0;
    return out;
  }

  /// Ghi các dòng vào máy (giữ bản có updated_at mới hơn).
  Future<void> upsertLocal(
    TableInfo<Table, dynamic> t,
    List<Map<String, dynamic>> rows,
  ) => _upsertLocal(t, rows);

  Map<String, dynamic> _toRemote(
    TableInfo<Table, dynamic> t,
    Map<String, dynamic> row,
  ) {
    final out = <String, dynamic>{'shop_id': shopId};
    final localOnly = localOnlyColumns[t.actualTableName] ?? const <String>{};
    for (final c in t.$columns) {
      if (c.name == 'synced' || localOnly.contains(c.name)) continue;
      final v = row[c.name];
      out[c.name] = switch (c.type) {
        DriftSqlType.dateTime when v != null =>
          DateTime.fromMillisecondsSinceEpoch(
            (v as int) * 1000,
            isUtc: true,
          ).toIso8601String(),
        DriftSqlType.bool when v != null => v == 1,
        _ => v,
      };
    }
    return out;
  }

  // ---------- Kéo về ----------
  Future<int> _pull(TableInfo<Table, dynamic> t) async {
    final name = t.actualTableName;
    final cursorKey = '$cursorPrefix$name';
    var since = await db.getSetting(cursorKey);
    var total = 0;
    while (true) {
      final rows = await remote.fetchChanges(name, shopId, since, pageSize);
      if (rows.isEmpty) break;
      var local = [for (final r in rows) _toLocal(t, r)];
      if (name == 'categories') local = _parentsFirst(local);
      await _upsertLocal(t, local);
      total += rows.length;
      final last = rows.last['server_updated_at'] as String;
      final newCursor =
          inclusiveCursor && last == since && rows.length == pageSize
          ? null
          : last;
      if (newCursor == null)
        break; // tránh lặp vô hạn khi cả trang cùng một thời điểm
      since = newCursor;
      await db.setSetting(cursorKey, since);
      if (rows.length < pageSize) break;
    }
    return total;
  }

  Map<String, dynamic> _toLocal(
    TableInfo<Table, dynamic> t,
    Map<String, dynamic> row,
  ) {
    final out = <String, dynamic>{};
    final localOnly = localOnlyColumns[t.actualTableName] ?? const <String>{};
    for (final c in t.$columns) {
      if (localOnly.contains(c.name)) continue;
      if (c.name == 'synced') {
        out['synced'] = 1;
        continue;
      }
      final v = row[c.name];
      out[c.name] = switch (c.type) {
        DriftSqlType.dateTime when v != null =>
          DateTime.parse(v as String).millisecondsSinceEpoch ~/ 1000,
        DriftSqlType.bool when v != null => (v == true || v == 1) ? 1 : 0,
        DriftSqlType.double when v != null =>
          (v is String ? double.parse(v) : (v as num).toDouble()),
        DriftSqlType.int when v != null =>
          (v is String ? int.parse(v) : (v as num).toInt()),
        _ => v,
      };
    }
    return out;
  }

  /// Ghi vào máy: thêm mới, hoặc cập nhật nếu bản server mới hơn hay bằng bản trên máy.
  Future<void> _upsertLocal(
    TableInfo<Table, dynamic> t,
    List<Map<String, dynamic>> rows,
  ) async {
    if (rows.isEmpty) return;
    final name = t.actualTableName;
    final cols = rows.first.keys.toList();
    final updates = cols
        .where((c) => c != 'id')
        .map((c) => '$c = excluded.$c')
        .join(', ');
    final sql =
        'INSERT INTO $name (${cols.join(', ')}) VALUES (${List.filled(cols.length, '?').join(', ')}) '
        'ON CONFLICT(id) DO UPDATE SET $updates WHERE excluded.updated_at >= $name.updated_at';
    await db.batch((b) {
      for (final r in rows) {
        b.customStatement(sql, [for (final c in cols) r[c]]);
      }
    });
    db.markTablesUpdated({t});
  }

  /// Sắp danh mục cha đứng trước danh mục con để không vướng khóa ngoại.
  static List<Map<String, dynamic>> _parentsFirst(
    List<Map<String, dynamic>> rows,
  ) {
    final ids = {for (final r in rows) r['id']};
    final placed = <dynamic>{};
    final out = <Map<String, dynamic>>[];
    var remaining = [...rows];
    while (remaining.isNotEmpty) {
      final next = <Map<String, dynamic>>[];
      for (final r in remaining) {
        final p = r['parent_id'];
        if (p == null || !ids.contains(p) || placed.contains(p)) {
          out.add(r);
          placed.add(r['id']);
        } else {
          next.add(r);
        }
      }
      if (next.length == remaining.length) {
        out.addAll(next); // vòng lặp cha-con bất thường: giữ nguyên
        break;
      }
      remaining = next;
    }
    return out;
  }
}

class SyncResult {
  const SyncResult(this.pushed, this.pulled);
  final int pushed;
  final int pulled;
}
