// Pengujian cache katalog web terakhir (remote_cache).
// APK pelanggan menampilkan display dari web — bahkan offline.
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:anugrah_cahaya/data/products.dart';
import 'package:anugrah_cahaya/services/remote_cache.dart';

void main() {
  test('produk: encode/decode mempertahankan semua field', () {
    const p = Product(
      id: 'karbon-filter',
      name: 'Karbon Filter',
      category: 'Sparepart',
      price: 70000,
      unitNote: '',
      badge: '',
      description: 'Desc',
      specs: ['a', 'b'],
      warranty: 'Garansi 1 thn',
      imageUrl: 'https://x/y.jpg',
    );
    final back = decodeProducts(encodeProducts([p]))!;
    expect(back.length, 1);
    expect(back.first.id, 'karbon-filter');
    expect(back.first.price, 70000);
    expect(back.first.specs, ['a', 'b']);
    expect(back.first.warranty, 'Garansi 1 thn');
    expect(back.first.imageUrl, 'https://x/y.jpg');
  });

  test('produk: harga null (Hubungi Kami) ikut tersimpan', () {
    const p = Product(
      id: 'paket-ro',
      name: 'Paket Depot Air RO (Reverse Osmosis)',
      category: 'Paket Depot',
      price: null,
    );
    final back = decodeProducts(encodeProducts([p]))!;
    expect(back.first.price, isNull);
  });

  test('decode rusak/kosong -> null', () {
    expect(decodeProducts(null), isNull);
    expect(decodeProducts(''), isNull);
    expect(decodeProducts('bukan-json'), isNull);
    expect(decodeProducts('[]'), isNull);
    expect(decodeServices('[]'), isNull);
  });

  test('simpan + muat lewat SharedPreferences', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    const products = [
      Product(
        id: 'karbon-filter',
        name: 'Karbon Filter',
        category: 'Sparepart',
        price: 70000,
      ),
    ];
    const services = [
      ServiceItem(
        id: 'jasa-service',
        name: 'Service & Perawatan Depot Air Minum',
        description: 'Service berkala.',
      ),
    ];
    await saveRemoteProducts(prefs, products);
    await saveRemoteServices(prefs, services);
    final loadedProducts = loadCachedProducts(prefs)!;
    final loadedServices = loadCachedServices(prefs)!;
    expect(loadedProducts.first.price, 70000);
    expect(loadedServices.first.name, 'Service & Perawatan Depot Air Minum');
  });
}
