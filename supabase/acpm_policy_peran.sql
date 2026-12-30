-- ============================================================
-- ACPM — Policy berbasis PERAN (30 Des 2026)
-- Proyek Supabase: ipktwifbornanhrntvlb (sama dengan school_progress;
-- file ini hanya menyentuh tabel/bucket ACPM).
--
-- MASALAH desain lama: semua hak tulis/baca sensitif diberikan ke
-- role `authenticated` TANPA syarat peran:
--   * acpm_products / acpm_services : tulis katalog (harga, gambar)
--   * acpm_orders                   : baca/ubah/hapus pesanan
--                                     (termasuk nomor HP pelanggan)
--   * storage bucket acpm-images    : upload/ganti/hapus foto
-- Artinya: SIAPA PUN yang berhasil membuat akun Auth (sign-up email
-- terbuka secara bawaan di Supabase) langsung jadi "admin" penuh.
-- Di repo TIDAK ada bukti sign-up sudah dimatikan (pengaturan itu
-- hanya ada di dashboard, bukan di kode/migrasi) — jadi anggap
-- sign-up MASIH TERBUKA sampai dicek di dashboard (langkah di bawah).
--
-- DESAIN BARU (mengikuti acpm_roles.sql: Admin DAN User undangan
-- boleh mengelola katalog/pesanan/foto; yang dibatasi hanya
-- pengelolaan pengguna):
--   * Tulis katalog, baca/ubah/hapus pesanan, tulis storage:
--     hanya akun login yang PUNYA baris di acpm_user_roles
--     (role 'admin' atau 'user'). Akun sign-up liar tanpa baris
--     peran tidak bisa apa-apa selain baca katalog publik.
--   * Pemilik (admin pertama, UID 5953ab43-...-8996) dan staf
--     undangan lewat Edge Function manage-user sudah punya baris
--     peran, jadi TIDAK terkunci. File ini berhenti (exception)
--     bila tidak ada admin sama sekali, supaya tidak mengunci diri.
--   * INSERT pesanan tamu (anon) tetap boleh, tapi dibatasi:
--     nama 1-80 karakter, HP format wajar 9-20 karakter, items
--     array JSON 1-50 item & <= 16 KB, total wajar, status 'baru'.
--     (Dibatasi lewat policy INSERT, bukan CHECK constraint, agar
--     baris lama yang melanggar tidak menghalangi update status.)
--
-- LANGKAH DASHBOARD WAJIB (di luar SQL ini):
--   1. Authentication > Sign In / Providers > Email:
--      MATIKAN "Allow new users to sign up". Undangan staf lewat
--      menu Pengguna (manage-user / inviteUserByEmail) tetap jalan
--      walau sign-up publik mati.
--   2. Authentication > Sign In / Providers: pastikan
--      "Anonymous sign-ins" MATI (kecuali memang dipakai — aplikasi
--      ACPM tidak memakainya).
--   3. Authentication > Users: bandingkan daftar akun dengan query
--      cek di Bagian 0. Akun asing tanpa baris peran = hapus dari
--      dashboard (keputusan pemilik; SQL ini tidak menghapus akun).
--   Catatan: proyek sedang ter-pause sejak 26 Des 2026 (school_
--   progress) — unpause dulu (Restore) sebelum menjalankan file ini;
--   selama pause katalog/pesanan ACPM juga tidak sinkron.
--
-- URUTAN: jalankan Bagian 0 dulu (cek), baca hasilnya, baru jalankan
-- sisanya. Seluruh file idempotent (aman dijalankan ulang).
-- ============================================================

-- ---------- Bagian 0: CEK SEBELUM (jalankan & baca dulu) ----------
-- Akun Auth yang TIDAK punya baris peran (calon sign-up liar):
select u.id, u.email, u.created_at, u.last_sign_in_at
from auth.users u
left join public.acpm_user_roles r on r.user_id = u.id
where r.user_id is null
order by u.created_at;

-- Siapa saja yang punya peran (pemilik harus 'admin'):
select user_id, role, display_name, username
from public.acpm_user_roles
order by role, display_name;

-- Policy yang aktif sekarang:
select tablename, policyname, roles, cmd from pg_policies
where schemaname = 'public'
  and tablename in ('acpm_products', 'acpm_services', 'acpm_orders',
                    'acpm_user_roles')
order by tablename, policyname;

-- ---------- Bagian 1: pengaman anti-kunci-diri ----------
do $$
begin
  if not exists (select 1 from public.acpm_user_roles
                  where role = 'admin') then
    raise exception
      'BERHENTI: tidak ada admin di acpm_user_roles. Jalankan acpm_roles.sql dulu agar pemilik tidak terkunci.';
  end if;
end $$;

-- ---------- Bagian 2: fungsi pemeriksa peran ----------
-- SECURITY DEFINER agar tidak rekursi RLS (sama pola acpm_is_admin).
create or replace function public.acpm_has_role()
returns boolean
language sql
security definer
stable
set search_path = public
as $$
  select exists (
    select 1 from public.acpm_user_roles where user_id = auth.uid()
  );
$$;
revoke all on function public.acpm_has_role() from public;
grant execute on function public.acpm_has_role() to authenticated;

-- ---------- Bagian 3: katalog (produk & jasa) ----------
alter table public.acpm_products enable row level security;
alter table public.acpm_services enable row level security;

do $$
declare pol record;
begin
  for pol in
    select policyname, tablename from pg_policies
    where schemaname = 'public'
      and tablename in ('acpm_products', 'acpm_services', 'acpm_orders')
  loop
    execute format('drop policy %I on public.%I',
                   pol.policyname, pol.tablename);
  end loop;
end $$;

-- Baca katalog: publik (pelanggan tanpa login).
create policy acpm_products_select on public.acpm_products
  for select to anon, authenticated using (true);
create policy acpm_services_select on public.acpm_services
  for select to anon, authenticated using (true);

-- Tulis katalog: hanya akun berperan (admin/user undangan).
create policy acpm_products_write on public.acpm_products
  for insert to authenticated with check (public.acpm_has_role());
create policy acpm_products_update on public.acpm_products
  for update to authenticated
  using (public.acpm_has_role()) with check (public.acpm_has_role());
create policy acpm_products_delete on public.acpm_products
  for delete to authenticated using (public.acpm_has_role());

create policy acpm_services_write on public.acpm_services
  for insert to authenticated with check (public.acpm_has_role());
create policy acpm_services_update on public.acpm_services
  for update to authenticated
  using (public.acpm_has_role()) with check (public.acpm_has_role());
create policy acpm_services_delete on public.acpm_services
  for delete to authenticated using (public.acpm_has_role());

revoke insert, update, delete on public.acpm_products from anon;
revoke insert, update, delete on public.acpm_services from anon;
grant select on public.acpm_products, public.acpm_services
  to anon, authenticated;
grant insert, update, delete on public.acpm_products, public.acpm_services
  to authenticated;

-- ---------- Bagian 4: pesanan ----------
create table if not exists public.acpm_orders (
  id uuid primary key default gen_random_uuid(),
  customer_name text not null,
  customer_phone text not null,
  items jsonb not null default '[]'::jsonb,
  total numeric,
  status text not null default 'baru' check (status in ('baru', 'selesai')),
  created_at timestamptz not null default now()
);
alter table public.acpm_orders enable row level security;

-- Tamu (anon) hanya INSERT, dengan batas ukuran/format anti-spam.
-- Aplikasi mengirim nama + HP (validasi HP >= 9 digit) + items
-- [{id,name,qty,price}] + total; batas di bawah jauh di atas
-- kebutuhan pesanan sah.
create policy acpm_orders_insert_anon on public.acpm_orders
  for insert to anon
  with check (
    status = 'baru'
    and length(btrim(customer_name)) between 1 and 80
    and customer_phone ~ '^\+?[0-9][0-9 ()-]{7,18}[0-9]$'
    and jsonb_typeof(items) = 'array'
    and jsonb_array_length(items) between 1 and 50
    and pg_column_size(items) <= 16384
    and (total is null or (total >= 0 and total <= 1000000000000))
  );

-- Akun berperan boleh juga INSERT (mis. input manual) tanpa batas
-- format tamu, tetap status wajar (CHECK tabel membatasi status).
create policy acpm_orders_insert_staff on public.acpm_orders
  for insert to authenticated
  with check (public.acpm_has_role());

-- Baca/ubah/hapus pesanan (nomor HP pelanggan): hanya akun berperan.
create policy acpm_orders_select on public.acpm_orders
  for select to authenticated using (public.acpm_has_role());
create policy acpm_orders_update on public.acpm_orders
  for update to authenticated
  using (public.acpm_has_role()) with check (public.acpm_has_role());
create policy acpm_orders_delete on public.acpm_orders
  for delete to authenticated using (public.acpm_has_role());

revoke select, update, delete on public.acpm_orders from anon;
grant insert on public.acpm_orders to anon;
grant select, insert, update, delete on public.acpm_orders
  to authenticated;

-- ---------- Bagian 5: tabel peran (grant eksplisit) ----------
-- Policy-nya sudah benar di acpm_roles.sql (baca peran sendiri,
-- admin kelola semua); di sini hanya grant tabel ditegaskan dan
-- anon ditutup total.
alter table public.acpm_user_roles enable row level security;
revoke all on public.acpm_user_roles from anon;
grant select, insert, update, delete on public.acpm_user_roles
  to authenticated;

-- ---------- Bagian 6: storage foto produk ----------
-- Baca publik tetap; tulis hanya akun berperan.
do $$
declare pol record;
begin
  for pol in
    select policyname from pg_policies
    where schemaname = 'storage' and tablename = 'objects'
      and policyname like 'acpm_images_%'
  loop
    execute format('drop policy %I on storage.objects', pol.policyname);
  end loop;
end $$;

create policy "acpm_images_public_read"
  on storage.objects for select
  to anon, authenticated
  using (bucket_id = 'acpm-images');

create policy "acpm_images_staff_insert"
  on storage.objects for insert
  to authenticated
  with check (bucket_id = 'acpm-images' and public.acpm_has_role());

create policy "acpm_images_staff_update"
  on storage.objects for update
  to authenticated
  using (bucket_id = 'acpm-images' and public.acpm_has_role())
  with check (bucket_id = 'acpm-images' and public.acpm_has_role());

create policy "acpm_images_staff_delete"
  on storage.objects for delete
  to authenticated
  using (bucket_id = 'acpm-images' and public.acpm_has_role());

-- ---------- Bagian 7: CEK SESUDAH ----------
select tablename, policyname, roles, cmd from pg_policies
where schemaname = 'public'
  and tablename in ('acpm_products', 'acpm_services', 'acpm_orders',
                    'acpm_user_roles')
order by tablename, policyname;

select policyname, roles, cmd from pg_policies
where schemaname = 'storage' and tablename = 'objects'
  and policyname like 'acpm_images_%'
order by policyname;

-- Sisa akun tanpa peran (harus sama seperti Bagian 0; akun-akun ini
-- sekarang tidak bisa menulis apa pun — hapus di dashboard bila asing):
select count(*) as akun_tanpa_peran
from auth.users u
left join public.acpm_user_roles r on r.user_id = u.id
where r.user_id is null;

-- ============================================================
-- TES MANUAL SETELAH TERAPKAN (dari aplikasi/dashboard):
--   1. Login pemilik di aplikasi > ubah harga/foto > harus BERHASIL.
--   2. Tab Pesanan pemilik > daftar pesanan tampil; ubah status &
--      hapus pesanan tes > harus BERHASIL.
--   3. Checkout sebagai tamu (tanpa login) > pesanan masuk tab
--      Pesanan; nama/HP/items normal tidak ditolak.
--   4. (Opsional, bukti lubang tertutup) sign-up akun baru — harus
--      GAGAL setelah "Allow new users to sign up" dimatikan; kalaupun
--      ada akun tanpa peran, PATCH harga dengan tokennya ditolak.
--
-- ROLLBACK DARURAT (membuka kembali lubang authenticated-tanpa-peran;
-- hanya bila pemilik/staf sah terkunci, lalu perbaiki baris perannya
-- dan terapkan ulang file ini): ganti public.acpm_has_role() pada
-- policy di atas menjadi true, atau jalankan ulang acpm_lockdown.sql
-- + acpm_orders.sql + acpm_storage.sql versi lama.
-- ============================================================
