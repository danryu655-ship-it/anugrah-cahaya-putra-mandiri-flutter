// Muat katalog dari Supabase (PostgREST) bila SUPABASE_URL + ANON KEY terisi.
// Bila kosong / gagal / offline, kembalikan null dan aplikasi memakai data
// lokal di lib/data/products.dart (offline-first). Supabase pernah tidak
// bisa di-resolve DNS-nya di HP user, jadi fallback lokal ini wajib ada.
//
// v1.0.0+12: ambil katalog menunggu 30 detik (bukan 10) — koneksi HP user
// pernah hanya 5,86 KB/s sehingga 10 detik tidak cukup — dan kegagalan
// dibedakan jenisnya lewat RemoteFetchFailure, supaya tombol Sinkron bisa
// memberitahu apakah masalahnya koneksi lambat atau server diblokir.
//
// v1.0.0+17: batas tunggu naik 30 -> 60 detik — relay terukur lambat +
// tidak stabil (GET produk 10–48 detik, POST login 7–24 detik dari VM),
// jadi 30 detik terlalu mepet untuk jaringan lambat.
//
// v1.0.0+13: semua panggilan Supabase lewat relay Cloudflare Worker
// dulu (https://acpm-supabase-relay.danryu655.workers.dev) — HP di jaringan
// Indonesia sering tidak bisa resolve *.supabase.co (filter DNS ISP),
// padahal Chrome di HP yang sama bisa (secure DNS). Bila relay tidak
// terjangkau, coba langsung ke Supabase sebagai cadangan.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../data/orders.dart';
import '../data/products.dart';

/// Alamat relay Supabase (Cloudflare Worker gratis, akun danryu655).
/// Dipakai sebagai jalur utama; jalur langsung ke Supabase jadi cadangan.
const supabaseRelayUrl =
    'https://acpm-supabase-relay.danryu655.workers.dev';

/// Batas tunggu satu permintaan ke Supabase (60 detik sejak v1.0.0+17 —
/// relay terukur lambat + tidak stabil: GET 10–48 detik dari VM).
const remoteTimeout = Duration(seconds: 60);

/// Jenis kegagalan saat mengambil katalog dari Supabase.
enum RemoteFailureKind {
  /// DNS tidak bisa resolve / tidak ada rute ke server (kemungkinan
  /// diblokir jaringan yang dipakai HP saat itu).
  unreachable,

  /// Server bisa dijangkau tapi respons tidak datang dalam batas waktu
  /// (koneksi lambat).
  slow,

  /// Server menjawab tapi bukan data yang diharapkan (status != 200 /
  /// JSON rusak / daftar kosong).
  badResponse,
}

/// Kegagalan bermakna dari fetchRemoteProducts / fetchRemoteServices.
/// Pemanggil diam-diam (_loadRemote) memperlakukannya seperti null;
/// pemanggil yang melapor (_syncNow) memetakan jenisnya ke pesan
/// lewat remoteFailureMessage.
class RemoteFetchFailure implements Exception {
  final RemoteFailureKind kind;
  const RemoteFetchFailure(this.kind);
}

/// Pesan gagal sinkron untuk jenis kegagalan tertentu (null = tidak
/// diketahui / tidak terkonfigurasi). Semua pesan diawali frasa yang sama
/// supaya pengujian offline tetap bisa mengenali pesan gagal ini.
String remoteFailureMessage(RemoteFailureKind? kind) {
  switch (kind) {
    case RemoteFailureKind.slow:
      return 'Gagal terhubung ke Supabase — koneksi terlalu lambat (menunggu 60 detik tapi data belum datang). Katalog tidak diperbarui. Coba di WiFi atau saat sinyal lebih kencang, lalu tekan Sinkron lagi.';
    case RemoteFailureKind.unreachable:
      return 'Gagal terhubung ke Supabase — server tidak ditemukan, kemungkinan diblokir jaringan ini. Coba WiFi lain / hotspot, atau ubah DNS HP ke 1.1.1.1, lalu tekan Sinkron lagi.';
    case RemoteFailureKind.badResponse:
      return 'Gagal terhubung ke Supabase — server menjawab tapi datanya tidak bisa dibaca. Katalog tidak diperbarui — coba tekan Sinkron lagi.';
    case null:
      return 'Gagal terhubung ke Supabase — katalog tidak diperbarui. Periksa internet HP ini (coba data seluler atau hotspot), lalu tekan Sinkron lagi.';
  }
}

/// Petakan exception jaringan ke jenis kegagalan sinkron.
RemoteFetchFailure _classifyFailure(Object error) {
  if (error is TimeoutException) {
    return const RemoteFetchFailure(RemoteFailureKind.slow);
  }
  if (error is SocketException) {
    return const RemoteFetchFailure(RemoteFailureKind.unreachable);
  }
  if (error is http.ClientException) {
    final msg = error.message.toLowerCase();
    if (msg.contains('failed host lookup') ||
        msg.contains('connection') ||
        msg.contains('socket')) {
      return const RemoteFetchFailure(RemoteFailureKind.unreachable);
    }
  }
  return const RemoteFetchFailure(RemoteFailureKind.badResponse);
}

bool get supabaseConfigured =>
    supabaseUrl.isNotEmpty && supabaseAnonKey.isNotEmpty;

Map<String, String> get _headers => {
  'apikey': supabaseAnonKey,
  'Authorization': 'Bearer $supabaseAnonKey',
  'Accept': 'application/json',
};

/// Satu permintaan HTTP (GET/POST/PATCH/DELETE) ke Supabase lewat relay
/// dulu, lalu langsung bila relay tidak terjangkau. Mengembalikan respons
/// apa pun statusnya (pemanggil yang menilai status); melempar
/// RemoteFetchFailure bila kedua jalur gagal. Jalur kedua hanya dicoba
/// bila jalur pertama gagal "tidak terjangkau" (gagal DNS yang cepat) —
/// bila lambat, jangan buang 60 detik lagi. `headers` menimpa header
/// baku (mis. Authorization token pemilik).
Future<http.Response> _requestRemote(
  String method,
  String path, {
  Map<String, String>? headers,
  Object? body,
}) async {
  final attempts = <String>[
    '$supabaseRelayUrl$path',
    '$supabaseUrl$path',
  ];
  RemoteFetchFailure? lastFailure;
  for (var i = 0; i < attempts.length; i++) {
    try {
      final req = http.Request(method, Uri.parse(attempts[i]))
        ..headers.addAll(_headers)
        ..headers.addAll(headers ?? {});
      if (body != null) {
        req.body = body is String ? body : jsonEncode(body);
        req.headers['Content-Type'] = 'application/json';
      }
      final streamed = await req.send().timeout(remoteTimeout);
      return await http.Response.fromStream(streamed);
    } catch (e) {
      lastFailure = _classifyFailure(e);
      if (lastFailure.kind != RemoteFailureKind.unreachable) break;
    }
  }
  throw lastFailure!;
}

/// GET satu path Supabase (lihat _requestRemote).
Future<http.Response> _getRemote(String path) =>
    _requestRemote('GET', path);

/// PATCH satu path Supabase lewat relay dulu, lalu langsung bila relay
/// tidak terjangkau. Mengembalikan true bila server menjawab 200/204.
Future<bool> _patchRemote(String path, Map<String, dynamic> body) async {
  try {
    final res = await _requestRemote(
      'PATCH',
      path,
      headers: {'Prefer': 'return=minimal'},
      body: body,
    );
    return res.statusCode == 200 || res.statusCode == 204;
  } on RemoteFetchFailure {
    return false;
  }
}

Future<List<Product>?> fetchRemoteProducts() async {
  if (!supabaseConfigured) return null;
  try {
    final res = await _getRemote(
      '/rest/v1/acpm_products?select=*&order=sort_order',
    );
    if (res.statusCode != 200) {
      throw const RemoteFetchFailure(RemoteFailureKind.badResponse);
    }
    final list = jsonDecode(res.body) as List;
    final items = list
        .map((e) => Product.fromJson(e as Map<String, dynamic>))
        .where((p) => p.id.isNotEmpty && p.name.isNotEmpty)
        .toList();
    return items.isEmpty ? null : items;
  } on RemoteFetchFailure {
    rethrow;
  } catch (e) {
    throw _classifyFailure(e);
  }
}

/// Kirim perubahan harga admin ke Supabase (PATCH).
/// Hanya dipanggil dari Mode Admin. Mengembalikan false bila gagal —
/// pemanggil tetap menyimpan harga secara lokal di HP admin.
/// CATATAN: policy tulis di SQL hanya untuk role `authenticated`, sedangkan
/// aplikasi saat ini memakai anon key saja, jadi PATCH ini akan ditolak
/// (403) sampai login admin Supabase Auth ditambahkan. Sampai saat itu,
/// harga Supabase diubah lewat dashboard; harga lokal admin tetap berlaku
/// di HP admin itu sendiri.
Future<bool> updateRemotePrice(String productId, double? price) async {
  if (!supabaseConfigured) return false;
  return _patchRemote(
    '/rest/v1/acpm_products?id=eq.$productId',
    {'price': price},
  );
}

/// Kirim perubahan gambar admin ke Supabase (PATCH image_url).
/// Hanya dipanggil dari Mode Admin dan hanya untuk URL (bukan aset lokal).
/// Batasan yang sama dengan updateRemotePrice: policy tulis hanya untuk
/// role `authenticated`, jadi dengan anon key saja PATCH ini ditolak (403)
/// sampai login admin Supabase Auth ditambahkan.
Future<bool> updateRemoteImage(String productId, String imageUrl) async {
  if (!supabaseConfigured) return false;
  return _patchRemote(
    '/rest/v1/acpm_products?id=eq.$productId',
    {'image_url': imageUrl},
  );
}

Future<List<ServiceItem>?> fetchRemoteServices() async {
  if (!supabaseConfigured) return null;
  try {
    final res = await _getRemote(
      '/rest/v1/acpm_services?select=*&order=sort_order',
    );
    if (res.statusCode != 200) {
      throw const RemoteFetchFailure(RemoteFailureKind.badResponse);
    }
    final list = jsonDecode(res.body) as List;
    final items = list
        .map((e) => ServiceItem.fromJson(e as Map<String, dynamic>))
        .where((s) => s.id.isNotEmpty && s.name.isNotEmpty)
        .toList();
    return items.isEmpty ? null : items;
  } on RemoteFetchFailure {
    rethrow;
  } catch (e) {
    throw _classifyFailure(e);
  }
}

// ---------------- PESANAN TAMU ----------------
// Tabel acpm_orders (lihat supabase/acpm_orders.sql). INSERT boleh anon
// (tamu memesan tanpa login); SELECT/UPDATE/DELETE hanya pemilik
// (authenticated) — nomor HP pelanggan tidak boleh bisa dibaca publik.

/// Simpan pesanan tamu ke Supabase (INSERT anon). Mengembalikan false bila
/// gagal — pemanggil tetap mengirim pesanan via WhatsApp, jadi pesanan
/// tidak hilang; hanya tidak tercatat di tab Pesanan admin.
Future<bool> submitOrder(CustomerOrder order) async {
  if (!supabaseConfigured) return false;
  try {
    final res = await _requestRemote(
      'POST',
      '/rest/v1/acpm_orders',
      headers: {'Prefer': 'return=minimal'},
      body: order.toInsertJson(),
    );
    return res.statusCode == 201 ||
        res.statusCode == 200 ||
        res.statusCode == 204;
  } on RemoteFetchFailure {
    return false;
  }
}

/// Ambil semua pesanan (terbaru dulu). Hanya untuk pemilik — wajib token
/// login pemilik. Melempar RemoteFetchFailure bila gagal.
Future<List<CustomerOrder>> fetchOrders(String ownerToken) async {
  final res = await _requestRemote(
    'GET',
    '/rest/v1/acpm_orders?select=*&order=created_at.desc',
    headers: {'Authorization': 'Bearer $ownerToken'},
  );
  if (res.statusCode != 200) {
    throw const RemoteFetchFailure(RemoteFailureKind.badResponse);
  }
  final list = jsonDecode(res.body) as List;
  return list
      .map((e) => CustomerOrder.fromJson(e as Map<String, dynamic>))
      .toList();
}

/// Ubah status pesanan ('baru'/'selesai'). Hanya untuk pemilik.
Future<bool> setOrderStatus(
  String orderId,
  String status,
  String ownerToken,
) async {
  try {
    final res = await _requestRemote(
      'PATCH',
      '/rest/v1/acpm_orders?id=eq.$orderId',
      headers: {
        'Authorization': 'Bearer $ownerToken',
        'Prefer': 'return=minimal',
      },
      body: {'status': status},
    );
    return res.statusCode == 200 || res.statusCode == 204;
  } on RemoteFetchFailure {
    return false;
  }
}

/// Hapus pesanan. Hanya untuk pemilik.
Future<bool> deleteOrder(String orderId, String ownerToken) async {
  try {
    final res = await _requestRemote(
      'DELETE',
      '/rest/v1/acpm_orders?id=eq.$orderId',
      headers: {'Authorization': 'Bearer $ownerToken'},
    );
    return res.statusCode == 200 || res.statusCode == 204;
  } on RemoteFetchFailure {
    return false;
  }
}
