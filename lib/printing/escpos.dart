import 'dart:convert';

import '../data/database.dart';
import 'money.dart';

/// Bỏ dấu tiếng Việt vì đa số máy in nhiệt không có bảng mã tiếng Việt.
String removeDiacritics(String s) {
  const groups = {
    'a': 'àáạảãâầấậẩẫăằắặẳẵ',
    'e': 'èéẹẻẽêềếệểễ',
    'i': 'ìíịỉĩ',
    'o': 'òóọỏõôồốộổỗơờớợởỡ',
    'u': 'ùúụủũưừứựửữ',
    'y': 'ỳýỵỷỹ',
    'd': 'đ',
    'A': 'ÀÁẠẢÃÂẦẤẬẨẪĂẰẮẶẲẴ',
    'E': 'ÈÉẸẺẼÊỀẾỆỂỄ',
    'I': 'ÌÍỊỈĨ',
    'O': 'ÒÓỌỎÕÔỒỐỘỔỖƠỜỚỢỞỠ',
    'U': 'ÙÚỤỦŨƯỪỨỰỬỮ',
    'Y': 'ỲÝỴỶỸ',
    'D': 'Đ',
  };
  final map = <int, String>{};
  groups.forEach((plain, chars) {
    for (final r in chars.runes) {
      map[r] = plain;
    }
  });
  final b = StringBuffer();
  for (final r in s.runes) {
    final m = map[r];
    if (m != null) {
      b.write(m);
    } else if (r < 128) {
      b.writeCharCode(r);
    } else if (r >= 0x300 && r <= 0x36F) {
      // dấu tổ hợp (Unicode dạng NFD): bỏ
    } else {
      b.write('?');
    }
  }
  return b.toString();
}

/// Bộ tạo lệnh ESC/POS cho máy in hóa đơn nhiệt.
class EscPos {
  EscPos({this.columns = 32});

  /// Số ký tự mỗi dòng: khổ 58mm = 32, khổ 80mm = 48.
  final int columns;
  final List<int> _bytes = [0x1B, 0x40]; // ESC @: khởi tạo

  List<int> get bytes => List.unmodifiable(_bytes);

  void _raw(List<int> b) => _bytes.addAll(b);

  void align(String a) =>
      _raw([0x1B, 0x61, a == 'center' ? 1 : (a == 'right' ? 2 : 0)]);
  void bold(bool on) => _raw([0x1B, 0x45, on ? 1 : 0]);
  void size({bool big = false}) => _raw([0x1D, 0x21, big ? 0x11 : 0x00]);

  void text(String s) {
    _raw(latin1.encode(removeDiacritics(s)));
    _raw([0x0A]);
  }

  /// Hai cột: chữ bên trái, số bên phải, tự xuống dòng nếu tên quá dài.
  void row(String left, String right) {
    final l = removeDiacritics(left);
    final r = removeDiacritics(right);
    final room = columns - r.length - 1;
    if (l.length <= room) {
      text(l + ' ' * (columns - l.length - r.length) + r);
    } else {
      text(l);
      text(' ' * (columns - r.length) + r);
    }
  }

  void line() => text('-' * columns);
  void feed(int n) => _raw([0x1B, 0x64, n]);

  /// Đẩy giấy và cắt (máy không có dao cắt sẽ bỏ qua lệnh này).
  void cut() {
    feed(3);
    _raw([0x1D, 0x56, 0x42, 0x00]);
  }

  /// Mở ngăn kéo đựng tiền nối với máy in.
  void openDrawer() => _raw([0x1B, 0x70, 0x00, 0x19, 0xFA]);
}

class ShopInfo {
  const ShopInfo({
    this.name = 'Quán Cafe',
    this.address = '',
    this.phone = '',
    this.footer = 'Cảm ơn quý khách, hẹn gặp lại!',
    this.columns = 32,
    this.openDrawer = false,
  });

  final String name;
  final String address;
  final String phone;
  final String footer;
  final int columns;
  final bool openDrawer;

  static ShopInfo fromSettings(Map<String, String> s) => ShopInfo(
        name: s['shop_name'] ?? 'Quán Cafe',
        address: s['shop_address'] ?? '',
        phone: s['shop_phone'] ?? '',
        footer: s['receipt_footer'] ?? 'Cảm ơn quý khách, hẹn gặp lại!',
        columns: s['paper_width'] == '80' ? 48 : 32,
        openDrawer: s['open_drawer'] == '1',
      );
}

const paymentLabels = {
  'cash': 'Tiền mặt',
  'transfer': 'Chuyển khoản',
  'card': 'Thẻ',
};

/// Tạo nội dung phiếu tính tiền cho khách.
List<int> buildReceipt({
  required ShopInfo shop,
  required Order order,
  required List<OrderItem> items,
  String? staffName,
}) {
  final p = EscPos(columns: shop.columns);
  String two(int v) => v.toString().padLeft(2, '0');
  final t = order.paidAt ?? order.createdAt;

  p.align('center');
  p.bold(true);
  p.size(big: true);
  p.text(shop.name);
  p.size();
  p.bold(false);
  if (shop.address.isNotEmpty) p.text(shop.address);
  if (shop.phone.isNotEmpty) p.text('DT: ${shop.phone}');
  p.line();
  p.bold(true);
  p.text('PHIẾU TÍNH TIỀN');
  p.bold(false);
  p.align('left');
  p.text('Số: ${order.code}');
  p.text('Ngày: ${two(t.day)}/${two(t.month)}/${t.year} ${two(t.hour)}:${two(t.minute)}');
  if (order.tableLabel != null) p.text('Bàn: ${order.tableLabel}');
  if (staffName != null) p.text('Thu ngân: $staffName');
  p.line();
  for (final i in items) {
    p.row(i.productName, formatMoney(i.unitPrice * i.quantity));
    p.text('  ${i.quantity} x ${formatMoney(i.unitPrice)}');
    if (i.note != null && i.note!.isNotEmpty) p.text('  (${i.note})');
  }
  p.line();
  p.row('Tạm tính', formatMoney(order.subtotal));
  if (order.discount > 0) p.row('Giảm giá', '-${formatMoney(order.discount)}');
  p.bold(true);
  p.row('TỔNG CỘNG', formatMoney(order.total));
  p.bold(false);
  p.row('Thanh toán',
      paymentLabels[order.paymentMethod] ?? order.paymentMethod ?? '');
  p.line();
  p.align('center');
  if (shop.footer.isNotEmpty) p.text(shop.footer);
  p.cut();
  if (shop.openDrawer && order.paymentMethod == 'cash') p.openDrawer();
  return p.bytes;
}

/// Phiếu in thử để kiểm tra máy in.
List<int> buildTestPage(ShopInfo shop) {
  final p = EscPos(columns: shop.columns);
  p.align('center');
  p.bold(true);
  p.text(shop.name);
  p.bold(false);
  p.text('In thử thành công');
  p.line();
  p.align('left');
  p.row('Cà phê sữa đá', formatMoney(25000));
  p.cut();
  return p.bytes;
}
