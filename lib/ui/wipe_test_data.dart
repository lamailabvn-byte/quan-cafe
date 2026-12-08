import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../auth/auth_service.dart';
import '../data/database.dart';
import '../sync/sync_service.dart';
import 'theme.dart';

/// Ô "Xóa dữ liệu bán thử" trong Cài đặt (chỉ Admin).
class WipeTestDataCard extends StatelessWidget {
  const WipeTestDataCard({super.key});

  @override
  Widget build(BuildContext context) {
    if (!context.watch<AuthService>().isAdmin) return const SizedBox.shrink();
    return Card(
      color: const Color(0xFFFFF5F5),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: Color(0xFFEF9A9A)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Xóa dữ liệu bán thử',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 6),
            const Text(
              'Dùng khi test xong, trước khi bán thật: xóa đơn bán, chấm công, '
              'thu chi... làm thử. Món, bàn, nhân viên được giữ nguyên.',
            ),
            const SizedBox(height: 10),
            FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
              onPressed: () => showWipeDialog(context),
              icon: const Icon(Icons.delete_sweep),
              label: const Text('Xóa dữ liệu bán thử'),
            ),
          ],
        ),
      ),
    );
  }
}

Future<void> showWipeDialog(BuildContext context) async {
  final db = context.read<AppDatabase>();
  final sync = context.read<SyncService>();
  final m = ScaffoldMessenger.of(context);
  final n = await showDialog<int>(
    context: context,
    builder: (_) => _WipeDialog(db: db),
  );
  if (n == null) return;
  m.showSnackBar(
    SnackBar(
      content: Text(
        '${n > 0 ? 'Đã xóa $n đơn bán thử' : 'Đã xóa'}. Đang đồng bộ lên cloud...',
      ),
    ),
  );
  await sync.syncNow();
}

class _WipeDialog extends StatefulWidget {
  const _WipeDialog({required this.db});
  final AppDatabase db;
  @override
  State<_WipeDialog> createState() => _WipeDialogState();
}

class _WipeDialogState extends State<_WipeDialog> {
  bool _orders = true;
  bool _restore = true;
  bool _expenses = false;
  bool _closings = false;
  bool _attendance = false;
  bool _stock = false;
  bool _busy = false;
  final _confirm = TextEditingController();

  @override
  Widget build(BuildContext context) {
    final any = _orders || _expenses || _closings || _attendance || _stock;
    final ok = _confirm.text.trim().toUpperCase() == 'XOA' && !_busy && any;
    Widget tick(String t, bool v, void Function(bool) f, {String? sub}) =>
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          dense: true,
          controlAffinity: ListTileControlAffinity.leading,
          title: Text(t),
          subtitle: sub == null ? null : Text(sub),
          value: v,
          onChanged: (x) => setState(() => f(x ?? false)),
        );
    return AlertDialog(
      title: const Text('Xóa dữ liệu bán thử'),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('Chọn những gì cần xóa. Xóa trên mọi máy của quán.'),
              const SizedBox(height: 8),
              tick(
                'Đơn bán thử',
                _orders,
                (v) => _orders = v,
                sub:
                    'Tất cả đơn đã thu, đã hủy, bàn đang mở. '
                    'Doanh thu, Lịch sử bán, Báo cáo về 0',
              ),
              if (_orders)
                Padding(
                  padding: const EdgeInsets.only(left: 24),
                  child: tick(
                    'Trả lại số tồn kho đã trừ khi bán thử',
                    _restore,
                    (v) => _restore = v,
                  ),
                ),
              tick('Sổ thu chi', _expenses, (v) => _expenses = v),
              tick('Chốt ca', _closings, (v) => _closings = v),
              tick('Chấm công', _attendance, (v) => _attendance = v),
              tick(
                'Phiếu nhập kho',
                _stock,
                (v) => _stock = v,
                sub: 'Chỉ xóa lịch sử phiếu, số tồn hiện tại giữ nguyên',
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _confirm,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  labelText: 'Gõ chữ XOA để xác nhận',
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Hủy'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
          onPressed: !ok
              ? null
              : () async {
                  setState(() => _busy = true);
                  final n = await widget.db.wipeTestData(
                    ordersToo: _orders,
                    restoreStock: _restore,
                    expensesToo: _expenses,
                    closingsToo: _closings,
                    attendanceToo: _attendance,
                    stockEntriesToo: _stock,
                  );
                  if (context.mounted) Navigator.pop(context, n);
                },
          child: const Text('Xóa'),
        ),
      ],
    );
  }
}

/// Xóa một đơn trong Lịch sử bán (Admin / chủ quán).
Future<bool> deleteOrderAction(BuildContext context, Order o) async {
  final db = context.read<AppDatabase>();
  final sync = context.read<SyncService>();
  var restore = o.status == 'paid';
  final yes = await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) => AlertDialog(
        title: const Text('Xóa đơn này?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Đơn ${o.code} (${o.tableLabel ?? ''}) sẽ mất khỏi doanh thu và '
              'lịch sử bán trên mọi máy. Không khôi phục lại được.',
            ),
            if (o.status == 'paid')
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: const Text('Trả lại số tồn kho đã trừ'),
                value: restore,
                onChanged: (v) => setState(() => restore = v ?? false),
              ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Không'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Xóa đơn'),
          ),
        ],
      ),
    ),
  );
  if (yes != true) return false;
  await db.deleteOrder(o.id, restoreStock: restore);
  await sync.syncNow();
  return true;
}
