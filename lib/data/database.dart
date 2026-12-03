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
  AppSettings,
])
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? executor])
      : super(executor ?? driftDatabase(name: 'quan_cafe'));

  @override
  int get schemaVersion => 2;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (m) async {
          await m.createAll();
          await _seed();
        },
        onUpgrade: (m, from, to) async {
          if (from < 2) await m.createTable(appSettings);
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

  // ---------- Cài đặt ----------
  Future<String?> getSetting(String key) async =>
      (await (select(appSettings)..where((s) => s.key.equals(key)))
              .getSingleOrNull())
          ?.value;

  Future<Map<String, String>> allSettings() async => {
        for (final s in await select(appSettings).get()) s.key: s.value,
      };

  Future<void> setSetting(String key, String value) => into(appSettings)
      .insertOnConflictUpdate(AppSettingsCompanion.insert(key: key, value: value));

  // ---------- Danh mục & món (theo dõi thay đổi để UI tự cập nhật) ----------
  Stream<List<Category>> watchCategories() => (select(categories)
        ..where((c) => c.deleted.equals(false))
        ..orderBy([
          (c) => OrderingTerm(expression: c.sortOrder),
          (c) => OrderingTerm(expression: c.name),
        ]))
      .watch();

  Stream<List<Product>> watchProducts({bool onlyActive = false}) {
    final q = select(products)..where((p) => p.deleted.equals(false));
    if (onlyActive) q.where((p) => p.active.equals(true));
    q.orderBy([
      (p) => OrderingTerm(expression: p.sortOrder),
      (p) => OrderingTerm(expression: p.name),
    ]);
    return q.watch();
  }

  Future<String> addCategory(String name, {String? parentId}) async {
    final id = newId();
    await into(categories).insert(CategoriesCompanion.insert(
        id: id, name: name.trim(), parentId: Value(parentId)));
    return id;
  }

  Future<void> renameCategory(String id, String name) =>
      (update(categories)..where((c) => c.id.equals(id))).write(
          CategoriesCompanion(
              name: Value(name.trim()),
              updatedAt: Value(DateTime.now()),
              synced: const Value(false)));

  /// Xóa mềm. Không cho xóa khi còn danh mục con hoặc món bên trong.
  Future<String?> deleteCategory(String id) async {
    final child = await (select(categories)
          ..where((c) => c.parentId.equals(id) & c.deleted.equals(false))
          ..limit(1))
        .getSingleOrNull();
    if (child != null) return 'Còn danh mục con bên trong, hãy xóa chúng trước';
    final prod = await (select(products)
          ..where((p) => p.categoryId.equals(id) & p.deleted.equals(false))
          ..limit(1))
        .getSingleOrNull();
    if (prod != null) return 'Còn món bên trong, hãy xóa hoặc chuyển món trước';
    await (update(categories)..where((c) => c.id.equals(id))).write(
        CategoriesCompanion(
            deleted: const Value(true),
            updatedAt: Value(DateTime.now()),
            synced: const Value(false)));
    return null;
  }

  /// Thêm mới (id = null) hoặc sửa món.
  Future<String> saveProduct({
    String? id,
    required String categoryId,
    required String name,
    required int price,
    String unit = 'phần',
    bool trackStock = false,
    double? stockQty,
    double lowStockThreshold = 5,
    bool active = true,
  }) async {
    final pid = id ?? newId();
    final c = ProductsCompanion(
      id: Value(pid),
      categoryId: Value(categoryId),
      name: Value(name.trim()),
      price: Value(price),
      unit: Value(unit.trim().isEmpty ? 'phần' : unit.trim()),
      trackStock: Value(trackStock),
      stockQty: stockQty == null ? const Value.absent() : Value(stockQty),
      lowStockThreshold: Value(lowStockThreshold),
      active: Value(active),
      updatedAt: Value(DateTime.now()),
      synced: const Value(false),
    );
    if (id == null) {
      await into(products).insert(c);
    } else {
      await (update(products)..where((p) => p.id.equals(id))).write(c);
    }
    return pid;
  }

  Future<void> deleteProduct(String id) =>
      (update(products)..where((p) => p.id.equals(id))).write(
          ProductsCompanion(
              deleted: const Value(true),
              updatedAt: Value(DateTime.now()),
              synced: const Value(false)));

  // ---------- Bán hàng ----------
  /// Mã đơn dạng 20261203-0007, đếm theo ngày trên máy này.
  Future<String> _nextOrderCode(DateTime now) async {
    final start = DateTime(now.year, now.month, now.day);
    final countExp = orders.id.count();
    final n = await (selectOnly(orders)
          ..addColumns([countExp])
          ..where(orders.createdAt.isBiggerOrEqualValue(start)))
        .map((r) => r.read(countExp)!)
        .getSingle();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${now.year}${two(now.month)}${two(now.day)}-${(n + 1).toString().padLeft(4, '0')}';
  }

  /// Tạo đơn đã thanh toán: ghi đơn + các món, trừ kho các món có theo dõi kho.
  Future<String> checkout({
    required List<CheckoutLine> lines,
    required String staffId,
    String? tableLabel,
    int discount = 0,
    String paymentMethod = 'cash',
  }) {
    if (lines.isEmpty) throw ArgumentError('Đơn hàng chưa có món');
    return transaction(() async {
      final now = DateTime.now();
      final orderId = newId();
      final subtotal =
          lines.fold<int>(0, (s, l) => s + l.unitPrice * l.quantity);
      final disc = discount.clamp(0, subtotal);
      await into(orders).insert(OrdersCompanion.insert(
        id: orderId,
        code: await _nextOrderCode(now),
        staffId: staffId,
        tableLabel: Value(
            (tableLabel?.trim().isEmpty ?? true) ? null : tableLabel!.trim()),
        status: const Value('paid'),
        subtotal: Value(subtotal),
        discount: Value(disc),
        total: Value(subtotal - disc),
        paymentMethod: Value(paymentMethod),
        createdAt: Value(now),
        paidAt: Value(now),
      ));
      for (final l in lines) {
        await into(orderItems).insert(OrderItemsCompanion.insert(
          id: newId(),
          orderId: orderId,
          productId: l.productId,
          productName: l.name,
          unitPrice: l.unitPrice,
          quantity: l.quantity,
          note: Value(l.note),
        ));
        await customUpdate(
          'UPDATE products SET stock_qty = stock_qty - ?, updated_at = ?, synced = 0 '
          'WHERE id = ? AND track_stock = 1',
          variables: [
            Variable.withReal(l.quantity.toDouble()),
            Variable.withDateTime(now),
            Variable.withString(l.productId),
          ],
          updates: {products},
        );
      }
      return orderId;
    });
  }

  Future<(Order, List<OrderItem>)> orderWithItems(String orderId) async {
    final o = await (select(orders)..where((t) => t.id.equals(orderId)))
        .getSingle();
    final items = await (select(orderItems)
          ..where((t) => t.orderId.equals(orderId)))
        .get();
    return (o, items);
  }
}

class CheckoutLine {
  const CheckoutLine({
    required this.productId,
    required this.name,
    required this.unitPrice,
    required this.quantity,
    this.note,
  });
  final String productId;
  final String name;
  final int unitPrice;
  final int quantity;
  final String? note;
}
