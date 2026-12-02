// Relay Supabase untuk APK ACPM (Cloudflare Worker, gratis).
//
// Masalah: HP pelanggan di jaringan Indonesia kadang tidak bisa resolve
// *.supabase.co (filter DNS ISP / Trust+ Positif) — aplikasi Flutter
// memakai resolver sistem sehingga fetch Supabase gagal "server tidak
// ditemukan", padahal Chrome di HP yang sama BISA membuka Supabase
// (Chrome memakai secure DNS sendiri). Tes 2 Des 2026 23:53 WIB:
// Chrome HP membuka /rest/v1/acpm_products dan dibalas JSON Supabase
// "No API key found in request" — domainnya terjangkau dari HP.
//
// Solusi: aplikasi memanggil Worker ini (workers.dev, tidak diblokir),
// Worker meneruskan permintaan ke proyek Supabase dan mengembalikan
// hasilnya. HANYA meneruskan ke satu host proyek ini + tiga prefix
// path di bawah — bukan proxy terbuka.
//
// Deploy: Cloudflare Dashboard → Workers & Pages → Create Worker →
// nama "acpm-supabase-relay" → tempel file ini → Deploy.
// URL hasil: https://acpm-supabase-relay.<subdomain>.workers.dev
// Uji: buka <url>/rest/v1/acpm_products?select=id&limit=1 di browser —
// harus dibalas JSON Supabase {"message":"No API key found ..."}.

const UPSTREAM = 'https://ipktwifbornanhrntvlb.supabase.co';
const ALLOWED_PREFIXES = ['/rest/v1/', '/auth/v1/', '/storage/v1/'];

function corsHeaders() {
  return {
    'Access-Control-Allow-Origin': '*',
    'Access-Control-Allow-Headers':
      'apikey, Authorization, Content-Type, Prefer',
    'Access-Control-Allow-Methods':
      'GET, POST, PATCH, PUT, DELETE, OPTIONS',
    'Access-Control-Max-Age': '86400',
  };
}

function json(obj, status) {
  return new Response(JSON.stringify(obj), {
    status,
    headers: { 'Content-Type': 'application/json', ...corsHeaders() },
  });
}

export default {
  async fetch(request) {
    const url = new URL(request.url);

    if (request.method === 'OPTIONS') {
      return new Response(null, { status: 204, headers: corsHeaders() });
    }

    if (!ALLOWED_PREFIXES.some((p) => url.pathname.startsWith(p))) {
      return json({ message: 'Not found' }, 404);
    }

    const upstream = new URL(UPSTREAM + url.pathname + url.search);
    const headers = new Headers(request.headers);
    const init = {
      method: request.method,
      headers,
      body: ['GET', 'HEAD'].includes(request.method)
        ? undefined
        : await request.arrayBuffer(),
      redirect: 'manual',
    };

    let res;
    try {
      res = await fetch(upstream, init);
    } catch (e) {
      return json(
        { message: 'Upstream tidak terjangkau', detail: String(e) },
        502,
      );
    }

    const out = new Headers(res.headers);
    out.set('Access-Control-Allow-Origin', '*');
    out.set(
      'Access-Control-Allow-Headers',
      'apikey, Authorization, Content-Type, Prefer',
    );
    out.set(
      'Access-Control-Allow-Methods',
      'GET, POST, PATCH, PUT, DELETE, OPTIONS',
    );
    return new Response(res.body, { status: res.status, headers: out });
  },
};
