import 'dart:async';

import 'package:flutter/material.dart';

import '../alerts/stock_alert.dart';
import '../data/database.dart';
import '../data/ingredient_store.dart';

/// Hiện hộp đỏ giữa màn hình mỗi khi một nguyên liệu sắp hết / đã hết vì vừa bán
/// (trên máy này hoặc máy khác của quán). Phải bấm "Đã biết" mới tắt.
class StockAlertListener extends StatefulWidget {
  const StockAlertListener({
    super.key,
    required this.alert,
    required this.navigatorKey,
    required this.child,
  });
  final StockAlert? alert;
  final GlobalKey<NavigatorState> navigatorKey;
  final Widget child;

  @override
  State<StockAlertListener> createState() => _StockAlertListenerState();
}

class _StockAlertListenerState extends State<StockAlertListener> {
  StreamSubscription<List<Ingredient>>? _sub;
  final Map<String, Ingredient> _pending = {};
  bool _showing = false;

  @override
  void initState() {
    super.initState();
    _sub = widget.alert?.alerts.listen((list) {
      for (final p in list) {
        _pending[p.id] = p;
      }
      _show();
    });
    widget.alert?.startWatching();
  }

  Future<void> _show() async {
    if (_showing || _pending.isEmpty) return;
    final ctx = widget.navigatorKey.currentContext;
    if (ctx == null) return;
    final list = _pending.values.toList();
    _pending.clear();
    _showing = true;
    await showDialog<void>(
      context: ctx,
      barrierDismissible: false,
      builder: (c) => StockAlertDialog(items: list),
    );
    _showing = false;
    if (_pending.isNotEmpty) unawaited(_show());
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class StockAlertDialog extends StatelessWidget {
  const StockAlertDialog({super.key, required this.items});
  final List<Ingredient> items;

  @override
  Widget build(BuildContext context) {
    final out = items.any((p) => p.stockQty <= 0);
    return AlertDialog(
      backgroundColor: const Color(0xFFFFEBEE),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: const BorderSide(color: Color(0xFFC62828), width: 3),
      ),
      title: Row(
        children: [
          const Icon(
            Icons.warning_amber_rounded,
            color: Color(0xFFC62828),
            size: 40,
          ),
          const SizedBox(width: 10),
          Flexible(
            child: Text(
              out ? 'HẾT NGUYÊN LIỆU' : 'SẮP HẾT NGUYÊN LIỆU',
              style: const TextStyle(
                color: Color(0xFFC62828),
                fontWeight: FontWeight.w900,
                fontSize: 24,
              ),
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final p in items)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        p.name,
                        style: const TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF1E2A44),
                        ),
                      ),
                    ),
                    Text(
                      p.stockQty <= 0
                          ? 'Đã hết'
                          : 'Còn ${fmtAmount(p.stockQty)} ${p.unit}',
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFFC62828),
                      ),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 6),
            const Text('Vào Nhập kho để nhập thêm nguyên liệu.'),
          ],
        ),
      ),
      actions: [
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: const Color(0xFFC62828),
            minimumSize: const Size(140, 52),
          ),
          onPressed: () => Navigator.pop(context),
          child: const Text('Đã biết', style: TextStyle(fontSize: 18)),
        ),
      ],
    );
  }
}
