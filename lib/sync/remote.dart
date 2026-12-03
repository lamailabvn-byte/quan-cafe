/// Nơi lưu dữ liệu trên server. Tách riêng để kiểm thử bằng bản giả lập.
abstract class SyncRemote {
  /// Ghi đè hoặc thêm các dòng (theo id). Server giữ bản có updated_at mới hơn.
  Future<void> upsert(String table, List<Map<String, dynamic>> rows);

  /// Các dòng của quán có server_updated_at >= [since], sắp theo server_updated_at.
  Future<List<Map<String, dynamic>>> fetchChanges(
    String table,
    String shopId,
    String? since,
    int limit,
  );
}
