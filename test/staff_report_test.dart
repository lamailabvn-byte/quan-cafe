import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quan_cafe/auth/auth_service.dart';
import 'package:quan_cafe/data/database.dart';

void main() {
  late AppDatabase db;
  late AuthService auth;
  late StaffData owner;
  late StaffData an;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    auth = AuthService(db);
    owner = await auth.createStaff(name: 'Lâm', pin: '1111', role: Role.owner);
    an = await auth.createStaff(
      name: 'An',
      pin: '2222',
      role: Role.staff,
      hourlyRate: 25000,
    );
  });
  tearDown(() => db.close());

  test('không cho bỏ chủ quán cuối cùng', () async {
    final err = await db.updateStaff(
      owner.id,
      name: 'Lâm',
      role: 'staff',
      hourlyRate: 0,
      active: true,
    );
    expect(err, isNotNull);
    expect(
      await db.updateStaff(
        an.id,
        name: 'An',
        role: 'staff',
        hourlyRate: 30000,
        active: false,
      ),
      isNull,
    );
  });

  test('đổi PIN', () async {
    await db.updateStaff(
      an.id,
      name: 'An',
      role: 'staff',
      hourlyRate: 25000,
      active: true,
      newPinHash: AuthService.hashPin(an.id, '9999'),
    );
    expect(await auth.login(an.id, '2222'), isFalse);
    expect(await auth.login(an.id, '9999'), isTrue);
  });

  test('đăng ký ca không trùng, hủy được', () async {
    final shift = (await db.watchShifts().first).first;
    final day = DateTime(2026, 12, 5, 15, 30);
    await db.registerShift(an.id, shift.id, day);
    await db.registerShift(an.id, shift.id, day);
    var regs = await db
        .watchRegistrations(DateTime(2026, 12, 1), DateTime(2026, 12, 8))
        .first;
    expect(regs, hasLength(1));
    expect(regs.single.$1.workDate, DateTime(2026, 12, 5));
    await db.cancelRegistration(regs.single.$1.id);
    regs = await db
        .watchRegistrations(DateTime(2026, 12, 1), DateTime(2026, 12, 8))
        .first;
    expect(regs, isEmpty);
  });

  test(
    'chấm công: vào ca gắn ca đã đăng ký, ra ca, tính giờ và tiền công',
    () async {
      final shift = (await db.watchShifts().first).first;
      final day = DateTime(2026, 12, 5);
      await db.registerShift(an.id, shift.id, day);
      await db.checkIn(an.id, at: DateTime(2026, 12, 5, 6, 0));
      await db.checkIn(
        an.id,
        at: DateTime(2026, 12, 5, 6, 5),
      ); // bấm lại không tạo lượt mới
      await db.checkOut(an.id, at: DateTime(2026, 12, 5, 12, 30));
      await db.checkIn(an.id, at: DateTime(2026, 12, 6, 18, 0));
      await db.checkOut(an.id, at: DateTime(2026, 12, 6, 21, 0));
      await db.checkIn(
        an.id,
        at: DateTime(2026, 12, 7, 6, 0),
      ); // chưa ra ca: không tính

      final rows = await db
          .watchAttendance(DateTime(2026, 12, 5), DateTime(2026, 12, 6))
          .first;
      expect(rows.single.$1.shiftId, shift.id);

      final hours = await db.staffHours(
        DateTime(2026, 12, 1),
        DateTime(2026, 12, 31),
      );
      expect(hours.single.hours, 9.5);
      expect(hours.single.sessions, 2);
      expect(hours.single.pay, 237500);
      expect(await db.openAttendance(an.id), isNotNull);
    },
  );

  test('báo cáo doanh thu theo khoảng ngày và món bán chạy', () async {
    final drinks = (await db.rootCategories()).first;
    final cf = await db.saveProduct(
      categoryId: drinks.id,
      name: 'Cà phê',
      price: 20000,
    );
    final tea = await db.saveProduct(
      categoryId: drinks.id,
      name: 'Trà',
      price: 15000,
    );
    await db.checkout(
      staffId: an.id,
      discount: 5000,
      lines: [
        CheckoutLine(
          productId: cf,
          name: 'Cà phê',
          unitPrice: 20000,
          quantity: 3,
        ),
      ],
    );
    await db.checkout(
      staffId: an.id,
      paymentMethod: 'transfer',
      lines: [
        CheckoutLine(
          productId: tea,
          name: 'Trà',
          unitPrice: 15000,
          quantity: 1,
        ),
        CheckoutLine(
          productId: cf,
          name: 'Cà phê',
          unitPrice: 20000,
          quantity: 1,
        ),
      ],
    );
    final now = DateTime.now();
    final r = await db.salesReport(
      dayOnly(now),
      dayOnly(now).add(const Duration(days: 1)),
    );
    expect(r.orderCount, 2);
    expect(r.revenue, 55000 + 35000);
    expect(r.discount, 5000);
    expect(r.byMethod, {'cash': 55000, 'transfer': 35000});
    expect(r.topProducts.first, ('Cà phê', 4, 80000));
    final empty = await db.salesReport(DateTime(2020), DateTime(2020, 2));
    expect(empty.orderCount, 0);
  });

  test('lịch sử nhập kho và danh sách sắp hết', () async {
    final snacks = (await db.rootCategories())[2];
    final p = await db.saveProduct(
      categoryId: snacks.id,
      name: 'Snack',
      price: 10000,
      trackStock: true,
      stockQty: 1,
    );
    expect((await db.watchLowStock().first).single.id, p);
    await db.addStock(
      productId: p,
      quantity: 30,
      unitCost: 6000,
      supplier: 'Đại lý A',
    );
    expect(await db.watchLowStock().first, isEmpty);
    final h = await db.watchStockHistory().first;
    expect(h, hasLength(2)); // tồn đầu + lần nhập
    expect(h.map((e) => e.$1.note), contains('Tồn đầu'));
    final entry = h.firstWhere((e) => e.$1.supplier == 'Đại lý A');
    expect(entry.$2.name, 'Snack');
  });
}
