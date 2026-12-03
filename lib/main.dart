import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'alerts/stock_alert.dart';
import 'auth/auth_service.dart';
import 'config.dart';
import 'data/database.dart';
import 'sync/sync_service.dart';
import 'ui/home_screen.dart';
import 'ui/login_screen.dart';
import 'ui/setup_owner_screen.dart';
import 'ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (supabaseConfigured) {
    await Supabase.initialize(url: supabaseUrl, anonKey: supabaseAnonKey);
  }
  final db = AppDatabase();
  final sync = SyncService(db)..start();
  final stockAlert = StockAlert(db)..load();
  runApp(
    MultiProvider(
      providers: [
        Provider<AppDatabase>.value(value: db),
        ChangeNotifierProvider(create: (_) => AuthService(db)),
        ChangeNotifierProvider.value(value: sync),
        Provider<StockAlert?>.value(value: stockAlert),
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
      title: 'Quán Cafe',
      debugShowCheckedModeBanner: false,
      locale: const Locale('vi'),
      supportedLocales: const [Locale('vi'), Locale('en')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: buildTheme(),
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

class _RootGateState extends State<RootGate> {
  // Lưu Future để không truy vấn lại mỗi lần vẽ lại màn hình.
  late Future<bool> _hasOwner = context.read<AppDatabase>().hasOwner();
  bool _wasLoggedIn = false;

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthService>();
    if (auth.isLoggedIn) {
      _wasLoggedIn = true;
      return const HomeScreen();
    }
    if (_wasLoggedIn) {
      // Vừa đăng xuất: kiểm tra lại (lúc này chắc chắn đã có chủ quán).
      _wasLoggedIn = false;
      _hasOwner = context.read<AppDatabase>().hasOwner();
    }
    return FutureBuilder<bool>(
      future: _hasOwner,
      builder: (context, snap) {
        if (!snap.hasData) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        return snap.data! ? const LoginScreen() : const SetupOwnerScreen();
      },
    );
  }
}
