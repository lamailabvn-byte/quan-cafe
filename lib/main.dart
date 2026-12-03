import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:provider/provider.dart';

import 'auth/auth_service.dart';
import 'data/database.dart';
import 'ui/home_screen.dart';
import 'ui/login_screen.dart';
import 'ui/setup_owner_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final db = AppDatabase();
  runApp(MultiProvider(
    providers: [
      Provider<AppDatabase>.value(value: db),
      ChangeNotifierProvider(create: (_) => AuthService(db)),
    ],
    child: const QuanCafeApp(),
  ));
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
      theme: ThemeData(
        colorSchemeSeed: const Color(0xFF6F4E37),
        useMaterial3: true,
      ),
      home: const RootGate(),
    );
  }
}

/// Chưa có chủ quán -> màn hình khởi tạo; chưa đăng nhập -> chọn người + PIN; đã đăng nhập -> trang chính.
class RootGate extends StatelessWidget {
  const RootGate({super.key});

  @override
  Widget build(BuildContext context) {
    final db = context.read<AppDatabase>();
    final auth = context.watch<AuthService>();
    if (auth.isLoggedIn) return const HomeScreen();
    return FutureBuilder<bool>(
      future: db.hasOwner(),
      builder: (context, snap) {
        if (!snap.hasData) {
          return const Scaffold(body: Center(child: CircularProgressIndicator()));
        }
        return snap.data! ? const LoginScreen() : const SetupOwnerScreen();
      },
    );
  }
}
