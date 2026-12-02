// Pengujian aset gambar (v1.0.0+14): semua gambar produk/kategori/logo
// memakai WebP hasil kompresi (bukan PNG besar) — menjaga ukuran APK
// tetap kecil dan mencegah ada referensi PNG lama yang tertinggal.
import 'package:flutter_test/flutter_test.dart';

import 'package:anugrah_cahaya/data/products.dart';

void main() {
  test('gambar produk memakai .webp sesuai id', () {
    const p = Product(
      id: 'paket-ro',
      name: 'Paket Depot Air RO',
      category: 'Paket Depot',
      price: null,
    );
    expect(p.imageAsset, 'assets/products/paket-ro.webp');
  });

  test('semua gambar kategori + jasa memakai .webp', () {
    for (final path in categoryImage.values) {
      expect(path, endsWith('.webp'));
    }
    expect(serviceImage, endsWith('.webp'));
  });

  test('setiap produk katalog punya gambar .webp', () {
    for (final p in products) {
      expect(p.imageAsset, endsWith('.webp'));
    }
    expect(products.length, 28);
  });
}
