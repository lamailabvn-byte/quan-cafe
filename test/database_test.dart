import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quan_cafe/auth/auth_service.dart';
import 'package:quan_cafe/data/database.dart';

void main() {
  late AppDatabase db;
  late AuthService auth;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    auth = AuthService(db);
  });
  tearDown(() => db.close());

  test('tạo sẵn 3 mục Cha và 3 ca', () async {
    final roots = await db.rootCategories();
    expect(roots.map((c) => c.name), ['Đồ uống', 'Cơm', 'Đồ ăn vặt']);
    expect(await db.select(db.shifts).get(), hasLength(3));
  });

  test('thêm danh mục con dưới mục Cha', () async {
    final drinks = (await db.rootCategories()).first;
    await db
        .into(db.categories)
        .insert(
          CategoriesCompanion.insert(
            id: newId(),
            name: 'Cà phê',
            parentId: Value(drinks.id),
          ),
        );
    final children = await db.childCategories(drinks.id);
    expect(children.single.name, 'Cà phê');
  });

  test('chủ quán đăng nhập bằng PIN, sai PIN bị từ chối', () async {
    expect(await db.hasOwner(), isFalse);
    final owner = await auth.createStaff(
      name: 'Lâm',
      pin: '1234',
      role: Role.owner,
    );
    expect(await db.hasOwner(), isTrue);
    expect(await auth.login(owner.id, '0000'), isFalse);
    expect(await auth.login(owner.id, '1234'), isTrue);
    expect(auth.can(Permission.manageStaff), isTrue);
  });

  test('nhân viên chỉ có quyền bán, chấm công, chọn ca', () async {
    final s = await auth.createStaff(name: 'An', pin: '5678', role: Role.staff);
    await auth.login(s.id, '5678');
    expect(auth.can(Permission.sell), isTrue);
    expect(auth.can(Permission.manageMenu), isFalse);
    expect(auth.can(Permission.viewReports), isFalse);
  });

  test('PIN không hợp lệ bị từ chối', () {
    expect(
      () => auth.createStaff(name: 'X', pin: '12', role: Role.staff),
      throwsArgumentError,
    );
  });

  test('nhập kho cộng số lượng và hết cảnh báo', () async {
    final cat = (await db.rootCategories())[2];
    final pid = newId();
    await db
        .into(db.products)
        .insert(
          ProductsCompanion.insert(
            id: pid,
            categoryId: cat.id,
            name: 'Bánh tráng trộn',
            price: 20000,
            trackStock: const Value(true),
            stockQty: const Value(2),
          ),
        );
    expect((await db.lowStockProducts()).single.id, pid);
    await db.addStock(productId: pid, quantity: 20, unitCost: 10000);
    expect(await db.lowStockProducts(), isEmpty);
    final p = await (db.select(
      db.products,
    )..where((t) => t.id.equals(pid))).getSingle();
    expect(p.stockQty, 22);
    expect(p.synced, isFalse);
  });

  test('đổi tài khoản quán: xóa dữ liệu quán, giữ cài đặt máy in, có lại danh mục mặc định', () async {
    final db = AppDatabase(NativeDatabase.memory());
    final roots = await db.rootCategories();
    await db.addCategory('Cà phê', parentId: roots.first.id);
    await db.setSetting('printer_name', 'XP-80');
    await db.setSetting('shop_name', 'Quán cũ');
    await db.resetLocalShopData();
    expect(await db.getSetting('printer_name'), 'XP-80');
    expect(await db.getSetting('shop_name'), isNull);
    expect((await db.rootCategories()).length, 3);
    expect(await db.hasOwner(), isFalse);
    await db.close();
  });

  test('đăng nhập tài khoản quán xong vào luôn quyền chủ quán, không cần PIN', () async {
    final db = AppDatabase(NativeDatabase.memory());
    final auth = AuthService(db);
    expect(await auth.loginOwnerByAccount(), isFalse);
    await auth.createStaff(name: 'An', pin: '1111', role: Role.staff);
    await auth.createStaff(name: 'Admin', pin: '1234', role: Role.owner);
    expect(await auth.loginOwnerByAccount(), isTrue);
    expect(auth.current!.name, 'Admin');
    expect(auth.isOwner, isTrue);
    final again = AuthService(db);
    await again.restore();
    expect(again.current!.name, 'Admin');
    await db.close();
  });
}
