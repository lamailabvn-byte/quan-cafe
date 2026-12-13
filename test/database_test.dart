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
      role: Role.admin,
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

  test(
    'đăng nhập tài khoản quán: chủ quán cũ thành Admin, vào luôn không cần PIN',
    () async {
      final db = AppDatabase(NativeDatabase.memory());
      final auth = AuthService(db);
      expect(await auth.loginAdminByAccount(), isFalse);
      await auth.createStaff(name: 'An', pin: '1111', role: Role.staff);
      await auth.createStaff(name: 'Admin', pin: '1234', role: Role.owner);
      await auth.createStaff(name: 'Chủ 2', pin: '2222', role: Role.owner);
      expect(await auth.loginAdminByAccount(), isTrue);
      expect(auth.current!.name, 'Admin');
      expect(auth.current!.role, 'admin');
      expect(auth.isAdmin, isTrue);
      expect(auth.can(Permission.manageStaff), isTrue);
      // Chỉ 1 người được nâng lên Admin.
      final roles =
          (await db.select(db.staff).get()).map((s) => s.role).toList()..sort();
      expect(roles, ['admin', 'owner', 'staff']);
      final again = AuthService(db);
      await again.restore();
      expect(again.current!.name, 'Admin');
      await db.close();
    },
  );

  test(
    'phân quyền: mặc định theo vai trò, Admin chọn quyền riêng từng người',
    () async {
      final db = AppDatabase(NativeDatabase.memory());
      final auth = AuthService(db);
      final an = await auth.createStaff(
        name: 'An',
        pin: '1111',
        role: Role.staff,
      );
      final chu = await auth.createStaff(
        name: 'Chủ',
        pin: '2222',
        role: Role.owner,
      );
      await auth.login(an.id, '1111');
      expect(auth.can(Permission.sell), isTrue);
      expect(auth.can(Permission.viewReports), isFalse);
      expect(auth.can(Permission.manageStaff), isFalse);
      await auth.login(chu.id, '2222');
      expect(auth.can(Permission.viewReports), isTrue);
      expect(auth.can(Permission.manageStaff), isFalse);
      // Admin cho An xem báo cáo, bỏ quyền hủy hóa đơn.
      await db.updateStaff(
        an.id,
        name: an.name,
        role: 'staff',
        hourlyRate: 0,
        active: true,
        permissions: AuthService.encodePermissions({
          Permission.sell,
          Permission.viewReports,
        }),
      );
      await auth.login(an.id, '1111');
      expect(auth.can(Permission.viewReports), isTrue);
      expect(auth.can(Permission.cancelOrder), isFalse);
      // Trở về mặc định.
      await db.updateStaff(
        an.id,
        name: an.name,
        role: 'staff',
        hourlyRate: 0,
        active: true,
        permissions: '',
      );
      await auth.refreshCurrent();
      expect(
        auth.can(Permission.cancelOrder),
        isFalse,
      ); // v1.13: nhân viên mặc định không bớt/hủy được
      expect(auth.can(Permission.viewReports), isFalse);
      // Không đổi vai trò hay cho nghỉ Admin được.
      final admin = await db.ensureAdmin();
      expect(admin!.id, chu.id);
      expect(
        await db.updateStaff(
          chu.id,
          name: 'Chủ',
          role: 'staff',
          hourlyRate: 0,
          active: true,
        ),
        isNotNull,
      );
      await db.close();
    },
  );
}
