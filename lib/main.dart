import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'alerts/stock_alert.dart';
import 'auth/auth_service.dart';
import 'config.dart';
import 'data/database.dart';
import 'sync/print_relay.dart';
import 'sync/sync_service.dart';
import 'ui/change_password_screen.dart';
import 'ui/home_screen.dart';
import 'ui/account_screen.dart';
import 'ui/login_screen.dart';
import 'ui/setup_owner_screen.dart';
import 'ui/shift_lock_watcher.dart';
import 'ui/stock_alert_listener.dart';
import 'ui/theme.dart';

final navigatorKey = GlobalKey<NavigatorState>();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (supabaseConfigured) {
    await Supabase.initialize(url: supabaseUrl, anonKey: supabaseAnonKey);
  }
  final db = AppDatabase();
  final sync = SyncService(db)..start();
  final stockAlert = StockAlert(db)..load();
  final printRelay = PrintRelay(db, sync);
  final auth = AuthService(db)..restore();
  auth.addListener(() => printRelay.refresh());
  runApp(
    MultiProvider(
      providers: [
        Provider<AppDatabase>.value(value: db),
        ChangeNotifierProvider.value(value: auth),
        ChangeNotifierProvider.value(value: sync),
        Provider<StockAlert?>.value(value: stockAlert),
        ChangeNotifierProvider<PrintRelay?>.value(value: printRelay),
      ],
      child: const QuanCafeApp(),
    ),
  );
}

class QuanCafeApp extends StatelessWidget {
  const QuanCafeApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: appName,
      debugShowCheckedModeBanner: false,
      locale: const Locale('vi'),
      supportedLocales: const [Locale('vi'), Locale('en')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: buildTheme(),
      navigatorKey: navigatorKey,
      navigatorObservers: [shiftRouteTracker],
      builder: (context, child) => ShiftLockWatcher(
        navigatorKey: navigatorKey,
        child: StockAlertListener(
          alert: context.read<StockAlert?>(),
          navigatorKey: navigatorKey,
          child: child ?? const SizedBox.shrink(),
        ),
      ),
      home: const RootGate(),
    );
  }
}

/// Chưa có chủ quán -> màn hình khởi tạo; chưa đăng nhập -> chọn người + PIN; đã đăng nhập -> trang chính.
class RootGate extends StatefulWidget {
  const RootGate({super.key});

  @override
  State<RootGate> createState() => _RootGateState();
}

/// Thứ tự màn hình khi mở app:
/// 1. Máy mới, chưa có dữ liệu, chưa có tài khoản quán -> Đăng ký / Đăng nhập tài khoản quán.
/// 2. Chưa có chủ quán (sau khi kéo dữ liệu về vẫn trống) -> tạo chủ quán.
/// 3. Có dữ liệu -> chọn người, nhập PIN.
class _RootGateState extends State<RootGate> {
  Future<bool>? _hasOwner;
  Object? _key;

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthService>();
    final sync = context.watch<SyncService>();
    if (auth.restoring) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (auth.isLoggedIn) {
      return auth.mustChangePassword
          ? const ChangePasswordScreen(forced: true)
          : const HomeScreen();
    }
    // Kiểm tra lại mỗi khi trạng thái đăng nhập / đồng bộ thay đổi.
    final key = (
      sync.connected,
      sync.lastSyncAt,
      sync.offlineMode,
      sync.running,
    );
    if (key != _key || _hasOwner == null) {
      _key = key;
      _hasOwner = context.read<AppDatabase>().hasOwner();
    }
    return FutureBuilder<bool>(
      future: _hasOwner,
      builder: (context, snap) {
        if (snap.hasError) {
          return Scaffold(
            body: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('Không mở được dữ liệu trên máy.'),
                  Text('${snap.error}', style: const TextStyle(fontSize: 11)),
                  const SizedBox(height: 12),
                  FilledButton(
                    onPressed: () => setState(() => _hasOwner = null),
                    child: const Text('Thử lại'),
                  ),
                ],
              ),
            ),
          );
        }
        // Máy đã có dữ liệu quán -> vào màn đăng nhập ngay, đồng bộ chạy nền
        // (mạng chậm / rớt mạng không làm app xoay mãi). Bản 1.22.1.
        if (!snap.hasData ||
            (!snap.data! &&
                sync.connected &&
                sync.lastSyncAt == null &&
                sync.lastError == null)) {
          return Scaffold(
            body: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const CircularProgressIndicator(),
                  if (sync.connected) ...[
                    const SizedBox(height: 12),
                    const Text('Đang tải dữ liệu quán...'),
                  ],
                ],
              ),
            ),
          );
        }
        if (snap.data!) return const LoginScreen();
        if (sync.configured && !sync.connected && !sync.offlineMode) {
          return const AccountScreen();
        }
        return const SetupOwnerScreen();
      },
    );
  }
}
