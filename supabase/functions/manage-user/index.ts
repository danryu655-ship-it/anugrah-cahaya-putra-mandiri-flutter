// Edge Function: manage-user — kelola pengguna dashboard ACPM.
// Hanya Admin yang boleh memanggil, KECUALI aksi resolve_username yang
// dipakai layar login (sebelum login) untuk mengubah username jadi email.
// Dipakai oleh dashboard GitHub Pages.
// Env otomatis Supabase: SUPABASE_URL, SUPABASE_ANON_KEY, SUPABASE_SERVICE_ROLE_KEY.
import { createClient } from 'https://esm.sh/@supabase/supabase-js@2.45.4';

const corsHeaders = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
};

function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, 'Content-Type': 'application/json' },
  });
}

function validUsername(u: string) {
  return /^[a-z0-9._-]{3,20}$/.test(u);
}

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: corsHeaders });
  if (req.method !== 'POST') return json({ ok: false, error: 'Metode tidak didukung.' }, 405);

  try {
    const url = Deno.env.get('SUPABASE_URL') ?? '';
    const anonKey = Deno.env.get('SUPABASE_ANON_KEY') ?? '';
    const serviceKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') ?? '';
    const admin = createClient(url, serviceKey, {
      auth: { persistSession: false, autoRefreshToken: false },
    });

    const body = await req.json().catch(() => ({}));
    const action = String(body.action ?? '');

    // Publik (tanpa login): ubah username jadi email untuk layar login.
    if (action === 'resolve_username') {
      const username = String(body.username ?? '').trim().toLowerCase();
      if (!username) return json({ ok: false, error: 'Username kosong.' }, 400);
      const { data: row } = await admin
        .from('acpm_user_roles')
        .select('user_id')
        .eq('username', username)
        .maybeSingle();
      if (!row) return json({ ok: false, error: 'Username tidak ditemukan.' }, 404);
      const { data: userData, error } = await admin.auth.admin.getUserById(row.user_id);
      if (error || !userData?.user?.email) {
        return json({ ok: false, error: 'Akun tidak ditemukan.' }, 404);
      }
      return json({ ok: true, email: userData.user.email });
    }

    // Semua aksi lain butuh login + peran admin.
    const token = (req.headers.get('Authorization') ?? '').replace(/^Bearer\s+/i, '');
    if (!token) return json({ ok: false, error: 'Belum login.' }, 401);

    const callerClient = createClient(url, anonKey, {
      global: { headers: { Authorization: `Bearer ${token}` } },
      auth: { persistSession: false, autoRefreshToken: false },
    });
    const { data: { user }, error: userErr } = await callerClient.auth.getUser();
    if (userErr || !user) return json({ ok: false, error: 'Sesi tidak valid, silakan login ulang.' }, 401);

    const { data: roleRow } = await admin
      .from('acpm_user_roles')
      .select('role')
      .eq('user_id', user.id)
      .maybeSingle();
    if (roleRow?.role !== 'admin') {
      return json({ ok: false, error: 'Hanya admin yang boleh mengelola pengguna.' }, 403);
    }

    if (action === 'list') {
      const { data: usersData, error } = await admin.auth.admin.listUsers({ page: 1, perPage: 100 });
      if (error) return json({ ok: false, error: error.message }, 400);
      const { data: roles } = await admin
        .from('acpm_user_roles')
        .select('user_id, role, display_name, username, created_at');
      const roleMap = new Map((roles ?? []).map((r: any) => [r.user_id, r]));
      const users = (usersData.users ?? []).map((u: any) => ({
        id: u.id,
        email: u.email,
        created_at: u.created_at,
        last_sign_in_at: u.last_sign_in_at,
        role: (roleMap.get(u.id) as any)?.role ?? null,
        display_name: (roleMap.get(u.id) as any)?.display_name ?? '',
        username: (roleMap.get(u.id) as any)?.username ?? '',
      }));
      return json({ ok: true, users });
    }

    if (action === 'invite') {
      const email = String(body.email ?? '').trim().toLowerCase();
      const displayName = String(body.display_name ?? '').trim();
      const username = String(body.username ?? '').trim().toLowerCase();
      if (!email || !email.includes('@')) return json({ ok: false, error: 'Email tidak valid.' }, 400);
      if (!username || !validUsername(username)) {
        return json({ ok: false, error: 'Username tidak valid (huruf kecil/angka/titik/underscore/strip, 3-20 karakter).' }, 400);
      }
      const { data: taken } = await admin
        .from('acpm_user_roles')
        .select('user_id')
        .eq('username', username)
        .maybeSingle();
      if (taken) return json({ ok: false, error: 'Username sudah dipakai.' }, 400);
      const { data, error } = await admin.auth.admin.inviteUserByEmail(email, {
        data: { display_name: displayName },
      });
      if (error) return json({ ok: false, error: error.message }, 400);
      const newId = (data as any)?.user?.id;
      if (!newId) return json({ ok: false, error: 'Undangan terkirim, tapi ID pengguna tidak kembali.' }, 500);
      const { error: roleErr } = await admin
        .from('acpm_user_roles')
        .upsert({ user_id: newId, role: 'user', display_name: displayName, username });
      if (roleErr) {
        return json({
          ok: true,
          warning: 'Undangan terkirim, tapi peran/username belum tersimpan — aktifkan manual dari menu Pengguna.',
          user_id: newId,
        });
      }
      return json({ ok: true, message: 'Undangan terkirim ke ' + email + '.', user_id: newId });
    }

    if (action === 'activate') {
      const userId = String(body.user_id ?? '');
      const displayName = String(body.display_name ?? '').trim();
      if (!userId) return json({ ok: false, error: 'ID pengguna kosong.' }, 400);
      const { error } = await admin
        .from('acpm_user_roles')
        .upsert({ user_id: userId, role: 'user', display_name: displayName });
      if (error) return json({ ok: false, error: error.message }, 400);
      return json({ ok: true, message: 'Pengguna diaktifkan sebagai User.' });
    }

    if (action === 'set_username') {
      const userId = String(body.user_id ?? '');
      const username = String(body.username ?? '').trim().toLowerCase();
      if (!userId) return json({ ok: false, error: 'ID pengguna kosong.' }, 400);
      if (!username || !validUsername(username)) {
        return json({ ok: false, error: 'Username tidak valid (huruf kecil/angka/titik/underscore/strip, 3-20 karakter).' }, 400);
      }
      const { data: taken } = await admin
        .from('acpm_user_roles')
        .select('user_id')
        .eq('username', username)
        .maybeSingle();
      if (taken && taken.user_id !== userId) {
        return json({ ok: false, error: 'Username sudah dipakai.' }, 400);
      }
      const { error } = await admin
        .from('acpm_user_roles')
        .update({ username })
        .eq('user_id', userId);
      if (error) return json({ ok: false, error: error.message }, 400);
      return json({ ok: true, message: 'Username diubah menjadi ' + username + '.' });
    }

    if (action === 'set_role') {
      const userId = String(body.user_id ?? '');
      const role = String(body.role ?? '');
      if (!userId || (role !== 'admin' && role !== 'user')) {
        return json({ ok: false, error: 'Data peran tidak valid.' }, 400);
      }
      if (userId === user.id && role !== 'admin') {
        return json({ ok: false, error: 'Admin tidak bisa menurunkan perannya sendiri.' }, 400);
      }
      if (role === 'user') {
        const { count } = await admin
          .from('acpm_user_roles')
          .select('user_id', { count: 'exact', head: true })
          .eq('role', 'admin');
        const { data: target } = await admin
          .from('acpm_user_roles')
          .select('role')
          .eq('user_id', userId)
          .maybeSingle();
        if (target?.role === 'admin' && (count ?? 0) <= 1) {
          return json({ ok: false, error: 'Tidak bisa — ini admin terakhir.' }, 400);
        }
      }
      const { error } = await admin
        .from('acpm_user_roles')
        .upsert({ user_id: userId, role });
      if (error) return json({ ok: false, error: error.message }, 400);
      return json({ ok: true, message: 'Peran diubah menjadi ' + (role === 'admin' ? 'Admin' : 'User') + '.' });
    }

    if (action === 'delete') {
      const userId = String(body.user_id ?? '');
      if (!userId) return json({ ok: false, error: 'ID pengguna kosong.' }, 400);
      if (userId === user.id) {
        return json({ ok: false, error: 'Admin tidak bisa menghapus akunnya sendiri.' }, 400);
      }
      const { data: target } = await admin
        .from('acpm_user_roles')
        .select('role')
        .eq('user_id', userId)
        .maybeSingle();
      if (target?.role === 'admin') {
        const { count } = await admin
          .from('acpm_user_roles')
          .select('user_id', { count: 'exact', head: true })
          .eq('role', 'admin');
        if ((count ?? 0) <= 1) {
          return json({ ok: false, error: 'Tidak bisa — ini admin terakhir.' }, 400);
        }
      }
      const { error } = await admin.auth.admin.deleteUser(userId);
      if (error) return json({ ok: false, error: error.message }, 400);
      return json({ ok: true, message: 'Pengguna dihapus.' });
    }

    if (action === 'reset_password') {
      const email = String(body.email ?? '').trim().toLowerCase();
      if (!email || !email.includes('@')) return json({ ok: false, error: 'Email tidak valid.' }, 400);
      const { data, error } = await admin.auth.admin.generateLink({ type: 'recovery', email });
      if (error) return json({ ok: false, error: error.message }, 400);
      const actionLink = (data as any)?.properties?.action_link ?? '';
      return json({ ok: true, action_link: actionLink, message: 'Salin link ini dan kirim ke pengguna.' });
    }

    return json({ ok: false, error: 'Aksi tidak dikenal.' }, 400);
  } catch (e) {
    return json({ ok: false, error: e instanceof Error ? e.message : 'Terjadi kesalahan.' }, 500);
  }
});
