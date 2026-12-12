import 'dart:convert';
import 'dart:io' if (dart.library.js_interop) 'web_io_stub.dart';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../config.dart';
import '../data/database.dart';
import 'windows_updater.dart';
import 'reload.dart' if (dart.library.js_interop) 'reload_web.dart';

/// Thông tin bản mới trong file update/version.json:
/// {"build": 8, "version": "1.6.0", "apk": "update/QuanCafe.apk", "notes": "..."}
class UpdateInfo {
  UpdateInfo(this.build, this.version, this.apkUrl, this.notes);
  final int build;
  final String version;
  final Uri apkUrl;
  final String notes;
}

/// Tự cập nhật:
/// - Bản web: thấy bản mới thì hỏi tải lại trang.
/// - Bản Android: tải APK mới về rồi mở màn hình cài (cài đè, giữ dữ liệu vì cùng khóa ký).
class UpdateService {
  UpdateService(this.db);
  final AppDatabase db;

  static const _channel = MethodChannel('quan_cafe/updater');
  static bool _checkedThisRun = false;

  bool get supported =>
      kIsWeb || defaultTargetPlatform == TargetPlatform.android;

  Future<Uri> _base() async {
    if (kIsWeb) return Uri.base;
    final s = await db.getSetting('update_url');
    return Uri.parse(
      (s == null || s.trim().isEmpty) ? defaultUpdateBase : s.trim(),
    );
  }

  Future<UpdateInfo?> check() async {
    final base = await _base();
    final url = base
        .resolve('update/version.json')
        .replace(
          queryParameters: {'t': '${DateTime.now().millisecondsSinceEpoch}'},
        );
    final r = await http.get(url).timeout(const Duration(seconds: 8));
    if (r.statusCode != 200) return null;
    final j = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
    final build = (j['build'] as num?)?.toInt() ?? 0;
    if (build <= appBuild) return null;
    return UpdateInfo(
      build,
      '${j['version'] ?? ''}',
      base.resolve('${j['apk'] ?? 'update/QuanCafe.apk'}'),
      '${j['notes'] ?? ''}',
    );
  }

  /// Kiểm tra 1 lần mỗi lần mở app; có bản mới thì hỏi người dùng.
  Future<void> checkOnStart(BuildContext context) async {
    if (_checkedThisRun || !supported) return;
    _checkedThisRun = true;
    try {
      final info = await check();
      if (info != null && context.mounted) await prompt(context, info);
    } catch (_) {
      // Mất mạng hoặc chưa có file version.json: bỏ qua, lần sau kiểm tra lại.
    }
  }

  Future<void> prompt(BuildContext context, UpdateInfo info) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.system_update, size: 40),
        title: Text('Có bản mới ${info.version}'),
        content: Text(
          [
            'Bạn đang dùng bản $appVersion.',
            if (info.notes.isNotEmpty) info.notes,
            kIsWeb
                ? 'Bấm Cập nhật để tải lại trang.'
                : 'Bấm Cập nhật để tải về và cài đè (dữ liệu vẫn giữ nguyên).',
          ].join('\n\n'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Để sau'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Cập nhật'),
          ),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    if (kIsWeb) {
      reloadPage();
      return;
    }
    await _downloadAndInstall(context, info);
  }

  Future<void> _downloadAndInstall(
    BuildContext context,
    UpdateInfo info,
  ) async {
    final progress = ValueNotifier<double?>(null);
    final messenger = ScaffoldMessenger.of(context);
    final nav = Navigator.of(context);
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => AlertDialog(
        title: const Text('Đang tải bản mới...'),
        content: ValueListenableBuilder<double?>(
          valueListenable: progress,
          builder: (_, v, _) => Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              LinearProgressIndicator(value: v),
              const SizedBox(height: 8),
              Text(v == null ? '' : '${(v * 100).round()}%'),
            ],
          ),
        ),
      ),
    );
    try {
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/QuanCafe-${info.version}.apk');
      final client = http.Client();
      final res = await client.send(http.Request('GET', info.apkUrl));
      if (res.statusCode != 200) throw StateError('Lỗi tải ${res.statusCode}');
      final total = res.contentLength ?? 0;
      final sink = file.openWrite();
      var got = 0;
      await for (final chunk in res.stream) {
        sink.add(chunk);
        got += chunk.length;
        if (total > 0) progress.value = got / total;
      }
      await sink.close();
      client.close();
      nav.pop();
      await _channel.invokeMethod('install', {'path': file.path});
    } catch (e) {
      nav.pop();
      messenger.showSnackBar(
        SnackBar(content: Text('Không cập nhật được: $e')),
      );
    }
  }
}

/// Gắn vào màn hình chính để tự kiểm tra bản mới khi mở app.
class UpdateCheck extends StatefulWidget {
  const UpdateCheck({super.key, required this.db});
  final AppDatabase db;

  @override
  State<UpdateCheck> createState() => _UpdateCheckState();
}

class _UpdateCheckState extends State<UpdateCheck> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => UpdateService(widget.db).checkOnStart(context),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!WindowsUpdater.supported) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: WindowsUpdater.instance,
      builder: (context, _) {
        final v = WindowsUpdater.instance.readyVersion;
        if (v == null) return const SizedBox.shrink();
        return Material(
          color: const Color(0xFF1E8A3A),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: Row(
              children: [
                const Icon(Icons.system_update, color: Colors.white),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Có bản mới $v, lần mở app sau sẽ tự cài.',
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                TextButton(
                  style: TextButton.styleFrom(foregroundColor: Colors.white),
                  onPressed: () => confirmWindowsUpdate(context),
                  child: const Text('CẬP NHẬT NGAY'),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Hỏi trước khi cài bản Windows mới (app tắt ~20 giây rồi tự mở lại).
Future<void> confirmWindowsUpdate(BuildContext context) async {
  final w = WindowsUpdater.instance;
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      icon: const Icon(Icons.system_update, size: 40),
      title: Text('Cài bản ${w.readyVersion} ngay?'),
      content: Text(
        [
          'Bạn đang dùng bản $appVersion.',
          if ((w.readyNotes ?? '').isNotEmpty) w.readyNotes!,
          'App sẽ tắt khoảng 20 giây rồi tự mở lại. Dữ liệu và bàn đang mở '
              'vẫn giữ nguyên. Đừng bấm khi đang tính tiền.',
        ].join('\n\n'),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('Để sau'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('Cài ngay'),
        ),
      ],
    ),
  );
  if (ok == true) await w.applyNow();
}
