import 'package:flutter/foundation.dart' hide Category;

import '../data/database.dart';

class CartLine {
  CartLine(this.product, [this.quantity = 1]);
  final Product product;
  int quantity;
  int get amount => product.price * quantity;
}

/// Giỏ hàng của đơn đang bán.
class Cart extends ChangeNotifier {
  final List<CartLine> _lines = [];
  String tableLabel = '';
  int discount = 0;
  String paymentMethod = 'cash';

  List<CartLine> get lines => List.unmodifiable(_lines);
  bool get isEmpty => _lines.isEmpty;
  int get itemCount => _lines.fold(0, (s, l) => s + l.quantity);
  int get subtotal => _lines.fold(0, (s, l) => s + l.amount);
  int get total => (subtotal - discount.clamp(0, subtotal));

  int quantityOf(String productId) => _lines
      .where((l) => l.product.id == productId)
      .fold(0, (s, l) => s + l.quantity);

  void add(Product p) {
    final i = _lines.indexWhere((l) => l.product.id == p.id);
    if (i >= 0) {
      _lines[i].quantity++;
    } else {
      _lines.add(CartLine(p));
    }
    notifyListeners();
  }

  void setQuantity(String productId, int q) {
    final i = _lines.indexWhere((l) => l.product.id == productId);
    if (i < 0) return;
    if (q <= 0) {
      _lines.removeAt(i);
    } else {
      _lines[i].quantity = q;
    }
    notifyListeners();
  }

  void setDiscount(int v) {
    discount = v < 0 ? 0 : v;
    notifyListeners();
  }

  void setPayment(String m) {
    paymentMethod = m;
    notifyListeners();
  }

  List<CheckoutLine> toCheckoutLines() => [
    for (final l in _lines)
      CheckoutLine(
        productId: l.product.id,
        name: l.product.name,
        unitPrice: l.product.price,
        quantity: l.quantity,
      ),
  ];

  void clear() {
    _lines.clear();
    tableLabel = '';
    discount = 0;
    paymentMethod = 'cash';
    notifyListeners();
  }
}

/// Lấy id của danh mục và mọi danh mục con cháu.
Set<String> descendantIds(String rootId, List<Category> all) {
  final result = {rootId};
  var added = true;
  while (added) {
    added = false;
    for (final c in all) {
      if (c.parentId != null &&
          result.contains(c.parentId) &&
          result.add(c.id)) {
        added = true;
      }
    }
  }
  return result;
}
