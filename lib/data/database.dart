import 'package:drift/drift.dart';

import 'connection/native.dart'
    if (dart.library.js_interop) 'connection/web.dart';

import 'package:uuid/uuid.dart';

import '../printing/money.dart';
import 'ingredient_store.dart';
import 'tables.dart';

part 'database.g.dart';

const _uuid = Uuid();
String newId() => _uuid.v4();

@DriftDatabase(
  tables: [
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
    OrderExtras,
    CashClosings,
    Expenses,
    ItemVoids,
    ShopConfig,
    PayAdjustments,
    ActivityLog,
    Ingredients,
    RecipeItems,
    IngredientEntries,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? executor]) : super(executor ?? openConnection());

  @override
  int get schemaVersion => 15;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) async {
      await m.createAll();
      await _seed();
    },
    onUpgrade: (m, from, to) async {
      if (from < 2) await m.createTable(appSettings);
      if (from < 3) await m.createTable(orderExtras);
      if (from < 4) {
        await m.addColumn(orders, orders.cancelReason);
        await m.addColumn(orders, orders.cancelledBy);
      }
      if (from < 5) await m.addColumn(staff, staff.permissions);
      if (from < 6) {
        await m.addColumn(staff, staff.username);
        await m.addColumn(staff, staff.passwordHash);
      }
      if (from < 8) await m.createTable(cashClosings);
      if (from < 9) {
        await m.addColumn(products, products.priceM);
        await m.addColumn(products, products.priceL);
        await m.addColumn(products, products.isTopping);
        await m.addColumn(orderItems, orderItems.variant);
        await m.createTable(expenses);
      }
      if (from < 10) await m.addColumn(shifts, shifts.days);
      if (from < 11) {
        await m.addColumn(staff, staff.payMode);
        await m.addColumn(staff, staff.shiftRate);
        await m.createTable(itemVoids);
        await m.createTable(shopConfig);
      }
      if (from < 12) await m.createTable(payAdjustments);
      if (from < 13) await m.createTable(activityLog);
      if (from < 14 && from >= 8) {
        await m.addColumn(cashClosings, cashClosings.expenseTotal);
        await m.addColumn(cashClosings, cashClosings.otherIncome);
      }
      if (from < 7) {
        await m.addColumn(attendance, attendance.paidFrom);
        await m.addColumn(attendance, attendance.editLog);
      }
      if (from < 15) {
        await m.createTable(ingredients);
        await m.createTable(recipeItems);
        await m.createTable(ingredientEntries);
      }
    },
    beforeOpen: (details) async {
      await customStatement('PRAGMA foreign_keys = ON');
      // Tính tồn nguyên liệu cần tìm nhanh món theo đơn và đơn theo giờ thu tiền.
      await customStatement(
        'CREATE INDEX IF NOT EXISTS idx_order_items_order ON order_items (order_id)',
      );
      await customStatement(
        'CREATE INDEX IF NOT EXISTS idx_orders_paid_at ON orders (paid_at)',
      );
    },
  );

  // ---------- Nhật ký thao tác ----------
  /// Người đang dùng máy (AuthService gán khi đăng nhập / đổi người).
  String? actorId;

  /// Ghi một dòng nhật ký: ai, làm gì, bàn nào, bao nhiêu tiền.
  Future<void> log(
    String action,
    String detail, {
    String? orderId,
    String? tableLabel,
    int? amount,
    String? staffId,
  }) async {
    var label = tableLabel;
    if (label == null && orderId != null) {
      label = (await (select(
        orders,
      )..where((o) => o.id.equals(orderId))).getSingleOrNull())?.tableLabel;
    }
    final now = DateTime.now();
    await into(activityLog).insert(
      ActivityLogCompanion.insert(
        id: newId(),
        at: now,
        staffId: Value(staffId ?? actorId),
        action: action,
        detail: detail,
        tableLabel: Value(label),
        orderId: Value(orderId),
        amount: Value(amount),
        updatedAt: Value(now),
      ),
    );
  }

  /// Nhật ký trong khoảng thời gian (mới nhất trước), kèm tên người làm.
  Future<List<(ActivityLogData, String)>> activities(
    DateTime from,
    DateTime to, {
    String? staffId,
    String? action,
  }) async {
    final q =
        select(activityLog).join([
            leftOuterJoin(staff, staff.id.equalsExp(activityLog.staffId)),
          ])
          ..where(
            activityLog.deleted.equals(false) &
                activityLog.at.isBiggerOrEqualValue(from) &
                activityLog.at.isSmallerThanValue(to),
          )
          ..orderBy([OrderingTerm.desc(activityLog.at)]);
    if (staffId != null) q.where(activityLog.staffId.equals(staffId));
    if (action != null) q.where(activityLog.action.equals(action));
    return [
      for (final r in await q.get())
        (r.readTable(activityLog), r.readTableOrNull(staff)?.name ?? '?'),
    ];
  }

  /// Số dòng trên máy chưa đẩy lên server.
  Future<int> unsyncedCount() async {
    var n = 0;
    for (final t in const [
      'categories',
      'products',
      'stock_entries',
      'staff',
      'shifts',
      'shift_registrations',
      'attendance',
      'orders',
      'order_items',
      'cash_closings',
      'expenses',
      'item_voids',
      'shop_config',
      'pay_adjustments',
      'activity_log',
      'ingredients',
      'recipe_items',
      'ingredient_entries',
    ]) {
      n += await customSelect('SELECT COUNT(*) AS c FROM $t WHERE synced = 0')
          .map((r) => r.read<int>('c'))
          .getSingle();
    }
    return n;
  }

  /// Xóa toàn bộ dữ liệu quán trên máy (dùng khi đổi sang tài khoản quán khác).
  /// Giữ cài đặt riêng của máy như máy in, khổ giấy.
  Future<void> resetLocalShopData() => transaction(() async {
    for (final t in const [
      'ingredient_entries',
      'recipe_items',
      'ingredients',
      'activity_log',
      'pay_adjustments',
      'item_voids',
      'shop_config',
      'cash_closings',
      'expenses',
      'order_extras',
      'order_items',
      'orders',
      'attendance',
      'shift_registrations',
      'stock_entries',
      'products',
      'staff',
      'shifts',
    ]) {
      await customStatement('DELETE FROM $t');
    }
    // Danh mục có cha-con: xóa con trước.
    await customStatement('PRAGMA defer_foreign_keys = ON');
    await customStatement('DELETE FROM categories');
    await customStatement(
      "DELETE FROM app_settings WHERE key LIKE 'sync_%' OR key IN "
      "('remote_shop_id','shop_name','shop_address','shop_phone','session_staff',"
      "'account_mode','attendance_device')",
    );
    await _seed();
    markTablesUpdated(allTables);
  });

  /// Dữ liệu mặc định: 3 mục Cha và 3 ca làm việc. Chủ quán sửa/thêm được sau.
  Future<void> _seed() async {
    const parents = ['Đồ uống', 'Cơm', 'Đồ ăn vặt'];
    for (var i = 0; i < parents.length; i++) {
      await into(categories).insert(
        CategoriesCompanion.insert(
          id: newId(),
          name: parents[i],
          sortOrder: Value(i),
        ),
      );
    }
    const shifts = [
      ('Ca sáng', '06:00', '12:00'),
      ('Ca chiều', '12:00', '18:00'),
      ('Ca tối', '18:00', '23:00'),
    ];
    for (final s in shifts) {
      await into(this.shifts).insert(
        ShiftsCompanion.insert(
          id: newId(),
          name: s.$1,
          startTime: s.$2,
          endTime: s.$3,
        ),
      );
    }
  }

  // ---------- Danh mục ----------
  Future<List<Category>> rootCategories() =>
      (select(categories)
            ..where((c) => c.parentId.isNull() & c.deleted.equals(false))
            ..orderBy([(c) => OrderingTerm(expression: c.sortOrder)]))
          .get();

  Future<List<Category>> childCategories(String parentId) =>
      (select(categories)
            ..where(
              (c) => c.parentId.equals(parentId) & c.deleted.equals(false),
            )
            ..orderBy([(c) => OrderingTerm(expression: c.sortOrder)]))
          .get();

  // ---------- Nhân viên ----------
  Future<bool> hasOwner() async {
    final q = select(staff)
      ..where(
        (s) => s.role.isIn(const ['owner', 'admin']) & s.deleted.equals(false),
      )
      ..limit(1);
    return (await q.getSingleOrNull()) != null;
  }

  Future<List<StaffData>> activeStaff() =>
      (select(staff)
            ..where((s) => s.active.equals(true) & s.deleted.equals(false))
            ..orderBy([(s) => OrderingTerm(expression: s.name)]))
          .get();

  // ---------- Kho ----------
  /// Món đang theo dõi kho mà số lượng <= ngưỡng cảnh báo.
  Future<List<Product>> lowStockProducts() =>
      (select(products)..where(
            (p) =>
                p.trackStock.equals(true) &
                p.deleted.equals(false) &
                p.stockQty.isSmallerOrEqual(p.lowStockThreshold),
          ))
          .get();

  /// Nhập kho: ghi phiếu nhập và cộng số lượng vào món.
  Future<void> addStock({
    required String productId,
    required double quantity,
    int unitCost = 0,
    String? supplier,
    String? note,
    String? staffId,
  }) => transaction(() async {
    await into(stockEntries).insert(
      StockEntriesCompanion.insert(
        id: newId(),
        productId: productId,
        quantity: quantity,
        unitCost: Value(unitCost),
        supplier: Value(supplier),
        note: Value(note),
        staffId: Value(staffId),
      ),
    );
    await customUpdate(
      'UPDATE products SET stock_qty = stock_qty + ?, updated_at = ?, synced = 0 WHERE id = ?',
      variables: [
        Variable.withReal(quantity),
        Variable.withDateTime(DateTime.now()),
        Variable.withString(productId),
      ],
      updates: {products},
    );
    await log(
      'stock',
      'Nhập ${_qty(quantity)} ${await _productName(productId)}'
          '${supplier == null || supplier.isEmpty ? '' : ' · $supplier'}',
      amount: (unitCost * quantity).round(),
      staffId: staffId,
    );
  });

  String _qty(double q) =>
      q == q.roundToDouble() ? q.toInt().toString() : q.toString();

  Future<String> _productName(String id) async =>
      (await (select(
        products,
      )..where((p) => p.id.equals(id))).getSingleOrNull())?.name ??
      '?';

  /// Sửa phiếu nhập kho (số lượng, giá 1 đơn vị, nhà cung cấp, ghi chú), tính lại tồn.
  Future<void> updateStockEntry(
    String id, {
    required double quantity,
    required int unitCost,
    String? supplier,
    String? note,
  }) => transaction(() async {
    final old = await (select(
      stockEntries,
    )..where((x) => x.id.equals(id))).getSingle();
    await log(
      'stock_edit',
      'Sửa phiếu nhập ${await _productName(old.productId)}: '
          'SL ${_qty(old.quantity)} → ${_qty(quantity)}, '
          'giá ${formatMoney(old.unitCost)} → ${formatMoney(unitCost)}',
      amount: (unitCost * quantity).round(),
    );
    await (update(stockEntries)..where((e) => e.id.equals(id))).write(
      StockEntriesCompanion(
        quantity: Value(quantity),
        unitCost: Value(unitCost),
        supplier: Value(supplier),
        note: Value(note),
        updatedAt: Value(DateTime.now()),
        synced: const Value(false),
      ),
    );
    await recomputeStock();
  });

  /// Xóa phiếu nhập kho (nhập nhầm), tính lại tồn.
  Future<void> deleteStockEntry(String id) => transaction(() async {
    final e = await (select(
      stockEntries,
    )..where((x) => x.id.equals(id))).getSingle();
    await log(
      'stock_delete',
      'Xóa phiếu nhập ${_qty(e.quantity)} ${await _productName(e.productId)}',
      amount: (e.unitCost * e.quantity).round(),
    );
    // Món không còn phiếu nhập nào thì không tính lại được: trừ thẳng số đã nhập.
    await customUpdate(
      'UPDATE products SET stock_qty = MAX(stock_qty - ?, 0), updated_at = ?, '
      'synced = 0 WHERE id = ?',
      variables: [
        Variable.withReal(e.quantity),
        Variable.withDateTime(DateTime.now()),
        Variable.withString(e.productId),
      ],
      updates: {products},
    );
    await (update(stockEntries)..where((e) => e.id.equals(id))).write(
      StockEntriesCompanion(
        deleted: const Value(true),
        updatedAt: Value(DateTime.now()),
        synced: const Value(false),
      ),
    );
    await recomputeStock();
  });

  // ---------- Cài đặt ----------
  Future<String?> getSetting(String key) async => (await (select(
    appSettings,
  )..where((s) => s.key.equals(key))).getSingleOrNull())?.value;

  /// Tài khoản nhận tiền: lưu chung cả quán (shop_config, đồng bộ) để máy nào cũng hiện
  /// đúng mã QR. Máy cũ chỉ có bản lưu riêng trên máy thì vẫn dùng bản đó.
  static const sharedPaymentKeys = [
    'bank_bin',
    'bank_account',
    'bank_holder',
    'momo_bin',
    'momo_account',
    'momo_holder',
  ];

  Future<Map<String, String>> allSettings() async {
    final m = {for (final s in await select(appSettings).get()) s.key: s.value};
    for (final k in sharedPaymentKeys) {
      final v = await getConfig(k);
      if (v != null) m[k] = v;
    }
    return m;
  }

  /// Lưu tài khoản nhận tiền cho cả quán (và trên máy này).
  Future<void> setPaymentSetting(String key, String value) async {
    await setSetting(key, value);
    await setConfig(key, value);
  }

  Future<void> setSetting(String key, String value) => into(
    appSettings,
  ).insertOnConflictUpdate(AppSettingsCompanion.insert(key: key, value: value));

  // ---------- Danh mục & món (theo dõi thay đổi để UI tự cập nhật) ----------
  Stream<List<Category>> watchCategories() =>
      (select(categories)
            ..where((c) => c.deleted.equals(false))
            ..orderBy([
              (c) => OrderingTerm(expression: c.sortOrder),
              (c) => OrderingTerm(expression: c.name),
            ]))
          .watch();

  /// [forSale]: chỉ món bán (bỏ topping) để hiện trong thực đơn gọi món.
  Stream<List<Product>> watchProducts({
    bool onlyActive = false,
    bool forSale = false,
  }) {
    final q = select(products)..where((p) => p.deleted.equals(false));
    if (onlyActive) q.where((p) => p.active.equals(true));
    if (forSale) q.where((p) => p.isTopping.equals(false));
    q.orderBy([
      (p) => OrderingTerm(expression: p.sortOrder),
      (p) => OrderingTerm(expression: p.name),
    ]);
    return q.watch();
  }

  Future<String> addCategory(String name, {String? parentId}) async {
    final id = newId();
    await into(categories).insert(
      CategoriesCompanion.insert(
        id: id,
        name: name.trim(),
        parentId: Value(parentId),
      ),
    );
    return id;
  }

  Future<void> renameCategory(String id, String name) =>
      (update(categories)..where((c) => c.id.equals(id))).write(
        CategoriesCompanion(
          name: Value(name.trim()),
          updatedAt: Value(DateTime.now()),
          synced: const Value(false),
        ),
      );

  /// Xóa mềm. Không cho xóa khi còn danh mục con hoặc món bên trong.
  Future<String?> deleteCategory(String id) async {
    final child =
        await (select(categories)
              ..where((c) => c.parentId.equals(id) & c.deleted.equals(false))
              ..limit(1))
            .getSingleOrNull();
    if (child != null) return 'Còn danh mục con bên trong, hãy xóa chúng trước';
    final prod =
        await (select(products)
              ..where((p) => p.categoryId.equals(id) & p.deleted.equals(false))
              ..limit(1))
            .getSingleOrNull();
    if (prod != null) return 'Còn món bên trong, hãy xóa hoặc chuyển món trước';
    await (update(categories)..where((c) => c.id.equals(id))).write(
      CategoriesCompanion(
        deleted: const Value(true),
        updatedAt: Value(DateTime.now()),
        synced: const Value(false),
      ),
    );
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
    int? priceM,
    int? priceL,
    bool isTopping = false,
  }) async {
    final pid = id ?? newId();
    final old = id == null
        ? null
        : await (select(
            products,
          )..where((p) => p.id.equals(id))).getSingleOrNull();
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
      priceM: Value(priceM),
      priceL: Value(priceL),
      isTopping: Value(isTopping),
      updatedAt: Value(DateTime.now()),
      synced: const Value(false),
    );
    if (id == null) {
      await transaction(() async {
        await into(products).insert(c);
        // Tồn đầu ghi thành phiếu nhập để tính lại tồn kho khi đồng bộ nhiều máy.
        if (trackStock && (stockQty ?? 0) > 0) {
          await into(stockEntries).insert(
            StockEntriesCompanion.insert(
              id: newId(),
              productId: pid,
              quantity: stockQty!,
              note: const Value('Tồn đầu'),
            ),
          );
        }
      });
    } else {
      await (update(products)..where((p) => p.id.equals(id))).write(c);
    }
    if (old == null) {
      await log('menu_add', 'Thêm món ${name.trim()}', amount: price);
    } else {
      String money(int? v) => v == null ? '-' : formatMoney(v);
      final changes = [
        if (old.price != price)
          'giá ${formatMoney(old.price)} → ${formatMoney(price)}',
        if (old.priceM != priceM)
          'giá M ${money(old.priceM)} → ${money(priceM)}',
        if (old.priceL != priceL)
          'giá L ${money(old.priceL)} → ${money(priceL)}',
        if (old.name != name.trim()) 'tên "${old.name}" → "${name.trim()}"',
        if (old.active != active) active ? 'mở bán lại' : 'ngừng bán',
      ];
      final priceChanged =
          old.price != price || old.priceM != priceM || old.priceL != priceL;
      await log(
        priceChanged ? 'menu_price' : 'menu_edit',
        'Sửa món ${name.trim()}'
        '${changes.isEmpty ? '' : ': ${changes.join(', ')}'}',
        amount: price,
      );
    }
    return pid;
  }

  Future<void> deleteProduct(String id) async {
    await log('menu_edit', 'Xóa món ${await _productName(id)}');
    await (update(products)..where((p) => p.id.equals(id))).write(
      ProductsCompanion(
        deleted: const Value(true),
        updatedAt: Value(DateTime.now()),
        synced: const Value(false),
      ),
    );
  }

  // ---------- Bán hàng ----------
  /// Mã đơn dạng 20261203-0007, đếm theo ngày trên máy này.
  Future<String> _nextOrderCode(DateTime now) async {
    final start = DateTime(now.year, now.month, now.day);
    final countExp = orders.id.count();
    final n =
        await (selectOnly(orders)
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
      final subtotal = lines.fold<int>(
        0,
        (s, l) => s + l.unitPrice * l.quantity,
      );
      final disc = discount.clamp(0, subtotal);
      await into(orders).insert(
        OrdersCompanion.insert(
          id: orderId,
          code: await _nextOrderCode(now),
          staffId: staffId,
          tableLabel: Value(
            (tableLabel?.trim().isEmpty ?? true) ? null : tableLabel!.trim(),
          ),
          status: const Value('paid'),
          subtotal: Value(subtotal),
          discount: Value(disc),
          total: Value(subtotal - disc),
          paymentMethod: Value(paymentMethod),
          createdAt: Value(now),
          paidAt: Value(now),
        ),
      );
      for (final l in lines) {
        await into(orderItems).insert(
          OrderItemsCompanion.insert(
            id: newId(),
            orderId: orderId,
            productId: l.productId,
            productName: l.name,
            unitPrice: l.unitPrice,
            quantity: l.quantity,
            note: Value(l.note),
          ),
        );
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
      await log(
        'pay',
        'Bán ${lines.length} món (${paymentLogLabel(paymentMethod)})',
        orderId: orderId,
        amount: subtotal - disc,
        staffId: staffId,
      );
      await recomputeIngredients();
      return orderId;
    });
  }

  // ---------- Bàn & đơn đang phục vụ ----------
  Stream<List<Order>> watchOpenOrders() =>
      (select(orders)
            ..where((o) => o.status.equals('open') & o.deleted.equals(false))
            ..orderBy([(o) => OrderingTerm(expression: o.createdAt)]))
          .watch();

  /// Đơn đã thu tiền từ [since] (mới nhất trước), để đọc "Bàn 5 đã thanh toán".
  Stream<List<Order>> watchRecentPaid(DateTime since) =>
      (select(orders)
            ..where(
              (o) =>
                  o.status.equals('paid') &
                  o.deleted.equals(false) &
                  o.paidAt.isBiggerOrEqualValue(since),
            )
            ..orderBy([(o) => OrderingTerm.desc(o.paidAt)])
            ..limit(30))
          .watch();

  Stream<Order?> watchOrder(String id) =>
      (select(orders)..where((o) => o.id.equals(id))).watchSingleOrNull();

  Stream<List<OrderItem>> watchOrderItems(String orderId) =>
      (select(orderItems)
            ..where((i) => i.orderId.equals(orderId) & i.deleted.equals(false))
            ..orderBy([(i) => OrderingTerm(expression: i.updatedAt)]))
          .watch();

  Future<List<Order>> _openOrdersAt(String tableLabel) =>
      (select(orders)
            ..where(
              (o) =>
                  o.status.equals('open') &
                  o.deleted.equals(false) &
                  o.tableLabel.equals(tableLabel),
            )
            ..orderBy([(o) => OrderingTerm(expression: o.createdAt)]))
          .get();

  /// Đơn đang mở của bàn (đơn mở sớm nhất nếu có nhiều đơn, VD do 2 máy cùng mở).
  Future<Order?> openOrderAt(String tableLabel, {String? excludeId}) async {
    final list = await _openOrdersAt(tableLabel);
    for (final o in list) {
      if (o.id != excludeId) return o;
    }
    return null;
  }

  /// Mở đơn cho bàn (nếu bàn đang có đơn thì dùng lại).
  Future<String> openOrderFor(String tableLabel, String staffId) =>
      transaction(() async {
        final list = await _openOrdersAt(tableLabel);
        if (list.isNotEmpty) {
          // Bàn có 2 đơn mở (2 máy cùng mở rồi đồng bộ): gộp lại thành 1.
          for (final dup in list.skip(1)) {
            await _mergeInto(dup.id, list.first.id, tableLabel);
          }
          return list.first.id;
        }
        final now = DateTime.now();
        final id = newId();
        await into(orders).insert(
          OrdersCompanion.insert(
            id: id,
            code: await _nextOrderCode(now),
            staffId: staffId,
            tableLabel: Value(tableLabel),
            createdAt: Value(now),
          ),
        );
        return id;
      });

  /// Nhãn mang về tiếp theo: "Mang về 1", "Mang về 2"... (không trùng đơn đang mở).
  Future<String> nextTakeawayLabel() async {
    final open = await watchOpenOrders().first;
    var n = 1;
    while (open.any((o) => o.tableLabel == 'Mang về $n')) {
      n++;
    }
    return 'Mang về $n';
  }

  Future<void> _recalcOrder(String orderId) async {
    final items = await (select(
      orderItems,
    )..where((i) => i.orderId.equals(orderId) & i.deleted.equals(false))).get();
    final sub = items.fold<int>(0, (s, i) => s + i.unitPrice * i.quantity);
    final o = await (select(
      orders,
    )..where((t) => t.id.equals(orderId))).getSingle();
    final ex = await orderExtraOf(orderId);
    final pct = ex?.discountPercent ?? 0;
    final disc = (pct > 0 ? sub * pct ~/ 100 : o.discount).clamp(0, sub);
    await (update(orders)..where((t) => t.id.equals(orderId))).write(
      OrdersCompanion(
        subtotal: Value(sub),
        discount: Value(disc),
        total: Value(sub - disc),
        updatedAt: Value(DateTime.now()),
        synced: const Value(false),
      ),
    );
  }

  // ---------- Số khách, khách hàng, giảm giá của đơn ----------
  Future<OrderExtra?> orderExtraOf(String orderId) => (select(
    orderExtras,
  )..where((e) => e.orderId.equals(orderId))).getSingleOrNull();

  Stream<OrderExtra?> watchOrderExtra(String orderId) => (select(
    orderExtras,
  )..where((e) => e.orderId.equals(orderId))).watchSingleOrNull();

  Future<void> _saveExtra(
    String orderId, {
    int? guests,
    String? customer,
    int? discountPercent,
  }) async {
    final cur = await orderExtraOf(orderId);
    await into(orderExtras).insertOnConflictUpdate(
      OrderExtrasCompanion.insert(
        orderId: orderId,
        guests: Value(guests ?? cur?.guests ?? 1),
        customer: Value(customer ?? cur?.customer),
        discountPercent: Value(discountPercent ?? cur?.discountPercent ?? 0),
      ),
    );
  }

  Future<void> setOrderGuests(String orderId, int guests) =>
      _saveExtra(orderId, guests: guests < 1 ? 1 : guests);

  Future<void> setOrderCustomer(String orderId, String customer) =>
      _saveExtra(orderId, customer: customer.trim());

  /// Giảm giá cho đơn đang mở: theo % (tự tính lại khi thêm món) hoặc số tiền cố định.
  Future<void> setOrderDiscount(
    String orderId, {
    int percent = 0,
    int amount = 0,
  }) => transaction(() async {
    final pct = percent.clamp(0, 100);
    await _saveExtra(orderId, discountPercent: pct);
    await (update(orders)..where((t) => t.id.equals(orderId))).write(
      OrdersCompanion(
        discount: Value(
          pct > 0
              ? 0
              : amount < 0
              ? 0
              : amount,
        ),
      ),
    );
    await _recalcOrder(orderId);
    await log(
      'discount',
      pct > 0
          ? 'Giảm giá $pct%'
          : amount > 0
          ? 'Giảm giá ${formatMoney(amount)} đ'
          : 'Bỏ giảm giá',
      orderId: orderId,
      amount: pct > 0 ? null : amount,
    );
  });

  /// Đặt số lượng một món trong đơn đang mở (0 = bỏ món).
  Future<void> setItemQuantity(
    String orderId,
    Product p,
    int quantity, {
    String? note,
  }) => transaction(() async {
    final item =
        await (select(orderItems)
              ..where(
                (i) =>
                    i.orderId.equals(orderId) &
                    i.productId.equals(p.id) &
                    i.variant.isNull() &
                    i.deleted.equals(false),
              )
              ..limit(1))
            .getSingleOrNull();
    final now = DateTime.now();
    if (item == null) {
      if (quantity <= 0) return;
      await into(orderItems).insert(
        OrderItemsCompanion.insert(
          id: newId(),
          orderId: orderId,
          productId: p.id,
          productName: p.name,
          unitPrice: p.price,
          quantity: quantity,
          note: Value(note),
          updatedAt: Value(now),
        ),
      );
    } else {
      await (update(orderItems)..where((i) => i.id.equals(item.id))).write(
        OrderItemsCompanion(
          quantity: Value(quantity <= 0 ? item.quantity : quantity),
          deleted: Value(quantity <= 0),
          note: note == null ? const Value.absent() : Value(note),
          updatedAt: Value(now),
          synced: const Value(false),
        ),
      );
    }
    await _recalcOrder(orderId);
  });

  // ---------- Chốt ca ----------
  Future<CashClosing?> lastClosing() =>
      (select(cashClosings)
            ..where((c) => c.deleted.equals(false))
            ..orderBy([(c) => OrderingTerm.desc(c.closedAt)])
            ..limit(1))
          .getSingleOrNull();

  /// Tiền bán được từ lần chốt ca trước (hoặc từ đầu ngày) tới [now],
  /// kèm các khoản chi / thu khác trong sổ thu chi cùng khoảng giờ đó.
  Future<ShiftCash> currentShiftCash({DateTime? now}) async {
    final t = now ?? DateTime.now();
    final last = await lastClosing();
    // Lần chốt trước đã tính tới hết giây chốt, ca này tính từ giây kế tiếp.
    final from =
        last?.closedAt.add(const Duration(seconds: 1)) ??
        DateTime(t.year, t.month, t.day);
    final end = t.add(const Duration(seconds: 1));
    var cash = 0, transfer = 0, momo = 0, count = 0;
    for (final (o, _) in await paidOrders(from, end)) {
      count++;
      if ((o.paymentMethod ?? 'cash') == 'cash') {
        cash += o.total;
      } else {
        transfer += o.total;
        if (o.paymentMethod == 'momo') momo += o.total;
      }
    }
    final items = await expensesWithNames(from, end);
    final dayStart = DateTime(t.year, t.month, t.day);
    var dayChi = 0;
    for (final (e, _) in await expensesWithNames(dayStart, end)) {
      if (e.kind == 'chi') dayChi += e.amount;
    }
    return ShiftCash(
      from: from,
      openingCash: last == null ? 0 : last.counted - last.withdrawn,
      cash: cash,
      transfer: transfer,
      momo: momo,
      count: count,
      items: items,
      dayExpense: dayChi,
    );
  }

  /// Các khoản thu chi trong [from, to), cũ trước mới sau, kèm tên người nhập.
  Future<List<(Expense, String)>> expensesWithNames(
    DateTime from,
    DateTime to,
  ) async {
    final q =
        select(expenses)
            .join([leftOuterJoin(staff, staff.id.equalsExp(expenses.staffId))])
          ..where(
            expenses.deleted.equals(false) &
                expenses.at.isBiggerOrEqualValue(from) &
                expenses.at.isSmallerThanValue(to),
          )
          ..orderBy([OrderingTerm.asc(expenses.at)]);
    return [
      for (final r in await q.get())
        (
          r.readTable(expenses),
          r.readTableOrNull(staff)?.name ??
              (r.readTable(expenses).staffId == null ? 'không rõ' : '?'),
        ),
    ];
  }

  /// Phần chuyển khoản qua MoMo của một lần chốt ca (tính lại từ đơn đã thu).
  Future<int> closingMomo(CashClosing c) async {
    var momo = 0;
    for (final (o, _) in await paidOrders(
      c.fromTime,
      c.closedAt.add(const Duration(seconds: 1)),
    )) {
      if (o.paymentMethod == 'momo') momo += o.total;
    }
    return momo;
  }

  /// Các khoản thu chi thuộc một lần chốt ca.
  Future<List<(Expense, String)>> closingExpenses(CashClosing c) =>
      expensesWithNames(c.fromTime, c.closedAt.add(const Duration(seconds: 1)));

  /// Giờ chốt ca gần nhất (khoản thu chi trước giờ này đã nằm trong phiếu chốt).
  Stream<DateTime?> watchLastClosedAt() =>
      (select(cashClosings)
            ..where((c) => c.deleted.equals(false))
            ..orderBy([(c) => OrderingTerm.desc(c.closedAt)])
            ..limit(1))
          .watchSingleOrNull()
          .map((c) => c?.closedAt);

  Future<CashClosing> closeShift({
    required String staffId,
    required ShiftCash data,
    required int openingCash,
    required int counted,
    required int withdrawn,
    String? note,
    DateTime? now,
  }) async {
    final id = newId();
    await into(cashClosings).insert(
      CashClosingsCompanion.insert(
        id: id,
        staffId: staffId,
        fromTime: data.from,
        closedAt: now ?? DateTime.now(),
        openingCash: Value(openingCash),
        cashSales: Value(data.cash),
        transferSales: Value(data.transfer),
        orderCount: Value(data.count),
        counted: Value(counted),
        withdrawn: Value(withdrawn),
        note: Value(note == null || note.trim().isEmpty ? null : note.trim()),
        expenseTotal: Value(data.expense),
        otherIncome: Value(data.otherIncome),
      ),
    );
    return (select(cashClosings)..where((c) => c.id.equals(id))).getSingle();
  }

  Stream<List<(CashClosing, String)>> watchClosings({
    int limit = 60,
    DateTime? since,
  }) {
    final q =
        select(cashClosings)
            .join([innerJoin(staff, staff.id.equalsExp(cashClosings.staffId))])
          ..where(
            cashClosings.deleted.equals(false) &
                (since == null
                    ? const Constant(true)
                    : cashClosings.closedAt.isBiggerOrEqualValue(since)),
          )
          ..orderBy([OrderingTerm.desc(cashClosings.closedAt)])
          ..limit(limit);
    return q.watch().map(
      (rows) => [
        for (final r in rows)
          (r.readTable(cashClosings), r.readTable(staff).name),
      ],
    );
  }

  // ---------- Xóa dữ liệu bán thử ----------
  /// Trả lại kho số món đã trừ khi bán (chỉ đơn đã thu, món có theo dõi kho).
  Future<void> _restoreStockOf(Iterable<String> paidOrderIds) async {
    final ids = paidOrderIds.toList();
    if (ids.isEmpty) return;
    final items = await (select(
      orderItems,
    )..where((i) => i.orderId.isIn(ids) & i.deleted.equals(false))).get();
    final now = DateTime.now();
    for (final it in items) {
      await customUpdate(
        'UPDATE products SET stock_qty = stock_qty + ?, updated_at = ?, synced = 0 '
        'WHERE id = ? AND track_stock = 1',
        variables: [
          Variable.withReal(it.quantity.toDouble()),
          Variable.withDateTime(now),
          Variable.withString(it.productId),
        ],
        updates: {products},
      );
    }
  }

  /// Xóa hẳn một đơn (đơn thử): mất khỏi doanh thu, lịch sử bán. Đồng bộ lên cloud.
  Future<void> deleteOrder(
    String orderId, {
    bool restoreStock = true,
  }) => transaction(() async {
    final o = await (select(
      orders,
    )..where((t) => t.id.equals(orderId))).getSingle();
    if (restoreStock && o.status == 'paid' && !o.deleted) {
      await _restoreStockOf([orderId]);
    }
    await log(
      'order_delete',
      'Xóa hẳn đơn ${o.code}',
      orderId: orderId,
      tableLabel: o.tableLabel,
      amount: o.total,
    );
    final now = DateTime.now();
    await (update(itemVoids)..where((v) => v.orderId.equals(orderId))).write(
      ItemVoidsCompanion(
        deleted: const Value(true),
        updatedAt: Value(now),
        synced: const Value(false),
      ),
    );
    await (update(orderItems)..where((i) => i.orderId.equals(orderId))).write(
      OrderItemsCompanion(
        deleted: const Value(true),
        updatedAt: Value(now),
        synced: const Value(false),
      ),
    );
    await (update(orders)..where((t) => t.id.equals(orderId))).write(
      OrdersCompanion(
        deleted: const Value(true),
        updatedAt: Value(now),
        synced: const Value(false),
      ),
    );
    await customStatement('DELETE FROM order_extras WHERE order_id = ?', [
      orderId,
    ]);
    await recomputeIngredients();
  });

  /// Dọn dữ liệu bán thử trước khi chạy thật. Giữ món, danh mục, bàn, nhân viên.
  /// Trả về số đơn đã xóa.
  Future<int> wipeTestData({
    bool ordersToo = true,
    bool restoreStock = true,
    bool expensesToo = false,
    bool closingsToo = false,
    bool attendanceToo = false,
    bool stockEntriesToo = false,
  }) => transaction(() async {
    final list = ordersToo
        ? await (select(orders)..where((o) => o.deleted.equals(false))).get()
        : <Order>[];
    if (ordersToo && restoreStock) {
      await _restoreStockOf(
        list.where((o) => o.status == 'paid').map((o) => o.id),
      );
    }
    final now = DateTime.now();
    Future<void> soft(String table) => customUpdate(
      'UPDATE $table SET deleted = 1, synced = 0, updated_at = ? WHERE deleted = 0',
      variables: [Variable.withDateTime(now)],
      updates: {
        for (final t in allTables)
          if (t.actualTableName == table) t,
      },
    );
    if (ordersToo) {
      await soft('activity_log');
      await soft('item_voids');
      await soft('order_items');
      await soft('orders');
      await customStatement('DELETE FROM order_extras');
    }
    if (expensesToo) await soft('expenses');
    if (closingsToo) await soft('cash_closings');
    if (attendanceToo) {
      await soft('attendance');
      await soft('pay_adjustments');
    }
    if (stockEntriesToo) {
      await soft('stock_entries');
      await soft('ingredient_entries');
    }
    await recomputeIngredients();
    return list.length;
  });

  // ---------- Size / topping ----------
  Future<List<Product>> toppings() =>
      (select(products)
            ..where(
              (p) =>
                  p.isTopping.equals(true) &
                  p.active.equals(true) &
                  p.deleted.equals(false),
            )
            ..orderBy([(p) => OrderingTerm(expression: p.name)]))
          .get();

  /// Tên, giá, mã biến thể của một dòng món theo size + topping.
  static (String, int, String?) variantOf(
    Product p, {
    String? size,
    List<Product> toppings = const [],
  }) {
    final base = switch (size) {
      'L' => p.priceL ?? p.priceM ?? p.price,
      'M' => p.priceM ?? p.price,
      _ => p.price,
    };
    final tops = [...toppings]..sort((a, b) => a.name.compareTo(b.name));
    final name = [
      p.name,
      if (size != null) ' ($size)',
      if (tops.isNotEmpty) ' + ${tops.map((t) => t.name).join(', ')}',
    ].join();
    final price = base + tops.fold<int>(0, (s, t) => s + t.price);
    final key = size == null && tops.isEmpty
        ? null
        : '${size ?? ''}|${tops.map((t) => t.id).join(',')}';
    return (name, price, key);
  }

  /// Thêm món (có thể kèm size / topping / ghi chú). Cùng size + topping + ghi chú
  /// thì cộng dồn vào dòng cũ, khác ghi chú thì tách dòng riêng cho pha chế dễ thấy.
  Future<void> addVariant(
    String orderId,
    Product p, {
    String? size,
    List<Product> toppings = const [],
    int quantity = 1,
    String? note,
  }) => transaction(() async {
    final (name, price, key) = variantOf(p, size: size, toppings: toppings);
    final n = (note ?? '').trim();
    final q = select(orderItems)
      ..where(
        (i) =>
            i.orderId.equals(orderId) &
            i.productId.equals(p.id) &
            i.deleted.equals(false),
      );
    q.where((i) => key == null ? i.variant.isNull() : i.variant.equals(key));
    final item = (await q.get())
        // Dòng đã sửa giá riêng thì không cộng dồn món mới vào đó.
        .where((i) => (i.note ?? '').trim() == n && i.unitPrice == price)
        .firstOrNull;
    final now = DateTime.now();
    if (item == null) {
      await into(orderItems).insert(
        OrderItemsCompanion.insert(
          id: newId(),
          orderId: orderId,
          productId: p.id,
          productName: name,
          unitPrice: price,
          quantity: quantity,
          variant: Value(key),
          note: Value(n.isEmpty ? null : n),
          updatedAt: Value(now),
        ),
      );
    } else {
      await (update(orderItems)..where((i) => i.id.equals(item.id))).write(
        OrderItemsCompanion(
          quantity: Value(item.quantity + quantity),
          updatedAt: Value(now),
          synced: const Value(false),
        ),
      );
    }
    await _recalcOrder(orderId);
    await log(
      'item_add',
      'Thêm $quantity $name${n.isEmpty ? '' : ' ($n)'}',
      orderId: orderId,
      amount: price * quantity,
    );
  });

  /// Đổi topping của một dòng món (giữ nguyên size).
  Future<void> setLineToppings(String itemId, List<Product> toppings) =>
      transaction(() async {
        final it = await (select(
          orderItems,
        )..where((i) => i.id.equals(itemId))).getSingle();
        final p = await (select(
          products,
        )..where((t) => t.id.equals(it.productId))).getSingle();
        final size = (it.variant ?? '').split('|').first;
        final (name, price, key) = variantOf(
          p,
          size: size.isEmpty ? null : size,
          toppings: toppings,
        );
        await (update(orderItems)..where((i) => i.id.equals(itemId))).write(
          OrderItemsCompanion(
            productName: Value(name),
            unitPrice: Value(price),
            variant: Value(key),
            updatedAt: Value(DateTime.now()),
            synced: const Value(false),
          ),
        );
        await _recalcOrder(it.orderId);
      });

  /// Topping đang có trên một dòng món.
  Future<List<Product>> lineToppings(OrderItem it) async {
    final ids = (it.variant ?? '|').split('|').last.split(',')
      ..removeWhere((e) => e.isEmpty);
    if (ids.isEmpty) return [];
    return (select(products)..where((p) => p.id.isIn(ids))).get();
  }

  /// Đổi số lượng một dòng món (0 = bỏ dòng).
  Future<void> setLineQuantity(String itemId, int quantity) =>
      transaction(() async {
        final it = await (select(
          orderItems,
        )..where((i) => i.id.equals(itemId))).getSingle();
        await (update(orderItems)..where((i) => i.id.equals(itemId))).write(
          OrderItemsCompanion(
            quantity: Value(quantity <= 0 ? it.quantity : quantity),
            deleted: Value(quantity <= 0),
            updatedAt: Value(DateTime.now()),
            synced: const Value(false),
          ),
        );
        await _recalcOrder(it.orderId);
        if (quantity > it.quantity) {
          final add = quantity - it.quantity;
          await log(
            'item_add',
            'Thêm $add ${it.productName}',
            orderId: it.orderId,
            amount: it.unitPrice * add,
          );
        }
      });

  /// Bớt / xóa món đã gọi (chỉ người có quyền), lưu lại ai bớt, bớt mấy, lý do.
  Future<void> reduceLine(
    String itemId,
    int newQuantity, {
    required String reason,
    String? staffId,
  }) => transaction(() async {
    final it = await (select(
      orderItems,
    )..where((i) => i.id.equals(itemId))).getSingle();
    final q = newQuantity < 0 ? 0 : newQuantity;
    final removed = it.quantity - q;
    if (removed <= 0) return;
    final now = DateTime.now();
    await into(itemVoids).insert(
      ItemVoidsCompanion.insert(
        id: newId(),
        orderId: it.orderId,
        productName: it.productName,
        quantity: removed,
        unitPrice: Value(it.unitPrice),
        reason: reason.trim(),
        staffId: Value(staffId),
        at: now,
        updatedAt: Value(now),
      ),
    );
    await setLineQuantity(itemId, q);
    await log(
      q == 0 ? 'item_delete' : 'item_reduce',
      '${q == 0 ? 'Xóa' : 'Bớt'} $removed ${it.productName} · Lý do: ${reason.trim()}',
      orderId: it.orderId,
      amount: it.unitPrice * removed,
      staffId: staffId,
    );
  });

  /// Sửa giá một dòng món (giảm giá riêng món, tặng...), ghi nhật ký giá cũ → mới.
  Future<void> setLinePrice(
    String itemId,
    int price, {
    String? reason,
  }) => transaction(() async {
    final it = await (select(
      orderItems,
    )..where((i) => i.id.equals(itemId))).getSingle();
    final p = price < 0 ? 0 : price;
    if (p == it.unitPrice) return;
    await (update(orderItems)..where((i) => i.id.equals(itemId))).write(
      OrderItemsCompanion(
        unitPrice: Value(p),
        updatedAt: Value(DateTime.now()),
        synced: const Value(false),
      ),
    );
    await _recalcOrder(it.orderId);
    final r = (reason ?? '').trim();
    await log(
      'item_price',
      'Giảm giá ${it.productName}: ${formatMoney(it.unitPrice)} → ${formatMoney(p)}'
          '${r.isEmpty ? '' : ' · $r'}',
      orderId: it.orderId,
      amount: (p - it.unitPrice) * it.quantity,
    );
  });

  /// Nhật ký bớt món của một đơn (mới nhất trước), kèm tên người bớt.
  Future<List<(ItemVoid, String)>> voidsOf(String orderId) async {
    final rows =
        await (select(itemVoids).join([
                leftOuterJoin(staff, staff.id.equalsExp(itemVoids.staffId)),
              ])
              ..where(
                itemVoids.orderId.equals(orderId) &
                    itemVoids.deleted.equals(false),
              )
              ..orderBy([OrderingTerm.desc(itemVoids.at)]))
            .get();
    return [
      for (final r in rows)
        (r.readTable(itemVoids), r.readTableOrNull(staff)?.name ?? '?'),
    ];
  }

  /// Số lần bớt món theo đơn trong khoảng thời gian (để đánh dấu ở Lịch sử bán).
  Future<Map<String, int>> voidCounts(Iterable<String> orderIds) async {
    final ids = orderIds.toList();
    if (ids.isEmpty) return {};
    final out = <String, int>{};
    for (var i = 0; i < ids.length; i += 500) {
      final part = ids.sublist(i, (i + 500).clamp(0, ids.length));
      final rows = await (select(
        itemVoids,
      )..where((v) => v.orderId.isIn(part) & v.deleted.equals(false))).get();
      for (final v in rows) {
        out[v.orderId] = (out[v.orderId] ?? 0) + v.quantity;
      }
    }
    return out;
  }

  // ---------- Cài đặt chung cả quán (đồng bộ) ----------
  Future<ShopConfigData?> _configRow(String name) =>
      (select(shopConfig)
            ..where((c) => c.name.equals(name) & c.deleted.equals(false))
            ..orderBy([(c) => OrderingTerm.desc(c.updatedAt)])
            ..limit(1))
          .getSingleOrNull();

  Future<String?> getConfig(String name) async =>
      (await _configRow(name))?.value;

  Future<int> configInt(String name, int fallback) async =>
      int.tryParse(await getConfig(name) ?? '') ?? fallback;

  Future<void> setConfig(String name, String value) async {
    final cur = await _configRow(name);
    final now = DateTime.now();
    if (cur == null) {
      await into(shopConfig).insert(
        ShopConfigCompanion.insert(
          id: newId(),
          name: name,
          value: value,
          updatedAt: Value(now),
        ),
      );
    } else if (cur.value != value) {
      await (update(shopConfig)..where((c) => c.id.equals(cur.id))).write(
        ShopConfigCompanion(
          value: Value(value),
          updatedAt: Value(now),
          synced: const Value(false),
        ),
      );
    }
  }

  // ---------- Sổ thu chi ----------
  Future<void> addExpense({
    required String kind,
    required String category,
    required int amount,
    String? note,
    String? staffId,
    DateTime? at,
  }) async {
    await into(expenses).insert(
      ExpensesCompanion.insert(
        id: newId(),
        kind: kind,
        category: category.trim(),
        amount: amount,
        note: Value(note == null || note.trim().isEmpty ? null : note.trim()),
        staffId: Value(staffId ?? actorId),
        at: at ?? DateTime.now(),
      ),
    );
    await log(
      'expense',
      'Ghi ${kind == 'thu' ? 'thu' : 'chi'}: ${category.trim()}'
          '${note == null || note.trim().isEmpty ? '' : ' · ${note.trim()}'}',
      amount: amount,
      staffId: staffId,
    );
  }

  Future<void> updateExpense(
    String id, {
    required String kind,
    required String category,
    required int amount,
    String? note,
    required DateTime at,
  }) async {
    final old = await (select(
      expenses,
    )..where((e) => e.id.equals(id))).getSingle();
    await (update(expenses)..where((e) => e.id.equals(id))).write(
      ExpensesCompanion(
        kind: Value(kind),
        category: Value(category.trim()),
        amount: Value(amount),
        note: Value(note == null || note.trim().isEmpty ? null : note.trim()),
        at: Value(at),
        updatedAt: Value(DateTime.now()),
        synced: const Value(false),
      ),
    );
    await log(
      'expense',
      'Sửa khoản ${old.kind == 'thu' ? 'thu' : 'chi'} ${old.category}'
          '${old.amount != amount ? ': ${formatMoney(old.amount)} → ${formatMoney(amount)}' : ''}',
      amount: amount,
    );
  }

  Future<void> deleteExpense(String id) async {
    final old = await (select(
      expenses,
    )..where((e) => e.id.equals(id))).getSingle();
    await (update(expenses)..where((e) => e.id.equals(id))).write(
      ExpensesCompanion(
        deleted: const Value(true),
        updatedAt: Value(DateTime.now()),
        synced: const Value(false),
      ),
    );
    await log(
      'expense',
      'Xóa khoản ${old.kind == 'thu' ? 'thu' : 'chi'} ${old.category}',
      amount: old.amount,
    );
  }

  Stream<List<Expense>> watchExpenses(DateTime from, DateTime to) =>
      (select(expenses)
            ..where(
              (e) =>
                  e.deleted.equals(false) &
                  e.at.isBiggerOrEqualValue(from) &
                  e.at.isSmallerThanValue(to),
            )
            ..orderBy([(e) => OrderingTerm.desc(e.at)]))
          .watch();

  /// Lời / lỗ theo ngày (hoặc tháng): doanh thu, thu khác, chi, tiền nhập kho.
  Future<List<ProfitRow>> profitByPeriod(
    DateTime from,
    DateTime to, {
    bool monthly = false,
  }) async {
    DateTime k(DateTime t) =>
        monthly ? DateTime(t.year, t.month) : DateTime(t.year, t.month, t.day);
    final rows = <DateTime, ProfitRow>{};
    ProfitRow r(DateTime t) => rows.putIfAbsent(k(t), () => ProfitRow(k(t)));
    for (final c in await revenueByPeriod(from, to, monthly: monthly)) {
      r(c.period).revenue += c.total;
    }
    final ex =
        await (select(expenses)..where(
              (e) =>
                  e.deleted.equals(false) &
                  e.at.isBiggerOrEqualValue(from) &
                  e.at.isSmallerThanValue(to),
            ))
            .get();
    for (final e in ex) {
      if (e.kind == 'thu') {
        r(e.at).otherIncome += e.amount;
      } else {
        r(e.at).expense += e.amount;
      }
    }
    // Giá vốn theo nguyên liệu (bản 1.26): món có công thức tính theo lượng nguyên liệu
    // × giá nhập 1 đơn vị (phiếu nhập gần nhất trước lúc bán), cộng cả topping.
    final recipes = await recipeIndex();
    final ingCost = await ingredientCostHistory();
    final withRecipe = recipes.keys.toSet();
    if (recipes.isNotEmpty) {
      final sold = await customSelect(
        'SELECT oi.product_id AS pid, oi.quantity AS q, oi.variant AS v, '
        'o.paid_at AS t '
        'FROM order_items oi JOIN orders o ON o.id = oi.order_id '
        "WHERE o.status = 'paid' AND o.deleted = 0 AND oi.deleted = 0 "
        'AND o.paid_at >= ? AND o.paid_at < ?',
        variables: [Variable.withDateTime(from), Variable.withDateTime(to)],
        readsFrom: {orders, orderItems},
      ).get();
      for (final row in sold) {
        final t = row.read<DateTime>('t');
        final lines = IngredientStore.recipeForLine(
          recipes,
          row.read<String>('pid'),
          row.readNullable<String>('v'),
        );
        if (lines.isEmpty) continue;
        var c = 0.0;
        for (final l in lines) {
          c +=
              l.amount * IngredientStore.unitCostAt(ingCost[l.ingredientId], t);
        }
        r(t).stockCost += (c * row.read<int>('q')).round();
      }
    }
    // Món chưa có công thức: số món đã bán × giá nhập 1 đơn vị (kho kiểu cũ).
    final costs =
        await (select(stockEntries)
              ..where(
                (e) =>
                    e.deleted.equals(false) & e.unitCost.isBiggerThanValue(0),
              )
              ..orderBy([(e) => OrderingTerm(expression: e.createdAt)]))
            .get();
    if (costs.isNotEmpty) {
      final byProduct = <String, List<StockEntry>>{};
      for (final e in costs) {
        (byProduct[e.productId] ??= []).add(e);
      }
      final sold = await customSelect(
        'SELECT oi.product_id AS pid, oi.quantity AS q, o.paid_at AS t '
        'FROM order_items oi JOIN orders o ON o.id = oi.order_id '
        "WHERE o.status = 'paid' AND o.deleted = 0 AND oi.deleted = 0 "
        'AND o.paid_at >= ? AND o.paid_at < ?',
        variables: [Variable.withDateTime(from), Variable.withDateTime(to)],
        readsFrom: {orders, orderItems},
      ).get();
      for (final row in sold) {
        if (withRecipe.contains(row.read<String>('pid'))) continue;
        final list = byProduct[row.read<String>('pid')];
        if (list == null) continue;
        final t = row.read<DateTime>('t');
        var unit = list.first.unitCost;
        for (final e in list) {
          if (e.createdAt.isAfter(t)) break;
          unit = e.unitCost;
        }
        r(t).stockCost += unit * row.read<int>('q');
      }
    }
    return rows.values.toList()..sort((a, b) => b.period.compareTo(a.period));
  }

  /// Ghi chú cho một món trong đơn (VD: ít đường, ít đá). Rỗng = bỏ ghi chú.
  Future<void> setItemNote(String itemId, String note) async {
    await (update(orderItems)..where((i) => i.id.equals(itemId))).write(
      OrderItemsCompanion(
        note: Value(note.trim().isEmpty ? null : note.trim()),
        updatedAt: Value(DateTime.now()),
        synced: const Value(false),
      ),
    );
  }

  Future<void> addItem(String orderId, Product p) async {
    final item =
        await (select(orderItems)
              ..where(
                (i) =>
                    i.orderId.equals(orderId) &
                    i.productId.equals(p.id) &
                    i.variant.isNull() &
                    i.deleted.equals(false),
              )
              ..limit(1))
            .getSingleOrNull();
    await setItemQuantity(orderId, p, (item?.quantity ?? 0) + 1);
  }

  /// Chuyển đơn sang bàn khác. Bàn đích đang có khách thì gộp món vào đơn đó.
  /// Trả về id đơn sau khi chuyển/gộp.
  Future<String> moveOrder(
    String orderId,
    String targetLabel,
  ) => transaction(() async {
    final target = await openOrderAt(targetLabel, excludeId: orderId);
    final from = await (select(
      orders,
    )..where((o) => o.id.equals(orderId))).getSingle();
    await log(
      'move',
      '${target == null ? 'Chuyển' : 'Gộp'} ${from.tableLabel ?? 'đơn'} → $targetLabel',
      orderId: orderId,
      tableLabel: from.tableLabel,
      amount: from.total,
    );
    final now = DateTime.now();
    if (target == null) {
      await (update(orders)..where((o) => o.id.equals(orderId))).write(
        OrdersCompanion(
          tableLabel: Value(targetLabel),
          updatedAt: Value(now),
          synced: const Value(false),
        ),
      );
      return orderId;
    }
    await _mergeInto(orderId, target.id, targetLabel);
    return target.id;
  });

  /// Gộp món (và số khách) của đơn [fromId] vào đơn [targetId], đơn cũ đánh dấu hủy.
  Future<void> _mergeInto(
    String fromId,
    String targetId,
    String targetLabel,
  ) async {
    final now = DateTime.now();
    final items = await (select(
      orderItems,
    )..where((i) => i.orderId.equals(fromId) & i.deleted.equals(false))).get();
    for (final it in items) {
      final same =
          await (select(orderItems)
                ..where(
                  (i) =>
                      i.orderId.equals(targetId) &
                      i.productId.equals(it.productId) &
                      i.deleted.equals(false),
                )
                ..limit(1))
              .getSingleOrNull();
      if (same != null) {
        await (update(orderItems)..where((i) => i.id.equals(same.id))).write(
          OrderItemsCompanion(
            quantity: Value(same.quantity + it.quantity),
            updatedAt: Value(now),
            synced: const Value(false),
          ),
        );
        await (update(orderItems)..where((i) => i.id.equals(it.id))).write(
          OrderItemsCompanion(
            deleted: const Value(true),
            updatedAt: Value(now),
            synced: const Value(false),
          ),
        );
      } else {
        await (update(orderItems)..where((i) => i.id.equals(it.id))).write(
          OrderItemsCompanion(
            orderId: Value(targetId),
            updatedAt: Value(now),
            synced: const Value(false),
          ),
        );
      }
    }
    await (update(orders)..where((o) => o.id.equals(fromId))).write(
      OrdersCompanion(
        status: const Value('cancelled'),
        cancelReason: Value('Gộp vào $targetLabel'),
        updatedAt: Value(now),
        synced: const Value(false),
      ),
    );
    // Gộp: cộng số khách của 2 bàn.
    final exFrom = await orderExtraOf(fromId);
    final exTo = await orderExtraOf(targetId);
    if (exFrom != null || exTo != null) {
      await _saveExtra(
        targetId,
        guests: (exTo?.guests ?? 1) + (exFrom?.guests ?? 1),
        customer: (exTo?.customer?.isNotEmpty ?? false)
            ? exTo!.customer
            : exFrom?.customer,
      );
    }
    await _recalcOrder(targetId);
  }

  /// Hủy đơn: ghi lại lý do và người hủy để chủ quán xem trong Lịch sử bán.
  Future<void> cancelOrder(
    String orderId, {
    String? reason,
    String? staffId,
  }) async {
    await (update(orders)..where((o) => o.id.equals(orderId))).write(
      OrdersCompanion(
        status: const Value('cancelled'),
        cancelReason: Value(reason),
        cancelledBy: Value(staffId),
        updatedAt: Value(DateTime.now()),
        synced: const Value(false),
      ),
    );
    await recomputeIngredients();
    // Bàn trống tự hủy (không có món) thì không cần ghi.
    if (reason == null) return;
    final o = await (select(
      orders,
    )..where((t) => t.id.equals(orderId))).getSingle();
    await log(
      'cancel',
      'Hủy hóa đơn ${o.code} · Lý do: $reason',
      orderId: orderId,
      amount: o.total,
      staffId: staffId,
    );
  }

  /// Thu theo hình thức (tiền mặt / chuyển khoản) theo từng ngày hoặc từng tháng.
  Future<List<CashRow>> revenueByPeriod(
    DateTime from,
    DateTime to, {
    bool monthly = false,
  }) async {
    final rows = <DateTime, CashRow>{};
    for (final (o, _) in await paidOrders(from, to)) {
      final t = o.paidAt ?? o.createdAt;
      final k = monthly
          ? DateTime(t.year, t.month)
          : DateTime(t.year, t.month, t.day);
      final r = rows.putIfAbsent(k, () => CashRow(k));
      r.count++;
      r.discount += o.discount;
      switch (o.paymentMethod ?? 'cash') {
        case 'cash':
          r.cash += o.total;
        case 'transfer':
          r.transfer += o.total;
        case 'momo':
          r.momo += o.total;
        default:
          r.other += o.total;
      }
    }
    return rows.values.toList()..sort((a, b) => a.period.compareTo(b.period));
  }

  /// Tính tiền đơn đang mở: ghi nhận thanh toán và trừ kho.
  Future<void> payOrder(
    String orderId, {
    int discount = 0,
    String paymentMethod = 'cash',
  }) => transaction(() async {
    final items = await (select(
      orderItems,
    )..where((i) => i.orderId.equals(orderId) & i.deleted.equals(false))).get();
    if (items.isEmpty) throw ArgumentError('Đơn hàng chưa có món');
    final o = await (select(
      orders,
    )..where((t) => t.id.equals(orderId))).getSingle();
    if (o.status != 'open') throw StateError('Đơn này đã đóng');
    final now = DateTime.now();
    final sub = items.fold<int>(0, (s, i) => s + i.unitPrice * i.quantity);
    final disc = discount.clamp(0, sub);
    await (update(orders)..where((t) => t.id.equals(orderId))).write(
      OrdersCompanion(
        status: const Value('paid'),
        subtotal: Value(sub),
        discount: Value(disc),
        total: Value(sub - disc),
        paymentMethod: Value(paymentMethod),
        paidAt: Value(now),
        updatedAt: Value(now),
        synced: const Value(false),
      ),
    );
    await log(
      'pay',
      'Thanh toán ${o.code} (${paymentLogLabel(paymentMethod)})'
          '${disc > 0 ? ' · giảm ${formatMoney(disc)}' : ''}',
      orderId: orderId,
      tableLabel: o.tableLabel,
      amount: sub - disc,
    );
    for (final it in items) {
      await customUpdate(
        'UPDATE products SET stock_qty = stock_qty - ?, updated_at = ?, synced = 0 '
        'WHERE id = ? AND track_stock = 1',
        variables: [
          Variable.withReal(it.quantity.toDouble()),
          Variable.withDateTime(now),
          Variable.withString(it.productId),
        ],
        updates: {products},
      );
    }
    await recomputeIngredients();
  });

  Future<(Order, List<OrderItem>)> orderWithItems(String orderId) async {
    final o = await (select(
      orders,
    )..where((t) => t.id.equals(orderId))).getSingle();
    final items = await (select(
      orderItems,
    )..where((t) => t.orderId.equals(orderId))).get();
    return (o, items);
  }

  // ---------- Nhập kho ----------
  Future<List<Product>> stockProducts() =>
      (select(products)
            ..where((p) => p.trackStock.equals(true) & p.deleted.equals(false))
            ..orderBy([(p) => OrderingTerm(expression: p.name)]))
          .get();

  Stream<List<Product>> watchLowStock() =>
      (select(products)
            ..where(
              (p) =>
                  p.trackStock.equals(true) &
                  p.deleted.equals(false) &
                  p.active.equals(true) &
                  p.stockQty.isSmallerOrEqual(p.lowStockThreshold),
            )
            ..orderBy([(p) => OrderingTerm(expression: p.stockQty)]))
          .watch();

  Stream<List<(StockEntry, Product)>> watchStockHistory({int limit = 100}) {
    final q =
        select(stockEntries).join([
            innerJoin(products, products.id.equalsExp(stockEntries.productId)),
          ])
          ..where(stockEntries.deleted.equals(false))
          ..orderBy([OrderingTerm.desc(stockEntries.createdAt)])
          ..limit(limit);
    return q.watch().map(
      (rows) => [
        for (final r in rows)
          (r.readTable(stockEntries), r.readTable(products)),
      ],
    );
  }

  /// Tính lại tồn kho = tổng nhập - tổng đã bán (tính từ lần nhập đầu tiên).
  /// Chỉ áp dụng cho món có phiếu nhập. Không đánh dấu cần đồng bộ vì mỗi máy tự tính.
  Future<void> recomputeStock() async {
    await customUpdate(
      '''
UPDATE products SET stock_qty =
  (SELECT COALESCE(SUM(se.quantity), 0) FROM stock_entries se
     WHERE se.product_id = products.id AND se.deleted = 0)
  - (SELECT COALESCE(SUM(oi.quantity), 0) FROM order_items oi
       JOIN orders o ON o.id = oi.order_id
     WHERE oi.product_id = products.id AND oi.deleted = 0 AND o.deleted = 0
       AND o.status = 'paid'
       AND o.created_at >= (SELECT MIN(se2.created_at) FROM stock_entries se2
                              WHERE se2.product_id = products.id AND se2.deleted = 0))
WHERE track_stock = 1
  AND EXISTS (SELECT 1 FROM stock_entries se3 WHERE se3.product_id = products.id AND se3.deleted = 0)
''',
      updates: {products},
    );
    await recomputeIngredients();
  }

  // ---------- Nhân viên ----------
  Stream<List<StaffData>> watchAllStaff() =>
      (select(staff)
            ..where((s) => s.deleted.equals(false))
            ..orderBy([
              (s) =>
                  OrderingTerm(expression: s.active, mode: OrderingMode.desc),
              (s) => OrderingTerm(expression: s.name),
            ]))
          .watch();

  /// Sửa thông tin nhân viên. Trả về lỗi nếu thao tác làm quán không còn người quản lý nào.
  /// [permissions]: null = giữ nguyên, '' = theo vai trò, còn lại = danh sách quyền riêng.
  Future<String?> updateStaff(
    String id, {
    required String name,
    String? phone,
    required String role,
    required int hourlyRate,
    required bool active,
    String? newPinHash,
    String? permissions,
    String? username,
    String? newPasswordHash,
  }) async {
    final cur = await (select(
      staff,
    )..where((s) => s.id.equals(id))).getSingleOrNull();
    if (cur?.role == 'admin' && (role != 'admin' || !active)) {
      return 'Không thể đổi vai trò hoặc cho nghỉ tài khoản Admin';
    }
    if ((role != 'owner' && role != 'admin') || !active) {
      final managers =
          await (select(staff)..where(
                (s) =>
                    s.role.isIn(const ['owner', 'admin']) &
                    s.active.equals(true) &
                    s.deleted.equals(false) &
                    s.id.equals(id).not(),
              ))
              .get();
      if (managers.isEmpty) {
        return 'Quán phải còn ít nhất một Admin hoặc chủ quán đang hoạt động';
      }
    }
    await (update(staff)..where((s) => s.id.equals(id))).write(
      StaffCompanion(
        name: Value(name.trim()),
        phone: Value(phone),
        role: Value(role),
        hourlyRate: Value(hourlyRate),
        active: Value(active),
        pinHash: newPinHash == null ? const Value.absent() : Value(newPinHash),
        permissions: permissions == null
            ? const Value.absent()
            : Value(permissions.isEmpty ? null : permissions),
        username: username == null
            ? const Value.absent()
            : Value(username.isEmpty ? null : username),
        passwordHash: newPasswordHash == null
            ? const Value.absent()
            : Value(newPasswordHash),
        updatedAt: Value(DateTime.now()),
        synced: const Value(false),
      ),
    );
    return null;
  }

  /// Đổi mật khẩu (đã băm) của một người, đồng bộ lên server như các thay đổi khác.
  Future<void> setStaffPassword(String id, String hash) async {
    await (update(staff)..where((s) => s.id.equals(id))).write(
      StaffCompanion(
        passwordHash: Value(hash),
        updatedAt: Value(DateTime.now()),
        synced: const Value(false),
      ),
    );
  }

  /// Cách tính lương: theo giờ ('hour') hoặc theo ca ('shift', kèm lương 1 ca).
  Future<void> setPayMode(String staffId, String mode, int shiftRate) async {
    final cur = await (select(
      staff,
    )..where((s) => s.id.equals(staffId))).getSingleOrNull();
    if (cur == null) return;
    final m = mode == 'shift' ? 'shift' : 'hour';
    if ((cur.payMode ?? 'hour') == m && cur.shiftRate == shiftRate) return;
    await (update(staff)..where((s) => s.id.equals(staffId))).write(
      StaffCompanion(
        payMode: Value(m),
        shiftRate: Value(shiftRate),
        updatedAt: Value(DateTime.now()),
        synced: const Value(false),
      ),
    );
  }

  /// Tìm người theo tên đăng nhập (không phân biệt hoa thường).
  Future<StaffData?> staffByUsername(
    String username, {
    String? exceptId,
  }) async {
    final u = username.trim().toLowerCase();
    if (u.isEmpty) return null;
    final rows = await customSelect(
      'SELECT id FROM staff WHERE lower(username) = ? AND deleted = 0'
      '${exceptId == null ? '' : ' AND id <> ?'} LIMIT 1',
      variables: [Variable(u), if (exceptId != null) Variable(exceptId)],
      readsFrom: {staff},
    ).get();
    if (rows.isEmpty) return null;
    final id = rows.first.read<String>('id');
    return (select(staff)..where((s) => s.id.equals(id))).getSingle();
  }

  /// Tài khoản quán (email) là Admin. Bản cũ chưa có Admin: nâng chủ quán tạo đầu tiên lên Admin.
  Future<StaffData?> ensureAdmin() async {
    final admin =
        await (select(staff)
              ..where((s) => s.role.equals('admin') & s.deleted.equals(false))
              ..limit(1))
            .getSingleOrNull();
    if (admin != null) return admin;
    final rows = await customSelect(
      "SELECT id FROM staff WHERE role = 'owner' AND deleted = 0 "
      'ORDER BY active DESC, rowid LIMIT 1',
      readsFrom: {staff},
    ).get();
    if (rows.isEmpty) return null;
    final id = rows.first.read<String>('id');
    await (update(staff)..where((s) => s.id.equals(id))).write(
      StaffCompanion(
        role: const Value('admin'),
        active: const Value(true),
        updatedAt: Value(DateTime.now()),
        synced: const Value(false),
      ),
    );
    return (select(staff)..where((s) => s.id.equals(id))).getSingle();
  }

  // ---------- Ca làm việc ----------
  Stream<List<Shift>> watchShifts() =>
      (select(shifts)
            ..where((s) => s.deleted.equals(false))
            ..orderBy([(s) => OrderingTerm(expression: s.startTime)]))
          .watch();

  /// Ca [s] có trong ngày [day] không (theo thứ trong tuần hoặc ca riêng 1 ngày).
  static bool shiftOnDay(Shift s, DateTime day) {
    final d = (s.days ?? '').trim();
    if (d.isEmpty) return true;
    if (d.startsWith('D:')) return d == oneOffDays(day);
    return d.split(',').contains('${day.weekday}');
  }

  static String oneOffDays(DateTime day) =>
      'D:${day.year}-${day.month.toString().padLeft(2, '0')}-'
      '${day.day.toString().padLeft(2, '0')}';

  static bool isOneOff(Shift s) => (s.days ?? '').startsWith('D:');

  /// Trả về id ca.
  Future<String> saveShift({
    String? id,
    required String name,
    required String start,
    required String end,
    String? days,
  }) async {
    if (id == null) {
      final sid = newId();
      await into(shifts).insert(
        ShiftsCompanion.insert(
          id: sid,
          name: name.trim(),
          startTime: start,
          endTime: end,
          days: Value(days),
        ),
      );
      return sid;
    } else {
      await (update(shifts)..where((s) => s.id.equals(id))).write(
        ShiftsCompanion(
          name: Value(name.trim()),
          startTime: Value(start),
          endTime: Value(end),
          days: Value(days),
          updatedAt: Value(DateTime.now()),
          synced: const Value(false),
        ),
      );
      return id;
    }
  }

  Future<void> deleteShift(String id) =>
      (update(shifts)..where((s) => s.id.equals(id))).write(
        ShiftsCompanion(
          deleted: const Value(true),
          updatedAt: Value(DateTime.now()),
          synced: const Value(false),
        ),
      );

  /// Đăng ký ca theo ngày. Không đăng ký trùng.
  /// Chép lịch làm của tuần [fromWeek] sang tuần [toWeek] (bỏ qua người đã có ca đó).
  Future<int> copyWeekSchedule(DateTime fromWeek, DateTime toWeek) =>
      transaction(() async {
        final src =
            await (select(shiftRegistrations)..where(
                  (r) =>
                      r.deleted.equals(false) &
                      r.workDate.isBiggerOrEqualValue(dayOnly(fromWeek)) &
                      r.workDate.isSmallerThanValue(
                        dayOnly(fromWeek).add(const Duration(days: 7)),
                      ),
                ))
                .get();
        final shift = dayOnly(toWeek).difference(dayOnly(fromWeek));
        final byId = {for (final x in await select(shifts).get()) x.id: x};
        var n = 0;
        for (final r in src) {
          final sh = byId[r.shiftId];
          final to = r.workDate.add(shift);
          // Ca riêng 1 ngày và ca không có trong ngày đó thì không chép.
          if (sh == null || sh.deleted || !shiftOnDay(sh, to)) continue;
          await registerShift(r.staffId, r.shiftId, to);
          n++;
        }
        return n;
      });

  /// Xếp nhiều nhân viên vào một ca cho nhiều ngày cùng lúc.
  Future<void> bulkRegister(
    Iterable<String> staffIds,
    String shiftId,
    Iterable<DateTime> days,
  ) => transaction(() async {
    for (final d in days) {
      for (final id in staffIds) {
        await registerShift(id, shiftId, d);
      }
    }
  });

  Future<void> registerShift(
    String staffId,
    String shiftId,
    DateTime day,
  ) async {
    final d = dayOnly(day);
    final existing =
        await (select(shiftRegistrations)..where(
              (r) =>
                  r.staffId.equals(staffId) &
                  r.shiftId.equals(shiftId) &
                  r.workDate.equals(d) &
                  r.deleted.equals(false),
            ))
            .getSingleOrNull();
    if (existing != null) return;
    await into(shiftRegistrations).insert(
      ShiftRegistrationsCompanion.insert(
        id: newId(),
        staffId: staffId,
        shiftId: shiftId,
        workDate: d,
      ),
    );
  }

  Future<void> cancelRegistration(String id) =>
      (update(shiftRegistrations)..where((r) => r.id.equals(id))).write(
        ShiftRegistrationsCompanion(
          deleted: const Value(true),
          updatedAt: Value(DateTime.now()),
          synced: const Value(false),
        ),
      );

  Stream<List<(ShiftRegistration, StaffData)>> watchRegistrations(
    DateTime from,
    DateTime to,
  ) {
    final q =
        select(shiftRegistrations).join([
            innerJoin(staff, staff.id.equalsExp(shiftRegistrations.staffId)),
          ])
          ..where(
            shiftRegistrations.deleted.equals(false) &
                shiftRegistrations.workDate.isBiggerOrEqualValue(
                  dayOnly(from),
                ) &
                shiftRegistrations.workDate.isSmallerThanValue(dayOnly(to)),
          )
          ..orderBy([OrderingTerm(expression: staff.name)]);
    return q.watch().map(
      (rows) => [
        for (final r in rows)
          (r.readTable(shiftRegistrations), r.readTable(staff)),
      ],
    );
  }

  // ---------- Chấm công ----------
  Future<AttendanceData?> openAttendance(String staffId) =>
      (select(attendance)
            ..where(
              (a) =>
                  a.staffId.equals(staffId) &
                  a.checkOut.isNull() &
                  a.deleted.equals(false),
            )
            ..orderBy([(a) => OrderingTerm.desc(a.checkIn)])
            ..limit(1))
          .getSingleOrNull();

  /// Vào ca. Tự gắn với ca đã đăng ký hôm nay (nếu có). Đang trong ca thì không vào lại.
  /// Vào sớm trước giờ ca thì công tính từ giờ ca.
  Future<String> checkIn(String staffId, {DateTime? at, Shift? shift}) async {
    final open = await openAttendance(staffId);
    if (open != null) return open.id;
    final now = at ?? DateTime.now();
    var shiftId = shift?.id;
    if (shift == null) {
      final reg =
          await (select(shiftRegistrations)
                ..where(
                  (r) =>
                      r.staffId.equals(staffId) &
                      r.workDate.equals(dayOnly(now)) &
                      r.deleted.equals(false),
                )
                ..limit(1))
              .getSingleOrNull();
      shiftId = reg?.shiftId;
    }
    DateTime? paidFrom;
    if (shift != null) {
      final start = atTime(now, shift.startTime);
      if (now.isBefore(start)) paidFrom = start;
    }
    final id = newId();
    await into(attendance).insert(
      AttendanceCompanion.insert(
        id: id,
        staffId: staffId,
        checkIn: now,
        shiftId: Value(shiftId),
        paidFrom: Value(paidFrom),
      ),
    );
    return id;
  }

  /// Số phút sau giờ hết ca mà nhân viên chưa chấm công về thì bị khóa (0 = tắt).
  Future<int> lockAfterShiftMinutes() =>
      configInt('lock_after_shift_minutes', 30);

  /// Lúc nhân viên đang trong ca [a] bị khóa vì quên chấm công về,
  /// hoặc null nếu không khóa (không có ca nào để so, hoặc chủ quán tắt).
  Future<DateTime?> shiftLockAt(AttendanceData a) async {
    final mins = await lockAfterShiftMinutes();
    if (mins <= 0) return null;
    final day = dayOnly(a.checkIn);
    final all = await select(shifts).get();
    final byId = {for (final s in all) s.id: s};
    final regs =
        await (select(shiftRegistrations)..where(
              (r) =>
                  r.staffId.equals(a.staffId) &
                  r.deleted.equals(false) &
                  r.workDate.isBiggerOrEqualValue(
                    day.subtract(const Duration(days: 1)),
                  ) &
                  r.workDate.isSmallerThanValue(
                    day.add(const Duration(days: 2)),
                  ),
            ))
            .get();
    return computeShiftLockAt(
      checkIn: a.checkIn,
      registered: [
        for (final r in regs)
          if (byId[r.shiftId] case final s?) (s, dayOnly(r.workDate)),
        if (a.shiftId != null && byId[a.shiftId] != null)
          (byId[a.shiftId]!, day),
      ],
      dayShifts: [
        for (final s in all)
          if (!s.deleted && shiftOnDay(s, day)) s,
      ],
      lockMinutes: mins,
    );
  }

  /// Đánh dấu trong editLog của lượt app tự chấm công về.
  static const autoCheckoutMark = 'Tự động: chấm về';

  static bool isAutoCheckout(AttendanceData a) =>
      (a.editLog ?? '').contains(autoCheckoutMark);

  /// Các lượt nhân viên (role staff) còn đang trong ca mà đã quá giờ hết ca + số phút quy định.
  /// Trả về (lượt, giờ hết ca).
  Future<List<(AttendanceData, DateTime)>> overdueSessions({
    DateTime? now,
  }) async {
    final mins = await lockAfterShiftMinutes();
    if (mins <= 0) return const [];
    final t = now ?? DateTime.now();
    final q = select(attendance).join([
      innerJoin(staff, staff.id.equalsExp(attendance.staffId)),
    ])..where(attendance.checkOut.isNull() & attendance.deleted.equals(false));
    final out = <(AttendanceData, DateTime)>[];
    for (final r in await q.get()) {
      if (r.readTable(staff).role != 'staff') continue;
      final a = r.readTable(attendance);
      final lock = await shiftLockAt(a);
      if (lock == null || t.isBefore(lock)) continue;
      out.add((a, lock.subtract(Duration(minutes: mins))));
    }
    return out;
  }

  /// Quá giờ hết ca + số phút quy định mà nhân viên chưa chấm công về: app tự ghi giờ về
  /// bằng giờ hết ca, ghi "Tự động" vào lịch sử để chủ quán kiểm tra. Máy nào chạy trước
  /// cũng được, chạy lại không ghi đè (chỉ sửa lượt còn đang làm). Trả về số lượt đã chấm.
  Future<int> autoCheckOutOverdue({DateTime? now}) async {
    final t = now ?? DateTime.now();
    final mins = await lockAfterShiftMinutes();
    var n = 0;
    for (final (a, end) in await overdueSessions(now: t)) {
      String two(int v) => v.toString().padLeft(2, '0');
      final line =
          '${two(t.day)}/${two(t.month)} ${two(t.hour)}:${two(t.minute)} '
          '$autoCheckoutMark ${two(end.hour)}:${two(end.minute)} '
          '(quá giờ hết ca $mins phút chưa chấm công về)';
      n +=
          await (update(
            attendance,
          )..where((x) => x.id.equals(a.id) & x.checkOut.isNull())).write(
            AttendanceCompanion(
              checkOut: Value(end),
              editLog: Value(
                [if ((a.editLog ?? '').isNotEmpty) a.editLog!, line].join('\n'),
              ),
              updatedAt: Value(t),
              synced: const Value(false),
            ),
          );
    }
    return n;
  }

  /// Tính giờ khóa: lấy ca đăng ký đang chạy lúc vào ca (hoặc bắt đầu trong 3 tiếng sau đó),
  /// nối thêm các ca đăng ký liền nhau (ca sau bắt đầu trước giờ khóa của ca trước),
  /// khóa sau giờ hết ca cuối cùng [lockMinutes] phút. Không đăng ký ca nào lúc đó thì lấy
  /// ca của quán gần giờ vào nhất (giống cách tính lương). Không có ca nào thì không khóa.
  static DateTime? computeShiftLockAt({
    required DateTime checkIn,
    required List<(Shift, DateTime)> registered,
    required List<Shift> dayShifts,
    required int lockMinutes,
  }) {
    if (lockMinutes <= 0) return null;
    (DateTime, DateTime) span(Shift s, DateTime day) {
      final st = atTime(day, s.startTime);
      var en = atTime(day, s.endTime);
      if (!en.isAfter(st)) en = en.add(const Duration(days: 1)); // ca qua đêm
      return (st, en);
    }

    final grace = Duration(minutes: lockMinutes);
    final window = checkIn.add(const Duration(hours: 3));
    final spans = [for (final (s, d) in registered) span(s, d)];
    bool current((DateTime, DateTime) x) =>
        x.$2.isAfter(checkIn) && !x.$1.isAfter(window);
    var anchors = spans.where(current).toList();
    if (anchors.isEmpty) {
      // Không đăng ký ca lúc này: lấy ca của quán gần giờ vào nhất (lệch không quá 3 tiếng).
      final day = dayOnly(checkIn);
      (DateTime, DateTime)? best;
      var bestGap = const Duration(hours: 3, minutes: 1);
      for (final s in dayShifts) {
        final x = span(s, day);
        final gap = x.$1.difference(checkIn).abs();
        if (gap < bestGap && x.$2.isAfter(checkIn)) {
          best = x;
          bestGap = gap;
        }
      }
      if (best != null) anchors = [best];
    }
    if (anchors.isEmpty) return null;
    var end = anchors.map((x) => x.$2).reduce((a, b) => a.isAfter(b) ? a : b);
    // Ca liền nhau / chồng nhau: ca sau bắt đầu trước giờ khóa thì làm tiếp tới hết ca sau.
    var grew = true;
    while (grew) {
      grew = false;
      for (final x in spans) {
        if (!x.$1.isAfter(end.add(grace)) && x.$2.isAfter(end)) {
          end = x.$2;
          grew = true;
        }
      }
    }
    return end.add(grace);
  }

  Future<void> checkOut(String staffId, {DateTime? at}) async {
    final open = await openAttendance(staffId);
    if (open == null) return;
    await (update(attendance)..where((a) => a.id.equals(open.id))).write(
      AttendanceCompanion(
        checkOut: Value(at ?? DateTime.now()),
        updatedAt: Value(DateTime.now()),
        synced: const Value(false),
      ),
    );
  }

  /// Chủ quán sửa giờ vào / ra. Bắt buộc có lý do; lưu lại ai sửa, sửa gì.
  Future<String?> editAttendance(
    String id, {
    required DateTime checkIn,
    DateTime? checkOut,
    required String reason,
    required String editorName,
  }) async {
    if (reason.trim().isEmpty) return 'Phải ghi lý do sửa giờ';
    if (checkOut != null && !checkOut.isAfter(checkIn)) {
      return 'Giờ ra phải sau giờ vào';
    }
    final a = await (select(
      attendance,
    )..where((t) => t.id.equals(id))).getSingle();
    String two(int v) => v.toString().padLeft(2, '0');
    String t(DateTime? d) =>
        d == null ? '--' : '${two(d.hour)}:${two(d.minute)}';
    final now = DateTime.now();
    final line =
        '${two(now.day)}/${two(now.month)} ${t(now)} $editorName sửa: '
        'vào ${t(a.checkIn)}→${t(checkIn)}, ra ${t(a.checkOut)}→${t(checkOut)}. '
        'Lý do: ${reason.trim()}';
    await (update(attendance)..where((t) => t.id.equals(id))).write(
      AttendanceCompanion(
        checkIn: Value(checkIn),
        checkOut: Value(checkOut),
        paidFrom: const Value(null),
        editLog: Value(
          [if ((a.editLog ?? '').isNotEmpty) a.editLog!, line].join('\n'),
        ),
        updatedAt: Value(now),
        synced: const Value(false),
      ),
    );
    return null;
  }

  /// Chủ quán / Admin thêm giờ công phát sinh (làm ngoài giờ mà không chấm công được):
  /// thêm một lượt chấm công từ [from] đến [to], ghi lý do + người thêm.
  Future<String?> addExtraAttendance(
    String staffId, {
    required DateTime from,
    required DateTime to,
    required String reason,
    required String editorName,
  }) async {
    if (reason.trim().isEmpty) return 'Phải ghi lý do';
    if (!to.isAfter(from)) return 'Số giờ phải lớn hơn 0';
    if (to.difference(from).inHours > 24) return 'Tối đa 24 giờ một lần';
    String two(int v) => v.toString().padLeft(2, '0');
    String t(DateTime d) => '${two(d.hour)}:${two(d.minute)}';
    final now = DateTime.now();
    await into(attendance).insert(
      AttendanceCompanion.insert(
        id: newId(),
        staffId: staffId,
        checkIn: from,
        checkOut: Value(to),
        editLog: Value(
          '${two(now.day)}/${two(now.month)} ${t(now)} $editorName '
          '$extraAttendanceMark ${t(from)}-${t(to)}. Lý do: ${reason.trim()}',
        ),
      ),
    );
    return null;
  }

  static const extraAttendanceMark = 'thêm giờ phát sinh';

  static bool isExtraAttendance(AttendanceData a) =>
      (a.editLog ?? '').contains(extraAttendanceMark);

  /// Xóa một lượt giờ phát sinh (chỉ lượt do chủ quán thêm tay).
  Future<void> deleteExtraAttendance(String id) async {
    final a = await (select(
      attendance,
    )..where((t) => t.id.equals(id))).getSingleOrNull();
    if (a == null || !isExtraAttendance(a)) return;
    await (update(attendance)..where((t) => t.id.equals(id))).write(
      AttendanceCompanion(
        deleted: const Value(true),
        updatedAt: Value(DateTime.now()),
        synced: const Value(false),
      ),
    );
  }

  Stream<List<(AttendanceData, StaffData)>> watchAttendance(
    DateTime from,
    DateTime to,
  ) {
    final q =
        select(attendance)
            .join([innerJoin(staff, staff.id.equalsExp(attendance.staffId))])
          ..where(
            attendance.deleted.equals(false) &
                attendance.checkIn.isBiggerOrEqualValue(from) &
                attendance.checkIn.isSmallerThanValue(to),
          )
          ..orderBy([OrderingTerm.desc(attendance.checkIn)]);
    return q.watch().map(
      (rows) => [
        for (final r in rows) (r.readTable(attendance), r.readTable(staff)),
      ],
    );
  }

  // ---------- Báo cáo ----------
  Future<SalesReport> salesReport(DateTime from, DateTime to) async {
    final paid =
        await (select(orders)..where(
              (o) =>
                  o.status.equals('paid') &
                  o.deleted.equals(false) &
                  o.paidAt.isBiggerOrEqualValue(from) &
                  o.paidAt.isSmallerThanValue(to),
            ))
            .get();
    final byMethod = <String, int>{};
    for (final o in paid) {
      byMethod.update(
        o.paymentMethod ?? 'cash',
        (v) => v + o.total,
        ifAbsent: () => o.total,
      );
    }
    final qty = orderItems.quantity.sum();
    final amount = (orderItems.unitPrice * orderItems.quantity).sum();
    final top =
        await (selectOnly(orderItems)
              ..join([
                innerJoin(orders, orders.id.equalsExp(orderItems.orderId)),
              ])
              ..addColumns([orderItems.productName, qty, amount])
              ..where(
                orders.status.equals('paid') &
                    orders.deleted.equals(false) &
                    orders.paidAt.isBiggerOrEqualValue(from) &
                    orders.paidAt.isSmallerThanValue(to),
              )
              ..groupBy([orderItems.productName])
              ..orderBy([OrderingTerm.desc(amount)])
              ..limit(20))
            .map(
              (r) => (
                r.read(orderItems.productName)!,
                r.read(qty) ?? 0,
                r.read(amount) ?? 0,
              ),
            )
            .get();
    return SalesReport(
      orderCount: paid.length,
      revenue: paid.fold(0, (s, o) => s + o.total),
      discount: paid.fold(0, (s, o) => s + o.discount),
      byMethod: byMethod,
      topProducts: top,
    );
  }

  /// Ca đã đăng ký hôm nay của nhân viên.
  Future<List<Shift>> todayShifts(String staffId) async {
    final q =
        select(shiftRegistrations).join([
            innerJoin(shifts, shifts.id.equalsExp(shiftRegistrations.shiftId)),
          ])
          ..where(
            shiftRegistrations.staffId.equals(staffId) &
                shiftRegistrations.deleted.equals(false) &
                shiftRegistrations.workDate.equals(dayOnly(DateTime.now())),
          )
          ..orderBy([OrderingTerm(expression: shifts.startTime)]);
    return (await q.get()).map((r) => r.readTable(shifts)).toList();
  }

  /// Máy này có được dùng để nhân viên chấm công không (chống chấm công từ xa).
  Future<bool> isAttendanceDevice() async =>
      (await getSetting('attendance_device')) == '1';

  /// Đơn đã thanh toán trong khoảng thời gian, kèm tên thu ngân.
  Future<List<(Order, String)>> paidOrders(DateTime from, DateTime to) async {
    final q =
        select(orders)
            .join([innerJoin(staff, staff.id.equalsExp(orders.staffId))])
          ..where(
            orders.status.equals('paid') &
                orders.deleted.equals(false) &
                orders.paidAt.isBiggerOrEqualValue(from) &
                orders.paidAt.isSmallerThanValue(to),
          )
          ..orderBy([OrderingTerm(expression: orders.paidAt)]);
    return [
      for (final r in await q.get())
        (r.readTable(orders), r.readTable(staff).name),
    ];
  }

  /// Doanh số theo nhân viên thu ngân: staffId -> (số đơn, doanh thu).
  /// Lịch sử bán hàng: đơn đã thu (theo giờ thu) và tuỳ chọn đơn đã huỷ (theo giờ mở),
  /// kèm tên nhân viên và các món. Mới nhất lên đầu.
  Future<List<SaleRecord>> salesHistory(
    DateTime from,
    DateTime to, {
    bool includeCancelled = false,
  }) async {
    final paid =
        orders.status.equals('paid') &
        orders.paidAt.isBiggerOrEqualValue(from) &
        orders.paidAt.isSmallerThanValue(to);
    final cancelled =
        orders.status.equals('cancelled') &
        orders.createdAt.isBiggerOrEqualValue(from) &
        orders.createdAt.isSmallerThanValue(to);
    final q =
        select(orders)
            .join([leftOuterJoin(staff, staff.id.equalsExp(orders.staffId))])
          ..where(
            orders.deleted.equals(false) &
                (includeCancelled ? (paid | cancelled) : paid),
          );
    final rows = await q.get();
    final list = [
      for (final r in rows)
        (r.readTable(orders), r.readTableOrNull(staff)?.name ?? ''),
    ];
    final ids = [for (final (o, _) in list) o.id];
    final items = <String, List<OrderItem>>{};
    for (var i = 0; i < ids.length; i += 500) {
      final chunk = ids.sublist(i, i + 500 > ids.length ? ids.length : i + 500);
      for (final it in await (select(
        orderItems,
      )..where((t) => t.orderId.isIn(chunk) & t.deleted.equals(false))).get()) {
        (items[it.orderId] ??= []).add(it);
      }
    }
    final staffNames = {
      for (final st in await select(staff).get()) st.id: st.name,
    };
    final voids = await voidCounts(ids);
    final res = [
      for (final (o, name) in list)
        // Đơn hủy không có món (bàn mở rồi bỏ, hoặc đã gộp sang bàn khác) thì không hiện.
        if (o.status != 'cancelled' || (items[o.id]?.isNotEmpty ?? false))
          SaleRecord(
            o,
            name,
            items[o.id] ?? const [],
            cancelledByName: staffNames[o.cancelledBy],
            voided: voids[o.id] ?? 0,
          ),
    ]..sort((a, b) => b.time.compareTo(a.time));
    return res;
  }

  Future<Map<String, (int, int)>> salesByStaff(
    DateTime from,
    DateTime to,
  ) async {
    final m = <String, (int, int)>{};
    for (final (o, _) in await paidOrders(from, to)) {
      final cur = m[o.staffId] ?? (0, 0);
      m[o.staffId] = (cur.$1 + 1, cur.$2 + o.total);
    }
    return m;
  }

  Future<List<(StockEntry, Product)>> stockEntriesBetween(
    DateTime from,
    DateTime to,
  ) async {
    final q =
        select(stockEntries).join([
            innerJoin(products, products.id.equalsExp(stockEntries.productId)),
          ])
          ..where(
            stockEntries.deleted.equals(false) &
                stockEntries.createdAt.isBiggerOrEqualValue(from) &
                stockEntries.createdAt.isSmallerThanValue(to),
          )
          ..orderBy([OrderingTerm(expression: stockEntries.createdAt)]);
    return [
      for (final r in await q.get())
        (r.readTable(stockEntries), r.readTable(products)),
    ];
  }

  /// Giờ công và tiền công từng nhân viên trong khoảng thời gian (chỉ tính lượt đã ra ca).
  /// Đánh giá từng lượt chấm công (đã ra ca) trong khoảng: ca nào, trễ / về sớm bao nhiêu,
  /// có được tròn ca không, giờ và số ca được tính.
  Future<Map<String, SessionEval>> sessionEvals(
    DateTime from,
    DateTime to,
  ) async {
    final rows = await watchAttendance(from, to).first;
    final late = await configInt('late_minutes', 5);
    final round = await configInt('round_minutes', 15);
    final roundLate = await configInt('round_late_minutes', round);
    final roundEarly = await configInt('round_early_minutes', round);
    final all = await select(shifts).get();
    final byId = {for (final s in all) s.id: s};
    final live = all.where((s) => !s.deleted).toList();
    final regs =
        await (select(shiftRegistrations)..where(
              (r) =>
                  r.deleted.equals(false) &
                  r.workDate.isBiggerOrEqualValue(
                    dayOnly(from).subtract(const Duration(days: 1)),
                  ) &
                  r.workDate.isSmallerThanValue(to),
            ))
            .get();
    final regMap = <String, List<Shift>>{};
    for (final r in regs) {
      final sh = byId[r.shiftId];
      if (sh == null) continue;
      (regMap['${r.staffId}|${dayOnly(r.workDate)}'] ??= []).add(sh);
    }
    final out = <String, SessionEval>{};
    for (final (a, _) in rows) {
      if (a.checkOut == null) continue;
      final day = dayOnly(a.checkIn);
      out[a.id] = evaluateSession(
        a,
        registered: [
          ...?regMap['${a.staffId}|$day'],
          if (a.shiftId != null && byId[a.shiftId] != null) byId[a.shiftId]!,
        ],
        dayShifts: [
          for (final s in live)
            if (shiftOnDay(s, day)) s,
        ],
        lateMinutes: late,
        roundLateMinutes: roundLate,
        roundEarlyMinutes: roundEarly,
      );
    }
    return out;
  }

  /// Một lượt chấm công so với ca: ca đăng ký trong ngày (trùng giờ làm), không có thì ca
  /// gần giờ vào nhất (lệch không quá 3 tiếng). Trễ / về sớm trong [roundMinutes] phút
  /// thì vẫn tính đủ giờ của ca (tròn ca); trễ quá [lateMinutes] phút thì đếm là đi trễ.
  static SessionEval evaluateSession(
    AttendanceData a, {
    required List<Shift> registered,
    required List<Shift> dayShifts,
    int lateMinutes = 5,
    int roundLateMinutes = 15,
    int roundEarlyMinutes = 15,
  }) {
    final ci = a.checkIn;
    final co = a.checkOut ?? ci;
    final actual = workedHours(a, co);
    final day = dayOnly(ci);
    (DateTime, DateTime) span(Shift s) {
      final st = atTime(day, s.startTime);
      var en = atTime(day, s.endTime);
      if (!en.isAfter(st)) en = en.add(const Duration(days: 1)); // ca qua đêm
      return (st, en);
    }

    final seen = <String>{};
    final reg = [
      for (final s in registered)
        if (seen.add(s.id)) s,
    ];
    var picked = [
      for (final s in reg)
        if (span(s).$1.isBefore(co) && span(s).$2.isAfter(ci)) s,
    ];
    if (picked.isEmpty) {
      Shift? best;
      var bestGap = const Duration(hours: 3, minutes: 1);
      for (final s in [...reg, ...dayShifts]) {
        final gap = span(s).$1.difference(ci).abs();
        if (gap < bestGap) {
          best = s;
          bestGap = gap;
        }
      }
      if (best != null) picked = [best];
    }
    if (picked.isEmpty) {
      return SessionEval(hours: actual, extraHours: actual);
    }
    picked.sort((x, y) => span(x).$1.compareTo(span(y).$1));
    final start = span(picked.first).$1;
    final end = span(picked.last).$2;
    final shiftHours = picked.fold<double>(
      0,
      (t, s) => t + hoursBetween(span(s).$1, span(s).$2),
    );
    final lateM = ci.isAfter(start) ? ci.difference(start).inMinutes : 0;
    final earlyM = co.isBefore(end) ? end.difference(co).inMinutes : 0;
    final full = lateM <= roundLateMinutes && earlyM <= roundEarlyMinutes;
    final hours = full ? (actual > shiftHours ? actual : shiftHours) : actual;
    final units = full
        ? picked.length.toDouble()
        : (shiftHours <= 0
              ? 0.0
              : (actual > shiftHours ? shiftHours : actual) /
                    shiftHours *
                    picked.length);
    return SessionEval(
      shifts: picked,
      hours: hours,
      shiftUnits: units,
      extraHours: hours > shiftHours ? hours - shiftHours : 0,
      lateMinutes: lateM,
      earlyMinutes: earlyM,
      late: lateM > lateMinutes,
      early: earlyM > lateMinutes,
      rounded: full && (lateM > 0 || earlyM > 0),
    );
  }

  Future<List<StaffHours>> staffHours(DateTime from, DateTime to) async {
    final rows = await watchAttendance(from, to).first;
    final evals = await sessionEvals(from, to);
    final map = <String, StaffHours>{};
    for (final (a, s) in rows) {
      final e = evals[a.id];
      if (e == null) continue;
      (map[s.id] ??= StaffHours(s)).add(e);
    }
    final adj = await adjustments(from, to);
    if (adj.isNotEmpty) {
      final people = {for (final st in await select(staff).get()) st.id: st};
      for (final x in adj) {
        final st = people[x.staffId];
        if (st == null) continue;
        (map[st.id] ??= StaffHours(st)).adjust(x);
      }
    }
    return map.values.toList()
      ..sort((a, b) => a.staff.name.compareTo(b.staff.name));
  }

  // ---------- Thưởng / phạt / ứng lương ----------
  Future<List<PayAdjustment>> adjustments(
    DateTime from,
    DateTime to, {
    String? staffId,
  }) =>
      (select(payAdjustments)
            ..where(
              (x) =>
                  x.deleted.equals(false) &
                  x.month.isBiggerOrEqualValue(
                    DateTime(from.year, from.month),
                  ) &
                  x.month.isSmallerThanValue(to) &
                  (staffId == null
                      ? const Constant(true)
                      : x.staffId.equals(staffId)),
            )
            ..orderBy([(x) => OrderingTerm(expression: x.at)]))
          .get();

  Future<void> addAdjustment({
    required String staffId,
    required DateTime month,
    required String kind,
    required int amount,
    String? note,
    String? createdBy,
  }) async {
    final now = DateTime.now();
    await into(payAdjustments).insert(
      PayAdjustmentsCompanion.insert(
        id: newId(),
        staffId: staffId,
        month: DateTime(month.year, month.month),
        kind: kind,
        amount: amount,
        note: Value((note ?? '').trim().isEmpty ? null : note!.trim()),
        createdBy: Value(createdBy),
        at: now,
        updatedAt: Value(now),
      ),
    );
  }

  Future<void> deleteAdjustment(String id) =>
      (update(payAdjustments)..where((x) => x.id.equals(id))).write(
        PayAdjustmentsCompanion(
          deleted: const Value(true),
          updatedAt: Value(DateTime.now()),
          synced: const Value(false),
        ),
      );
}

/// Tên hình thức thanh toán ghi trong nhật ký thao tác.
String paymentLogLabel(String? m) => switch (m) {
  'transfer' => 'chuyển khoản ngân hàng',
  'momo' => 'MoMo',
  _ => 'tiền mặt',
};

DateTime dayOnly(DateTime d) => DateTime(d.year, d.month, d.day);

/// Giờ công của một lượt chấm (tính từ giờ ca nếu vào sớm).
double workedHours(AttendanceData a, DateTime end) =>
    hoursBetween(a.paidFrom ?? a.checkIn, end);

/// Ngày của [day] lúc giờ 'HH:mm'.
DateTime atTime(DateTime day, String hhmm) {
  final p = hhmm.split(':');
  return DateTime(
    day.year,
    day.month,
    day.day,
    int.tryParse(p[0]) ?? 0,
    p.length > 1 ? int.tryParse(p[1]) ?? 0 : 0,
  );
}

double hoursBetween(DateTime a, DateTime b) =>
    b.isBefore(a) ? 0 : b.difference(a).inMinutes / 60.0;

class SalesReport {
  const SalesReport({
    required this.orderCount,
    required this.revenue,
    required this.discount,
    required this.byMethod,
    required this.topProducts,
  });
  final int orderCount;
  final int revenue;
  final int discount;
  final Map<String, int> byMethod;
  final List<(String name, int qty, int amount)> topProducts;
}

class StaffHours {
  StaffHours(this.staff);
  final StaffData staff;
  double hours = 0;
  int sessions = 0;

  /// Số ca (có thể lẻ nếu thiếu giờ quá mức tròn ca).
  double shiftUnits = 0;

  /// Giờ ngoài ca (không khớp ca nào, hoặc làm thêm sau ca): tính theo lương giờ.
  double extraHours = 0;
  int lateCount = 0;
  int lateMinutes = 0;
  int earlyCount = 0;
  int earlyMinutes = 0;

  bool get byShift => staff.payMode == 'shift';

  void add(SessionEval e) {
    sessions++;
    hours += e.hours;
    shiftUnits += e.shiftUnits;
    extraHours += e.extraHours;
    if (e.late) {
      lateCount++;
      lateMinutes += e.lateMinutes;
    }
    if (e.early) {
      earlyCount++;
      earlyMinutes += e.earlyMinutes;
    }
  }

  int get pay => byShift
      ? (shiftUnits * staff.shiftRate + extraHours * staff.hourlyRate).round()
      : (hours * staff.hourlyRate).round();

  int bonus = 0;
  int penalty = 0;
  int advance = 0;
  final List<PayAdjustment> items = [];

  void adjust(PayAdjustment x) {
    items.add(x);
    switch (x.kind) {
      case 'thuong':
        bonus += x.amount;
      case 'phat':
        penalty += x.amount;
      case 'ung':
        advance += x.amount;
    }
  }

  /// Thực lãnh = lương + thưởng − phạt − đã ứng.
  int get net => pay + bonus - penalty - advance;
}

/// Loại thao tác trong Nhật ký.
const activityLabels = {
  'item_add': 'Thêm món',
  'item_reduce': 'Bớt món',
  'item_delete': 'Xóa món',
  'item_price': 'Giảm giá món',
  'discount': 'Giảm giá',
  'pay': 'Bán (thanh toán)',
  'cancel': 'Hủy hóa đơn',
  'move': 'Chuyển / gộp bàn',
  'order_delete': 'Xóa hẳn đơn',
  'menu_add': 'Thêm món vào menu',
  'menu_price': 'Sửa giá menu',
  'menu_edit': 'Sửa / xóa món menu',
  'stock': 'Nhập kho',
  'stock_edit': 'Sửa phiếu nhập',
  'stock_delete': 'Xóa phiếu nhập',
  'expense': 'Thu chi',
};

const adjustmentLabels = {
  'thuong': 'Thưởng',
  'phat': 'Phạt',
  'ung': 'Ứng lương',
};

/// Kết quả so một lượt chấm công với ca làm.
class SessionEval {
  const SessionEval({
    this.shifts = const [],
    required this.hours,
    this.shiftUnits = 0,
    this.extraHours = 0,
    this.lateMinutes = 0,
    this.earlyMinutes = 0,
    this.late = false,
    this.early = false,
    this.rounded = false,
  });
  final List<Shift> shifts;
  final double hours;
  final double shiftUnits;
  final double extraHours;
  final int lateMinutes;
  final int earlyMinutes;
  final bool late;
  final bool early;

  /// Trễ / về sớm nhưng trong mức cho phép nên vẫn tính đủ ca.
  final bool rounded;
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

/// Một đơn trong lịch sử bán hàng.
/// Một dòng báo cáo lời / lỗ.
class ProfitRow {
  ProfitRow(this.period);
  final DateTime period;
  int revenue = 0;
  int otherIncome = 0;
  int expense = 0;
  int stockCost = 0;
  int get totalIn => revenue + otherIncome;
  int get totalOut => expense + stockCost;
  int get profit => totalIn - totalOut;
}

/// Số liệu để chốt ca: từ lần chốt trước tới giờ.
class ShiftCash {
  ShiftCash({
    required this.from,
    required this.openingCash,
    required this.cash,
    required this.transfer,
    this.momo = 0,
    required this.count,
    this.items = const [],
    this.dayExpense = 0,
  });
  final DateTime from;
  final int openingCash;
  final int cash;

  /// Các khoản thu chi trong ca (kèm tên người nhập).
  final List<(Expense, String)> items;

  /// Tổng chi cả ngày hôm nay (để đối chiếu).
  final int dayExpense;

  int get expense =>
      items.where((x) => x.$1.kind == 'chi').fold(0, (a, x) => a + x.$1.amount);
  int get otherIncome =>
      items.where((x) => x.$1.kind == 'thu').fold(0, (a, x) => a + x.$1.amount);

  /// Tất cả chuyển khoản (ngân hàng + MoMo).
  final int transfer;

  /// Phần chuyển khoản qua MoMo (đã nằm trong [transfer]).
  final int momo;
  final int count;
  int get expected => openingCash + cash + otherIncome - expense;
}

extension CashClosingMath on CashClosing {
  /// Két phải có = đầu ca + bán tiền mặt + thu khác − chi trong ca.
  int get expected => openingCash + cashSales + otherIncome - expenseTotal;
  int get diff => counted - expected;

  /// Tổng tiền ca = tiền mặt đếm được trong két + chuyển khoản (NH + MoMo).
  int get totalMoney => counted + transferSales;
}

class CashRow {
  CashRow(this.period);
  final DateTime period; // ngày (hoặc tháng)
  int cash = 0;
  int transfer = 0; // chuyển khoản ngân hàng
  int momo = 0;
  int other = 0;
  int count = 0;
  int discount = 0;
  int get total => cash + transfer + momo + other;
}

class SaleRecord {
  SaleRecord(
    this.order,
    this.staffName,
    this.items, {
    this.cancelledByName,
    this.voided = 0,
  });
  final Order order;

  /// Số món đã bị bớt / xóa khỏi đơn (có lý do, xem trong chi tiết).
  final int voided;
  final String? cancelledByName;
  final String staffName;
  final List<OrderItem> items;

  DateTime get time => order.paidAt ?? order.createdAt;
  bool get cancelled => order.status == 'cancelled';
  int get itemCount => items.fold(0, (a, i) => a + i.quantity);
}
