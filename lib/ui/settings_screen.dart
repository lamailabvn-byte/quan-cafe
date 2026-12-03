import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data/database.dart';
import '../printing/printer_service.dart';

/// Cài đặt quán và máy in hóa đơn.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _name = TextEditingController();
  final _address = TextEditingController();
  final _phone = TextEditingController();
  final _footer = TextEditingController();
  String? _printer;
  String _paper = '58';
  bool _drawer = false;
  List<String> _printers = [];
  bool _loaded = false;
  late final PrinterService _ps = PrinterService(context.read<AppDatabase>());

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final s = await context.read<AppDatabase>().allSettings();
    List<String> printers = [];
    try {
      printers = _ps.listPrinters();
    } catch (_) {}
    setState(() {
      _name.text = s['shop_name'] ?? 'Quán Cafe';
      _address.text = s['shop_address'] ?? '';
      _phone.text = s['shop_phone'] ?? '';
      _footer.text = s['receipt_footer'] ?? 'Cảm ơn quý khách, hẹn gặp lại!';
      _printer = s['printer_name'];
      _paper = s['paper_width'] ?? '58';
      _drawer = s['open_drawer'] == '1';
      _printers = printers;
      _loaded = true;
    });
  }

  Future<void> _save() async {
    final db = context.read<AppDatabase>();
    await db.setSetting('shop_name', _name.text.trim());
    await db.setSetting('shop_address', _address.text.trim());
    await db.setSetting('shop_phone', _phone.text.trim());
    await db.setSetting('receipt_footer', _footer.text.trim());
    await db.setSetting('printer_name', _printer ?? '');
    await db.setSetting('paper_width', _paper);
    await db.setSetting('open_drawer', _drawer ? '1' : '0');
  }

  Future<void> _testPrint() async {
    final m = ScaffoldMessenger.of(context);
    await _save();
    try {
      await _ps.printTest();
      m.showSnackBar(const SnackBar(content: Text('Đã gửi lệnh in thử')));
    } catch (e) {
      m.showSnackBar(SnackBar(content: Text('Lỗi: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_loaded)
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    final printerItems = {
      ..._printers,
      if (_printer != null && _printer!.isNotEmpty) _printer!,
    };
    return Scaffold(
      appBar: AppBar(title: const Text('Cài đặt')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text(
                'Thông tin in trên hóa đơn',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              TextField(
                controller: _name,
                decoration: const InputDecoration(labelText: 'Tên quán'),
              ),
              TextField(
                controller: _address,
                decoration: const InputDecoration(labelText: 'Địa chỉ'),
              ),
              TextField(
                controller: _phone,
                decoration: const InputDecoration(labelText: 'Số điện thoại'),
              ),
              TextField(
                controller: _footer,
                decoration: const InputDecoration(
                  labelText: 'Lời chào cuối phiếu',
                ),
              ),
              const SizedBox(height: 24),
              Text('Máy in', style: Theme.of(context).textTheme.titleMedium),
              if (!_ps.supported)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    'Thiết bị này không in trực tiếp được. Hóa đơn được in ở máy tính tiền Windows.',
                  ),
                )
              else ...[
                DropdownButtonFormField<String>(
                  initialValue: (_printer?.isEmpty ?? true) ? null : _printer,
                  decoration: const InputDecoration(
                    labelText: 'Chọn máy in hóa đơn',
                  ),
                  items: [
                    for (final p in printerItems)
                      DropdownMenuItem(value: p, child: Text(p)),
                  ],
                  onChanged: (v) => setState(() => _printer = v),
                ),
                if (_printers.isEmpty)
                  const Text(
                    'Không thấy máy in nào. Hãy cài driver máy in USB trên Windows trước.',
                    style: TextStyle(color: Colors.red),
                  ),
                const SizedBox(height: 12),
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: '58', label: Text('Khổ 58mm')),
                    ButtonSegment(value: '80', label: Text('Khổ 80mm')),
                  ],
                  selected: {_paper},
                  onSelectionChanged: (s) => setState(() => _paper = s.first),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Mở ngăn kéo tiền khi thu tiền mặt'),
                  value: _drawer,
                  onChanged: (v) => setState(() => _drawer = v),
                ),
                OutlinedButton.icon(
                  onPressed: _testPrint,
                  icon: const Icon(Icons.print),
                  label: const Text('In thử'),
                ),
              ],
              const SizedBox(height: 24),
              FilledButton(
                onPressed: () async {
                  final m = ScaffoldMessenger.of(context);
                  await _save();
                  m.showSnackBar(const SnackBar(content: Text('Đã lưu')));
                },
                child: const Text('Lưu cài đặt'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
