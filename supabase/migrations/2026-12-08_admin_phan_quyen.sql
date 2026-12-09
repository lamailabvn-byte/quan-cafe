-- Bản 1.6: thêm vai trò Admin (quản trị viên) và phân quyền riêng cho từng người.
-- Chạy 1 lần trong Supabase > SQL Editor. Chạy lại nhiều lần cũng không sao.
-- Không xóa hay sửa dữ liệu cũ.

-- Lý do hủy đơn (bản 1.5), phòng khi chưa chạy file trước.
alter table orders add column if not exists cancel_reason text;
alter table orders add column if not exists cancelled_by uuid;

-- Cho phép vai trò 'admin'.
alter table staff drop constraint if exists staff_role_check;
alter table staff add constraint staff_role_check
  check (role in ('admin','owner','staff'));

-- Quyền riêng từng người (trống = theo vai trò).
alter table staff add column if not exists permissions text;
