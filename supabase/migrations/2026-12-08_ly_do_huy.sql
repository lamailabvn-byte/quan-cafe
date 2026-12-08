-- Bản 1.5: lưu lý do hủy đơn và người hủy.
-- Chạy 1 lần trong Supabase > SQL Editor. Chạy lại nhiều lần cũng không sao.
alter table orders add column if not exists cancel_reason text;
alter table orders add column if not exists cancelled_by uuid;
