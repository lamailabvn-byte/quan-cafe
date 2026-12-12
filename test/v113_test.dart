import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quan_cafe/auth/auth_service.dart';
import 'package:quan_cafe/data/database.dart';
import 'package:quan_cafe/printing/escpos.dart';
import 'package:quan_cafe/printing/printer_service.dart';

void main() {
  test('nhân viên mặc định không bớt / hủy được; chủ quán được', () {
    expect(
      AuthService.defaultPermissions('staff').contains(Permission.cancelOrder),
      isFalse,
    );
    expect(
      AuthService.defaultPermissions('owner').contains(Permission.cancelOrder),
      isTrue,
    );
  });

  test('Máy bán hàng: bán như nhân viên, tự bật in giúp + mã QR', () async {
    final db = AppDatabase(NativeDatabase.memory());
    final auth = AuthService(db);
    await auth.createStaff(
      name: 'Máy quầy',
      role: Role.pos,
      username: 'mayquay',
      password: '123456',
    );
    expect(await auth.loginWithPassword('mayquay', '123456'), isTrue);
    expect(auth.isPosMachine, isTrue);
    expect(auth.can(Permission.sell), isTrue);
    expect(auth.can(Permission.cancelOrder), isFalse);
    expect(auth.can(Permission.checkIn), isTrue);
    expect(await db.getSetting('print_host'), '1');
    expect(await db.isAttendanceDevice(), isTrue);
    expect(roleLabel('pos'), 'Máy bán hàng');
  });

  test('bớt món có lý do được lưu lại, tổng tiền tính lại', () async {
    final db = AppDatabase(NativeDatabase.memory());
    final chu = await AuthService(db)
        .createStaff(name: 'Chủ', pin: '1234', role: Role.owner);
    final cat = (await db.rootCategories()).first;
    final pid = await db.saveProduct(
      categoryId: cat.id,
      name: 'Bạc xỉu',
      price: 20000,
    );
    final p = await (db.select(
      db.products,
    )..where((t) => t.id.equals(pid))).getSingle();
    final o = await db.openOrderFor('Bàn 2', chu.id);
    await db.addVariant(o, p, quantity: 3);
    await db.addVariant(o, p, quantity: 1, note: 'Ít đá');
    await db.addVariant(o, p, quantity: 2); // cộng dồn vào dòng không ghi chú
    var items = await db.watchOrderItems(o).first;
    expect(items, hasLength(2));
    final plain = items.firstWhere((i) => i.note == null);
    expect(plain.quantity, 5);

    await db.reduceLine(plain.id, 3, reason: 'Gọi nhầm món', staffId: chu.id);
    items = await db.watchOrderItems(o).first;
    expect(items.firstWhere((i) => i.id == plain.id).quantity, 3);
    final order = await db.watchOrder(o).first;
    expect(order!.total, 4 * 20000);
    final v = await db.voidsOf(o);
    expect(v, hasLength(1));
    expect(v.first.$1.quantity, 2);
    expect(v.first.$1.reason, 'Gọi nhầm món');
    expect(v.first.$2, 'Chủ');

    await db.payOrder(o);
    final hist = await db.salesHistory(
      DateTime.now().subtract(const Duration(days: 1)),
      DateTime.now().add(const Duration(days: 1)),
    );
    expect(hist.single.voided, 2);
  });

  test('xóa dữ liệu thử: chỉ chấm công, giữ đơn bán', () async {
    final db = AppDatabase(NativeDatabase.memory());
    final an = await AuthService(db)
        .createStaff(name: 'An', pin: '1111', role: Role.staff);
    final o = await db.openOrderFor('Bàn 1', an.id);
    final now = DateTime.now();
    await db.checkIn(an.id, at: now.subtract(const Duration(hours: 2)));
    await db.checkOut(an.id, at: now);
    final n = await db.wipeTestData(ordersToo: false, attendanceToo: true);
    expect(n, 0);
    expect((await db.watchOrder(o).first)!.deleted, isFalse);
    expect(
      await db
          .watchAttendance(
            now.subtract(const Duration(days: 1)),
            now.add(const Duration(days: 1)),
          )
          .first,
      isEmpty,
    );
  });

  test('sửa / xóa phiếu nhập kho: tồn và giá vốn tính lại', () async {
    final db = AppDatabase(NativeDatabase.memory());
    final cat = (await db.rootCategories()).first;
    final pid = await db.saveProduct(
      categoryId: cat.id,
      name: 'Sting',
      price: 15000,
      trackStock: true,
    );
    await db.addStock(
      productId: pid,
      quantity: 24,
      unitCost: 270000,
    ); // gõ nhầm
    final e = (await db.watchStockHistory().first).single.$1;
    await db.updateStockEntry(e.id, quantity: 24, unitCost: 11250);
    var p = await (db.select(
      db.products,
    )..where((t) => t.id.equals(pid))).getSingle();
    expect(p.stockQty, 24);
    expect((await db.watchStockHistory().first).single.$1.unitCost, 11250);
    await db.deleteStockEntry(e.id);
    expect(await db.watchStockHistory().first, isEmpty);
    p = await (db.select(
      db.products,
    )..where((t) => t.id.equals(pid))).getSingle();
    expect(p.stockQty, 0);
  });

  test('cài đặt chung cả quán: bản sửa sau cùng thắng', () async {
    final db = AppDatabase(NativeDatabase.memory());
    expect(await db.configInt('late_minutes', 5), 5);
    await db.setConfig('late_minutes', '10');
    expect(await db.configInt('late_minutes', 5), 10);
    await db.setConfig('late_minutes', '7');
    expect(await db.configInt('late_minutes', 5), 7);
    final rows = await db.select(db.shopConfig).get();
    expect(rows, hasLength(1));
    expect(rows.single.synced, isFalse);
  });

  group('chấm công theo ca', () {
    final day = DateTime(2026, 12, 9);
    Shift shift(String id, String a, String b) => Shift(
      id: id,
      name: id,
      startTime: a,
      endTime: b,
      updatedAt: day,
      deleted: false,
      synced: true,
    );
    AttendanceData att(String inT, String outT, {String? shiftId}) =>
        AttendanceData(
          id: 'a',
          staffId: 's',
          shiftId: shiftId,
          checkIn: atTime(day, inT),
          checkOut: atTime(day, outT),
          updatedAt: day,
          deleted: false,
          synced: true,
        );
    final sang = shift('Ca sáng', '06:00', '12:00');
    final chieu = shift('Ca chiều', '12:00', '18:00');

    test('trễ 12 phút: tính đi trễ nhưng vẫn tròn ca', () {
      final e = AppDatabase.evaluateSession(
        att('06:12', '12:00'),
        registered: [sang],
        dayShifts: [sang, chieu],
      );
      expect(e.late, isTrue);
      expect(e.lateMinutes, 12);
      expect(e.rounded, isTrue);
      expect(e.hours, 6);
      expect(e.shiftUnits, 1);
    });

    test('trễ 3 phút: không tính trễ', () {
      final e = AppDatabase.evaluateSession(
        att('06:03', '12:00'),
        registered: [sang],
        dayShifts: const [],
      );
      expect(e.late, isFalse);
      expect(e.hours, 6);
    });

    test('trễ 40 phút, về sớm 30 phút: tính giờ thật, ca lẻ', () {
      final e = AppDatabase.evaluateSession(
        att('06:40', '11:30'),
        registered: [sang],
        dayShifts: const [],
      );
      expect(e.late, isTrue);
      expect(e.early, isTrue);
      expect(e.earlyMinutes, 30);
      expect(e.rounded, isFalse);
      expect(e.hours, closeTo(4 + 50 / 60, 0.01));
      expect(e.shiftUnits, closeTo((4 + 50 / 60) / 6, 0.01));
    });

    test('không đăng ký ca: so với ca gần giờ vào nhất', () {
      final e = AppDatabase.evaluateSession(
        att('12:20', '18:00'),
        registered: const [],
        dayShifts: [sang, chieu],
      );
      expect(e.shifts.single.name, 'Ca chiều');
      expect(e.lateMinutes, 20);
      expect(e.rounded, isFalse); // quá 15 phút
    });

    test('làm 2 ca liền: tính 2 ca', () {
      final e = AppDatabase.evaluateSession(
        att('06:05', '17:50'),
        registered: [sang, chieu],
        dayShifts: const [],
      );
      expect(e.shifts, hasLength(2));
      expect(e.shiftUnits, 2);
      expect(e.hours, 12);
    });

    test('lương theo ca = số ca × lương ca (+ giờ ngoài ca)', () async {
      final db = AppDatabase(NativeDatabase.memory());
      final an = await AuthService(db).createStaff(
        name: 'An',
        pin: '1111',
        role: Role.staff,
        hourlyRate: 20000,
      );
      await db.setPayMode(an.id, 'shift', 150000);
      final ca = (await db.watchShifts().first).firstWhere(
        (s) => s.name == 'Ca sáng',
      );
      await db.registerShift(an.id, ca.id, day);
      await db.checkIn(an.id, at: atTime(day, '06:10'));
      await db.checkOut(an.id, at: atTime(day, '12:00'));
      await db.setConfig('round_minutes', '5'); // trễ 10 > 5: không tròn ca
      var h = (await db.staffHours(
        day,
        day.add(const Duration(days: 1)),
      )).single;
      expect(h.lateCount, 1);
      expect(h.lateMinutes, 10);
      expect(h.shiftUnits, closeTo(350 / 360, 0.001));
      await db.setConfig('round_minutes', '15');
      h = (await db.staffHours(day, day.add(const Duration(days: 1)))).single;
      expect(h.shiftUnits, 1);
      expect(h.pay, 150000);
    });
  });

  test('thưởng / phạt / ứng lương → thực lãnh', () async {
    final db = AppDatabase(NativeDatabase.memory());
    final an = await AuthService(
      db,
    ).createStaff(name: 'An', pin: '1111', role: Role.staff, hourlyRate: 20000);
    final m = DateTime(2026, 12);
    await db.checkIn(an.id, at: DateTime(2026, 12, 5, 13));
    await db.checkOut(an.id, at: DateTime(2026, 12, 5, 15));
    await db.addAdjustment(
      staffId: an.id,
      month: m,
      kind: 'thuong',
      amount: 50000,
    );
    await db.addAdjustment(
      staffId: an.id,
      month: m,
      kind: 'phat',
      amount: 10000,
    );
    await db.addAdjustment(
      staffId: an.id,
      month: m,
      kind: 'ung',
      amount: 20000,
    );
    await db.addAdjustment(
      staffId: an.id,
      month: DateTime(2026, 11),
      kind: 'thuong',
      amount: 99000,
    ); // tháng khác: không tính
    final h = (await db.staffHours(m, DateTime(2027))).single;
    expect(h.pay, 40000);
    expect(h.bonus, 50000);
    expect(h.net, 40000 + 50000 - 10000 - 20000);
    await db.deleteAdjustment(h.items.first.id);
    expect((await db.staffHours(m, DateTime(2027))).single.bonus, 0);
  });

  test('mức tròn ca riêng cho vào trễ và ra sớm', () {
    final day = DateTime(2026, 12, 9);
    final ca = Shift(
      id: 'c',
      name: 'Ca sáng',
      startTime: '06:00',
      endTime: '12:00',
      updatedAt: day,
      deleted: false,
      synced: true,
    );
    final a = AttendanceData(
      id: 'a',
      staffId: 's',
      checkIn: atTime(day, '06:10'),
      checkOut: atTime(day, '11:50'),
      updatedAt: day,
      deleted: false,
      synced: true,
    );
    var e = AppDatabase.evaluateSession(
      a,
      registered: [ca],
      dayShifts: const [],
      roundLateMinutes: 15,
      roundEarlyMinutes: 5,
    );
    expect(e.rounded, isFalse); // ra sớm 10 > 5
    e = AppDatabase.evaluateSession(
      a,
      registered: [ca],
      dayShifts: const [],
      roundLateMinutes: 15,
      roundEarlyMinutes: 10,
    );
    expect(e.hours, 6);
  });

  test('in đậm: ESC E 1 + ESC G 1, tổng tiền chữ to', () {
    final p = EscPos(columns: 48, dark: true);
    expect(p.bytes.sublist(0, 8), [0x1B, 0x40, 0x1B, 0x45, 1, 0x1B, 0x47, 1]);
    p.bold(false);
    expect(p.bytes.sublist(p.bytes.length - 3), [0x1B, 0x45, 1]); // vẫn đậm
    p.bigRow('TỔNG', '125.000');
    final text = latin1.decode(p.bytes);
    expect(text, contains('TONG'));
    expect(p.bytes, containsAllInOrder([0x1D, 0x21, 0x11]));
    final plain = EscPos(columns: 32);
    expect(plain.bytes, [0x1B, 0x40]);
  });

  test('máy chưa chọn máy in: gửi lệnh sang máy tính tiền', () async {
    final db = AppDatabase(NativeDatabase.memory());
    final sent = <(String, Map<String, dynamic>)>[];
    PrinterService.remote = (kind, data) async {
      sent.add((kind, data));
      return 'Đã in ở máy tính tiền';
    };
    PrinterService.remoteReady = () => true;
    addTearDown(() {
      PrinterService.remote = null;
      PrinterService.remoteReady = null;
    });
    final ps = PrinterService(db);
    expect(await ps.ready(), isTrue);
    final label = CupLabel(
      product: 'Trà đào',
      table: 'Bàn 4',
      index: 1,
      count: 2,
      time: DateTime(2026, 12, 9, 10, 30),
      note: 'Ít đá',
    );
    expect(await ps.printCupLabels([label]), 'Đã in ở máy tính tiền');
    expect(sent.single.$1, 'labels');
    final back = CupLabel.fromJson(
      jsonDecode(jsonEncode(sent.single.$2))['labels'][0]
          as Map<String, dynamic>,
    );
    expect(back.product, 'Trà đào');
    expect(back.time, DateTime(2026, 12, 9, 10, 30));
    expect(back.note, 'Ít đá');
  });
}
