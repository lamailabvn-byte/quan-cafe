// Trang thử riêng màn quét QR chấm công (không cần đăng nhập).
// flutter build web --release --no-web-resources-cdn -t tool/dev/scan_demo.dart -o /tmp/scan_demo
import 'package:flutter/material.dart';
import 'package:quan_cafe/ui/attendance_qr.dart';

void main() => runApp(const MaterialApp(home: _Home()));

class _Home extends StatefulWidget {
  const _Home();
  @override
  State<_Home> createState() => _HomeState();
}

class _HomeState extends State<_Home> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final v = await Navigator.push<String>(
        context,
        MaterialPageRoute(
          builder: (_) => const AttendanceScanScreen(title: 'Quét mã để Vào ca'),
        ),
      );
      // ignore: avoid_print
      print('SCAN_RESULT $v');
    });
  }

  @override
  Widget build(BuildContext context) => const Scaffold();
}
