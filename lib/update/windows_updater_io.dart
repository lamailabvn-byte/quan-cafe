import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../config.dart';

/// Tự cập nhật app Windows trên máy POS (bản 1.27).
///
/// - Cứ vài tiếng kiểm tra file version.json trên Supabase Storage.
/// - Có bản mới: tải ngầm file .zip, kiểm tra mã sha256, giải nén ra thư mục chờ
///   (%LOCALAPPDATA%\CoffeeYenLan\update\ready). Đang bán vẫn bình thường.
/// - Lần mở app sau (hoặc bấm "Cập nhật ngay"): app tắt, script PowerShell chép
///   bản mới đè vào thư mục app (giữ nguyên đường dẫn nên icon Desktop vẫn chạy),
///   lưu bản cũ ở ...\update\backup để quay lại nếu chép lỗi, rồi mở lại app.
/// - Dữ liệu (cơ sở dữ liệu trong Documents) không nằm trong thư mục app nên không bị đụng.
class WindowsUpdater extends ChangeNotifier {
  WindowsUpdater._();
  static final WindowsUpdater instance = WindowsUpdater._();

  static bool get supported => Platform.isWindows;

  /// Bản mới đã tải xong, sẵn sàng cài (null = chưa có).
  String? readyVersion;
  String? readyNotes;

  /// Trạng thái để hiện trong Cài đặt.
  String status = '';
  bool _busy = false;
  Timer? _timer;

  static Directory get _root {
    final base =
        Platform.environment['LOCALAPPDATA'] ??
        '${Platform.environment['USERPROFILE']}\\AppData\\Local';
    return Directory('$base\\CoffeeYenLan\\update');
  }

  static Directory get _ready => Directory('${_root.path}\\ready');
  static File get _readyInfo => File('${_root.path}\\ready.json');
  static File get _skipFile => File('${_root.path}\\skip.txt');
  static Directory get _appDir => File(Platform.resolvedExecutable).parent;

  /// Gọi đầu main(). Có bản mới đã tải sẵn thì chạy script cài rồi trả về true
  /// (main phải dừng, app sẽ được mở lại sau khi chép xong).
  static Future<bool> applyPendingOnStart() async {
    if (!supported) return false;
    try {
      // Script cài đang chạy (người dùng bấm mở app trong lúc chờ): thoát luôn,
      // script sẽ tự mở lại app khi chép xong.
      final running = File('${_root.path}\\running.txt');
      if (running.existsSync() &&
          DateTime.now().difference(running.lastModifiedSync()).inMinutes < 3) {
        return true;
      }
      final info = await _readReady();
      if (info == null) return false;
      // Đã thử cài bản này 2 lần mà app vẫn là bản cũ: bỏ qua để app mở bình thường.
      final attempt = File('${_root.path}\\attempt.txt');
      final prev = attempt.existsSync()
          ? attempt.readAsStringSync().trim()
          : '';
      final build = '${info['build']}';
      final tries = prev == '$build#2' ? 3 : (prev == '$build#1' ? 2 : 1);
      if (tries > 2) {
        _skipFile.writeAsStringSync(build);
        _readyInfo.deleteSync();
        _ready.deleteSync(recursive: true);
        return false;
      }
      attempt.writeAsStringSync('$build#$tries');
      return await _launchApply(info);
    } catch (e) {
      debugPrint('Tự cập nhật: lỗi lúc mở app: $e');
      return false;
    }
  }

  /// Bắt đầu kiểm tra định kỳ (lúc mở app + mỗi 3 tiếng).
  void start() {
    if (!supported || _timer != null) return;
    _readReady().then((i) {
      if (i != null) {
        readyVersion = '${i['version']}';
        readyNotes = '${i['notes'] ?? ''}';
        notifyListeners();
      }
    });
    Future.delayed(const Duration(minutes: 2), checkNow);
    _timer = Timer.periodic(const Duration(hours: 3), (_) => checkNow());
  }

  /// Kiểm tra và tải ngầm bản mới. Trả về thông báo ngắn.
  Future<String> checkNow({bool manual = false}) async {
    if (!supported) return 'Chỉ có trên app Windows';
    if (manual && _skipFile.existsSync()) _skipFile.deleteSync();
    if (_busy) return status;
    _busy = true;
    try {
      final r = await http
          .get(
            Uri.parse(
              '$windowsUpdateBase/version.json'
              '?t=${DateTime.now().millisecondsSinceEpoch}',
            ),
          )
          .timeout(const Duration(seconds: 15));
      if (r.statusCode != 200) {
        return _set('Chưa kiểm tra được bản mới (mã ${r.statusCode})');
      }
      final j = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
      final build = (j['build'] as num?)?.toInt() ?? 0;
      final version = '${j['version'] ?? ''}';
      if (build <= appBuild)
        return _set('Đang dùng bản mới nhất ($appVersion)');
      if (_skipFile.existsSync() &&
          _skipFile.readAsStringSync().trim() == '$build') {
        return _set('Bản $version cài bị lỗi lần trước, bỏ qua');
      }
      final cur = await _readReady();
      if (cur != null && (cur['build'] as num?)?.toInt() == build) {
        return _set('Bản $version đã tải xong, mở lại app để cài');
      }
      _set('Đang tải bản $version...');
      await _download(j, build, version);
      return _set('Bản $version đã tải xong, mở lại app để cài');
    } catch (e) {
      return _set('Không tải được bản mới: $e');
    } finally {
      _busy = false;
    }
  }

  /// Cài ngay: app tự tắt, chép bản mới rồi tự mở lại (~10–30 giây).
  Future<void> applyNow() async {
    final info = await _readReady();
    if (info == null) return;
    File('${_root.path}\\attempt.txt').writeAsStringSync('${info['build']}#1');
    if (await _launchApply(info)) exit(0);
  }

  String _set(String s) {
    status = s;
    notifyListeners();
    return s;
  }

  Future<void> _download(
    Map<String, dynamic> j,
    int build,
    String version,
  ) async {
    final root = _root..createSync(recursive: true);
    final zip = File('${root.path}\\download.zip');
    final client = http.Client();
    try {
      final url = Uri.parse('$windowsUpdateBase/${j['zip']}');
      final res = await client
          .send(http.Request('GET', url))
          .timeout(const Duration(seconds: 30));
      if (res.statusCode != 200) throw StateError('mã ${res.statusCode}');
      final sink = zip.openWrite();
      await res.stream.pipe(sink);
    } finally {
      client.close();
    }
    final want = '${j['sha256'] ?? ''}'.toLowerCase();
    if (want.isNotEmpty) {
      final got = (await sha256.bind(zip.openRead()).first).toString();
      if (got != want) {
        zip.deleteSync();
        throw StateError('file tải về bị lỗi (sai mã kiểm tra)');
      }
    }
    // Giải nén ra thư mục tạm rồi mới đổi tên thành "ready".
    final tmp = Directory('${root.path}\\unzip');
    if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    if (_readyInfo.existsSync()) _readyInfo.deleteSync();
    if (_ready.existsSync()) _ready.deleteSync(recursive: true);
    final p = await Process.run('powershell', [
      '-NoProfile',
      '-ExecutionPolicy',
      'Bypass',
      '-Command',
      'Expand-Archive -LiteralPath ${_q(zip.path)} '
          '-DestinationPath ${_q(tmp.path)} -Force',
    ]);
    if (p.exitCode != 0) throw StateError('giải nén lỗi: ${p.stderr}');
    final exe = Platform.resolvedExecutable.split('\\').last;
    if (!File('${tmp.path}\\$exe').existsSync()) {
      throw StateError('trong file zip không có $exe');
    }
    tmp.renameSync(_ready.path);
    zip.deleteSync();
    _readyInfo.writeAsStringSync(
      jsonEncode({
        'build': build,
        'version': version,
        'notes': j['notes'] ?? '',
      }),
    );
    readyVersion = version;
    readyNotes = '${j['notes'] ?? ''}';
    notifyListeners();
  }

  static Future<Map<String, dynamic>?> _readReady() async {
    if (!_readyInfo.existsSync() || !_ready.existsSync()) return null;
    final j =
        jsonDecode(await _readyInfo.readAsString()) as Map<String, dynamic>;
    final build = (j['build'] as num?)?.toInt() ?? 0;
    if (build <= appBuild) {
      // Đã cài rồi (hoặc bản cũ hơn): dọn đi.
      _readyInfo.deleteSync();
      _ready.deleteSync(recursive: true);
      return null;
    }
    return j;
  }

  static Future<bool> _launchApply(Map<String, dynamic> info) async {
    final script = File('${_root.path}\\apply.ps1');
    script.writeAsStringSync(_applyScript, encoding: utf8);
    final exe = Platform.resolvedExecutable.split('\\').last;
    await Process.start('powershell', [
      '-NoProfile',
      '-ExecutionPolicy',
      'Bypass',
      '-WindowStyle',
      'Hidden',
      '-File',
      script.path,
      '-ProcId',
      '$pid',
      '-Src',
      _ready.path,
      '-Dst',
      _appDir.path,
      '-Root',
      _root.path,
      '-Exe',
      exe,
      '-Build',
      '${info['build']}',
    ], mode: ProcessStartMode.detached);
    return true;
  }

  static String _q(String s) => "'${s.replaceAll("'", "''")}'";
}

const _applyScript = r'''
param([int]$ProcId, [string]$Src, [string]$Dst, [string]$Root, [string]$Exe, [string]$Build)
$log = Join-Path $Root 'apply.log'
$run = Join-Path $Root 'running.txt'
$Build | Out-File $run -Encoding ascii
$Host.UI.RawUI.WindowTitle = 'Dang cap nhat Yen Lan Coffee...'
Write-Host 'DANG CAP NHAT COFFEE YEN LAN - VUI LONG CHO, APP SE TU MO LAI'
"$(Get-Date) bat dau cai ban $Build vao $Dst" | Out-File $log -Encoding utf8
# Cho app cu tat han (toi da 30 giay).
for ($i = 0; $i -lt 60; $i++) {
  if (-not (Get-Process -Id $ProcId -ErrorAction SilentlyContinue)) { break }
  Start-Sleep -Milliseconds 500
}
Start-Sleep -Seconds 1
$bak = Join-Path $Root 'backup'
robocopy $Dst $bak /MIR /R:2 /W:1 /NP /NFL /NDL | Out-Null
"backup: $LASTEXITCODE" | Out-File $log -Append -Encoding utf8
robocopy $Src $Dst /E /R:10 /W:1 /NP /NFL /NDL | Out-Null
$rc = $LASTEXITCODE
"copy: $rc" | Out-File $log -Append -Encoding utf8
if ($rc -ge 8) {
  # Chep loi: tra lai ban cu, danh dau bo qua ban nay.
  robocopy $bak $Dst /E /R:10 /W:1 /NP /NFL /NDL | Out-Null
  $Build | Out-File (Join-Path $Root 'skip.txt') -Encoding ascii
  "loi, da tra lai ban cu" | Out-File $log -Append -Encoding utf8
}
Remove-Item (Join-Path $Root 'ready.json') -Force -ErrorAction SilentlyContinue
Remove-Item $Src -Recurse -Force -ErrorAction SilentlyContinue
Remove-Item $run -Force -ErrorAction SilentlyContinue
Start-Process -FilePath (Join-Path $Dst $Exe) -WorkingDirectory $Dst
"$(Get-Date) xong" | Out-File $log -Append -Encoding utf8
''';
