// Login pemilik Supabase (Auth) + upload foto produk ke Storage.
// Dipakai admin agar foto produk terlihat SEMUA pelanggan, bukan cuma
// di HP ini. Alurnya: login pemilik (email + password akun Auth yang
// dibuat di dashboard) -> pilih foto galeri -> upload ke bucket
// `acpm-images` (upsert) -> image_url produk diupdate lewat PostgREST
// (policy `acpm_products_write` sudah mengizinkan role `authenticated`).
//
// Token login disimpan terenkripsi (flutter_secure_storage), BUKAN di
// SharedPreferences biasa. Service role key TIDAK PERNAH dipakai di
// aplikasi — upload memakai token login pemilik (role authenticated),
// jadi tamu/pelanggan tetap tidak bisa mengunggah apa pun.
//
// Sejak v1.0.0+14 semua panggilan di sini lewat relay Cloudflare Worker
// dulu (supabaseRelayUrl), lalu langsung bila relay tidak terjangkau —
// HP di jaringan Indonesia sering tidak bisa resolve *.supabase.co.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

import '../data/products.dart';
import 'acpm_supabase.dart';

const String ownerStorageBucket = 'acpm-images';

class OwnerAuthError implements Exception {
  OwnerAuthError(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Penyimpanan token pemilik. Implementasi produksi memakai
/// flutter_secure_storage (terenkripsi); test memakai versi memori.
abstract class OwnerTokenStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

class SecureOwnerTokenStore implements OwnerTokenStore {
  SecureOwnerTokenStore([FlutterSecureStorage? storage])
    : _storage = storage ?? const FlutterSecureStorage();
  final FlutterSecureStorage _storage;
  @override
  Future<String?> read(String key) => _storage.read(key: key);
  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value);
  @override
  Future<void> delete(String key) => _storage.delete(key: key);
}

class MemoryOwnerTokenStore implements OwnerTokenStore {
  final Map<String, String> _map = {};
  @override
  Future<String?> read(String key) async => _map[key];
  @override
  Future<void> write(String key, String value) async {
    _map[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    _map.remove(key);
  }
}

class SupabaseOwnerService {
  SupabaseOwnerService({http.Client? client, OwnerTokenStore? store})
    : _client = client ?? http.Client(),
      _store = store ?? SecureOwnerTokenStore();

  final http.Client _client;
  final OwnerTokenStore _store;

  static const _kAccessToken = 'acpm_owner_access_token';
  static const _kRefreshToken = 'acpm_owner_refresh_token';
  static const _kExpiry = 'acpm_owner_token_expiry';
  static const _kEmail = 'acpm_owner_email';

  Map<String, String> get _jsonHeaders => {
    'apikey': supabaseAnonKey,
    'Content-Type': 'application/json',
  };

  /// Error terakhir dari percobaan lewat relay (null = relay berhasil
  /// atau belum dicoba). Pemanggil membacanya bila jalur langsung juga
  /// gagal, supaya detail diagnosis menampilkan KEDUA jalur — sebelumnya
  /// hanya error terakhir (jalur langsung) yang terlihat, padahal
  /// penyebab aslinya bisa ada di relay.
  String? lastRelayError;

  /// Kirim satu permintaan lewat relay dulu; bila relay tidak terjangkau
  /// di level soket/DNS, coba langsung ke Supabase. Timeout tetap
  /// dihitung per percobaan oleh pemanggil. Timeout (koneksi lambat)
  /// TIDAK dicoba ulang — langsung dilempar.
  ///
  /// Celah yang ditutup v1.0.0+17: pesan ClientException di Dart/Android
  /// tidak selalu berbunyi 'Failed host lookup' — putus di tengah jalan
  /// pun terbungkus ClientException. Jadi SEMUA ClientException dari
  /// relay langsung coba jalur langsung, bukan hanya yang pesannya cocok.
  Future<http.Response> _sendWithFallback(
    Future<http.Response> Function(String base) request,
  ) async {
    lastRelayError = null;
    try {
      return await request(supabaseRelayUrl);
    } on SocketException catch (e) {
      lastRelayError = 'Relay gagal: $e';
      return await request(supabaseUrl);
    } on http.ClientException catch (e) {
      lastRelayError = 'Relay gagal: $e';
      return await request(supabaseUrl);
    }
  }

  /// Email pemilik yang tersimpan (null = belum pernah login).
  Future<String?> storedEmail() => _store.read(_kEmail);

  /// Apakah ada sesi pemilik yang tersimpan (belum tentu masih berlaku).
  Future<bool> get hasSession async =>
      await _store.read(_kRefreshToken) != null;

  Future<void> signIn(String email, String password) async {
    final res = await _sendWithFallback(
      (base) => _client
          .post(
            Uri.parse('$base/auth/v1/token?grant_type=password'),
            headers: _jsonHeaders,
            body: jsonEncode({'email': email.trim(), 'password': password}),
          )
          // 60 detik sejak v1.0.0+17: relay terukur lambat + tidak stabil
          // (GET 10–48 detik, POST 7–24 detik dari VM) — 30 detik terlalu
          // mepet untuk jaringan lambat.
          .timeout(const Duration(seconds: 60)),
    );
    if (res.statusCode != 200) {
      throw OwnerAuthError(_authErrorMessage(res));
    }
    final body = jsonDecode(res.body) as Map<String, dynamic>;
    await _saveSession(body, email.trim());
  }

  Future<void> signOut() async {
    final token = await _store.read(_kAccessToken);
    if (token != null) {
      try {
        await _sendWithFallback(
          (base) => _client
              .post(
                Uri.parse('$base/auth/v1/logout'),
                headers: {..._jsonHeaders, 'Authorization': 'Bearer $token'},
              )
              .timeout(const Duration(seconds: 10)),
        );
      } catch (_) {}
    }
    await _store.delete(_kAccessToken);
    await _store.delete(_kRefreshToken);
    await _store.delete(_kExpiry);
    await _store.delete(_kEmail);
  }

  /// Token akses yang masih berlaku; refresh otomatis bila kedaluwarsa.
  Future<String> validAccessToken() async {
    final expiryRaw = await _store.read(_kExpiry);
    final token = await _store.read(_kAccessToken);
    final expiry = int.tryParse(expiryRaw ?? '');
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    if (token != null && expiry != null && expiry - now > 60) return token;
    final refreshToken = await _store.read(_kRefreshToken);
    if (refreshToken == null || refreshToken.isEmpty) {
      throw OwnerAuthError('Belum login sebagai pemilik — silakan login dulu.');
    }
    final res = await _sendWithFallback(
      (base) => _client
          .post(
            Uri.parse('$base/auth/v1/token?grant_type=refresh_token'),
            headers: _jsonHeaders,
            body: jsonEncode({'refresh_token': refreshToken}),
          )
          .timeout(const Duration(seconds: 60)),
    );
    if (res.statusCode != 200) {
      await signOut();
      throw OwnerAuthError('Sesi pemilik kedaluwarsa — silakan login lagi.');
    }
    final body = jsonDecode(res.body) as Map<String, dynamic>;
    final email = await _store.read(_kEmail) ?? '';
    await _saveSession(body, email);
    return body['access_token'] as String;
  }

  /// Upload foto produk ke Storage (upsert) lalu update image_url produk.
  /// Mengembalikan URL publik foto. File diambil dari galeri oleh pemanggil.
  Future<String> uploadProductImage(String productId, File file) async {
    final token = await validAccessToken();
    final ext = _extensionOf(file.path);
    final objectPath = 'products/$productId.$ext';
    final bytes = await file.readAsBytes();
    final res = await _sendWithFallback(
      (base) => _client
          .post(
            Uri.parse('$base/storage/v1/object/$ownerStorageBucket/$objectPath'),
            headers: {
              'apikey': supabaseAnonKey,
              'Authorization': 'Bearer $token',
              'Content-Type': _mimeOf(ext),
              'x-upsert': 'true',
            },
            body: bytes,
          )
          .timeout(const Duration(seconds: 60)),
    );
    if (res.statusCode != 200 && res.statusCode != 201) {
      throw OwnerAuthError(_storageErrorMessage(res));
    }
    // URL publik lewat relay juga — HP pelanggan sering tidak bisa resolve
    // *.supabase.co, jadi gambar yang diunggah pun harus lewat relay
    // supaya tampil di aplikasi.
    final publicUrl =
        '$supabaseRelayUrl/storage/v1/object/public/$ownerStorageBucket/$objectPath';
    final ok = await _updateImageUrl(token, productId, publicUrl);
    if (!ok) {
      throw OwnerAuthError(
        'Foto terunggah, tapi gagal menyimpan tautannya ke produk. Coba lagi.',
      );
    }
    return publicUrl;
  }

  Future<bool> _updateImageUrl(
    String token,
    String productId,
    String url,
  ) async {
    return _patchProduct(token, productId, {'image_url': url});
  }

  /// Ubah harga produk di Supabase (PATCH sebagai pemilik).
  /// Mengembalikan false bila gagal — pemanggil tetap menyimpan harga
  /// secara lokal di HP admin.
  Future<bool> updateProductPrice(String productId, double? price) async {
    try {
      final token = await validAccessToken();
      final ok = await _patchProduct(token, productId, {'price': price});
      return ok;
    } on OwnerAuthError {
      return false;
    } catch (_) {
      return false;
    }
  }

  /// Ubah image_url produk di Supabase (PATCH sebagai pemilik).
  /// Dipakai untuk URL yang ditempel (bukan upload file — itu jalurnya
  /// uploadProductImage). Mengembalikan false bila gagal.
  Future<bool> updateProductImageUrl(String productId, String url) async {
    try {
      final token = await validAccessToken();
      final ok = await _patchProduct(token, productId, {'image_url': url});
      return ok;
    } on OwnerAuthError {
      return false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> _patchProduct(
    String token,
    String productId,
    Map<String, dynamic> body,
  ) async {
    try {
      final res = await _sendWithFallback(
        (base) => _client
            .patch(
              Uri.parse('$base/rest/v1/acpm_products?id=eq.$productId'),
              headers: {
                'apikey': supabaseAnonKey,
                'Authorization': 'Bearer $token',
                'Content-Type': 'application/json',
                'Prefer': 'return=minimal',
              },
              body: jsonEncode(body),
            )
            .timeout(const Duration(seconds: 60)),
      );
      return res.statusCode == 200 || res.statusCode == 204;
    } catch (_) {
      return false;
    }
  }

  Future<void> _saveSession(Map<String, dynamic> body, String email) async {
    final access = body['access_token'] as String?;
    final refresh = body['refresh_token'] as String?;
    final expiresIn = (body['expires_in'] as num?)?.toInt() ?? 3600;
    if (access == null || refresh == null) {
      throw OwnerAuthError('Login gagal — respons server tidak lengkap.');
    }
    final expiry = DateTime.now().millisecondsSinceEpoch ~/ 1000 + expiresIn;
    await _store.write(_kAccessToken, access);
    await _store.write(_kRefreshToken, refresh);
    await _store.write(_kExpiry, expiry.toString());
    await _store.write(_kEmail, email);
  }

  String _authErrorMessage(http.Response res) {
    try {
      final body = jsonDecode(res.body) as Map<String, dynamic>;
      final msg =
          (body['msg'] as String?) ?? (body['message'] as String?) ?? '';
      if (msg.toLowerCase().contains('invalid login')) {
        return 'Email atau password pemilik salah.';
      }
      if (msg.isNotEmpty) return msg;
    } catch (_) {}
    if (res.statusCode == 400) return 'Email atau password pemilik salah.';
    if (res.statusCode == 422) {
      return 'Email pemilik belum terdaftar / belum dikonfirmasi.';
    }
    return 'Login gagal (HTTP ${res.statusCode}) — periksa koneksi.';
  }

  String _storageErrorMessage(http.Response res) {
    if (res.statusCode == 401 || res.statusCode == 403) {
      return 'Upload ditolak — login pemilik tidak berlaku atau bucket belum dibuat. Jalankan SQL bucket dulu.';
    }
    if (res.statusCode == 404) {
      return 'Bucket acpm-images belum ada — jalankan SQL bucket di Supabase dulu.';
    }
    try {
      final body = jsonDecode(res.body) as Map<String, dynamic>;
      final msg = (body['message'] as String?) ?? '';
      if (msg.isNotEmpty) return 'Upload gagal: $msg';
    } catch (_) {}
    return 'Upload gagal (HTTP ${res.statusCode}) — periksa koneksi.';
  }

  static String _extensionOf(String path) {
    final ext = path.split('.').last.toLowerCase();
    return ['jpg', 'jpeg', 'png', 'webp'].contains(ext) ? ext : 'jpg';
  }

  static String _mimeOf(String ext) => switch (ext) {
    'png' => 'image/png',
    'webp' => 'image/webp',
    _ => 'image/jpeg',
  };
}
