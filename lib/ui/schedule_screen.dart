import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../auth/auth_service.dart';
import '../data/database.dart';
import 'common.dart';
import 'shift_lock_watcher.dart' show shiftLockExemptScreens;
import 'theme.dart';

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
    shiftLockExemptScreens++;
    context.read<AppDatabase>().getSetting('staff_self_pick').then((v) {
      if (mounted) setState(() => _selfPick = v != '0');
    });
  }

  @override
  void dispose() {
    shiftLockExemptScreens--;
    super.dispose();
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
    final staff = (await db.activeStaff())
        .where((x) => x.role != 'pos')
        .toList();
    final shifts = (await db.watchShifts().first)
        .where((s) => !AppDatabase.isOneOff(s))
        .toList();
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
                'shifts' => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const ShiftsScreen()),
                ),
                _ => null,
              },
              itemBuilder: (_) => [
                const PopupMenuItem(
                  value: 'shifts',
                  child: ListTile(
                    leading: Icon(Icons.schedule),
                    title: Text('Quản lý ca (thêm ca, ngày áp dụng)'),
                  ),
                ),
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
                                        for (final s in shifts.where(
                                          (s) => AppDatabase.shiftOnDay(s, day),
                                        ))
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
                                        if (!past && auth.isOwner)
                                          Padding(
                                            padding: const EdgeInsets.only(
                                              top: 4,
                                            ),
                                            child: ActionChip(
                                              avatar: const Icon(
                                                Icons.more_time,
                                                size: 16,
                                              ),
                                              label: const Text(
                                                'Thêm ca riêng',
                                              ),
                                              onPressed: () =>
                                                  _oneOff(context, db, day),
                                            ),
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
                  : () async {
                      await db.cancelRegistration(r.id);
                      // Ca riêng không còn ai thì xóa luôn ca.
                      if (AppDatabase.isOneOff(s) && regs.length == 1) {
                        await db.deleteShift(s.id);
                      }
                    },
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

  /// Ca riêng: 1 người, 1 ngày, giờ tự chọn (VD An làm 14:00-18:00 ngày 10/12).
  Future<void> _oneOff(
    BuildContext context,
    AppDatabase db,
    DateTime day,
  ) async {
    final staff = (await db.activeStaff())
        .where((x) => x.role != 'pos')
        .toList();
    if (!context.mounted || staff.isEmpty) return;
    String? who;
    var start = const TimeOfDay(hour: 14, minute: 0);
    var end = const TimeOfDay(hour: 18, minute: 0);
    final name = TextEditingController(text: 'Ca riêng');
    String f(TimeOfDay t) => '${two(t.hour)}:${two(t.minute)}';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: Text('Ca riêng ngày ${fmtDate(day)}'),
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text('Ai làm'),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final x in staff)
                        ChoiceChip(
                          label: Text(x.name),
                          selected: who == x.id,
                          onSelected: (_) => set(() => who = x.id),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: name,
                    decoration: const InputDecoration(labelText: 'Tên ca'),
                  ),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Bắt đầu'),
                    trailing: Text(
                      f(start),
                      style: const TextStyle(fontSize: 18),
                    ),
                    onTap: () async {
                      final t = await showTimePicker(
                        context: ctx,
                        initialTime: start,
                      );
                      if (t != null) set(() => start = t);
                    },
                  ),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Kết thúc'),
                    trailing: Text(
                      f(end),
                      style: const TextStyle(fontSize: 18),
                    ),
                    onTap: () async {
                      final t = await showTimePicker(
                        context: ctx,
                        initialTime: end,
                      );
                      if (t != null) set(() => end = t);
                    },
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Hủy'),
            ),
            FilledButton(
              onPressed: who == null ? null : () => Navigator.pop(ctx, true),
              child: const Text('Thêm ca'),
            ),
          ],
        ),
      ),
    );
    if (ok != true || who == null) return;
    final sid = await db.saveShift(
      name: name.text.trim().isEmpty ? 'Ca riêng' : name.text,
      start: f(start),
      end: f(end),
      days: AppDatabase.oneOffDays(day),
    );
    await db.registerShift(who!, sid, day);
  }

  Future<void> _assign(
    BuildContext context,
    AppDatabase db,
    Shift s,
    DateTime day,
    Set<String> taken,
  ) async {
    final staff = (await db.activeStaff())
        .where((x) => !taken.contains(x.id) && x.role != 'pos')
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
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Quản lý ca')),
    body: const ShiftsPanel(),
  );
}

/// Tab "Lên lịch" (Admin, chủ quán): quy định chấm công, danh sách ca, xếp lịch tuần.
class ShiftsPanel extends StatelessWidget {
  const ShiftsPanel({super.key, this.showSchedule = false});
  final bool showSchedule;

  @override
  Widget build(BuildContext context) {
    final db = context.read<AppDatabase>();
    return StreamBuilder<List<Shift>>(
      stream: db.watchShifts(),
      builder: (context, snap) => ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          const AttendanceRulesCard(),
          if (showSchedule)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
              child: FilledButton.icon(
                icon: const Icon(Icons.calendar_month),
                label: const Text('Xếp lịch làm việc theo tuần'),
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const ScheduleScreen()),
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 8, 0),
            child: Row(
              children: [
                const Expanded(
                  child: Text(
                    'Các ca làm việc',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                  ),
                ),
                TextButton.icon(
                  icon: const Icon(Icons.add),
                  label: const Text('Thêm ca'),
                  onPressed: () => editShiftDialog(context, db),
                ),
              ],
            ),
          ),
          for (final s in (snap.data ?? <Shift>[]).where(
            (s) => !AppDatabase.isOneOff(s),
          ))
            Card(
              margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              child: ListTile(
                title: Text(
                  s.name,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: Text(
                  '${s.startTime} - ${s.endTime} · ${daysLabel(s.days)}',
                ),
                onTap: () => editShiftDialog(context, db, s),
                trailing: IconButton(
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () => db.deleteShift(s.id),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _ShiftEdit {
  static Future<void> edit(BuildContext context, AppDatabase db, [Shift? s]) {
    final name = TextEditingController(text: s?.name);
    var start = _parse(s?.startTime ?? '06:00');
    var end = _parse(s?.endTime ?? '12:00');
    final days = <int>{
      for (final d in (s?.days ?? '').split(','))
        if (int.tryParse(d) != null) int.parse(d),
    };
    if (days.isEmpty) days.addAll([1, 2, 3, 4, 5, 6, 7]);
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
              const SizedBox(height: 8),
              const Align(
                alignment: Alignment.centerLeft,
                child: Text('Ca có vào các ngày'),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (var d = 1; d <= 7; d++)
                    FilterChip(
                      label: Text(weekdayNames[d - 1]),
                      selected: days.contains(d),
                      onSelected: (on) => setState(() {
                        on ? days.add(d) : days.remove(d);
                      }),
                    ),
                ],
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
                if (name.text.trim().isEmpty || days.isEmpty) return;
                await db.saveShift(
                  id: s?.id,
                  name: name.text,
                  start: f(start),
                  end: f(end),
                  days: days.length == 7
                      ? null
                      : (days.toList()..sort()).join(','),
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

/// '6,7' -> 'T7, CN'; trống -> 'Mọi ngày'.
/// Thêm / sửa một ca làm việc.
Future<void> editShiftDialog(
  BuildContext context,
  AppDatabase db, [
  Shift? s,
]) => _ShiftEdit.edit(context, db, s);

String daysLabel(String? days) {
  final d = (days ?? '').trim();
  if (d.isEmpty) return 'Mọi ngày';
  final list = [
    for (final x in d.split(','))
      if (int.tryParse(x) case final n? when n >= 1 && n <= 7)
        weekdayNames[n - 1],
  ];
  return list.isEmpty ? 'Mọi ngày' : list.join(', ');
}

/// Quy định chấm công chung cả quán: trễ bao nhiêu phút thì tính đi trễ, tròn ca bao nhiêu phút.
class AttendanceRulesCard extends StatefulWidget {
  const AttendanceRulesCard({super.key});

  @override
  State<AttendanceRulesCard> createState() => _AttendanceRulesCardState();
}

class _AttendanceRulesCardState extends State<AttendanceRulesCard> {
  int? _late;
  int? _roundLate;
  int? _roundEarly;
  int? _lock;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final db = context.read<AppDatabase>();
    final l = await db.configInt('late_minutes', 5);
    final r = await db.configInt('round_minutes', 15);
    final rl = await db.configInt('round_late_minutes', r);
    final re = await db.configInt('round_early_minutes', r);
    final lk = await db.lockAfterShiftMinutes();
    if (mounted) {
      setState(() {
        _late = l;
        _roundLate = rl;
        _roundEarly = re;
        _lock = lk;
      });
    }
  }

  Future<void> _edit() async {
    final db = context.read<AppDatabase>();
    final late = TextEditingController(text: '${_late ?? 5}');
    final rl = TextEditingController(text: '${_roundLate ?? 15}');
    final re = TextEditingController(text: '${_roundEarly ?? 15}');
    final lk = TextEditingController(text: '${_lock ?? 30}');
    Widget field(TextEditingController c, String label, String help) => Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: TextField(
        controller: c,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        decoration: InputDecoration(
          labelText: label,
          helperText: help,
          helperMaxLines: 2,
          suffixText: 'phút',
        ),
      ),
    );
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Quy định chấm công'),
        content: SizedBox(
          width: 440,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                field(
                  late,
                  'Vào trễ quá ... phút thì tính đi trễ',
                  'Cũng dùng để đếm về sớm',
                ),
                field(
                  rl,
                  'Vào trễ không quá ... phút vẫn đủ ca',
                  'Nhân viên tính lương theo ca vẫn được trọn ca',
                ),
                field(
                  re,
                  'Ra sớm không quá ... phút vẫn đủ ca',
                  'Trễ và ra sớm đều trong mức này thì tính đủ giờ của ca',
                ),
                field(
                  lk,
                  'Hết ca quá ... phút chưa chấm công về thì app tự chấm về',
                  'Theo lịch làm việc; giờ về ghi bằng giờ hết ca, có chữ "Tự động". 0 = tắt',
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Hủy'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Lưu'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    int v(TextEditingController c, int d) =>
        (int.tryParse(c.text) ?? d).clamp(0, 240);
    final l = v(late, 5), a = v(rl, 15), b = v(re, 15), k = v(lk, 30);
    await db.setConfig('late_minutes', '$l');
    await db.setConfig('round_late_minutes', '$a');
    await db.setConfig('round_early_minutes', '$b');
    await db.setConfig('lock_after_shift_minutes', '$k');
    if (mounted) {
      setState(() {
        _late = l;
        _roundLate = a;
        _roundEarly = b;
        _lock = k;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthService>();
    Widget row(IconData i, String t) => Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        children: [
          Icon(i, size: 18, color: AppColors.primary),
          const SizedBox(width: 8),
          Expanded(child: Text(t)),
        ],
      ),
    );
    return Card(
      margin: const EdgeInsets.fromLTRB(12, 12, 12, 8),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: auth.isOwner ? _edit : null,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Quy định chấm công',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                      ),
                    ),
                  ),
                  if (auth.isOwner)
                    const Icon(Icons.edit, color: AppColors.primary),
                ],
              ),
              if (_late != null) ...[
                row(Icons.timer, 'Vào trễ quá $_late phút: tính là đi trễ'),
                row(
                  Icons.login,
                  'Vào trễ không quá $_roundLate phút: vẫn đủ ca',
                ),
                row(
                  Icons.logout,
                  'Ra sớm không quá $_roundEarly phút: vẫn đủ ca',
                ),
                row(
                  Icons.lock_clock,
                  _lock == 0
                      ? 'Quên chấm công về: không tự chấm'
                      : 'Hết ca quá $_lock phút chưa chấm về: app tự chấm về (giờ hết ca)',
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
