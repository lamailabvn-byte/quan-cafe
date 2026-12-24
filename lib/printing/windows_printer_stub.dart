class PrintQueueStuck implements Exception {}

/// Bản thay thế cho nền tảng không có dart:ffi (web): không in trực tiếp được.
class WindowsPrinter {
  WindowsPrinter._();
  static final instance = WindowsPrinter._();
  List<String> listPrinters() => const [];
  void printRaw(
    String printerName,
    List<int> data, {
    String jobName = 'Hoa don',
  }) => throw UnsupportedError('Không in trực tiếp được trên thiết bị này');
  static Future<void> printRawAsync(
    String printerName,
    List<int> data, {
    String jobName = 'Hoa don',
    Duration timeout = const Duration(seconds: 20),
  }) async =>
      throw UnsupportedError('Không in trực tiếp được trên thiết bị này');
  static Future<List<String>> listPrintersAsync() async => const [];
  static Future<(int jobs, int status)?> queueInfoAsync(
    String printerName,
  ) async => null;
  static Future<(int deleted, int left)> clearQueueAsync(
    String printerName,
  ) async => (0, 0);
  static String statusText(int s) => '';
}
