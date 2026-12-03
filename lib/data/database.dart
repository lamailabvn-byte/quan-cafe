import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:uuid/uuid.dart';

import 'tables.dart';

part 'database.g.dart';

const _uuid = Uuid();
String newId() => _uuid.v4();

@DriftDatabase(tables: [
  Categories,
  Products,
  StockEntries,
  Staff,
  Shifts,
  ShiftRegistrations,
  Attendance,
  Orders,
  OrderItems,
])
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? executor])
      : super(executor ?? driftDatabase(name: 'quan_cafe'));

  @override
  int get schemaVersion => 1;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (m) async {
          await m.createAll();
          await _seed();
        },
        beforeOpen: (details) async {
          await customStatement('PRAGMA foreign_keys = ON');
        },
      );

  /// Dữ liệu mặc định: 3 mục Cha và 3 ca làm việc. Chủ quán sửa/thêm được sau.
  Future<void> _seed() async {
    const parents = ['Đồ uống', 'Cơm', 'Đồ ăn vặt'];
    for (var i = 0; i < parents.length; i++) {
      await into(categories).insert(CategoriesCompanion.insert(
          id: newId(), name: parents[i], sortOrder: Value(i)));
    }
    const shifts = [
      ('Ca sáng', '06:00', '12:00'),
      ('Ca chiều', '12:00', '18:00'),
      ('Ca tối', '18:00', '23:00'),
    ];
    for (final s in shifts) {
      await into(this.shifts).insert(ShiftsCompanion.insert(
          id: newId(), name: s.$1, startTime: s.$2, endTime: s.$3));
    }
  }

  // ---------- Danh mục ----------
  Future<List<Category>> rootCategories() => (select(categories)
        ..where((c) => c.parentId.isNull() & c.deleted.equals(false))
        ..orderBy([(c) => OrderingTerm(expression: c.sortOrder)]))
      .get();

  Future<List<Category>> childCategories(String parentId) => (select(categories)
        ..where((c) => c.parentId.equals(parentId) & c.deleted.equals(false))
        ..orderBy([(c) => OrderingTerm(expression: c.sortOrder)]))
      .get();

  // ---------- Nhân viên ----------
  Future<bool> hasOwner() async {
    final q = select(staff)
      ..where((s) => s.role.equals('owner') & s.deleted.equals(false))
      ..limit(1);
    return (await q.getSingleOrNull()) != null;
  }

  Future<List<StaffData>> activeStaff() => (select(staff)
        ..where((s) => s.active.equals(true) & s.deleted.equals(false))
        ..orderBy([(s) => OrderingTerm(expression: s.name)]))
      .get();

  // ---------- Kho ----------
  /// Món đang theo dõi kho mà số lượng <= ngưỡng cảnh báo.
  Future<List<Product>> lowStockProducts() => (select(products)
        ..where((p) =>
            p.trackStock.equals(true) &
            p.deleted.equals(false) &
            p.stockQty.isSmallerOrEqual(p.lowStockThreshold)))
      .get();

  /// Nhập kho: ghi phiếu nhập và cộng số lượng vào món.
  Future<void> addStock({
    required String productId,
    required double quantity,
    int unitCost = 0,
    String? supplier,
    String? note,
    String? staffId,
  }) =>
      transaction(() async {
        await into(stockEntries).insert(StockEntriesCompanion.insert(
          id: newId(),
          productId: productId,
          quantity: quantity,
          unitCost: Value(unitCost),
          supplier: Value(supplier),
          note: Value(note),
          staffId: Value(staffId),
        ));
        await customUpdate(
          'UPDATE products SET stock_qty = stock_qty + ?, updated_at = ?, synced = 0 WHERE id = ?',
          variables: [
            Variable.withReal(quantity),
            Variable.withDateTime(DateTime.now()),
            Variable.withString(productId),
          ],
          updates: {products},
        );
      });
}
