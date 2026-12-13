import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../data/database.dart';
import '../hub/hub_server.dart';
import '../sync/sync_service.dart';

/// Máy POS chạy app Windows thì làm máy chủ trong quán.
bool get hubHostPlatform =>
    !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;

/// Cài đặt > Máy chủ trong quán (bản 1.25).
/// - Máy POS (Windows): bật/tắt máy chủ, xem địa chỉ + mã QR cho điện thoại mở.
/// - Điện thoại đang mở app từ máy POS: cho biết đang nối máy POS.
/// - App Android: nhập địa chỉ máy POS để đồng bộ qua wifi quán.
class HubSection extends StatefulWidget {
  const HubSection({super.key});

  @override
  State<HubSection> createState() => _HubSectionState();
}

String _d(DateTime t) =>
    '${t.day.toString().padLeft(2, '0')}/${t.month.toString().padLeft(2, '0')}/${t.year}';

/// Bản 1.28: dòng cho biết máy đang đồng bộ qua máy POS hay qua internet.
Widget _autoLine(SyncService sync) {
  if (sync.autoHubBase == null) return const SizedBox.shrink();
  return Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(
      sync.viaHub
          ? 'Đang đồng bộ qua máy POS trong quán (wifi quán, không cần internet).'
          : 'Đang đồng bộ qua internet'
                '${sync.autoHubStatus == null ? '' : ' (${sync.autoHubStatus})'}'
                '. Bắt wifi quán là tự chuyển sang máy POS.',
      style: TextStyle(
        color: sync.viaHub ? const Color(0xFF2E7D32) : null,
        fontWeight: sync.viaHub ? FontWeight.bold : null,
      ),
    ),
  );
}

class _HubSectionState extends State<HubSection> {
  List<String>? _addrs;
  bool? _enabled;
  final _url = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final db = context.read<AppDatabase>();
    final hub = context.read<HubServer?>();
    final en = await db.getSetting('hub_enabled') != '0';
    final addrs = hub == null ? <String>[] : await hub.addresses();
    _url.text = await db.getSetting('hub_url') ?? '';
    if (mounted) {
      setState(() {
        _enabled = en;
        _addrs = addrs;
      });
    }
  }

  @override
  void dispose() {
    _url.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final sync = context.watch<SyncService>();
    final hub = context.watch<HubServer?>();
    final children = <Widget>[Text('Máy chủ trong quán', style: t.titleMedium)];

    if (hubHostPlatform && hub != null) {
      children.addAll([
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: _enabled ?? true,
          title: const Text('Máy này làm máy chủ trong quán'),
          subtitle: const Text(
            'Điện thoại dùng wifi quán mở địa chỉ bên dưới: bán hàng, xem bàn '
            'với nhau được cả khi rớt mạng internet.',
          ),
          onChanged: (v) async {
            await context.read<AppDatabase>().setSetting(
              'hub_enabled',
              v ? '1' : '0',
            );
            setState(() => _enabled = v);
            v ? await hub.start() : await hub.stop();
          },
        ),
        if (hub.error != null)
          Text(
            'Không mở được máy chủ: ${hub.error}',
            style: const TextStyle(color: Colors.red),
          ),
        if (hub.running) ...[
          Text(
            'Đang chạy · ${hub.activeClients} máy đang nối',
            style: const TextStyle(
              color: Color(0xFF2E7D32),
              fontWeight: FontWeight.bold,
            ),
          ),
          Text(
            hub.secureRunning
                ? 'Link chung: đang mở cổng https ${HubServer.securePort}'
                      '${hub.certExpires == null ? '' : ' · chứng chỉ hạn ${_d(hub.certExpires!)}'}'
                      '. Điện thoại mở link chung bắt wifi quán tự đi qua máy này.'
                : hub.secureError != null
                ? 'Cổng https lỗi: ${hub.secureError}'
                : 'Link chung: chưa có chứng chỉ https (chờ cài tên miền).',
            style: TextStyle(
              color: hub.secureError != null ? Colors.red : null,
            ),
          ),
          const SizedBox(height: 8),
          if (_addrs == null)
            const LinearProgressIndicator()
          else if (_addrs!.isEmpty)
            const Text('Máy chưa nối wifi / mạng LAN.')
          else
            for (final a in _addrs!)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    Container(
                      color: Colors.white,
                      padding: const EdgeInsets.all(6),
                      child: QrImageView(data: a, size: 120),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SelectableText(
                            a,
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const Text(
                            'Điện thoại quét mã này (hoặc gõ địa chỉ vào Safari/Chrome), '
                            'rồi "Thêm vào MH chính" để lần sau bấm icon là vào.',
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
        ],
      ]);
    } else if (kIsWeb && sync.hubMode) {
      children.addAll([
        Text(
          sync.connected
              ? 'Máy này đang nối máy POS (${sync.hubUrl}). Bán hàng được cả khi '
                    'quán rớt mạng internet; máy POS tự gửi dữ liệu lên cloud.'
              : 'Mở từ máy POS (${sync.hubUrl}) nhưng chưa đăng nhập.',
        ),
      ]);
    } else if (!kIsWeb) {
      children.addAll([
        _autoLine(sync),
        const Text(
          'Nhập địa chỉ máy POS (vd. 192.168.1.50:8080) để máy này đồng bộ với '
          'máy POS qua wifi quán thay vì qua internet. Để trống = dùng cloud như cũ.',
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _url,
          decoration: const InputDecoration(labelText: 'Địa chỉ máy POS'),
        ),
        const SizedBox(height: 8),
        FilledButton.tonal(
          onPressed: () async {
            final m = ScaffoldMessenger.of(context);
            await sync.setHubUrl(_url.text);
            m.showSnackBar(
              SnackBar(
                content: Text(
                  sync.hubMode
                      ? 'Đã đặt máy chủ POS. Đăng xuất rồi đăng nhập lại bằng tên đăng nhập.'
                      : 'Đã quay về đồng bộ qua cloud.',
                ),
              ),
            );
          },
          child: const Text('Lưu địa chỉ'),
        ),
      ]);
    } else if (sync.autoHubBase != null && sync.connected) {
      children.add(_autoLine(sync));
    } else {
      return const SizedBox.shrink();
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: children,
    );
  }
}
