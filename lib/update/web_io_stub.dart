/// Bản web không có file hệ thống; lớp giả để code dùng chung biên dịch được.
class File {
  File(this.path);
  final String path;
  dynamic openWrite() => throw UnsupportedError('web');
}
