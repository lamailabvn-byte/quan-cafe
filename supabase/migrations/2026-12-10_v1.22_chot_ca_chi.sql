-- Bản 1.22: phiếu chốt ca lưu tổng chi và tổng thu khác trong ca.
alter table cash_closings add column if not exists expense_total bigint not null default 0;
alter table cash_closings add column if not exists other_income bigint not null default 0;
