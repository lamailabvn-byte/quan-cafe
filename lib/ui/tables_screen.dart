import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../auth/auth_service.dart';
import '../data/database.dart';
import '../printing/money.dart';
import 'order_screen.dart';
import 'theme.dart';

/// Sơ đồ bàn: bấm vào bàn để gọi món. Bàn có khách hiện tổng tiền và thời gian ngồi.
class TablesScreen extends StatefulWidget {
  const TablesScreen({super.key});

  @override
  State<TablesScreen> createState() => _TablesScreenState();
}

class _TablesScreenState extends State<TablesScreen> {
  int _tableCount = 40;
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
    final db = context.read<AppDatabase>();
    return Scaffold(
      appBar: AppBar(title: const Text('Bán hàng')),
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

  Widget _section(String t) => SliverToBoxAdapter(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Text(
        t,
        style: const TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.bold,
          color: Color(0xFF0D2B52),
        ),
      ),
    ),
  );

  Widget _stat(String label, String value) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(label, style: const TextStyle(color: Colors.white70, fontSize: 13)),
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
      color: busy ? AppColors.tableBusy : AppColors.tableFree,
      borderRadius: BorderRadius.circular(16),
      elevation: busy ? 3 : 0,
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
                    mins < 60
                        ? '$mins phút'
                        : '${mins ~/ 60}g${(mins % 60).toString().padLeft(2, '0')}',
                    style: const TextStyle(color: Colors.white70, fontSize: 12),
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
