import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../auth/auth_service.dart';
import '../data/database.dart';
import 'common.dart';

/// Chấm công: nút Vào ca / Ra ca cho người đang đăng nhập, và danh sách chấm công hôm nay.
class AttendanceScreen extends StatefulWidget {
  const AttendanceScreen({super.key});

  @override
  State<AttendanceScreen> createState() => _AttendanceScreenState();
}

class _AttendanceScreenState extends State<AttendanceScreen> {
  late Timer _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(minutes: 1), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _tick.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final db = context.read<AppDatabase>();
    final auth = context.watch<AuthService>();
    final me = auth.current!;
    final today = dayOnly(DateTime.now());
    final tomorrow = today.add(const Duration(days: 1));

    return Scaffold(
      appBar: AppBar(title: const Text('Chấm công')),
      body: StreamBuilder<List<(AttendanceData, StaffData)>>(
        stream: db.watchAttendance(today, tomorrow),
        builder: (context, snap) {
          final rows = snap.data ?? [];
          final visible = auth.isOwner
              ? rows
              : rows.where((r) => r.$2.id == me.id).toList();
          final myOpen = rows
              .where((r) => r.$2.id == me.id && r.$1.checkOut == null)
              .firstOrNull;
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Center(
                child: Column(
                  children: [
                    Text(
                      me.name,
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      myOpen == null
                          ? 'Chưa vào ca'
                          : 'Đang trong ca từ ${fmtTime(myOpen.$1.checkIn)} '
                                '(${fmtHours(hoursBetween(myOpen.$1.checkIn, DateTime.now()))})',
                    ),
                    const SizedBox(height: 16),
                    SizedBox(
                      width: 240,
                      height: 64,
                      child: myOpen == null
                          ? FilledButton.icon(
                              icon: const Icon(Icons.login),
                              label: const Text(
                                'Vào ca',
                                style: TextStyle(fontSize: 20),
                              ),
                              onPressed: () => db.checkIn(me.id),
                            )
                          : FilledButton.icon(
                              style: FilledButton.styleFrom(
                                backgroundColor: Colors.red.shade700,
                              ),
                              icon: const Icon(Icons.logout),
                              label: const Text(
                                'Ra ca',
                                style: TextStyle(fontSize: 20),
                              ),
                              onPressed: () => db.checkOut(me.id),
                            ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),
              Text(
                auth.isOwner
                    ? 'Chấm công hôm nay (tất cả)'
                    : 'Chấm công hôm nay',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              if (visible.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(8),
                  child: Text('Chưa có'),
                ),
              for (final (a, s) in visible)
                ListTile(
                  leading: Icon(
                    a.checkOut == null ? Icons.circle : Icons.check_circle,
                    color: a.checkOut == null ? Colors.green : Colors.grey,
                    size: 16,
                  ),
                  title: Text(s.name),
                  subtitle: Text(
                    '${fmtTime(a.checkIn)} - ${a.checkOut == null ? 'đang làm' : fmtTime(a.checkOut!)}',
                  ),
                  trailing: Text(
                    fmtHours(
                      hoursBetween(a.checkIn, a.checkOut ?? DateTime.now()),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
