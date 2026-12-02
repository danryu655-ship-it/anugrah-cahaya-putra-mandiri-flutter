// Pengujian rekonsiliasi override lokal dengan katalog Supabase.
// Supabase adalah sumber kebenaran: override yang berbeda dari Supabase
// dihapus (web menang), kecuali foto galeri lokal ('file:...').
import 'package:flutter_test/flutter_test.dart';

import 'package:anugrah_cahaya/data/products.dart';
import 'package:anugrah_cahaya/services/override_sync.dart';

Product _p(String id, {double? price, String? imageUrl}) => Product(
  id: id,
  name: id,
  category: 'Sparepart',
  price: price,
  imageUrl: imageUrl,
);

void main() {
  test('harga: override berbeda dari Supabase dihapus (web menang)', () {
    final kept = reconcilePriceOverrides(
      {'karbon-filter': 65000},
      [_p('karbon-filter', price: 70000)],
    );
    expect(kept, isEmpty);
  });

  test('harga: override sama dengan Supabase dipertahankan', () {
    final kept = reconcilePriceOverrides(
      {'karbon-filter': 70000},
      [_p('karbon-filter', price: 70000)],
    );
    expect(kept, {'karbon-filter': 70000});
  });

  test('harga: produk tidak ada di Supabase dipertahankan', () {
    final kept = reconcilePriceOverrides(
      {'produk-lama': 1000},
      [_p('karbon-filter', price: 70000)],
    );
    expect(kept, {'produk-lama': 1000});
  });

  test('harga: null (Hubungi Kami) diperlakukan sama seperti angka', () {
    final kept = reconcilePriceOverrides(
      {'paket-ro': null},
      [_p('paket-ro', price: 5000000)],
    );
    expect(kept, isEmpty);
    final kept2 = reconcilePriceOverrides(
      {'paket-ro': null},
      [_p('paket-ro', price: null)],
    );
    expect(kept2, {'paket-ro': null});
  });

  test('gambar: foto galeri lokal selalu dipertahankan', () {
    final kept = reconcileImageOverrides(
      {'karbon-filter': 'file:/data/foto.jpg'},
      [_p('karbon-filter', imageUrl: 'https://x/y.jpg')],
    );
    expect(kept, {'karbon-filter': 'file:/data/foto.jpg'});
  });

  test('gambar: URL berbeda dari Supabase dihapus (web menang)', () {
    final kept = reconcileImageOverrides(
      {'karbon-filter': 'https://lama.com/a.jpg'},
      [_p('karbon-filter', imageUrl: 'https://baru.com/b.jpg')],
    );
    expect(kept, isEmpty);
  });

  test('gambar: URL sama dengan Supabase dipertahankan', () {
    final kept = reconcileImageOverrides(
      {'karbon-filter': 'https://baru.com/b.jpg'},
      [_p('karbon-filter', imageUrl: 'https://baru.com/b.jpg')],
    );
    expect(kept, {'karbon-filter': 'https://baru.com/b.jpg'});
  });
}
