import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data/database.dart';
import '../printing/money.dart';
import 'common.dart';
import 'report_screen.dart';

/// Doanh thu hôm nay: tổng thu, tiền mặt, chuyển khoản, số đơn, bàn đang có khách.
class TodayScreen extends StatelessWidget {
  const TodayScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final db = context.read<AppDatabase>();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    return Scaffold(
      appBar: AppBar(
        title: Text('Hôm nay ${fmtDate(now)}'),
        actions: [
          TextButton.icon(
            style: TextButton.styleFrom(foregroundColor: Colors.white),
            icon: const Icon(Icons.bar_chart),
            label: const Text('Báo cáo'),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const ReportScreen()),
            ),
          ),
        ],
      ),
      body: StreamBuilder<List<Order>>(
        stream: db.watchOpenOrders(),
        builder: (context, open) => FutureBuilder<List<CashRow>>(
          future: db.revenueByPeriod(today, today.add(const Duration(days: 1))),
          builder: (context, snap) {
            final r = snap.data?.firstOrNull;
            final openList = open.data ?? [];
            final busy = openList
                .where((o) => (o.tableLabel ?? '').startsWith('Bàn'))
                .length;
            final waiting = openList.fold<int>(0, (s, o) => s + o.total);
            return ListView(
              padding: const EdgeInsets.all(16),
              children: [
                _big(r?.total ?? 0),
                const SizedBox(height: 12),
                GridView(
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 260,
                    mainAxisSpacing: 12,
                    crossAxisSpacing: 12,
                    mainAxisExtent: 100,
                  ),
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  children: [
                    _stat(
                      'Tiền mặt',
                      formatMoney(r?.cash ?? 0),
                      Icons.payments_outlined,
                      const Color(0xFF2E7D32),
                    ),
                    _stat(
                      'CK ngân hàng',
                      formatMoney((r?.transfer ?? 0) + (r?.other ?? 0)),
                      Icons.qr_code_2,
                      const Color(0xFF163A96),
                    ),
                    _stat(
                      'MoMo',
                      formatMoney(r?.momo ?? 0),
                      Icons.account_balance_wallet,
                      const Color(0xFFA50064),
                    ),
                    _stat(
                      'Số đơn đã thu',
                      '${r?.count ?? 0}',
                      Icons.receipt_long,
                      const Color(0xFF8E24AA),
                    ),
                    _stat(
                      'Giảm giá',
                      formatMoney(r?.discount ?? 0),
                      Icons.percent,
                      const Color(0xFFEF6C00),
                    ),
                    _stat(
                      'Bàn có khách',
                      '$busy',
                      Icons.table_restaurant,
                      const Color(0xFFC62828),
                    ),
                    _stat(
                      'Đang chờ thu',
                      formatMoney(waiting),
                      Icons.hourglass_bottom,
                      const Color(0xFF1E8A3A),
                    ),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _big(int total) => Container(
    padding: const EdgeInsets.all(20),
    decoration: BoxDecoration(
      gradient: const LinearGradient(
        colors: [Color(0xFF0F2C78), Color(0xFF163A96)],
      ),
      borderRadius: BorderRadius.circular(18),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Doanh thu hôm nay',
          style: TextStyle(color: Colors.white70, fontSize: 15),
        ),
        const SizedBox(height: 6),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            '${formatMoney(total)}đ',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 36,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      ],
    ),
  );

  Widget _stat(String label, String value, IconData icon, Color color) =>
      Material(
        color: Colors.white,
        elevation: 1,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: color),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.grey.shade600,
                        fontSize: 13,
                      ),
                    ),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        value,
                        style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF1E2A44),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
}
