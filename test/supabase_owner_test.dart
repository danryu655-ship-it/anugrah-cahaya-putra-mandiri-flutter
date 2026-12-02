// Pengujian login pemilik + upload Storage dengan HTTP palsu.
// TIDAK menyentuh Supabase asli: semua respons datang dari MockClient,
// token disimpan di MemoryOwnerTokenStore.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:anugrah_cahaya/services/acpm_supabase.dart';
import 'package:anugrah_cahaya/services/supabase_owner.dart';

MockClient _mockClient({
  required Map<String, dynamic> tokenBody,
  int tokenStatus = 200,
  int storageStatus = 200,
  int patchStatus = 204,
}) {
  return MockClient((http.Request req) async {
    final url = req.url.toString();
    if (url.contains('/auth/v1/token?grant_type=password')) {
      return http.Response(
        jsonEncode(tokenBody),
        tokenStatus,
        headers: {'content-type': 'application/json'},
      );
    }
    if (url.contains('/auth/v1/token?grant_type=refresh_token')) {
      return http.Response(
        jsonEncode({
          'access_token': 'new-access',
          'refresh_token': 'new-refresh',
          'expires_in': 3600,
        }),
        200,
        headers: {'content-type': 'application/json'},
      );
    }
    if (url.contains('/storage/v1/object/acpm-images/')) {
      if (storageStatus == 404) {
        return http.Response(
          jsonEncode({'message': 'Bucket not found'}),
          404,
          headers: {'content-type': 'application/json'},
        );
      }
      return http.Response(
        '{}',
        storageStatus,
        headers: {'content-type': 'application/json'},
      );
    }
    if (url.contains('/rest/v1/acpm_products')) {
      return http.Response('', patchStatus);
    }
    return http.Response('not found', 404);
  });
}

const _tokenBody = {
  'access_token': 'access-123',
  'refresh_token': 'refresh-123',
  'expires_in': 3600,
  'user': {'email': 'danryu655@gmail.com'},
};

void main() {
  test('signIn sukses menyimpan token + email', () async {
    final store = MemoryOwnerTokenStore();
    final svc = SupabaseOwnerService(
      client: _mockClient(tokenBody: _tokenBody),
      store: store,
    );
    await svc.signIn('danryu655@gmail.com', 'rahasia');
    expect(await store.read('acpm_owner_access_token'), 'access-123');
    expect(await store.read('acpm_owner_refresh_token'), 'refresh-123');
    expect(await store.read('acpm_owner_email'), 'danryu655@gmail.com');
    expect(await svc.hasSession, isTrue);
  });

  test('signIn fallback: ClientException relay (bukan Failed host lookup) '
      'tetap coba langsung', () async {
    final store = MemoryOwnerTokenStore();
    final client = MockClient((http.Request req) async {
      // Relay gagal dengan ClientException yang pesannya BUKAN
      // 'Failed host lookup' (mis. putus di tengah jalan).
      if (req.url.host.contains('workers.dev')) {
        throw http.ClientException(
          'Connection closed before full header was received',
        );
      }
      return http.Response(
        jsonEncode(_tokenBody),
        200,
        headers: {'content-type': 'application/json'},
      );
    });
    final svc = SupabaseOwnerService(client: client, store: store);
    await svc.signIn('danryu655@gmail.com', 'rahasia');
    expect(await store.read('acpm_owner_access_token'), 'access-123');
  });

  test('signIn gagal di kedua jalur: lastRelayError simpan error relay', () async {
    final store = MemoryOwnerTokenStore();
    final client = MockClient((http.Request req) async {
      if (req.url.host.contains('workers.dev')) {
        throw const SocketException(
          "Failed host lookup: 'acpm-supabase-relay.danryu655.workers.dev'",
        );
      }
      throw const SocketException(
        "Failed host lookup: 'ipktwifbornanhrntvlb.supabase.co'",
      );
    });
    final svc = SupabaseOwnerService(client: client, store: store);
    await expectLater(
      () => svc.signIn('danryu655@gmail.com', 'rahasia'),
      throwsA(isA<SocketException>()),
    );
    expect(svc.lastRelayError, contains('Relay gagal'));
    expect(svc.lastRelayError, contains('workers.dev'));
  });

  test('signIn gagal: pesan Indonesia untuk login salah', () async {
    final svc = SupabaseOwnerService(
      client: _mockClient(
        tokenBody: {'msg': 'Invalid login credentials'},
        tokenStatus: 400,
      ),
      store: MemoryOwnerTokenStore(),
    );
    expect(
      () => svc.signIn('danryu655@gmail.com', 'salah'),
      throwsA(
        isA<OwnerAuthError>().having(
          (e) => e.message,
          'message',
          'Email atau password pemilik salah.',
        ),
      ),
    );
  });

  test(
    'validAccessToken memakai token tersimpan bila belum kedaluwarsa',
    () async {
      final store = MemoryOwnerTokenStore();
      final svc = SupabaseOwnerService(
        client: _mockClient(tokenBody: _tokenBody),
        store: store,
      );
      await svc.signIn('danryu655@gmail.com', 'rahasia');
      expect(await svc.validAccessToken(), 'access-123');
    },
  );

  test('validAccessToken refresh otomatis bila kedaluwarsa', () async {
    final store = MemoryOwnerTokenStore();
    final svc = SupabaseOwnerService(
      client: _mockClient(tokenBody: _tokenBody),
      store: store,
    );
    await svc.signIn('danryu655@gmail.com', 'rahasia');
    // Paksa kedaluwarsa.
    await store.write(
      'acpm_owner_token_expiry',
      ((DateTime.now().millisecondsSinceEpoch ~/ 1000) - 10).toString(),
    );
    expect(await svc.validAccessToken(), 'new-access');
    expect(await store.read('acpm_owner_access_token'), 'new-access');
  });

  test('uploadProductImage mengembalikan URL publik + PATCH image_url', () async {
    final store = MemoryOwnerTokenStore();
    String? patchedBody;
    final client = MockClient((http.Request req) async {
      final url = req.url.toString();
      if (url.contains('/auth/v1/token')) {
        return http.Response(
          jsonEncode(_tokenBody),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      if (url.contains('/storage/v1/object/acpm-images/')) {
        expect(req.headers['x-upsert'], 'true');
        expect(url, contains('products/karbon-filter.jpg'));
        return http.Response(
          '{}',
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      if (url.contains('/rest/v1/acpm_products')) {
        patchedBody = req.body;
        return http.Response('', 204);
      }
      return http.Response('not found', 404);
    });
    final svc = SupabaseOwnerService(client: client, store: store);
    await svc.signIn('danryu655@gmail.com', 'rahasia');
    final dir = await Directory.systemTemp.createTemp();
    final file = File('${dir.path}/foto.jpg');
    await file.writeAsBytes([1, 2, 3]);
    final url = await svc.uploadProductImage('karbon-filter', file);
    // URL publik lewat relay — HP pelanggan sering tidak bisa resolve
    // *.supabase.co, jadi gambar yang diunggah pun harus lewat relay.
    expect(
      url,
      '$supabaseRelayUrl/storage/v1/object/public/acpm-images/products/karbon-filter.jpg',
    );
    expect(jsonDecode(patchedBody!)['image_url'], url);
  });

  test('upload gagal 404: pesan bucket belum ada', () async {
    final store = MemoryOwnerTokenStore();
    final svc = SupabaseOwnerService(
      client: _mockClient(tokenBody: _tokenBody, storageStatus: 404),
      store: store,
    );
    await svc.signIn('danryu655@gmail.com', 'rahasia');
    final dir = await Directory.systemTemp.createTemp();
    final file = File('${dir.path}/foto.jpg');
    await file.writeAsBytes([1, 2, 3]);
    expect(
      () => svc.uploadProductImage('karbon-filter', file),
      throwsA(
        isA<OwnerAuthError>().having(
          (e) => e.message,
          'message',
          contains('Bucket acpm-images belum ada'),
        ),
      ),
    );
  });

  Future<SupabaseOwnerService> signedInService({
    required int patchStatus,
    void Function(String body)? onPatch,
  }) async {
    final store = MemoryOwnerTokenStore();
    final expiry = DateTime.now().millisecondsSinceEpoch ~/ 1000 + 3600;
    await store.write('acpm_owner_access_token', 'access-123');
    await store.write('acpm_owner_refresh_token', 'refresh-123');
    await store.write('acpm_owner_token_expiry', expiry.toString());
    await store.write('acpm_owner_email', 'danryu655@gmail.com');
    final client = MockClient((http.Request req) async {
      if (req.url.toString().contains('/rest/v1/acpm_products')) {
        onPatch?.call(req.body);
        return http.Response('', patchStatus);
      }
      return http.Response('not found', 404);
    });
    return SupabaseOwnerService(client: client, store: store);
  }

  test('updateProductPrice PATCH harga sebagai pemilik', () async {
    String? body;
    final svc = await signedInService(
      patchStatus: 204,
      onPatch: (b) => body = b,
    );
    expect(await svc.updateProductPrice('karbon-filter', 70000), isTrue);
    expect(jsonDecode(body!)['price'], 70000);
  });

  test('updateProductPrice null = Hubungi Kami', () async {
    String? body;
    final svc = await signedInService(
      patchStatus: 204,
      onPatch: (b) => body = b,
    );
    expect(await svc.updateProductPrice('paket-ro', null), isTrue);
    expect(jsonDecode(body!)['price'], isNull);
  });

  test('updateProductPrice gagal 403 -> false', () async {
    final svc = await signedInService(patchStatus: 403);
    expect(await svc.updateProductPrice('karbon-filter', 70000), isFalse);
  });

  test('updateProductImageUrl PATCH image_url sebagai pemilik', () async {
    String? body;
    final svc = await signedInService(
      patchStatus: 200,
      onPatch: (b) => body = b,
    );
    expect(
      await svc.updateProductImageUrl(
        'karbon-filter',
        'https://contoh.com/foto.jpg',
      ),
      isTrue,
    );
    expect(jsonDecode(body!)['image_url'], 'https://contoh.com/foto.jpg');
  });
}
