import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:provider/provider.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../attendance/qr_token.dart';
import '../data/database.dart';

/// Khóa riêng của quán để ký mã QR (máy quán và điện thoại cùng quán giống nhau).
Future<String> attendanceKey(AppDatabase db) async {
  final id = await db.getSetting('remote_shop_id');
  return (id == null || id.isEmpty) ? 'local' : id;
}

/// Mã QR chấm công trên máy quán: tự đổi mỗi 30 giây.
class AttendanceQrPanel extends StatefulWidget {
  const AttendanceQrPanel({super.key});

  @override
  State<AttendanceQrPanel> createState() => _AttendanceQrPanelState();
}

class _AttendanceQrPanelState extends State<AttendanceQrPanel> {
  late final Timer _t;
  DateTime _now = DateTime.now();
  String? _key;

  @override
  void initState() {
    super.initState();
    attendanceKey(context.read<AppDatabase>())
        .then((k) => mounted ? setState(() => _key = k) : null);
    _t = Timer.periodic(
      const Duration(seconds: 1),
      (_) => setState(() => _now = DateTime.now()),
    );
  }

  @override
  void dispose() {
    _t.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final key = _key;
    final left = AttendanceQr.secondsLeft(_now);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (key == null)
            const SizedBox(
              width: 220,
              height: 220,
              child: Center(child: CircularProgressIndicator()),
            )
          else
            QrImageView(
              data: AttendanceQr.make(key, _now),
              size: 240,
              backgroundColor: Colors.white,
            ),
          const SizedBox(height: 8),
          const Text(
            'Mở app trên điện thoại > Chấm công > Quét mã',
            textAlign: TextAlign.center,
            style: TextStyle(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 4),
          Text(
            'Mã đổi sau $left giây',
            style: TextStyle(color: Colors.grey.shade700),
          ),
          const SizedBox(height: 6),
          SizedBox(
            width: 220,
            child: LinearProgressIndicator(
              value: left / AttendanceQr.period,
              minHeight: 6,
              borderRadius: BorderRadius.circular(3),
            ),
          ),
        ],
      ),
    );
  }
}

/// Màn quét mã QR trên điện thoại nhân viên. Trả về mã đã quét (chuỗi) hoặc null.
class AttendanceScanScreen extends StatefulWidget {
  const AttendanceScanScreen({super.key, required this.title});
  final String title;

  @override
  State<AttendanceScanScreen> createState() => _AttendanceScanScreenState();
}

class _AttendanceScanScreenState extends State<AttendanceScanScreen> {
  final _ctrl = MobileScannerController(
    detectionSpeed: DetectionSpeed.noDuplicates,
    formats: const [BarcodeFormat.qrCode],
  );
  bool _done = false;
  bool _slow = false;
  Timer? _slowTimer;

  @override
  void initState() {
    super.initState();
    if (kIsWeb) {
      // Bản 1.28.9: bộ đọc mã nằm sẵn trong app (web/zxing_reader.js + .wasm).
      // Trước đây iPhone phải tải từ jsdelivr, mạng chặn thì camera lên hình mà
      // không đọc được mã; Android dùng bộ đọc của máy, máy thiếu thì cũng im lặng.
      MobileScannerPlatform.instance
        ..setBarcodeLibraryScriptUrl('zxing_reader.js')
        ..setWebBarcodeReader(WebBarcodeReader.zxingWasm);
    }
    _slowTimer = Timer(const Duration(seconds: 10), () {
      if (mounted) setState(() => _slow = true);
    });
  }

  @override
  void dispose() {
    _slowTimer?.cancel();
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          MobileScanner(
            controller: _ctrl,
            onDetect: (cap) {
              if (_done) return;
              final v = cap.barcodes
                  .map((b) => b.rawValue)
                  .whereType<String>()
                  .where((v) => v.startsWith(AttendanceQr.prefix))
                  .firstOrNull;
              if (v == null) return;
              _done = true;
              Navigator.pop(context, v);
            },
            errorBuilder: (context, error) => Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  scanErrorText(error),
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white),
                ),
              ),
            ),
          ),
          // Đang báo lỗi thì ẩn khung ngắm + câu hướng dẫn để khỏi đè chữ.
          ValueListenableBuilder(
            valueListenable: _ctrl,
            builder: (context, state, _) => state.error != null
                ? const SizedBox.shrink()
                : Stack(
                    children: [
                      Center(
                        child: Container(
                          width: 250,
                          height: 250,
                          decoration: BoxDecoration(
                            border: Border.all(color: Colors.white, width: 3),
                            borderRadius: BorderRadius.circular(20),
                          ),
                        ),
                      ),
                      Positioned(
                        left: 16,
                        right: 16,
                        bottom: 48,
                        child: Text(
                          _slow
                              ? 'Chưa đọc được mã. Đưa máy lại gần cho mã nằm gọn trong khung, '
                                    'giữ yên và tránh bị chói màn hình.'
                              : 'Đưa camera vào mã QR trên máy của quán',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

/// Câu báo khi màn quét không chạy được, theo đúng nguyên nhân.
String scanErrorText(MobileScannerException error) => switch (error.errorCode) {
  MobileScannerErrorCode.permissionDenied =>
    'App chưa được phép dùng camera. Mở cài đặt trình duyệt, cho phép '
        'camera cho trang này rồi quét lại.',
  MobileScannerErrorCode.unsupported =>
    'Trình duyệt không cho dùng camera ở trang này. Mở app bằng link '
        'https://yenlan.lamphongtro.vn rồi quét lại.',
  _ => 'Chưa mở được phần quét mã. Đóng app, mở lại rồi quét lại.\n($error)',
};

/// Quét mã rồi vào / ra ca cho người đang đăng nhập. Trả về câu báo kết quả.
Future<String?> scanAndCheck(
  BuildContext context,
  AppDatabase db,
  StaffData me, {
  required bool checkingIn,
}) async {
  final code = await Navigator.push<String>(
    context,
    MaterialPageRoute(
      builder: (_) => AttendanceScanScreen(
        title: checkingIn ? 'Quét mã để Vào ca' : 'Quét mã để Ra ca',
      ),
    ),
  );
  if (code == null) return null;
  return checkWithCode(db, me, code, checkingIn: checkingIn);
}

/// Kiểm tra mã QR rồi chấm công. Mỗi mã chỉ dùng 1 lần cho mỗi người.
Future<String> checkWithCode(
  AppDatabase db,
  StaffData me,
  String code, {
  required bool checkingIn,
  DateTime? now,
}) async {
  final t = now ?? DateTime.now();
  final w = AttendanceQr.verify(await attendanceKey(db), code, t);
  if (w == null) {
    return 'Mã không đúng hoặc đã hết hạn. Quét lại mã đang hiện trên máy của quán '
        '(nếu vẫn lỗi: kiểm tra giờ trên máy quán và điện thoại có đúng không).';
  }
  final usedKey = 'qr_used_${me.id}';
  if (await db.getSetting(usedKey) == '$w') {
    return 'Mã này vừa dùng rồi, chờ mã mới (tối đa 30 giây) rồi quét lại.';
  }
  await db.setSetting(usedKey, '$w');
  if (checkingIn) {
    await db.checkIn(me.id, at: t);
    return 'OK:Đã vào ca lúc ${_hm(t)}';
  }
  await db.checkOut(me.id, at: t);
  return 'OK:Đã ra ca lúc ${_hm(t)}';
}

String _hm(DateTime t) =>
    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
