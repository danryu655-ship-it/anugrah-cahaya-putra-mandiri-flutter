// Pengujian pesan gagal sinkron (v1.0.0+12): tiap jenis kegagalan
// mendapat pesan yang berbeda dan bisa dibedakan — koneksi lambat,
// server tidak ditemukan, data rusak, dan tidak diketahui.
import 'package:flutter_test/flutter_test.dart';

import 'package:anugrah_cahaya/services/acpm_supabase.dart';

void main() {
  test('relay Supabase terkonfigurasi ke workers.dev', () {
    expect(supabaseRelayUrl, startsWith('https://'));
    expect(supabaseRelayUrl, contains('workers.dev'));
    expect(supabaseRelayUrl, contains('acpm-supabase-relay'));
  });

  test('pesan lambat menyebut 60 detik dan WiFi', () {
    final msg = remoteFailureMessage(RemoteFailureKind.slow);
    expect(msg, contains('Gagal terhubung ke Supabase'));
    expect(msg, contains('terlalu lambat'));
    expect(msg, contains('60 detik'));
    expect(msg, contains('WiFi'));
  });

  test('pesan server tak ditemukan menyebut DNS / jaringan diblokir', () {
    final msg = remoteFailureMessage(RemoteFailureKind.unreachable);
    expect(msg, contains('Gagal terhubung ke Supabase'));
    expect(msg, contains('tidak ditemukan'));
    expect(msg, contains('1.1.1.1'));
  });

  test('pesan data rusak menyebut data tidak bisa dibaca', () {
    final msg = remoteFailureMessage(RemoteFailureKind.badResponse);
    expect(msg, contains('Gagal terhubung ke Supabase'));
    expect(msg, contains('tidak bisa dibaca'));
  });

  test('pesan tak diketahui = pesan generik lama', () {
    final msg = remoteFailureMessage(null);
    expect(msg, contains('Gagal terhubung ke Supabase'));
    expect(msg, contains('katalog tidak diperbarui'));
  });
}
