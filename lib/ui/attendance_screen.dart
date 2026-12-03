import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../auth/auth_service.dart';
import '../data/database.dart';
import '../printing/money.dart';
import 'common.dart';
import 'theme.dart';

DateTime monthStart(DateTime d) => DateTime(d.year, d.month);
DateTime nextMonth(DateTime d) => DateTime(d.year, d.month + 1);

/// Chấm công: đồng hồ lớn, ca hôm nay, nút Vào/Ra ca, giờ công hôm nay và trong tháng.
class AttendanceScreen extends StatefulWidget {
  const AttendanceScreen({super.key});

  @override
  State<AttendanceScreen> createState() => _AttendanceScreenState();
}

class _AttendanceScreenState extends State<AttendanceScreen> {
  late Timer _tick;
  DateTime _now = DateTime.now();
  bool? _deviceAllowed;
  List<Shift> _todayShifts = [];

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(
      const Duration(seconds: 1),
      (_) => setState(() => _now = DateTime.now()),
    );
    final db = context.read<AppDatabase>();
    final me = context.read<AuthService>().current!;
    db.isAttendanceDevice().then(
      (v) => mounted ? setState(() => _deviceAllowed = v) : null,
    );
    db
        .todayShifts(me.id)
        .then((v) => mounted ? setState(() => _todayShifts = v) : null);
  }

  @override
  void dispose() {
    _tick.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthService>();
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Chấm công'),
          bottom: const TabBar(
            tabs: [
              Tab(text: 'Hôm nay'),
              Tab(text: 'Giờ công tháng'),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            _today(context, auth),
            MonthlyHoursView(staffId: auth.isOwner ? null : auth.current!.id),
          ],
        ),
      ),
    );
  }

  Widget _today(BuildContext context, AuthService auth) {
    final db = context.read<AppDatabase>();
    final me = auth.current!;
    final today = dayOnly(_now);
    final canCheck = auth.isOwner || (_deviceAllowed ?? false);
    return StreamBuilder<List<(AttendanceData, StaffData)>>(
      stream: db.watchAttendance(today, today.add(const Duration(days: 1))),
      builder: (context, snap) {
        final rows = snap.data ?? [];
        final mine = rows.where((r) => r.$2.id == me.id).toList();
        final open = mine.where((r) => r.$1.checkOut == null).firstOrNull;
        final todayHours = mine.fold<double>(
          0,
          (s, r) => s + hoursBetween(r.$1.checkIn, r.$1.checkOut ?? _now),
        );
        final others = auth.isOwner ? rows : mine;
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                gradient: AppColors.headerGradient,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Column(
                children: [
                  Row(
                    children: [
                      CircleAvatar(
                        radius: 26,
                        backgroundColor: Colors.white,
                        child: Text(
                          me.name.characters.first.toUpperCase(),
                          style: const TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.bold,
                            color: AppColors.primary,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              me.name,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 20,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            Text(
                              _todayShifts.isEmpty
                                  ? 'Hôm nay chưa đăng ký ca'
                                  : _todayShifts
                                        .map(
                                          (s) =>
                                              '${s.name} ${s.startTime}-${s.endTime}',
                                        )
                                        .join(', '),
                              style: const TextStyle(color: Colors.white70),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Text(
                    '${fmtTime(_now)}:${two(_now.second)}',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 52,
                      fontWeight: FontWeight.w300,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                  Text(
                    '${_weekday(_now)}, ${fmtDate(_now)}',
                    style: const TextStyle(color: Colors.white70, fontSize: 16),
                  ),
                  const SizedBox(height: 20),
                  if (!canCheck)
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.white24,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Row(
                        children: [
                          Icon(Icons.lock, color: Colors.white),
                          SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Máy này không dùng để chấm công. Hãy chấm công trên máy của quán.',
                              style: TextStyle(color: Colors.white),
                            ),
                          ),
                        ],
                      ),
                    )
                  else
                    SizedBox(
                      width: 220,
                      height: 64,
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: open == null
                              ? Colors.white
                              : AppColors.danger,
                          foregroundColor: open == null
                              ? AppColors.primary
                              : Colors.white,
                          shape: const StadiumBorder(),
                        ),
                        icon: Icon(
                          open == null ? Icons.login : Icons.logout,
                          size: 28,
                        ),
                        label: Text(
                          open == null ? 'Vào ca' : 'Ra ca',
                          style: const TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        onPressed: () async {
                          if (open == null) {
                            await db.checkIn(me.id);
                          } else {
                            await db.checkOut(me.id);
                          }
                        },
                      ),
                    ),
                  if (open != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Text(
                        'Vào lúc ${fmtTime(open.$1.checkIn)} · đã làm ${fmtHours(hoursBetween(open.$1.checkIn, _now))}',
                        style: const TextStyle(color: Colors.white),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            FutureBuilder<List<StaffHours>>(
              future: db.staffHours(monthStart(_now), nextMonth(_now)),
              builder: (context, snap) {
                final h = (snap.data ?? [])
                    .where((x) => x.staff.id == me.id)
                    .firstOrNull;
                return Row(
                  children: [
                    _statCard('Hôm nay', fmtHours(todayHours), Icons.today),
                    const SizedBox(width: 10),
                    _statCard(
                      'Tháng ${_now.month}',
                      fmtHours(h?.hours ?? 0),
                      Icons.calendar_month,
                    ),
                    const SizedBox(width: 10),
                    _statCard(
                      'Lương tạm tính',
                      '${formatMoney(h?.pay ?? 0)}đ',
                      Icons.payments,
                    ),
                  ],
                );
              },
            ),
            const SizedBox(height: 20),
            Text(
              auth.isOwner
                  ? 'Chấm công hôm nay của cả quán'
                  : 'Lượt chấm công hôm nay',
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            if (others.isEmpty)
              const Card(
                child: ListTile(title: Text('Chưa có lượt chấm công nào')),
              ),
            for (final (a, s) in others)
              Card(
                child: ListTile(
                  leading: CircleAvatar(
                    backgroundColor: a.checkOut == null
                        ? AppColors.success
                        : AppColors.tableFree,
                    child: Text(
                      s.name.characters.first.toUpperCase(),
                      style: TextStyle(
                        color: a.checkOut == null
                            ? Colors.white
                            : AppColors.primary,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  title: Text(
                    s.name,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  subtitle: Text(
                    '${fmtTime(a.checkIn)} - ${a.checkOut == null ? 'đang làm' : fmtTime(a.checkOut!)}',
                  ),
                  trailing: Text(
                    fmtHours(hoursBetween(a.checkIn, a.checkOut ?? _now)),
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: AppColors.primary,
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _statCard(String label, String value, IconData icon) => Expanded(
    child: Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: AppColors.secondary),
            const SizedBox(height: 6),
            Text(
              label,
              style: TextStyle(color: Colors.grey.shade600, fontSize: 12),
            ),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                value,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF0D2B52),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );

  static String _weekday(DateTime d) => const [
    'Thứ Hai',
    'Thứ Ba',
    'Thứ Tư',
    'Thứ Năm',
    'Thứ Sáu',
    'Thứ Bảy',
    'Chủ Nhật',
  ][d.weekday - 1];
}

/// Giờ công theo tháng. staffId = null: chủ quán xem cả quán.
class MonthlyHoursView extends StatefulWidget {
  const MonthlyHoursView({super.key, this.staffId});
  final String? staffId;

  @override
  State<MonthlyHoursView> createState() => _MonthlyHoursViewState();
}

class _MonthlyHoursViewState extends State<MonthlyHoursView> {
  DateTime _month = monthStart(DateTime.now());

  @override
  Widget build(BuildContext context) {
    final db = context.read<AppDatabase>();
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(8),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconButton(
                icon: const Icon(Icons.chevron_left),
                onPressed: () => setState(
                  () => _month = DateTime(_month.year, _month.month - 1),
                ),
              ),
              Text(
                'Tháng ${_month.month}/${_month.year}',
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
              IconButton(
                icon: const Icon(Icons.chevron_right),
                onPressed: () => setState(
                  () => _month = DateTime(_month.year, _month.month + 1),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: FutureBuilder<(List<StaffHours>, List<(AttendanceData, StaffData)>)>(
            future: () async {
              final h = await db.staffHours(_month, nextMonth(_month));
              final rows = await db
                  .watchAttendance(_month, nextMonth(_month))
                  .first;
              return (h, rows);
            }(),
            builder: (context, snap) {
              if (!snap.hasData)
                return const Center(child: CircularProgressIndicator());
              var (hours, rows) = snap.data!;
              if (widget.staffId != null) {
                hours = hours
                    .where((h) => h.staff.id == widget.staffId)
                    .toList();
                rows = rows.where((r) => r.$2.id == widget.staffId).toList();
              }
              final totalPay = hours.fold<int>(0, (s, h) => s + h.pay);
              final totalHours = hours.fold<double>(0, (s, h) => s + h.hours);
              return ListView(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                children: [
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      gradient: AppColors.headerGradient,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: _big('Tổng giờ công', fmtHours(totalHours)),
                        ),
                        Expanded(
                          child: _big(
                            'Tổng lương',
                            '${formatMoney(totalPay)}đ',
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (widget.staffId == null) ...[
                    if (hours.isEmpty)
                      const Card(
                        child: ListTile(title: Text('Chưa có giờ công')),
                      ),
                    for (final h in hours)
                      Card(
                        child: ListTile(
                          leading: CircleAvatar(
                            child: Text(
                              h.staff.name.characters.first.toUpperCase(),
                            ),
                          ),
                          title: Text(
                            h.staff.name,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          subtitle: Text(
                            '${h.sessions} lượt · ${fmtHours(h.hours)}'
                            '${h.staff.hourlyRate > 0 ? ' × ${formatMoney(h.staff.hourlyRate)}đ/giờ' : ''}',
                          ),
                          trailing: Text(
                            '${formatMoney(h.pay)}đ',
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              color: AppColors.primary,
                            ),
                          ),
                        ),
                      ),
                  ] else ...[
                    if (rows.isEmpty)
                      const Card(
                        child: ListTile(title: Text('Chưa có lượt chấm công')),
                      ),
                    for (final (a, _) in rows)
                      Card(
                        child: ListTile(
                          leading: const Icon(
                            Icons.event_available,
                            color: AppColors.secondary,
                          ),
                          title: Text(fmtDate(a.checkIn)),
                          subtitle: Text(
                            '${fmtTime(a.checkIn)} - ${a.checkOut == null ? 'chưa ra ca' : fmtTime(a.checkOut!)}',
                          ),
                          trailing: Text(
                            a.checkOut == null
                                ? '-'
                                : fmtHours(
                                    hoursBetween(a.checkIn, a.checkOut!),
                                  ),
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                        ),
                      ),
                  ],
                ],
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _big(String label, String v) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: const TextStyle(color: Colors.white70)),
      FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          v,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 22,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
    ],
  );
}
