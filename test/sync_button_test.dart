// Pengujian tombol Sinkron di Pengaturan (v1.0.0+11): memaksa muat ulang
// katalog dari Supabase dan melaporkan hasilnya.
// Di lingkungan test tidak ada jaringan ke Supabase, jadi sinkron gagal
// dan pesan gagalnya yang tampil — itu perilaku yang diuji di sini.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:anugrah_cahaya/main.dart';

void main() {
  testWidgets('tombol Sinkron ada di Pengaturan + gagal offline tampilkan pesan', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const AnugrahCahayaApp());
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.settings));
    await tester.pumpAndSettle();
    expect(find.text('Sinkronisasi'), findsOneWidget);
    expect(find.text('Terakhir sinkron: belum pernah'), findsOneWidget);
    expect(find.text('Sinkronkan Sekarang'), findsOneWidget);
    await tester.tap(find.text('Sinkronkan Sekarang'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Gagal terhubung ke Supabase'),
      findsOneWidget,
    );
  });

  testWidgets('gagal offline dibedakan: pesan menyebut data tak bisa dibaca', (
    tester,
  ) async {
    // v1.0.0+12: di lingkungan test, TestWidgetsFlutterBinding membuat
    // semua HTTP mengembalikan 400 tanpa jaringan nyata — jadi jenis
    // gagalnya badResponse dan pesannya harus menyebut data tidak bisa
    // dibaca, bukan sekadar "gagal" generik.
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const AnugrahCahayaApp());
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.settings));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sinkronkan Sekarang'));
    await tester.pumpAndSettle();
    expect(find.textContaining('tidak bisa dibaca'), findsOneWidget);
  });
}
