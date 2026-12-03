import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../auth/auth_service.dart';
import '../data/database.dart';
import 'common.dart';

/// Lịch làm việc theo tuần. Nhân viên chạm vào ô để tự đăng ký / hủy ca.
/// Chủ quán có thêm nút quản lý ca và xếp ca cho người khác.
class ScheduleScreen extends StatefulWidget {
  const ScheduleScreen({super.key});

  @override
  State<ScheduleScreen> createState() => _ScheduleScreenState();
}

class _ScheduleScreenState extends State<ScheduleScreen> {
  DateTime _week = startOfWeek(DateTime.now());

  @override
  Widget build(BuildContext context) {
    final db = context.read<AppDatabase>();
    final auth = context.watch<AuthService>();
    final me = auth.current!;
    final weekEnd = _week.add(const Duration(days: 7));
    final today = dayOnly(DateTime.now());

    return Scaffold(
      appBar: AppBar(
        title: const Text('Lịch làm việc'),
        actions: [
          if (auth.isOwner)
            TextButton.icon(
              icon: const Icon(Icons.schedule),
              label: const Text('Quản lý ca'),
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const ShiftsScreen()),
              ),
            ),
        ],
      ),
      body: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconButton(
                icon: const Icon(Icons.chevron_left),
                onPressed: () => setState(
                  () => _week = _week.subtract(const Duration(days: 7)),
                ),
              ),
              Flexible(
                child: Text(
                  '${fmtDate(_week)} - ${fmtDate(weekEnd.subtract(const Duration(days: 1)))}',
                  style: Theme.of(context).textTheme.titleMedium,
                  textAlign: TextAlign.center,
                ),
              ),
              IconButton(
                icon: const Icon(Icons.chevron_right),
                onPressed: () =>
                    setState(() => _week = _week.add(const Duration(days: 7))),
              ),
            ],
          ),
          Expanded(
            child: StreamBuilder<List<Shift>>(
              stream: db.watchShifts(),
              builder: (context, shiftSnap) =>
                  StreamBuilder<List<(ShiftRegistration, StaffData)>>(
                    stream: db.watchRegistrations(_week, weekEnd),
                    builder: (context, regSnap) {
                      final shifts = shiftSnap.data ?? [];
                      final regs = regSnap.data ?? [];
                      if (shifts.isEmpty) {
                        return const Center(
                          child: Text(
                            'Chưa có ca nào. Chủ quán bấm "Quản lý ca".',
                          ),
                        );
                      }
                      return ListView(
                        children: [
                          for (var i = 0; i < 7; i++)
                            Builder(
                              builder: (context) {
                                final day = _week.add(Duration(days: i));
                                final past = day.isBefore(today);
                                return Card(
                                  margin: const EdgeInsets.fromLTRB(8, 4, 8, 4),
                                  color: day == today
                                      ? Theme.of(context)
                                            .colorScheme
                                            .primaryContainer
                                      : null,
                                  child: Padding(
                                    padding: const EdgeInsets.all(8),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          '${weekdayNames[i]} ${fmtDate(day)}',
                                          style: const TextStyle(
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                        for (final s in shifts)
                                          _shiftRow(
                                            context,
                                            db,
                                            auth,
                                            me,
                                            s,
                                            day,
                                            past,
                                            regs
                                                .where(
                                                  (r) =>
                                                      r.$1.shiftId == s.id &&
                                                      r.$1.workDate == day,
                                                )
                                                .toList(),
                                          ),
                                      ],
                                    ),
                                  ),
                                );
                              },
                            ),
                        ],
                      );
                    },
                  ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _shiftRow(
    BuildContext context,
    AppDatabase db,
    AuthService auth,
    StaffData me,
    Shift s,
    DateTime day,
    bool past,
    List<(ShiftRegistration, StaffData)> regs,
  ) {
    final mine = regs.where((r) => r.$2.id == me.id).firstOrNull;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 6,
        runSpacing: 4,
        children: [
          SizedBox(
            width: 150,
            child: Text(
              '${s.name} (${s.startTime}-${s.endTime})',
              style: const TextStyle(fontSize: 13),
            ),
          ),
          for (final (r, st) in regs)
            InputChip(
              label: Text(st.name),
              selected: st.id == me.id,
              onDeleted: past || !(auth.isOwner || st.id == me.id)
                  ? null
                  : () => db.cancelRegistration(r.id),
            ),
          if (!past && mine == null)
            ActionChip(
              avatar: const Icon(Icons.add, size: 16),
              label: const Text('Đăng ký'),
              onPressed: () => db.registerShift(me.id, s.id, day),
            ),
          if (!past && auth.isOwner)
            ActionChip(
              avatar: const Icon(Icons.group_add, size: 16),
              label: const Text('Xếp người'),
              onPressed: () => _assign(
                context,
                db,
                s,
                day,
                regs.map((r) => r.$2.id).toSet(),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _assign(
    BuildContext context,
    AppDatabase db,
    Shift s,
    DateTime day,
    Set<String> taken,
  ) async {
    final staff = (await db.activeStaff())
        .where((x) => !taken.contains(x.id))
        .toList();
    if (!context.mounted) return;
    final picked = await showDialog<StaffData>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text('${s.name} ${fmtDate(day)}'),
        children: [
          if (staff.isEmpty)
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text('Mọi người đều đã đăng ký'),
            ),
          for (final x in staff)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, x),
              child: Text(x.name),
            ),
        ],
      ),
    );
    if (picked != null) await db.registerShift(picked.id, s.id, day);
  }
}

/// Thêm / sửa / xóa ca làm việc (chỉ chủ quán).
class ShiftsScreen extends StatelessWidget {
  const ShiftsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final db = context.read<AppDatabase>();
    return Scaffold(
      appBar: AppBar(title: const Text('Quản lý ca')),
      floatingActionButton: FloatingActionButton.extended(
        icon: const Icon(Icons.add),
        label: const Text('Thêm ca'),
        onPressed: () => _edit(context, db),
      ),
      body: StreamBuilder<List<Shift>>(
        stream: db.watchShifts(),
        builder: (context, snap) => ListView(
          padding: const EdgeInsets.only(bottom: 96),
          children: [
            for (final s in snap.data ?? <Shift>[])
              ListTile(
                title: Text(s.name),
                subtitle: Text('${s.startTime} - ${s.endTime}'),
                onTap: () => _edit(context, db, s),
                trailing: IconButton(
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () => db.deleteShift(s.id),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _edit(BuildContext context, AppDatabase db, [Shift? s]) {
    final name = TextEditingController(text: s?.name);
    var start = _parse(s?.startTime ?? '06:00');
    var end = _parse(s?.endTime ?? '12:00');
    String f(TimeOfDay t) => '${two(t.hour)}:${two(t.minute)}';
    return showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) => AlertDialog(
          title: Text(s == null ? 'Thêm ca' : 'Sửa ca'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: name,
                decoration: const InputDecoration(labelText: 'Tên ca'),
              ),
              ListTile(
                title: const Text('Bắt đầu'),
                trailing: Text(f(start)),
                onTap: () async {
                  final t = await showTimePicker(
                    context: ctx,
                    initialTime: start,
                  );
                  if (t != null) setState(() => start = t);
                },
              ),
              ListTile(
                title: const Text('Kết thúc'),
                trailing: Text(f(end)),
                onTap: () async {
                  final t = await showTimePicker(
                    context: ctx,
                    initialTime: end,
                  );
                  if (t != null) setState(() => end = t);
                },
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Hủy'),
            ),
            FilledButton(
              onPressed: () async {
                if (name.text.trim().isEmpty) return;
                await db.saveShift(
                  id: s?.id,
                  name: name.text,
                  start: f(start),
                  end: f(end),
                );
                if (ctx.mounted) Navigator.pop(ctx);
              },
              child: const Text('Lưu'),
            ),
          ],
        ),
      ),
    );
  }

  static TimeOfDay _parse(String s) {
    final p = s.split(':');
    return TimeOfDay(hour: int.parse(p[0]), minute: int.parse(p[1]));
  }
}
