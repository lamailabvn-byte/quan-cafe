import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../auth/auth_service.dart';
import '../data/database.dart';
import '../printing/money.dart';
import 'order_pos.dart' show PosButton, PosColors;
import 'order_screen.dart';
import 'report_screen.dart';
import 'theme.dart';
import 'sync_banner.dart';

/// Sơ đồ bàn: bấm vào bàn để gọi món. Bàn có khách hiện tổng tiền và thời gian ngồi.
class TablesScreen extends StatefulWidget {
  const TablesScreen({super.key});

  @override
  State<TablesScreen> createState() => _TablesScreenState();
}

class _TablesScreenState extends State<TablesScreen> {
  int _tableCount = 40;
  bool _onlyBusy = false;
  late final Timer _tick;

  @override
  void initState() {
    super.initState();
    context.read<AppDatabase>().getSetting('table_count').then((v) {
      final n = int.tryParse(v ?? '');
      if (n != null && n > 0 && mounted) setState(() => _tableCount = n);
    });
    _tick = Timer.periodic(const Duration(minutes: 1), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _tick.cancel();
    super.dispose();
  }

  Future<void> _open(String label) async {
    final db = context.read<AppDatabase>();
    final staffId = context.read<AuthService>().current!.id;
    final nav = Navigator.of(context);
    final id = await db.openOrderFor(label, staffId);
    await nav.push(OrderScreen.route(id));
    // Quay lại mà bàn chưa gọi món nào thì bỏ đơn trống.
    final items = await db.watchOrderItems(id).first;
    final o = await db.watchOrder(id).first;
    if (items.isEmpty && o?.status == 'open') await db.cancelOrder(id);
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.sizeOf(context).width >= 900) return _pos(context);
    final db = context.read<AppDatabase>();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Bán hàng'),
        actions: const [SyncStatusIcon(size: 22), SizedBox(width: 8)],
      ),
      floatingActionButton: FloatingActionButton.extended(
        icon: const Icon(Icons.takeout_dining),
        label: const Text('Mang về'),
        onPressed: () async => _open(await db.nextTakeawayLabel()),
      ),
      body: StreamBuilder<List<Order>>(
        stream: db.watchOpenOrders(),
        builder: (context, snap) {
          final open = {
            for (final o in snap.data ?? <Order>[]) o.tableLabel: o,
          };
          final takeaway = open.values
              .where((o) => (o.tableLabel ?? '').startsWith('Mang về'))
              .toList();
          final busy = open.keys
              .where((k) => (k ?? '').startsWith('Bàn'))
              .length;
          final totalOpen = open.values.fold<int>(0, (s, o) => s + o.total);
          return CustomScrollView(
            slivers: [
              SliverToBoxAdapter(
                child: Container(
                  margin: const EdgeInsets.all(12),
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    gradient: AppColors.headerGradient,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Wrap(
                    spacing: 32,
                    runSpacing: 8,
                    children: [
                      _stat('Bàn có khách', '$busy / $_tableCount'),
                      _stat('Mang về', '${takeaway.length}'),
                      _stat('Đang chờ thu', '${formatMoney(totalOpen)}đ'),
                    ],
                  ),
                ),
              ),
              if (takeaway.isNotEmpty) ...[
                _section('Đơn mang về'),
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  sliver: SliverGrid.extent(
                    maxCrossAxisExtent: 150,
                    mainAxisSpacing: 10,
                    crossAxisSpacing: 10,
                    childAspectRatio: 1.1,
                    children: [
                      for (final o in takeaway)
                        _tile(o.tableLabel!, o, Icons.takeout_dining),
                    ],
                  ),
                ),
              ],
              _section('Sơ đồ bàn'),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 96),
                sliver: SliverGrid.extent(
                  maxCrossAxisExtent: 150,
                  mainAxisSpacing: 10,
                  crossAxisSpacing: 10,
                  childAspectRatio: 1.1,
                  children: [
                    for (var i = 1; i <= _tableCount; i++)
                      _tile('Bàn $i', open['Bàn $i'], Icons.table_restaurant),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  /// Sơ đồ bàn kiểu máy tính tiền: lưới bàn to, cột nút bên phải.
  Widget _pos(BuildContext context) {
    final db = context.read<AppDatabase>();
    final auth = context.read<AuthService>();
    return Scaffold(
      body: ColoredBox(
        color: PosColors.page,
        child: SafeArea(
          child: StreamBuilder<List<Order>>(
            stream: db.watchOpenOrders(),
            builder: (context, snap) {
              final open = {
                for (final o in snap.data ?? <Order>[]) o.tableLabel: o,
              };
              final takeaway = open.values
                  .where((o) => (o.tableLabel ?? '').startsWith('Mang về'))
                  .toList();
              final labels = <String>[
                for (final o in takeaway) o.tableLabel!,
                for (var i = 1; i <= _tableCount; i++)
                  if (!_onlyBusy || open.containsKey('Bàn $i')) 'Bàn $i',
              ];
              return Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: LayoutBuilder(
                        builder: (context, c) {
                          const cols = 5, rows = 5, gap = 12.0;
                          final w = (c.maxWidth - gap * (cols - 1)) / cols;
                          final h = (c.maxHeight - gap * (rows - 1)) / rows;
                          return GridView.count(
                            crossAxisCount: cols,
                            mainAxisSpacing: gap,
                            crossAxisSpacing: gap,
                            childAspectRatio: w / h,
                            children: [
                              for (final l in labels) _posTile(l, open[l]),
                            ],
                          );
                        },
                      ),
                    ),
                  ),
                  Container(
                    width: 250,
                    color: PosColors.rail,
                    padding: const EdgeInsets.all(10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            const CircleAvatar(
                              radius: 18,
                              backgroundColor: Color(0xFF4A6BB5),
                              child: Icon(Icons.person, color: Colors.white),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                auth.current?.name ?? '',
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 17,
                                ),
                              ),
                            ),
                            const SyncStatusIcon(size: 24),
                          ],
                        ),
                        const Divider(color: Colors.white54, height: 20),
                        const SizedBox(height: 10),
                        _posStat(
                          'Có khách',
                          '${open.keys.where((k) => (k ?? '').startsWith('Bàn')).length}/$_tableCount',
                        ),
                        _posStat(
                          'Chờ thu',
                          formatMoney(
                            open.values.fold<int>(0, (s, o) => s + o.total),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Expanded(
                          child: _railButtons([
                            PosButton(
                              icon: Icons.home,
                              label: 'TRANG CHÍNH',
                              color: const Color(0xFF163A96),
                              onTap: () =>
                                  Navigator.popUntil(context, (r) => r.isFirst),
                            ),
                            PosButton(
                              icon: Icons.takeout_dining,
                              label: 'MANG VỀ',
                              color: const Color(0xFFE07B39),
                              onTap: () async =>
                                  _open(await db.nextTakeawayLabel()),
                            ),
                            PosButton(
                              icon: _onlyBusy ? Icons.grid_view : Icons.search,
                              label: _onlyBusy ? 'TẤT CẢ BÀN' : 'ĐANG MỞ',
                              color: const Color(0xFF6B7F3A),
                              onTap: () =>
                                  setState(() => _onlyBusy = !_onlyBusy),
                            ),
                            if (auth.can(Permission.viewReports))
                              PosButton(
                                icon: Icons.assignment,
                                label: 'THỐNG KÊ',
                                color: const Color(0xFF3B3F8F),
                                onTap: () => Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => const ReportScreen(),
                                  ),
                                ),
                              ),
                            PosButton(
                              icon: Icons.lock,
                              label: 'ĐĂNG XUẤT',
                              color: const Color(0xFF2E7D5B),
                              onTap: () {
                                Navigator.popUntil(context, (r) => r.isFirst);
                                auth.logout();
                              },
                            ),
                          ]),
                        ),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  /// Các nút to ở thanh bên phải: chia đều chiều cao còn lại, mỗi nút cao tối đa 120.
  Widget _railButtons(List<Widget> buttons) => LayoutBuilder(
    builder: (context, c) {
      const gap = 10.0;
      final h = ((c.maxHeight - gap * buttons.length) / buttons.length).clamp(
        48.0,
        120.0,
      );
      return Column(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          for (final b in buttons)
            Padding(
              padding: const EdgeInsets.only(top: gap),
              child: SizedBox(height: h, child: b),
            ),
        ],
      );
    },
  );

  Widget _posStat(String label, String value) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Row(
      children: [
        Text(
          label,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 18,
            fontWeight: FontWeight.bold,
          ),
        ),
        const Spacer(),
        Text(
          value,
          style: const TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.bold,
            fontSize: 20,
          ),
        ),
      ],
    ),
  );

  static String _hhmm(DateTime t) {
    final l = t.toLocal();
    return '${l.hour.toString().padLeft(2, '0')}:${l.minute.toString().padLeft(2, '0')}';
  }

  static String _dur(int mins) => mins < 60
      ? '$mins phút'
      : '${mins ~/ 60}g${(mins % 60).toString().padLeft(2, '0')}';

  Widget _posTile(String label, Order? o) {
    final busy = o != null;
    final mins = busy ? DateTime.now().difference(o.createdAt).inMinutes : 0;
    final n = int.tryParse(label.replaceFirst('Bàn ', ''));
    final name = n != null ? 'Bàn ${n.toString().padLeft(2, '0')}' : label;
    return Material(
      color: busy ? null : const Color(0xFFEAF0FC),
      elevation: 3,
      shadowColor: const Color(0x55163A96),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: busy
            ? BorderSide.none
            : const BorderSide(color: Color(0xFF0F2C78), width: 3),
      ),
      clipBehavior: Clip.antiAlias,
      child: Ink(
        decoration: busy
            ? BoxDecoration(
                gradient: n == null ? PosColors.takeaway : PosColors.busyTable,
              )
            : null,
        child: InkWell(
          onTap: () => _open(label),
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    n == null ? Icons.takeout_dining : Icons.table_restaurant,
                    color: busy ? Colors.white70 : AppColors.primary,
                    size: 28,
                  ),
                  Text(
                    name,
                    style: TextStyle(
                      color: busy ? Colors.white : PosColors.navy,
                      fontWeight: FontWeight.w900,
                      fontSize: 25,
                    ),
                  ),
                  if (busy) ...[
                    Text(
                      formatMoney(o.total),
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                        fontSize: 16,
                      ),
                    ),
                    Text(
                      'Vào ${_hhmm(o.createdAt)}',
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                        fontSize: 15,
                      ),
                    ),
                    Text(
                      _dur(mins),
                      style: const TextStyle(color: Colors.white),
                    ),
                  ] else
                    const Text(
                      'Trống',
                      style: TextStyle(
                        color: Color(0xFF3F64C8),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _section(String t) => SliverToBoxAdapter(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Text(
        t,
        style: const TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.bold,
          color: Color(0xFF0B2260),
        ),
      ),
    ),
  );

  Widget _stat(String label, String value) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(
        label,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 14,
          fontWeight: FontWeight.w700,
        ),
      ),
      Text(
        value,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 22,
          fontWeight: FontWeight.bold,
        ),
      ),
    ],
  );

  Widget _tile(String label, Order? o, IconData icon) {
    final busy = o != null;
    final mins = busy ? DateTime.now().difference(o.createdAt).inMinutes : 0;
    final fg = busy ? Colors.white : AppColors.primary;
    return Material(
      color: busy ? AppColors.tableBusy : const Color(0xFFEAF0FC),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: busy
            ? BorderSide.none
            : const BorderSide(color: Color(0xFF0F2C78), width: 2.5),
      ),
      elevation: 2,
      shadowColor: const Color(0x55163A96),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => _open(label),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, color: fg, size: 28),
                const SizedBox(height: 4),
                Text(
                  label,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: fg,
                    fontWeight: FontWeight.bold,
                    fontSize: 16,
                  ),
                ),
                if (busy) ...[
                  Text(
                    '${formatMoney(o.total)}đ',
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    'Vào ${_hhmm(o.createdAt)} · ${_dur(mins)}',
                    style: const TextStyle(color: Colors.white, fontSize: 12),
                  ),
                ] else
                  Text(
                    'Trống',
                    style: TextStyle(
                      color: fg.withValues(alpha: 0.6),
                      fontSize: 12,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
