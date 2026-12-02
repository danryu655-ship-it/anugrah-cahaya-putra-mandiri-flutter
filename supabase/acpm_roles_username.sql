-- ============================================================
-- ACPM — Username untuk login dashboard
-- Jalankan sekali di SQL Editor Supabase (project ipktwifbornanhrntvlb).
-- Idempotent: aman dijalankan ulang.
-- ============================================================

-- 1) Kolom username di tabel peran (huruf kecil, unik, boleh kosong
--    untuk akun lama yang belum diberi username).
alter table public.acpm_user_roles
  add column if not exists username text;

-- Unik tanpa membedakan huruf besar/kecil; NULL tidak dihitung.
create unique index if not exists acpm_user_roles_username_key
  on public.acpm_user_roles (lower(username))
  where username is not null;

-- 2) Username akun pemilik (Admin pertama): danryu.
update public.acpm_user_roles
  set username = 'danryu'
  where user_id = '5953ab43-fc46-4652-8e80-4146a3088996'
    and username is null;
