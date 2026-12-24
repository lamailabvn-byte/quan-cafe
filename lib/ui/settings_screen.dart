import 'wipe_test_data.dart';

import 'package:flutter/foundation.dart'
    show kIsWeb, defaultTargetPlatform, TargetPlatform;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'diag_section.dart';
import 'hub_section.dart';

import '../auth/auth_service.dart';
import '../payment/vietqr.dart';

import '../alerts/stock_alert.dart';
import '../config.dart';
import '../data/database.dart';
import '../update/update_service.dart';
import '../update/windows_updater.dart';
import '../printing/printer_service.dart';
import '../sync/sync_service.dart';
import '../sync/print_relay.dart';
import 'common.dart';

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
  final _tables = TextEditingController();
  final _bankAccount = TextEditingController();
  final _bankHolder = TextEditingController();
  String _bankBin = '';
  final _momoAccount = TextEditingController();
  final _momoHolder = TextEditingController();
  final _updateUrl = TextEditingController();
  bool _voice = true;
  bool _payVoice = true;
  bool? _viVoice;
  bool _attendanceDevice = false;
  String? _printer;
  String _paper = '58';
  bool _drawer = false;
  bool _dark = true;
  bool _printHost = false;
  String _labelPrinter = '';
  String _labelMode = 'tspl';
  String _labelSize = '40x30';
  List<PrinterChoice> _printers = [];
  bool _loaded = false;
  late final PrinterService _ps = PrinterService(context.read<AppDatabase>());

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final s = await context.read<AppDatabase>().allSettings();
    List<PrinterChoice> printers = [];
    try {
      printers = await _ps.listPrinters();
    } catch (_) {}
    setState(() {
      _name.text = shopDisplayName(s['shop_name']);
      _address.text = s['shop_address'] ?? '';
      _phone.text = s['shop_phone'] ?? '';
      _footer.text = s['receipt_footer'] ?? 'Cảm ơn quý khách, hẹn gặp lại!';
      _bankBin = s['bank_bin'] ?? '';
      _bankAccount.text = s['bank_account'] ?? '';
      _bankHolder.text = s['bank_holder'] ?? '';
      _momoAccount.text = s['momo_account'] ?? '';
      _momoHolder.text = s['momo_holder'] ?? '';
      _printer = s['printer_name'];
      _paper = s['paper_width'] ?? '58';
      _drawer = s['open_drawer'] == '1';
      _dark = s['print_dark'] != '0';
      _printHost = s['print_host'] == '1';
      _labelPrinter = s['label_printer_name'] ?? '';
      _labelMode = s['label_mode'] ?? 'tspl';
      _labelSize = '${s['label_width'] ?? '40'}x${s['label_height'] ?? '30'}';
      _tables.text = s['table_count'] ?? '40';
      _updateUrl.text = s['update_url'] ?? defaultUpdateBase;
      _voice = s['stock_voice'] != '0';
      _payVoice = s['pay_voice'] != '0';
      _attendanceDevice = s['attendance_device'] == '1';
      _printers = printers;
      _loaded = true;
    });
  }

  Future<void> _save() async {
    final db = context.read<AppDatabase>();
    final alert = context.read<StockAlert?>();
    final relay = context.read<PrintRelay?>();
    await db.setSetting('shop_name', _name.text.trim());
    await db.setSetting('shop_address', _address.text.trim());
    await db.setSetting('shop_phone', _phone.text.trim());
    await db.setSetting('receipt_footer', _footer.text.trim());
    if (context.read<AuthService>().isOwner) {
      await db.setPaymentSetting('bank_bin', _bankBin);
      await db.setPaymentSetting(
        'bank_account',
        _bankAccount.text.replaceAll(RegExp(r'\s'), ''),
      );
      await db.setPaymentSetting('bank_holder', _bankHolder.text.trim());
      await db.setPaymentSetting('momo_bin', VietQr.momoBin);
      await db.setPaymentSetting(
        'momo_account',
        _momoAccount.text.replaceAll(RegExp(r'\s'), '').toUpperCase(),
      );
      await db.setPaymentSetting('momo_holder', _momoHolder.text.trim());
    }
    await db.setSetting('printer_name', _printer ?? '');
    await db.setSetting('paper_width', _paper);
    await db.setSetting('open_drawer', _drawer ? '1' : '0');
    await db.setSetting('print_dark', _dark ? '1' : '0');
    await db.setSetting('print_host', _printHost ? '1' : '0');
    await relay?.refresh();
    await db.setSetting('label_printer_name', _labelPrinter);
    await db.setSetting('label_mode', _labelMode);
    final size = _labelSize.split('x');
    await db.setSetting('label_width', size[0]);
    await db.setSetting('label_height', size[1]);
    final n = int.tryParse(_tables.text);
    if (n != null && n > 0 && n <= 200)
      await db.setSetting('table_count', '$n');
    await alert?.setEnabled(_voice);
    await alert?.setPayVoice(_payVoice);
    await db.setSetting('attendance_device', _attendanceDevice ? '1' : '0');
    await db.setSetting('update_url', _updateUrl.text.trim());
  }

  Future<void> _checkUpdate() async {
    final m = ScaffoldMessenger.of(context);
    await _save();
    if (!mounted) return;
    if (WindowsUpdater.supported) {
      final w = WindowsUpdater.instance;
      m.showSnackBar(const SnackBar(content: Text('Đang kiểm tra bản mới...')));
      final msg = await w.checkNow(manual: true);
      if (!mounted) return;
      m.hideCurrentSnackBar();
      if (w.readyVersion != null) {
        await confirmWindowsUpdate(context);
      } else {
        m.showSnackBar(SnackBar(content: Text(msg)));
      }
      return;
    }
    final up = UpdateService(context.read<AppDatabase>());
    try {
      final info = await up.check();
      if (!mounted) return;
      if (info == null) {
        m.showSnackBar(const SnackBar(content: Text('Đang dùng bản mới nhất')));
      } else {
        await up.prompt(context, info);
      }
    } catch (e) {
      m.showSnackBar(SnackBar(content: Text('Không kiểm tra được: $e')));
    }
  }

  Future<void> _clearQueue() async {
    final messenger = ScaffoldMessenger.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Xóa lệnh in đang chờ?'),
        content: const Text(
          'Các phiếu chưa in ra giấy trên máy này sẽ bị xóa. Đơn bán và doanh thu '
          'vẫn giữ nguyên, cần phiếu nào thì vào Lịch sử bán để in lại.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Quay lại'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Xóa'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    String msg;
    try {
      msg = await _ps.clearQueue();
    } catch (e) {
      msg = 'Không xóa được: $e';
    }
    messenger.showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _testPrint() async {
    final m = ScaffoldMessenger.of(context);
    await _save();
    try {
      if ((_printer ?? '').isEmpty && await _ps.ready()) {
        final r = await _ps.printTestRemote();
        m.showSnackBar(SnackBar(content: Text(r)));
        return;
      }
      await _ps.printTest();
      m.showSnackBar(const SnackBar(content: Text('Đã gửi lệnh in thử')));
    } catch (e) {
      m.showSnackBar(SnackBar(content: Text('Lỗi: $e')));
    }
  }

  Future<void> _testLabel() async {
    final m = ScaffoldMessenger.of(context);
    await _save();
    try {
      await _ps.printTestLabel();
      m.showSnackBar(const SnackBar(content: Text('Đã gửi lệnh in thử tem')));
    } catch (e) {
      m.showSnackBar(SnackBar(content: Text('Lỗi: $e')));
    }
  }

  String _relayStatus() {
    final r = context.watch<PrintRelay?>();
    if (r == null || !_printHost) return '';
    if (r.lastError != null)
      return '\nLần in giúp gần nhất bị lỗi: ${r.lastError}';
    if (r.printed > 0) return '\nĐã in giúp ${r.printed} lệnh từ lúc mở app.';
    return '';
  }

  Future<void> _refreshPrinters() async {
    try {
      final list = await _ps.listPrinters();
      setState(() => _printers = list);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    if (!_loaded)
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    final printerItems = <String, String>{
      if (_printer != null && _printer!.isNotEmpty)
        _printer!: '${_printer!} (chưa cắm)',
      for (final p in _printers) p.key: p.label,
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
              const SizedBox(height: 12),
              TextField(
                controller: _name,
                decoration: const InputDecoration(labelText: 'Tên quán'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _address,
                decoration: const InputDecoration(labelText: 'Địa chỉ'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _phone,
                decoration: const InputDecoration(labelText: 'Số điện thoại'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _footer,
                decoration: const InputDecoration(
                  labelText: 'Lời chào cuối phiếu',
                ),
              ),
              // Tài khoản nhận tiền: chỉ chủ quán và admin xem / sửa.
              if (context.read<AuthService>().isOwner) ...[
                const SizedBox(height: 24),
                Text(
                  'Tài khoản ngân hàng (mã QR chuyển khoản)',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 4),
                Text(
                  'Khách chọn chuyển khoản thì hiện mã QR có sẵn số tiền; phiếu tạm tính in kèm mã. '
                  'Lưu chung cho cả quán, máy nào cũng dùng được.',
                  style: TextStyle(color: Colors.grey.shade700, fontSize: 13),
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  initialValue: _bankBin,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Ngân hàng'),
                  items: [
                    const DropdownMenuItem(value: '', child: Text('Chưa chọn')),
                    for (final (bin, name) in VietQr.banks)
                      DropdownMenuItem(value: bin, child: Text(name)),
                  ],
                  onChanged: (v) => setState(() => _bankBin = v ?? ''),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _bankAccount,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Số tài khoản'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _bankHolder,
                  textCapitalization: TextCapitalization.characters,
                  decoration: const InputDecoration(
                    labelText: 'Tên chủ tài khoản (không bắt buộc)',
                  ),
                ),
                const SizedBox(height: 24),
                Text(
                  'Tài khoản MoMo (mã QR MoMo)',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 4),
                Text(
                  'Ví MoMo nhận tiền qua số tài khoản ở Ngân hàng Bản Việt (BVBank), '
                  'xem trong app MoMo > Nhận tiền > tài khoản ngân hàng. Khách quét bằng MoMo '
                  'hoặc app ngân hàng nào cũng được.',
                  style: TextStyle(color: Colors.grey.shade700, fontSize: 13),
                ),
                const SizedBox(height: 8),
                const InputDecorator(
                  decoration: InputDecoration(labelText: 'Ngân hàng'),
                  child: Text('BVBank - NH TMCP Bản Việt'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _momoAccount,
                  textCapitalization: TextCapitalization.characters,
                  decoration: const InputDecoration(
                    labelText: 'Số tài khoản MoMo (VD 99MM...)',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _momoHolder,
                  textCapitalization: TextCapitalization.characters,
                  decoration: const InputDecoration(
                    labelText: 'Tên chủ tài khoản (không bắt buộc)',
                  ),
                ),
              ],
              const SizedBox(height: 24),
              Text(
                'Phiên bản & cập nhật',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(child: Text('Đang dùng bản $appVersion')),
                  OutlinedButton.icon(
                    icon: const Icon(Icons.system_update),
                    label: const Text('Kiểm tra bản mới'),
                    onPressed: _checkUpdate,
                  ),
                ],
              ),
              if (WindowsUpdater.supported)
                ListenableBuilder(
                  listenable: WindowsUpdater.instance,
                  builder: (_, _) => Text(
                    'App tự tải bản mới (mỗi 3 tiếng), mở lại app là cài. '
                    '${WindowsUpdater.instance.status}',
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
              if (!kIsWeb && !WindowsUpdater.supported) ...[
                const SizedBox(height: 8),
                TextField(
                  controller: _updateUrl,
                  decoration: const InputDecoration(
                    labelText: 'Địa chỉ lấy bản mới (trang web của quán)',
                    isDense: true,
                  ),
                ),
              ],
              const SizedBox(height: 24),
              Text('Máy in', style: Theme.of(context).textTheme.titleMedium),
              if (!_ps.supported)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    'Thiết bị này không in trực tiếp được. Bấm In thì lệnh tự gửi sang máy tính tiền.',
                  ),
                )
              else ...[
                DropdownButtonFormField<String>(
                  initialValue: (_printer?.isEmpty ?? true) ? '' : _printer,
                  decoration: const InputDecoration(
                    labelText: 'Chọn máy in hóa đơn',
                  ),
                  items: [
                    const DropdownMenuItem(
                      value: '',
                      child: Text('Không có (gửi lệnh in sang máy tính tiền)'),
                    ),
                    for (final e in printerItems.entries)
                      DropdownMenuItem(value: e.key, child: Text(e.value)),
                  ],
                  onChanged: (v) => setState(() => _printer = v),
                ),
                Row(
                  children: [
                    if (_printers.isEmpty && kIsWeb)
                      // Bản 1.28.3: điện thoại không cắm máy in -> bill in ở máy
                      // tính tiền (qua wifi quán, hoặc qua mạng khi dùng 4G/5G).
                      Expanded(
                        child: Text(
                          context.watch<SyncService>().canHubPrint
                              ? 'Bill được in trực tiếp tại máy chủ (qua wifi)'
                              : 'Bill gửi lên Server sang máy chủ',
                          style: const TextStyle(color: Color(0xFF2E7D32)),
                        ),
                      )
                    else if (_printers.isEmpty)
                      Expanded(
                        child: Text(
                          _ps.hint,
                          style: const TextStyle(color: Colors.red),
                        ),
                      )
                    else
                      const Spacer(),
                    TextButton.icon(
                      onPressed: _refreshPrinters,
                      icon: const Icon(Icons.refresh),
                      label: const Text('Làm mới'),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                SegmentedButton<String>(
                  showSelectedIcon: false,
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
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('In đậm (chữ rõ hơn)'),
                  subtitle: const Text('Tắt nếu phiếu in ra quá đậm, nhòe'),
                  value: _dark,
                  onChanged: (v) => setState(() => _dark = v),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Máy này in giúp các máy khác'),
                  subtitle: Text(
                    'Bật ở máy tính tiền có cắm máy in. Điện thoại, máy chưa chọn '
                    'máy in bấm In thì lệnh tự chuyển sang máy này in (cần mở app).'
                    '${_relayStatus()}',
                  ),
                  value: _printHost,
                  onChanged: (v) => setState(() => _printHost = v),
                ),
                OutlinedButton.icon(
                  onPressed: _testPrint,
                  icon: const Icon(Icons.print),
                  label: const Text('In thử'),
                ),
                if (PrinterService.canClearQueue) ...[
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: _clearQueue,
                    icon: const Icon(Icons.delete_sweep),
                    label: const Text('Xóa lệnh in đang chờ'),
                  ),
                ],
                const SizedBox(height: 24),
                Text(
                  'Máy in tem dán ly',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  initialValue: _labelPrinter,
                  decoration: const InputDecoration(
                    labelText: 'Chọn máy in tem',
                  ),
                  items: [
                    const DropdownMenuItem(
                      value: '',
                      child: Text('Dùng chung máy in hóa đơn'),
                    ),
                    if (_labelPrinter.isNotEmpty &&
                        !_printers.any((p) => p.key == _labelPrinter))
                      DropdownMenuItem(
                        value: _labelPrinter,
                        child: Text('$_labelPrinter (chưa cắm)'),
                      ),
                    for (final p in _printers)
                      DropdownMenuItem(value: p.key, child: Text(p.label)),
                  ],
                  onChanged: (v) => setState(() => _labelPrinter = v ?? ''),
                ),
                if (_labelPrinter.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  SegmentedButton<String>(
                    showSelectedIcon: false,
                    segments: const [
                      ButtonSegment(
                        value: 'tspl',
                        label: Text('Máy in tem (TSPL)'),
                      ),
                      ButtonSegment(
                        value: 'escpos',
                        label: Text('Máy in bill (ESC/POS)'),
                      ),
                    ],
                    selected: {_labelMode},
                    onSelectionChanged: (s) =>
                        setState(() => _labelMode = s.first),
                  ),
                  if (_labelMode == 'tspl') ...[
                    const SizedBox(height: 12),
                    SegmentedButton<String>(
                      showSelectedIcon: false,
                      segments: const [
                        ButtonSegment(value: '40x30', label: Text('40x30mm')),
                        ButtonSegment(value: '50x30', label: Text('50x30mm')),
                        ButtonSegment(value: '35x25', label: Text('35x25mm')),
                      ],
                      selected: {_labelSize},
                      onSelectionChanged: (s) =>
                          setState(() => _labelSize = s.first),
                    ),
                  ],
                ],
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: _testLabel,
                  icon: const Icon(Icons.label_outline),
                  label: const Text('In thử tem'),
                ),
              ],
              const SizedBox(height: 24),
              Text('Bán hàng', style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 12),
              TextField(
                controller: _tables,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Số bàn trong quán',
                ),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Đọc to cảnh báo hết nguyên liệu'),
                subtitle: const Text(
                  'Bíp và đọc tên nguyên liệu khi sắp hết hoặc đã hết',
                ),
                value: _voice,
                onChanged: (v) => setState(() => _voice = v),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Đọc khi thanh toán'),
                subtitle: const Text(
                  'VD: "Bàn 5 đã thanh toán 85 nghìn" (máy nào bán cũng đọc)',
                ),
                value: _payVoice,
                onChanged: (v) => setState(() => _payVoice = v),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Máy này dùng để chấm công'),
                subtitle: const Text(
                  'Nhân viên chỉ Vào/Ra ca được trên máy bật mục này (máy của quán), tránh chấm công từ xa',
                ),
                value: _attendanceDevice,
                onChanged: (v) => setState(() => _attendanceDevice = v),
              ),
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                  onPressed: () async {
                    final alert = context.read<StockAlert?>();
                    await alert?.test();
                    final ok = alert?.hasVietnamese;
                    if (mounted) setState(() => _viVoice = ok);
                  },
                  icon: const Icon(Icons.volume_up),
                  label: const Text('Thử loa'),
                ),
              ),
              if (_viVoice == false &&
                  (kIsWeb || defaultTargetPlatform == TargetPlatform.windows))
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: Text(
                    'Máy này không có sẵn giọng tiếng Việt nên app đọc bằng giọng Việt '
                    'của Google qua mạng. Mất mạng thì phát câu báo ghi âm sẵn.',
                  ),
                ),
              if (_viVoice == false &&
                  !kIsWeb &&
                  defaultTargetPlatform != TargetPlatform.windows)
                Container(
                  margin: const EdgeInsets.only(top: 8),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFEBEE),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Text(
                    'Máy này chưa có giọng đọc tiếng Việt nên đọc sai giọng. Cách cài: '
                    'Cài đặt điện thoại > Quản lý chung > Chuyển văn bản thành giọng nói > '
                    'chọn "Google" > bấm bánh răng > Cài đặt dữ liệu giọng nói > Tiếng Việt > tải về. '
                    'Trên máy tính: dùng Chrome/Edge bản mới.',
                    style: TextStyle(color: Color(0xFFC62828)),
                  ),
                ),
              const SizedBox(height: 24),
              const _SyncSection(),
              const SizedBox(height: 24),
              const HubSection(),
              const SizedBox(height: 24),
              const DiagSection(),
              const SizedBox(height: 24),
              const WipeTestDataCard(),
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

/// Kết nối tài khoản quán trên Supabase để đồng bộ dữ liệu giữa các máy.
class _SyncSection extends StatefulWidget {
  const _SyncSection();

  @override
  State<_SyncSection> createState() => _SyncSectionState();
}

class _SyncSectionState extends State<_SyncSection> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  Widget build(BuildContext context) {
    final sync = context.watch<SyncService>();
    final t = Theme.of(context).textTheme;
    final children = <Widget>[Text('Đồng bộ dữ liệu', style: t.titleMedium)];
    if (!sync.configured) {
      children.add(
        const Text('Bản app này chưa gắn Supabase nên chỉ lưu trên máy.'),
      );
    } else if (!sync.connected) {
      children.addAll([
        const Text(
          'Đăng nhập tài khoản quán (dùng chung cho mọi máy của quán).',
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _email,
          keyboardType: TextInputType.emailAddress,
          decoration: const InputDecoration(labelText: 'Email'),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _password,
          obscureText: true,
          decoration: const InputDecoration(labelText: 'Mật khẩu'),
        ),
        if (_error != null)
          Text(_error!, style: const TextStyle(color: Colors.red)),
        const SizedBox(height: 8),
        FilledButton.tonal(
          onPressed: _busy
              ? null
              : () async {
                  setState(() {
                    _busy = true;
                    _error = null;
                  });
                  final shopName =
                      await context.read<AppDatabase>().getSetting(
                        'shop_name',
                      ) ??
                      appName;
                  final err = await sync.connect(
                    _email.text,
                    _password.text,
                    shopName,
                  );
                  if (mounted) {
                    setState(() {
                      _busy = false;
                      _error = err;
                    });
                  }
                },
          child: Text(_busy ? 'Đang kết nối...' : 'Kết nối'),
        ),
      ]);
    } else {
      children.addAll([
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(
            sync.lastError == null ? Icons.cloud_done : Icons.cloud_off,
            color: sync.lastError == null ? Colors.green : Colors.red,
          ),
          title: Text(sync.accountLabel ?? ''),
          subtitle: Text(
            sync.running
                ? 'Đang đồng bộ...'
                : sync.lastError != null
                ? 'Lỗi: ${sync.lastError}'
                : sync.lastSyncAt == null
                ? 'Chưa đồng bộ'
                : 'Đồng bộ lúc ${fmtTime(sync.lastSyncAt!)}'
                      ' (gửi ${sync.lastResult?.pushed ?? 0}, nhận ${sync.lastResult?.pulled ?? 0})',
          ),
        ),
        ListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          leading: Icon(
            Icons.bolt,
            color: sync.realtimeOn ? Colors.green : Colors.orange,
          ),
          title: Text(
            sync.realtimeOn
                ? 'Đồng bộ nhanh: đang bật (máy khác thấy trong 1-2 giây)'
                : 'Đồng bộ nhanh: chưa bật, đang đồng bộ 1 phút/lần',
          ),
        ),
        Wrap(
          spacing: 8,
          children: [
            OutlinedButton.icon(
              onPressed: sync.running ? null : sync.syncNow,
              icon: const Icon(Icons.sync),
              label: const Text('Đồng bộ ngay'),
            ),
            TextButton(
              onPressed: sync.disconnect,
              child: const Text('Đăng xuất tài khoản quán'),
            ),
          ],
        ),
      ]);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: children,
    );
  }
}
