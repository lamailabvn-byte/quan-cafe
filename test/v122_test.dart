import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quan_cafe/auth/auth_service.dart';
import 'package:quan_cafe/data/database.dart';

void main() {
  test('chốt ca trừ chi, cộng thu khác trong ca, giữ số lúc chốt', () async {
    final db = AppDatabase(NativeDatabase.memory());
    final auth = AuthService(db);
    final a = await auth.createStaff(
      name: 'Hoa',
      pin: '5678',
      role: Role.staff,
    );
    final b = await auth.createStaff(
      name: 'Lan',
      pin: '1234',
      role: Role.staff,
    );
    final t = DateTime.now();
    final day = DateTime(t.year, t.month, t.day);
    await db.addExpense(
      kind: 'chi',
      category: 'Đá',
      amount: 20000,
      staffId: a.id,
      at: day.add(const Duration(hours: 7)),
    );
    await db.addExpense(
      kind: 'chi',
      category: 'Sữa',
      amount: 50000,
      staffId: b.id,
      at: day.add(const Duration(hours: 8)),
    );
    await db.addExpense(
      kind: 'thu',
      category: 'Bán ve chai',
      amount: 10000,
      staffId: a.id,
      at: day.add(const Duration(hours: 8, minutes: 30)),
    );
    final s1 = await db.currentShiftCash(
      now: day.add(const Duration(hours: 9)),
    );
    expect(s1.expense, 70000);
    expect(s1.otherIncome, 10000);
    expect(s1.items.map((x) => x.$2).toSet(), {'Hoa', 'Lan'});
    final c1 = await db.closeShift(
      staffId: a.id,
      data: s1,
      openingCash: 500000,
      counted: 440000,
      withdrawn: 0,
      now: day.add(const Duration(hours: 9)),
    );
    expect(c1.expenseTotal, 70000);
    expect(c1.expected, 440000);
    expect(c1.diff, 0);
    expect(c1.totalMoney, 440000 + c1.transferSales);
    expect(await db.closingMomo(c1), 0);

    // Ca sau chỉ tính chi sau giờ chốt, nhưng tổng chi ngày đủ hết.
    await db.addExpense(
      kind: 'chi',
      category: 'Gas',
      amount: 30000,
      staffId: b.id,
      at: day.add(const Duration(hours: 10)),
    );
    final s2 = await db.currentShiftCash(
      now: day.add(const Duration(hours: 11)),
    );
    expect(s2.expense, 30000);
    expect(s2.dayExpense, 100000);
    expect(s2.openingCash, 440000);
    expect((await db.closingExpenses(c1)).length, 3);
    await db.close();
  });
}
