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
  bool _selfPick = true;

  @override
  void initState() {
    super.initState();
    context.read<AppDatabase>().getSetting('staff_self_pick').then((v) {
      if (mounted) setState(() => _selfPick = v != '0');
    });
  }

  Future<void> _toggleSelfPick(AppDatabase db) async {
    final v = !_selfPick;
    await db.setSetting('staff_self_pick', v ? '1' : '0');
    setState(() => _selfPick = v);
  }

  Future<void> _copyLastWeek(BuildContext context, AppDatabase db) async {
    final m = ScaffoldMessenger.of(context);
    final n = await db.copyWeekSchedule(
      _week.subtract(const Duration(days: 7)),
      _week,
    );
    m.showSnackBar(SnackBar(content: Text('Đã chép $n lượt ca từ tuần trước')));
  }

  /// Chủ quán chọn nhân viên + ca + các ngày trong tuần, xếp một lần.
  Future<void> _bulk(BuildContext context, AppDatabase db) async {
    final staff = await db.activeStaff();
    final shifts = await db.watchShifts().first;
    if (!context.mounted || shifts.isEmpty) return;
    final people = <String>{};
    var shiftId = shifts.first.id;
    final days = <int>{0, 1, 2, 3, 4, 5, 6};
    var weeks = 1;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: const Text('Xếp ca nhiều ngày'),
          content: SizedBox(
            width: 460,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Ca',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  Wrap(
                    spacing: 6,
                    children: [
                      for (final s in shifts)
                        ChoiceChip(
                          label: Text('${s.name} ${s.startTime}-${s.endTime}'),
                          selected: shiftId == s.id,
                          onSelected: (_) => set(() => shiftId = s.id),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Nhân viên',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  Wrap(
                    spacing: 6,
                    children: [
                      for (final x in staff)
                        FilterChip(
                          label: Text(x.name),
                          selected: people.contains(x.id),
                          onSelected: (v) => set(
                            () => v ? people.add(x.id) : people.remove(x.id),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Ngày trong tuần',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  Wrap(
                    spacing: 6,
                    children: [
                      for (var i = 0; i < 7; i++)
                        FilterChip(
                          label: Text(weekdayNames[i]),
                          selected: days.contains(i),
                          onSelected: (v) =>
                              set(() => v ? days.add(i) : days.remove(i)),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      const Text('Áp dụng cho '),
                      DropdownButton<int>(
                        value: weeks,
                        items: [
                          for (final w in [1, 2, 4])
                            DropdownMenuItem(value: w, child: Text('$w tuần')),
                        ],
                        onChanged: (v) => set(() => weeks = v ?? 1),
                      ),
                      Text(' từ tuần ${fmtDate(_week)}'),
                    ],
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Đóng'),
            ),
            FilledButton(
              onPressed: people.isEmpty || days.isEmpty
                  ? null
                  : () => Navigator.pop(ctx, true),
              child: const Text('Xếp ca'),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;
    final today = dayOnly(DateTime.now());
    await db.bulkRegister(people, shiftId, [
      for (var w = 0; w < weeks; w++)
        for (final i in days)
          if (!_week.add(Duration(days: w * 7 + i)).isBefore(today))
            _week.add(Duration(days: w * 7 + i)),
    ]);
  }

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
            PopupMenuButton<String>(
              tooltip: 'Xếp ca',
              icon: const Icon(Icons.edit_calendar),
              onSelected: (v) => switch (v) {
                'bulk' => _bulk(context, db),
                'copy' => _copyLastWeek(context, db),
                'self' => _toggleSelfPick(db),
                _ => null,
              },
              itemBuilder: (_) => [
                const PopupMenuItem(
                  value: 'bulk',
                  child: ListTile(
                    leading: Icon(Icons.group_add),
                    title: Text('Xếp ca nhiều ngày'),
                  ),
                ),
                const PopupMenuItem(
                  value: 'copy',
                  child: ListTile(
                    leading: Icon(Icons.copy_all),
                    title: Text('Chép lịch tuần trước sang tuần này'),
                  ),
                ),
                PopupMenuItem(
                  value: 'self',
                  child: ListTile(
                    leading: Icon(
                      _selfPick ? Icons.toggle_on : Icons.toggle_off,
                    ),
                    title: Text(
                      _selfPick
                          ? 'Đang cho nhân viên tự đăng ký ca'
                          : 'Chỉ chủ quán xếp ca',
                    ),
                  ),
                ),
              ],
            ),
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
          if (!past && mine == null && (_selfPick || auth.isOwner))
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
