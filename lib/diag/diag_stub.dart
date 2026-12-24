/// Bản web / Android: không dùng.
class Diag {
  static void start() {}
  static void step(String what) {}
  static void write(String line) {}
  static String? get logPath => null;
  static String lastKey = '';
  static DateTime? lastKeyAt;
  static List<String> tail([int n = 20]) => const [];
}
