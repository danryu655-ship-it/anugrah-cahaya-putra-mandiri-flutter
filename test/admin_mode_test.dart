// Pengujian role ACPM: splash lalu langsung katalog sebagai Tamu (tanpa
// tombol edit), PIN salah di dialog admin Pengaturan.
// PIN benar end-to-end tidak diuji di sini karena PIN asli tidak boleh
// tertulis di repo/test dalam bentuk apa pun. Logika "PIN benar diterima"
// diuji unit dengan hash yang disuntikkan ke verifyPin(), dan tampilan
// Mode Admin diuji dengan isAdmin=true langsung pada halaman detail.
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:anugrah_cahaya/data/products.dart';
import 'package:anugrah_cahaya/main.dart';
import 'package:anugrah_cahaya/services/admin_auth.dart';

void main() {
  test('verifyPin menolak format PIN yang tidak valid', () {
    expect(verifyPin('12'), isFalse);
    expect(verifyPin('12345'), isFalse);
    expect(verifyPin('abcd'), isFalse);
    expect(verifyPin(''), isFalse);
  });

  test('verifyPin menerima PIN benar bila hash-nya cocok', () {
    final hash = sha256.convert(utf8.encode('5678')).toString();
    expect(verifyPin('5678', hash: hash), isTrue);
    expect(verifyPin('5679', hash: hash), isFalse);
    expect(verifyPin('1234', hash: hash), isFalse);
  });

  testWidgets('layar awal: splash lalu langsung masuk katalog sebagai tamu', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const AnugrahCahayaApp());
    await tester.pump();
    // Splash tampil dulu: logo + tagline, katalog belum terlihat.
    expect(find.text('SPESIALIS DEPOT AIR MINUM'), findsOneWidget);
    expect(find.text('Karbon Filter'), findsNothing);
    await tester.pumpAndSettle();
    // Tanpa ketuk apa pun, langsung masuk katalog sebagai tamu.
    expect(find.text('Paket Depot Air Mineral Standar'), findsOneWidget);
    expect(find.text('Login Admin'), findsNothing);
    expect(find.text('Masuk sebagai Tamu'), findsNothing);
    expect(find.text('Masukkan PIN Admin'), findsNothing);
  });

  testWidgets('PIN salah di Pengaturan: pesan tampil, tetap mode Tamu', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const AnugrahCahayaApp());
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.settings));
    await tester.pumpAndSettle();
    // Bagian Mode Admin ada di bawah lipatan (ListView membangunnya
    // secara malas), jadi scroll dulu — sama seperti tombol di bawah
    // lipatan pada halaman detail produk.
    await tester.scrollUntilVisible(find.text('Masuk sebagai Admin'), 300);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Masuk sebagai Admin'));
    await tester.pumpAndSettle();
    // Dialog PIN terbuka (judul 'Mode Admin' juga ada di halaman
    // Pengaturan di belakang dialog, jadi cek label field-nya).
    expect(find.text('PIN Admin'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '1234');
    await tester.tap(find.text('Masuk'));
    await tester.pumpAndSettle();
    expect(find.text('PIN salah'), findsOneWidget);
    await tester.tap(find.text('Batal'));
    await tester.pumpAndSettle();
    // Masih tamu: Pengaturan tetap menawarkan masuk admin, bukan keluar.
    expect(find.text('Masuk sebagai Admin'), findsOneWidget);
    expect(find.text('Keluar dari Mode Admin'), findsNothing);
  });

  testWidgets('mode Tamu: detail produk tanpa tombol edit apa pun', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const AnugrahCahayaApp());
    await tester.pumpAndSettle();
    // Langsung masuk katalog sebagai tamu, tanpa layar login.
    expect(find.text('Paket Depot Air Mineral Standar'), findsOneWidget);
    await tester.tap(find.text('Paket Depot Air Mineral Standar'));
    await tester.pumpAndSettle();
    expect(find.text('Edit Harga'), findsNothing);
    expect(find.text('Ubah Gambar'), findsNothing);
    expect(find.text('Reset ke Harga Web'), findsNothing);
    expect(find.byIcon(Icons.edit), findsNothing);
    // Tamu tetap bisa memesan. Tombol pesan ada di bawah lipatan halaman
    // detail (di bawah gambar + deskripsi lengkap), jadi scroll dulu.
    await tester.scrollUntilVisible(find.text('Tambah ke Keranjang'), 300);
    await tester.pumpAndSettle();
    expect(find.text('Tambah ke Keranjang'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Pesan via WhatsApp'), 300);
    await tester.pumpAndSettle();
    expect(find.text('Pesan via WhatsApp'), findsOneWidget);
  });

  testWidgets('mode Admin: tombol edit terlihat di detail produk', (
    tester,
  ) async {
    // Menguji wiring isAdmin=true langsung pada halaman detail (tanpa PIN,
    // karena PIN asli tidak boleh tertulis di repo/test).
    final p = products.firstWhere((e) => e.id == 'karbon-filter');
    await tester.pumpWidget(
      MaterialApp(
        home: ProductDetailPage(
          product: p,
          price: 65000,
          isOverridden: false,
          isAdmin: true,
          waNumber: '6281234567890',
          onAddToCart: () {},
          onSetPrice: (_) {},
          onResetPrice: () {},
          onSetImage: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Edit Harga'), findsOneWidget);
    expect(find.text('Ubah Gambar'), findsOneWidget);
    // Ikon edit ada 2: ikon pensil di AppBar + ikon tombol Edit Harga.
    expect(find.byIcon(Icons.edit), findsNWidgets(2));
  });

  testWidgets('mode Admin: dialog Ubah Gambar ada tombol galeri HP', (
    tester,
  ) async {
    final p = products.firstWhere((e) => e.id == 'karbon-filter');
    await tester.pumpWidget(
      MaterialApp(
        home: ProductDetailPage(
          product: p,
          price: 65000,
          isOverridden: false,
          isAdmin: true,
          waNumber: '6281234567890',
          onAddToCart: () {},
          onSetPrice: (_) {},
          onResetPrice: () {},
          onSetImage: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ubah Gambar'));
    await tester.pumpAndSettle();
    expect(find.text('Ubah Gambar'), findsWidgets);
    expect(find.text('Pilih Foto dari Galeri HP'), findsOneWidget);
    expect(find.text('Pilih gambar kategori:'), findsOneWidget);
    expect(find.text('Pakai URL Ini'), findsOneWidget);
  });

  testWidgets('mode Admin: dialog Ubah Gambar ada bagian Supabase', (
    tester,
  ) async {
    final p = products.firstWhere((e) => e.id == 'karbon-filter');
    await tester.pumpWidget(
      MaterialApp(
        home: ProductDetailPage(
          product: p,
          price: 65000,
          isOverridden: false,
          isAdmin: true,
          waNumber: '6281234567890',
          onAddToCart: () {},
          onSetPrice: (_) {},
          onResetPrice: () {},
          onSetImage: (_) {},
          onOwnerSignIn: (_, _) async => (null, null),
          onOwnerSignOut: () async {},
          onUploadImageToSupabase: () async => (true, null),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ubah Gambar'));
    await tester.pumpAndSettle();
    expect(find.text('Untuk semua pelanggan (Supabase):'), findsOneWidget);
    expect(find.text('Login Pemilik Supabase'), findsOneWidget);
    expect(find.text('Upload Foto ke Supabase'), findsNothing);
    // Login dialog: validasi kosong + login sukses.
    await tester.ensureVisible(find.text('Login Pemilik Supabase'));
    await tester.tap(find.text('Login Pemilik Supabase'));
    await tester.pumpAndSettle();
    expect(find.text('Email pemilik'), findsOneWidget);
    await tester.tap(find.text('Login'));
    await tester.pumpAndSettle();
    expect(find.text('Isi email dan password.'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, 'password-pemilik');
    await tester.tap(find.text('Login'));
    await tester.pumpAndSettle();
    expect(find.text('Login sebagai danryu655@gmail.com'), findsOneWidget);
    expect(find.text('Upload Foto ke Supabase'), findsOneWidget);
    // Upload sukses: dialog tertutup + snackbar tampil.
    await tester.ensureVisible(find.text('Upload Foto ke Supabase'));
    await tester.tap(find.text('Upload Foto ke Supabase'));
    await tester.pumpAndSettle();
    expect(
      find.text('Foto diunggah — semua pelanggan akan melihatnya.'),
      findsOneWidget,
    );
  });

  testWidgets('override file galeri yang hilang jatuh ke gambar bawaan', (
    tester,
  ) async {
    final p = products.firstWhere((e) => e.id == 'karbon-filter');
    await tester.pumpWidget(
      MaterialApp(
        home: ProductDetailPage(
          product: p,
          price: 65000,
          isOverridden: false,
          isAdmin: true,
          // File tidak ada di HP ini: halaman tetap tampil, gambar bawaan.
          imageOverride: 'file:/tidak-ada.jpg',
          waNumber: '6281234567890',
          onAddToCart: () {},
          onSetPrice: (_) {},
          onResetPrice: () {},
          onSetImage: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Karbon Filter'), findsWidgets);
    expect(find.text('Ubah Gambar'), findsOneWidget);
  });

  testWidgets('mode Tamu: Pengaturan tanpa ubah WA / reset harga', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const AnugrahCahayaApp());
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.settings));
    await tester.pumpAndSettle();
    expect(find.text('Nomor WhatsApp Toko'), findsOneWidget);
    // Bagian Mode Admin ada di bawah lipatan (ListView membangunnya
    // secara malas), jadi scroll dulu sebelum mengeceknya.
    await tester.scrollUntilVisible(find.text('Masuk sebagai Admin'), 300);
    await tester.pumpAndSettle();
    expect(find.text('Masuk sebagai Admin'), findsOneWidget);
    expect(find.text('Simpan Nomor WA'), findsNothing);
    expect(find.text('Reset Semua Harga ke Harga Web'), findsNothing);
  });
}
