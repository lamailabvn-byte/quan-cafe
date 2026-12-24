import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../diag/diag.dart';

/// Cài đặt > Chẩn đoán máy (chỉ app Windows): kiểm tra bàn phím và xem nhật ký treo.
class DiagSection extends StatefulWidget {
  const DiagSection({super.key});

  @override
  State<DiagSection> createState() => _DiagSectionState();
}

class _DiagSectionState extends State<DiagSection> {
  Timer? _t;
  final _typing = TextEditingController();
  late int _hangs = _countHangs();

  static int _countHangs() =>
      Diag.tail(400).where((l) => l.contains('APP TREO')).length;

  @override
  void initState() {
    super.initState();
    _t = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _t?.cancel();
    _typing.dispose();
    super.dispose();
  }

  void _showLog() {
    final lines = Diag.tail(40);
    setState(() => _hangs = _countHangs());
    showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Nhật ký máy này'),
        content: SizedBox(
          width: 640,
          child: SingleChildScrollView(
            reverse: true,
            child: SelectableText(
              lines.isEmpty ? '(chưa có gì)' : lines.join('\n'),
              style: const TextStyle(fontSize: 13),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('Đóng'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.windows) {
      return const SizedBox.shrink();
    }
    final at = Diag.lastKeyAt;
    final keyText = at == null
        ? 'Chưa nhận được phím nào từ lúc mở app'
        : '${Diag.lastKey}  (${DateTime.now().difference(at).inSeconds} giây trước)';
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Chẩn đoán máy',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Text('Phím bấm gần nhất app nhận được: $keyText'),
            const SizedBox(height: 8),
            TextField(
              controller: _typing,
              decoration: const InputDecoration(
                labelText: 'Gõ thử bàn phím vào đây',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 4),
            const Text(
              'Bấm phím mà dòng "phím gần nhất" đổi nhưng ô trên không hiện chữ: '
              'do bộ gõ tiếng Việt của Windows. Bấm chữ "ENG VI" ở góc phải dưới '
              'màn hình, chọn bàn phím US.',
              style: TextStyle(fontSize: 13, color: Colors.black54),
            ),
            const SizedBox(height: 12),
            Text('Số lần app bị treo ghi được: $_hangs'),
            if (Diag.logPath != null)
              SelectableText(
                'File nhật ký: ${Diag.logPath}',
                style: const TextStyle(fontSize: 13, color: Colors.black54),
              ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: _showLog,
              icon: const Icon(Icons.description_outlined),
              label: const Text('Xem nhật ký'),
            ),
          ],
        ),
      ),
    );
  }
}
