import 'package:drift/drift.dart';

/// Cột chung cho mọi bảng: id dạng UUID (tạo trên máy, không trùng khi đồng bộ),
/// thời điểm sửa cuối, cờ xóa mềm và cờ "đã đồng bộ lên server".
mixin SyncColumns on Table {
  TextColumn get id => text()();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();
  BoolColumn get deleted => boolean().withDefault(const Constant(false))();
  BoolColumn get synced => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
}

/// Danh mục nhiều cấp: Đồ uống > Cà phê > ... (parentId = null là mục Cha).
class Categories extends Table with SyncColumns {
  TextColumn get parentId => text().nullable().references(Categories, #id)();
  TextColumn get name => text().withLength(min: 1, max: 100)();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
}

/// Món bán. Giá tính bằng đồng (VND), số nguyên.
/// Kho trừ theo số lượng món: mỗi lần bán 1 món trừ 1 vào stockQty (nếu trackStock).
class Products extends Table with SyncColumns {
  TextColumn get categoryId => text().references(Categories, #id)();
  TextColumn get name => text().withLength(min: 1, max: 150)();
  IntColumn get price => integer()();
  TextColumn get unit => text().withDefault(const Constant('phần'))();
  BoolColumn get trackStock => boolean().withDefault(const Constant(false))();
  RealColumn get stockQty => real().withDefault(const Constant(0))();
  RealColumn get lowStockThreshold => real().withDefault(const Constant(5))();
  BoolColumn get active => boolean().withDefault(const Constant(true))();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();

  /// Giá mang về theo size (trống = món không có size). Uống tại chỗ dùng [price].
  IntColumn get priceM => integer().nullable()();
  IntColumn get priceL => integer().nullable()();

  /// Topping (trân châu, thạch...): không hiện trong thực đơn, thêm vào món khác.
  BoolColumn get isTopping => boolean().withDefault(const Constant(false))();
}

/// Phiếu nhập kho khi mua hàng về.
class StockEntries extends Table with SyncColumns {
  TextColumn get productId => text().references(Products, #id)();
  RealColumn get quantity => real()();
  IntColumn get unitCost => integer().withDefault(const Constant(0))();
  TextColumn get supplier => text().nullable()();
  TextColumn get note => text().nullable()();
  TextColumn get staffId => text().nullable().references(Staff, #id)();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
}

/// Chủ quán và nhân viên. Đăng nhập bằng mã PIN để dùng được cả khi mất mạng.
class Staff extends Table with SyncColumns {
  TextColumn get name => text().withLength(min: 1, max: 100)();
  TextColumn get role => text()(); // 'admin' | 'owner' | 'staff'
  /// Quyền riêng của từng người (tên quyền cách nhau dấu phẩy). Trống = theo vai trò.
  TextColumn get permissions => text().nullable()();

  /// Tên đăng nhập riêng (chữ thường, không dấu) và mật khẩu đã băm kèm id.
  TextColumn get username => text().nullable()();
  TextColumn get passwordHash => text().nullable()();
  TextColumn get pinHash => text()();
  TextColumn get phone => text().nullable()();
  IntColumn get hourlyRate => integer().withDefault(const Constant(0))();
  BoolColumn get active => boolean().withDefault(const Constant(true))();

  /// Cách tính lương: 'shift' = theo số ca đủ × lương 1 ca; trống / 'hour' = theo giờ.
  TextColumn get payMode => text().nullable()();
  IntColumn get shiftRate => integer().withDefault(const Constant(0))();
}

/// Ca làm việc do chủ quán định nghĩa (VD: Sáng 6:00-12:00). Giờ dạng 'HH:mm'.
class Shifts extends Table with SyncColumns {
  TextColumn get name => text()();
  TextColumn get startTime => text()();
  TextColumn get endTime => text()();

  /// Ngày áp dụng: trống = mọi ngày; '6,7' = thứ 7 và chủ nhật (1 = thứ 2);
  /// 'D:2026-12-10' = ca riêng chỉ có trong ngày đó.
  TextColumn get days => text().nullable()();
}

/// Lịch làm việc: nhân viên tự chọn ca theo ngày.
class ShiftRegistrations extends Table with SyncColumns {
  TextColumn get staffId => text().references(Staff, #id)();
  TextColumn get shiftId => text().references(Shifts, #id)();
  DateTimeColumn get workDate => dateTime()();
}

/// Chấm công thực tế: giờ vào, giờ ra.
class Attendance extends Table with SyncColumns {
  TextColumn get staffId => text().references(Staff, #id)();
  TextColumn get shiftId => text().nullable().references(Shifts, #id)();
  DateTimeColumn get checkIn => dateTime()();
  DateTimeColumn get checkOut => dateTime().nullable()();

  /// Giờ bắt đầu tính công: vào sớm trước giờ ca thì tính từ giờ ca.
  DateTimeColumn get paidFrom => dateTime().nullable()();

  /// Lịch sử chủ quán sửa giờ (mỗi lần một dòng: lúc sửa, ai sửa, sửa gì, lý do).
  TextColumn get editLog => text().nullable()();
}

/// Đơn hàng.
class Orders extends Table with SyncColumns {
  TextColumn get code => text()(); // mã in trên phiếu, VD 20261203-0012
  TextColumn get tableLabel => text().nullable()(); // tên bàn, VD "Bàn 5"
  TextColumn get staffId => text().references(Staff, #id)();
  TextColumn get status =>
      text().withDefault(const Constant('open'))(); // open | paid | cancelled
  IntColumn get subtotal => integer().withDefault(const Constant(0))();
  IntColumn get discount => integer().withDefault(const Constant(0))();
  IntColumn get total => integer().withDefault(const Constant(0))();
  TextColumn get paymentMethod => text().nullable()(); // cash | transfer | card
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get paidAt => dateTime().nullable()();
  TextColumn get cancelReason => text().nullable()(); // lý do hủy
  TextColumn get cancelledBy => text().nullable()(); // id nhân viên hủy
}

/// Dòng món trong đơn. Lưu lại tên và giá lúc bán để hóa đơn cũ không đổi khi sửa menu.
class OrderItems extends Table with SyncColumns {
  TextColumn get orderId => text().references(Orders, #id)();
  TextColumn get productId => text().references(Products, #id)();
  TextColumn get productName => text()();
  IntColumn get unitPrice => integer()();
  IntColumn get quantity => integer()();
  TextColumn get note => text().nullable()();

  /// Size + topping của dòng món, dạng 'L|idTopping1,idTopping2' (trống = món thường).
  TextColumn get variant => text().nullable()();
}

/// Cài đặt riêng của từng máy (tên quán in trên phiếu, máy in, khổ giấy...). Không đồng bộ.
class AppSettings extends Table {
  TextColumn get key => text()();
  TextColumn get value => text()();

  @override
  Set<Column> get primaryKey => {key};
}

/// Thông tin thêm của đơn đang phục vụ: số khách, tên khách, giảm giá theo %.
/// Chỉ lưu trên máy (không đồng bộ) để không phải đổi bảng trên server.
class OrderExtras extends Table {
  TextColumn get orderId => text()();
  IntColumn get guests => integer().withDefault(const Constant(1))();
  TextColumn get customer => text().nullable()();
  IntColumn get discountPercent => integer().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {orderId};
}

/// Chốt ca: đếm tiền trong két cuối ca, so với tiền mặt bán được.
class CashClosings extends Table with SyncColumns {
  TextColumn get staffId => text().references(Staff, #id)();
  DateTimeColumn get fromTime => dateTime()();
  DateTimeColumn get closedAt => dateTime()();
  IntColumn get openingCash => integer().withDefault(const Constant(0))();
  IntColumn get cashSales => integer().withDefault(const Constant(0))();
  IntColumn get transferSales => integer().withDefault(const Constant(0))();
  IntColumn get orderCount => integer().withDefault(const Constant(0))();
  IntColumn get counted => integer().withDefault(const Constant(0))();

  /// Tiền rút ra nộp chủ quán; còn lại để trong két làm tiền đầu ca sau.
  IntColumn get withdrawn => integer().withDefault(const Constant(0))();
  TextColumn get note => text().nullable()();

  /// Tổng chi (sổ thu chi) trong ca, lấy từ két. Bản 1.22.
  IntColumn get expenseTotal => integer().withDefault(const Constant(0))();

  /// Tổng thu khác (bán ve chai...) trong ca, bỏ vào két. Bản 1.22.
  IntColumn get otherIncome => integer().withDefault(const Constant(0))();
}

/// Sổ thu chi: tiền chi ra (đá, sữa, điện nước, lương...) và thu khác ngoài bán hàng.
class Expenses extends Table with SyncColumns {
  TextColumn get kind => text()(); // 'chi' | 'thu'
  TextColumn get category => text()();
  IntColumn get amount => integer()();
  TextColumn get note => text().nullable()();
  TextColumn get staffId => text().nullable().references(Staff, #id)();
  DateTimeColumn get at => dateTime()();
}

/// Nhật ký bớt / xóa món đã gọi (chỉ Admin, chủ quán; bắt buộc lý do).
class ItemVoids extends Table with SyncColumns {
  TextColumn get orderId => text().references(Orders, #id)();
  TextColumn get productName => text()();
  IntColumn get quantity => integer()(); // số món bị bớt
  IntColumn get unitPrice => integer().withDefault(const Constant(0))();
  TextColumn get reason => text()();
  TextColumn get staffId => text().nullable().references(Staff, #id)();
  DateTimeColumn get at => dateTime()();
}

/// Cài đặt chung của cả quán (đồng bộ mọi máy). Trùng tên thì lấy bản sửa sau cùng.
class ShopConfig extends Table with SyncColumns {
  TextColumn get name => text()();
  TextColumn get value => text()();
}

/// Thưởng / phạt / ứng lương của nhân viên trong một tháng (chủ quán nhập tay).
class PayAdjustments extends Table with SyncColumns {
  TextColumn get staffId => text().references(Staff, #id)();
  DateTimeColumn get month => dateTime()(); // ngày 1 của tháng
  TextColumn get kind => text()(); // 'thuong' | 'phat' | 'ung'
  IntColumn get amount => integer()();
  TextColumn get note => text().nullable()();
  TextColumn get createdBy => text().nullable()();
  DateTimeColumn get at => dateTime()();
}

/// Nhật ký thao tác (ai làm gì): thêm/bớt món, sửa giá, giảm giá, bán, hủy,
/// sửa menu, nhập kho, thu chi. Chỉ Admin, chủ quán xem.
class ActivityLog extends Table with SyncColumns {
  DateTimeColumn get at => dateTime()();
  TextColumn get staffId => text().nullable()();
  TextColumn get action => text()(); // xem activityLabels
  TextColumn get detail => text()();
  TextColumn get tableLabel => text().nullable()();
  TextColumn get orderId => text().nullable()();
  IntColumn get amount => integer().nullable()();
}

/// Nguyên liệu (bản 1.26): cà phê, sữa đặc, dâu, ly nhựa... Kho trừ theo công thức món.
/// [stockQty] do mỗi máy tự tính (nhập - đã dùng theo công thức), không gửi lên server.
class Ingredients extends Table with SyncColumns {
  TextColumn get name => text().withLength(min: 1, max: 100)();
  TextColumn get unit => text().withDefault(const Constant('gam'))();
  RealColumn get lowThreshold => real().withDefault(const Constant(0))();

  /// Quy cách nhập (không bắt buộc): 1 [packName] = [packSize] [unit]. VD 1 hộp = 380 gam.
  TextColumn get packName => text().nullable()();
  RealColumn get packSize => real().nullable()();
  RealColumn get stockQty => real().withDefault(const Constant(0))();
  BoolColumn get active => boolean().withDefault(const Constant(true))();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
}

/// Công thức: 1 phần món [productId] (theo [size]) dùng [amount] nguyên liệu.
/// size: '' = tại chỗ / món không size / topping, 'M', 'L' = mang về theo size.
class RecipeItems extends Table with SyncColumns {
  TextColumn get productId => text().references(Products, #id)();
  TextColumn get size => text().withDefault(const Constant(''))();
  TextColumn get ingredientId => text().references(Ingredients, #id)();
  RealColumn get amount => real()();
}

/// Phiếu kho nguyên liệu. kind 'in' = nhập hàng ([quantity] theo đơn vị gốc, [totalCost]
/// tiền cả lô). kind 'count' = kiểm kho: tồn thực tế lúc đó là [quantity].
class IngredientEntries extends Table with SyncColumns {
  TextColumn get ingredientId => text().references(Ingredients, #id)();
  TextColumn get kind => text().withDefault(const Constant('in'))();
  RealColumn get quantity => real()();
  IntColumn get totalCost => integer().withDefault(const Constant(0))();
  TextColumn get supplier => text().nullable()();
  TextColumn get note => text().nullable()();
  TextColumn get staffId => text().nullable()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
}
