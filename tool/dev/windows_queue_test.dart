// Thử với dịch vụ in thật của Windows (chạy trên GitHub Actions, xem windows-pos.yml).
// Cần máy in tên trong biến MAY_IN_THU, đang tạm dừng (Pause).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:quan_cafe/printing/windows_printer.dart';

void main() {
  test('chặn khi đủ số lệnh chờ, xóa được hàng chờ, in lại được', () async {
    final name = Platform.environment['MAY_IN_THU']!;
    Future<void> send() => WindowsPrinter.printRawAsync(name, [65, 66, 10]);
    for (var i = 0; i < WindowsPrinter.maxQueue; i++) {
      await send();
    }
    expect(
      (await WindowsPrinter.queueInfoAsync(name))!.$1,
      WindowsPrinter.maxQueue,
    );
    await expectLater(send(), throwsA(isA<PrintQueueStuck>()));
    expect(await WindowsPrinter.clearQueueAsync(name), (
      WindowsPrinter.maxQueue,
      0,
    ));
    expect(await WindowsPrinter.clearQueueAsync(name), (0, 0));
    await send(); // để lại 2 lệnh cho bước thử file .bat
    await send();
    expect((await WindowsPrinter.queueInfoAsync(name))!.$1, 2);
  });
}
