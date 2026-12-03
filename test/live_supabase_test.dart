// Thử đồng bộ với Supabase thật. Chỉ chạy khi có biến môi trường:
//   QC_EMAIL=... QC_PASSWORD=... flutter test test/live_supabase_test.dart
// Nên dùng một tài khoản thử riêng (không phải tài khoản quán thật).
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quan_cafe/auth/auth_service.dart';
import 'package:quan_cafe/config.dart';
import 'package:quan_cafe/data/database.dart';
import 'package:quan_cafe/sync/supabase_remote.dart';
import 'package:quan_cafe/sync/sync_engine.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  final email = Platform.environment['QC_EMAIL'];
  final password = Platform.environment['QC_PASSWORD'];

  test(
    '2 máy đồng bộ qua Supabase thật',
    () async {
      final clientA = SupabaseClient(
        supabaseUrl,
        supabaseAnonKey,
        authOptions: const AuthClientOptions(
          authFlowType: AuthFlowType.implicit,
        ),
      );
      final clientB = SupabaseClient(
        supabaseUrl,
        supabaseAnonKey,
        authOptions: const AuthClientOptions(
          authFlowType: AuthFlowType.implicit,
        ),
      );
      final remoteA = SupabaseRemote(clientA);
      final remoteB = SupabaseRemote(clientB);
      final shopA = await remoteA.signInAndEnsureShop(
        email!,
        password!,
        'Quán thử',
      );
      final shopB = await remoteB.signInAndEnsureShop(
        email,
        password,
        'Quán thử',
      );
      expect(shopB, shopA);

      final a = AppDatabase(NativeDatabase.memory());
      final b = AppDatabase(NativeDatabase.memory());
      final tag = DateTime.now().millisecondsSinceEpoch.toString();
      final owner = await AuthService(a)
          .createStaff(name: 'Thử $tag', pin: '1234', role: Role.owner);
      final snacks = (await a.rootCategories())[2];
      final pid = await a.saveProduct(
        categoryId: snacks.id,
        name: 'Món thử $tag',
        price: 12000,
        trackStock: true,
        stockQty: 10,
      );
      await a.checkout(
        staffId: owner.id,
        tableLabel: 'Bàn thử',
        lines: [
          CheckoutLine(
            productId: pid,
            name: 'Món thử $tag',
            unitPrice: 12000,
            quantity: 2,
          ),
        ],
      );

      final ra = await SyncEngine(a, remoteA, shopA).run();
      expect(ra.pushed, greaterThan(0));
      final rb = await SyncEngine(b, remoteB, shopB).run();
      expect(rb.pulled, greaterThan(0));

      final p = await (b.select(
        b.products,
      )..where((t) => t.id.equals(pid))).getSingle();
      expect(p.name, 'Món thử $tag');
      expect(p.stockQty, 8);
      expect(await AuthService(b).login(owner.id, '1234'), isTrue);
      final orders = await b.select(b.orders).get();
      expect(orders.where((o) => o.tableLabel == 'Bàn thử'), isNotEmpty);
      // ignore: avoid_print
      print('OK: shop=$shopA, A gửi ${ra.pushed}, B nhận ${rb.pulled}');
      await a.close();
      await b.close();
    },
    skip: email == null || password == null
        ? 'Chưa có QC_EMAIL/QC_PASSWORD'
        : false,
    timeout: const Timeout(Duration(minutes: 2)),
  );
}
