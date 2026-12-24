import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'alerts/stock_alert.dart';
import 'auth/auth_service.dart';
import 'config.dart';
import 'data/connection/reset_native.dart'
    if (dart.library.js_interop) 'data/connection/reset_web.dart';
import 'data/database.dart';
import 'diag/diag.dart';
import 'hub/hub_server.dart';
import 'sync/print_relay.dart';
import 'sync/sync_service.dart';
import 'ui/change_password_screen.dart';
import 'ui/home_screen.dart';
import 'ui/hub_section.dart';
import 'ui/account_screen.dart';
import 'ui/login_screen.dart';
import 'ui/setup_owner_screen.dart';
import 'ui/shift_lock_watcher.dart';
import 'ui/stock_alert_listener.dart';
import 'ui/sync_banner.dart';
import 'ui/theme.dart';
import 'update/exit.dart' if (dart.library.js_interop) 'update/exit_web.dart';
import 'update/old_session.dart';
import 'update/windows_updater.dart';

final navigatorKey = GlobalKey<NavigatorState>();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // App Windows: nhật ký treo / lỗi / phím bấm (xem ở Cài đặt > Chẩn đoán máy).
  Diag.start();
  // App Windows: có bản mới đã tải sẵn thì cài trước khi mở (app tự mở lại).
  if (await WindowsUpdater.applyPendingOnStart()) {
    exit(0);
  }
  await migrateOldSupportDir();
  if (supabaseConfigured) {
    await Supabase.initialize(url: supabaseUrl, anonKey: supabaseAnonKey);
  }
  final db = AppDatabase();
  final sync = SyncService(db)..start();
  final stockAlert = StockAlert(db)..load();
  final printRelay = PrintRelay(db, sync);
  final auth = AuthService(db)..restore();
  auth.addListener(() => printRelay.refresh());
  // Bản 1.25: app Windows trên máy POS làm máy chủ trong quán.
  final hub = hubHostPlatform ? HubServer(db) : null;
  if (hub != null) {
    db.getSetting('hub_enabled').then((v) {
      if (v != '0') hub.start();
    });
  }
  WindowsUpdater.instance.start();
  runApp(
    MultiProvider(
      providers: [
        Provider<AppDatabase>.value(value: db),
        ChangeNotifierProvider.value(value: auth),
        ChangeNotifierProvider.value(value: sync),
        Provider<StockAlert?>.value(value: stockAlert),
        ChangeNotifierProvider<PrintRelay?>.value(value: printRelay),
        ChangeNotifierProvider<HubServer?>.value(value: hub),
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
      builder: (context, child) => SyncBanner(
        child: DuplicateTablesBanner(
          child: ShiftLockWatcher(
            navigatorKey: navigatorKey,
            child: StockAlertListener(
              alert: context.read<StockAlert?>(),
              navigatorKey: navigatorKey,
              child: child ?? const SizedBox.shrink(),
            ),
          ),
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
          return BrokenDataScreen(
            error: '${snap.error}',
            onRetry: () => setState(() => _hasOwner = null),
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

/// Dữ liệu trên máy bị hỏng (vd. rút điện lúc đang ghi). Bản 1.22.2.
class BrokenDataScreen extends StatefulWidget {
  const BrokenDataScreen({
    super.key,
    required this.error,
    required this.onRetry,
  });

  final String error;
  final VoidCallback onRetry;

  @override
  State<BrokenDataScreen> createState() => _BrokenDataScreenState();
}

class _BrokenDataScreenState extends State<BrokenDataScreen> {
  bool _busy = false;
  String? _msg;

  Future<void> _reset() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Làm mới dữ liệu máy này?'),
        content: const Text(
          'Dữ liệu trên máy này bị hỏng nên không mở được.\n\n'
          'App sẽ lưu một bản sao file hỏng (để cứu sau nếu cần), xóa dữ liệu '
          'trên máy này rồi tải lại toàn bộ dữ liệu quán từ cloud.\n\n'
          'Đơn đã đồng bộ lên cloud không mất. Máy cần có mạng.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Thôi'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Làm mới'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    setState(() {
      _busy = true;
      _msg = 'Đang làm mới, trang sẽ tự tải lại...';
    });
    try {
      await resetLocalDatabase();
    } catch (e) {
      setState(() {
        _busy = false;
        _msg = 'Không làm mới được: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Không mở được dữ liệu trên máy.',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 4),
              Text(widget.error, style: const TextStyle(fontSize: 11)),
              const SizedBox(height: 16),
              Wrap(
                spacing: 12,
                runSpacing: 12,
                alignment: WrapAlignment.center,
                children: [
                  OutlinedButton(
                    onPressed: _busy ? null : widget.onRetry,
                    child: const Text('Thử lại'),
                  ),
                  if (canResetLocalDatabase)
                    FilledButton.icon(
                      onPressed: _busy ? null : _reset,
                      icon: const Icon(Icons.cloud_download),
                      label: const Text(
                        'Làm mới dữ liệu máy này (tải lại từ cloud)',
                      ),
                    ),
                ],
              ),
              if (_msg != null) ...[const SizedBox(height: 12), Text(_msg!)],
            ],
          ),
        ),
      ),
    );
  }
}
