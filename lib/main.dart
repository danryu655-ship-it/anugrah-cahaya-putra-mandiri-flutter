import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import 'data/orders.dart';
import 'data/products.dart';
import 'services/acpm_supabase.dart';
import 'services/admin_auth.dart';
import 'services/override_sync.dart';
import 'services/product_images.dart';
import 'services/remote_cache.dart';
import 'services/supabase_owner.dart';

void main() => runApp(const AnugrahCahayaApp());

const String defaultWaNumber = '6281234567890';
const String waWarning =
    'Nomor WA di web terlihat seperti nomor contoh — ganti dengan nomor WA asli sebelum APK dibagikan ke pelanggan.';

String formatIDR(double v) {
  var s = v.round().toString();
  final buf = StringBuffer();
  var c = 0;
  for (var i = s.length - 1; i >= 0; i--) {
    buf.write(s[i]);
    c++;
    if (c % 3 == 0 && i != 0) buf.write('.');
  }
  return 'Rp${buf.toString().split('').reversed.join()}';
}

String priceText(double? price) =>
    price == null ? 'Hubungi Kami' : formatIDR(price);

/// Pesan error login pemilik yang membedakan penyebabnya — supaya admin
/// tahu apakah salah email/password, koneksi lambat, atau server diblokir.
String ownerLoginErrorMessage(Object e) {
  if (e is OwnerAuthError) return e.message;
  if (e is TimeoutException) {
    return 'Login gagal — koneksi terlalu lambat (menunggu 60 detik tapi tidak ada jawaban). Coba di WiFi, lalu login lagi.';
  }
  if (e is SocketException) {
    return 'Login gagal — server tidak ditemukan, kemungkinan diblokir jaringan ini. Coba WiFi lain / hotspot, atau ubah DNS HP ke 1.1.1.1, lalu login lagi.';
  }
  return 'Login gagal — periksa koneksi.';
}

IconData iconForCategory(String category) => switch (category) {
  'Paket Depot' => Icons.store,
  'Mesin RO' => Icons.water_drop,
  'Pasir & Media' => Icons.grain,
  _ => Icons.build,
};

/// Item navbar bawah — selalu 3, isinya beda per mode:
/// tamu: Katalog/Jasa/Keranjang (pesan); admin: Katalog/Jasa/Pesanan
/// (admin tidak pesan, dia yang melayani pesanan).
List<BottomNavigationBarItem> navItems({
  required bool isAdmin,
  required int cartCount,
}) {
  return [
    const BottomNavigationBarItem(icon: Icon(Icons.store), label: 'Katalog'),
    const BottomNavigationBarItem(icon: Icon(Icons.build), label: 'Jasa'),
    if (isAdmin)
      const BottomNavigationBarItem(
        icon: Icon(Icons.receipt_long),
        label: 'Pesanan',
      )
    else
      BottomNavigationBarItem(
        icon: const Icon(Icons.shopping_cart),
        label: cartCount > 0 ? 'Keranjang ($cartCount)' : 'Keranjang',
      ),
  ];
}

class CartItem {
  CartItem({required this.kind, required this.id, required this.qty});
  final String kind; // 'product' atau 'service'
  final String id;
  int qty;
  String get key => '$kind:$id';
  Map<String, dynamic> toJson() => {'kind': kind, 'id': id, 'qty': qty};
  factory CartItem.fromJson(Map<String, dynamic> j) => CartItem(
    kind: j['kind'] as String? ?? 'product',
    id: j['id'] as String? ?? '',
    qty: (j['qty'] as num? ?? 1).toInt(),
  );
}

Future<void> showWaDialog(
  BuildContext context,
  String waNumber,
  String message,
) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Pesan via WhatsApp'),
      content: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Nomor WA: $waNumber',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.grey.shade100,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(message),
            ),
            const SizedBox(height: 8),
            const Text(
              priceDisclaimer,
              style: TextStyle(color: Colors.grey, fontSize: 12),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () {
            Clipboard.setData(ClipboardData(text: message));
            Navigator.pop(ctx, false);
            ScaffoldMessenger.of(context)
                .showSnackBar(const SnackBar(content: Text('Pesan disalin.')));
          },
          child: const Text('Salin Pesan'),
        ),
        FilledButton.icon(
          onPressed: () => Navigator.pop(ctx, true),
          icon: const Icon(Icons.chat),
          label: const Text('Buka WhatsApp'),
        ),
      ],
    ),
  );
  if (ok == true) {
    final uri = Uri.parse(
      'https://wa.me/$waNumber?text=${Uri.encodeComponent(message)}',
    );
    final launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!launched && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'WhatsApp tidak bisa dibuka — pesan sudah disiapkan, silakan salin manual.',
          ),
        ),
      );
    }
  }
}

class AnugrahCahayaApp extends StatelessWidget {
  const AnugrahCahayaApp({super.key});
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'ACPM',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF0E6BA8),
          primary: const Color(0xFF0E6BA8),
        ),
        useMaterial3: true,
      ),
      home: const HomePage(),
    );
  }
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> with WidgetsBindingObserver {
  int _tab = 0;
  List<CartItem> _cart = [];
  Map<String, double?> _overrides = {};
  String _waNumber = defaultWaNumber;
  bool _loaded = false;
  // Terakhir kali katalog berhasil disinkronkan dari Supabase (tombol
  // Sinkron di Pengaturan). Disimpan di SharedPreferences.
  String? _lastSync;
  // Katalog aktif: data lokal dulu, ditimpa data Supabase bila tersedia.
  List<Product> _catalog = products;
  List<ServiceItem> _serviceList = services;
  // Mode Admin: MEMORI SAJA, sengaja tidak disimpan ke SharedPreferences.
  // Tiap aplikasi ditutup lalu dibuka lagi, mode admin mati. Masuk admin
  // lewat Pengaturan → Masuk sebagai Admin (PIN 4 digit).
  bool _isAdmin = false;
  // Splash: tampil sebentar saat aplikasi dibuka, lalu langsung masuk
  // katalog sebagai tamu (pelanggan) — tanpa layar login.
  bool _showingSplash = true;
  // Override gambar produk oleh admin: id produk -> aset kategori / URL.
  Map<String, String> _imageOverrides = {};
  // Login pemilik Supabase (untuk upload foto ke Storage). Email saja yang
  // disimpan di state; tokennya terenkripsi di secure storage.
  final _owner = SupabaseOwnerService();
  String? _ownerEmail;
  // Data pemesan (nama + nomor HP) — wajib diisi sebelum checkout, tersimpan
  // di HP pelanggan supaya pesanan berikutnya tinggal tekan tombol.
  String _customerName = '';
  String _customerPhone = '';
  // Pesanan tamu (tab Pesanan, khusus Mode Admin + login pemilik).
  List<CustomerOrder> _orders = [];
  bool _ordersLoading = false;
  String? _ordersError;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
    _loadRemote();
    _owner.storedEmail().then((e) {
      if (mounted) setState(() => _ownerEmail = e);
    });
    // Splash sebentar, lalu langsung masuk katalog sebagai tamu.
    Future.delayed(const Duration(milliseconds: 1500), () {
      if (mounted) setState(() => _showingSplash = false);
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // Kembali dari latar: muat ulang katalog supaya harga/gambar yang
  // diubah dari web dashboard langsung terlihat tanpa restart aplikasi.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _loadRemote();
  }

  // Muat dari Supabase bila dikonfigurasi; gagal/offline = tetap data lokal
  // (kegagalan fetch diabaikan diam-diam di sini — tombol Sinkron yang
  // melaporkannya). Bila HP ini login sebagai pemilik, override lokal
  // yang berbeda dari Supabase dihapus (web yang menang — Supabase
  // sumber kebenaran).
  Future<void> _loadRemote() async {
    List<Product>? remoteProducts;
    List<ServiceItem>? remoteServices;
    try {
      remoteProducts = await fetchRemoteProducts();
    } on RemoteFetchFailure {
      remoteProducts = null;
    }
    try {
      remoteServices = await fetchRemoteServices();
    } on RemoteFetchFailure {
      remoteServices = null;
    }
    if (remoteProducts != null || remoteServices != null) {
      await _applyRemote(remoteProducts, remoteServices);
    }
  }

  // Terapkan katalog dari Supabase ke state + simpan snapshot web terakhir.
  // Dipakai _loadRemote (otomatis) dan _syncNow (tombol Sinkron manual).
  Future<void> _applyRemote(
    List<Product>? remoteProducts,
    List<ServiceItem>? remoteServices,
  ) async {
    if (!mounted) return;
    final ownerLoggedIn = await _owner.hasSession;
    if (!mounted) return;
    setState(() {
      if (remoteProducts != null) {
        _catalog = remoteProducts;
        if (ownerLoggedIn) {
          _overrides = reconcilePriceOverrides(_overrides, remoteProducts);
          _imageOverrides = reconcileImageOverrides(
            _imageOverrides,
            remoteProducts,
          );
        }
      }
      if (remoteServices != null) _serviceList = remoteServices;
    });
    if (ownerLoggedIn && remoteProducts != null) {
      _saveOverrides();
      _saveImageOverrides();
    }
    // Simpan snapshot web terakhir: saat offline, pelanggan tetap
    // melihat display dari web (bukan data bawaan lama di APK).
    final prefs = await SharedPreferences.getInstance();
    if (remoteProducts != null) {
      await saveRemoteProducts(prefs, remoteProducts);
    }
    if (remoteServices != null) {
      await saveRemoteServices(prefs, remoteServices);
    }
  }

  // Tombol Sinkron di Pengaturan: paksa muat ulang katalog dari Supabase
  // dan laporkan hasilnya — supaya pemilik tahu apakah HP ini berhasil
  // menjangkau Supabase atau tidak (gagal = tetap katalog lama).
  // Sejak v1.0.0+12 tiap fetch menunggu 60 detik dan pesan gagalnya
  // membedakan koneksi lambat vs server tidak ditemukan vs data rusak.
  // Satu sumber berhasil tetap diterapkan meski sumber lain gagal.
  Future<String> _syncNow() async {
    List<Product>? products;
    List<ServiceItem>? services;
    RemoteFailureKind? failure;
    try {
      products = await fetchRemoteProducts();
    } on RemoteFetchFailure catch (e) {
      failure ??= e.kind;
    }
    try {
      services = await fetchRemoteServices();
    } on RemoteFetchFailure catch (e) {
      failure ??= e.kind;
    }
    if (products == null && services == null) {
      return remoteFailureMessage(failure);
    }
    await _applyRemote(products, services);
    final now = DateTime.now();
    final stamp =
        '${now.day}/${now.month}/${now.year} ${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('acpm_last_sync', stamp);
    if (!mounted) return 'Katalog diperbarui dari web.';
    setState(() => _lastSync = stamp);
    var msg =
        'Katalog diperbarui dari web (${products?.length ?? _catalog.length} produk, ${services?.length ?? _serviceList.length} jasa).';
    if (_overrides.isNotEmpty) {
      msg +=
          ' ${_overrides.length} harga masih memakai ubahan lokal HP ini.';
    }
    return msg;
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final cartRaw = prefs.getString('acpm_cart');
    final ovRaw = prefs.getString('acpm_price_overrides');
    final imgRaw = prefs.getString('acpm_image_overrides');
    final wa = prefs.getString('acpm_wa_number');
    final customerName = prefs.getString('acpm_customer_name');
    final customerPhone = prefs.getString('acpm_customer_phone');
    // Katalog web terakhir yang tersimpan (bila ada) menggantikan data
    // bawaan — jadi tampilan awal pun sudah display dari web.
    final cachedProducts = loadCachedProducts(prefs);
    final cachedServices = loadCachedServices(prefs);
    final lastSync = prefs.getString('acpm_last_sync');
    setState(() {
      _lastSync = lastSync;
      _customerName = customerName ?? '';
      _customerPhone = customerPhone ?? '';
      if (cachedProducts != null) _catalog = cachedProducts;
      if (cachedServices != null) _serviceList = cachedServices;
      if (cartRaw != null) {
        try {
          final list = jsonDecode(cartRaw) as List;
          _cart = list
              .map((e) => CartItem.fromJson(e as Map<String, dynamic>))
              .toList();
        } catch (_) {}
      }
      if (ovRaw != null) {
        try {
          final m = jsonDecode(ovRaw) as Map<String, dynamic>;
          _overrides = {
            for (final e in m.entries) e.key: (e.value as num?)?.toDouble(),
          };
        } catch (_) {}
      }
      if (imgRaw != null) {
        try {
          final m = jsonDecode(imgRaw) as Map<String, dynamic>;
          _imageOverrides = {
            for (final e in m.entries) e.key: e.value.toString(),
          };
        } catch (_) {}
      }
      if (wa != null && wa.trim().isNotEmpty) _waNumber = wa.trim();
      _loaded = true;
    });
  }

  Future<void> _saveCart() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      'acpm_cart',
      jsonEncode(_cart.map((e) => e.toJson()).toList()),
    );
  }

  Future<void> _saveOverrides() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('acpm_price_overrides', jsonEncode(_overrides));
  }

  Future<void> _saveImageOverrides() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('acpm_image_overrides', jsonEncode(_imageOverrides));
  }

  Future<void> _saveCustomer(String name, String phone) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('acpm_customer_name', name);
    await prefs.setString('acpm_customer_phone', phone);
  }

  // Checkout: simpan pesanan ke Supabase (agar muncul di tab Pesanan admin)
  // lalu buka dialog WhatsApp. Simpan ke Supabase boleh gagal (mis. offline)
  // — pesanan via WhatsApp tetap jalan, itu jalur utamanya.
  Future<void> _checkout(String name, String phone) async {
    final items = _cart
        .map(
          (c) => OrderItem(
            id: c.id,
            name: itemName(c),
            qty: c.qty,
            price: itemPrice(c),
          ),
        )
        .toList();
    double? total;
    var hasPriced = false;
    for (final item in items) {
      if (item.price != null) {
        hasPriced = true;
        total = (total ?? 0) + item.price! * item.qty;
      }
    }
    final order = CustomerOrder(
      customerName: name.trim(),
      customerPhone: phone.trim(),
      items: items,
      total: hasPriced ? total : null,
    );
    await _saveCustomer(name.trim(), phone.trim());
    setState(() {
      _customerName = name.trim();
      _customerPhone = phone.trim();
    });
    // Catat ke Supabase — jangan blokir WA bila gagal.
    try {
      await submitOrder(order).timeout(const Duration(seconds: 10));
    } catch (_) {}
    if (!mounted) return;
    final itemLines = items
        .map(
          (item) =>
              '- ${item.name} x${item.qty} = ${item.price == null ? 'Hubungi Kami' : formatIDR(item.price! * item.qty)}',
        )
        .toList();
    final message = buildOrderMessage(
      customerName: name.trim(),
      customerPhone: phone.trim(),
      itemLines: itemLines,
      totalLine: hasPriced
          ? 'Total (item berhaga): ${formatIDR(total!)}'
          : null,
      hasUnpriced: items.any((e) => e.price == null),
      priceDisclaimer: priceDisclaimer,
    );
    await showWaDialog(context, _waNumber, message);
  }

  // Muat daftar pesanan untuk tab Pesanan (khusus admin + login pemilik).
  Future<void> _loadOrders() async {
    if (_ownerEmail == null) return;
    setState(() {
      _ordersLoading = true;
      _ordersError = null;
    });
    try {
      final token = await _owner.validAccessToken();
      final list = await fetchOrders(token);
      if (mounted) {
        setState(() {
          _orders = list;
          _ordersLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _ordersLoading = false;
          _ordersError = e is RemoteFetchFailure
              ? remoteFailureMessage(e.kind)
              : e is OwnerAuthError
                  ? e.message
                  : 'Gagal memuat pesanan — periksa koneksi, lalu coba lagi.';
        });
      }
    }
  }

  Future<void> _markOrderDone(CustomerOrder order) async {
    if (order.id == null) return;
    try {
      final token = await _owner.validAccessToken();
      final ok = await setOrderStatus(order.id!, 'selesai', token);
      if (ok && mounted) {
        setState(() {
          _orders = _orders
              .map(
                (e) => e.id == order.id
                    ? CustomerOrder(
                        id: e.id,
                        customerName: e.customerName,
                        customerPhone: e.customerPhone,
                        items: e.items,
                        total: e.total,
                        status: 'selesai',
                        createdAt: e.createdAt,
                      )
                    : e,
              )
              .toList();
        });
      }
    } catch (_) {}
  }

  Future<void> _deleteOrder(CustomerOrder order) async {
    if (order.id == null) return;
    try {
      final token = await _owner.validAccessToken();
      final ok = await deleteOrder(order.id!, token);
      if (ok && mounted) {
        setState(() => _orders.removeWhere((e) => e.id == order.id));
      }
    } catch (_) {}
  }

  void _goToTab(int i) {
    setState(() => _tab = i);
    if (i == 2 && _isAdmin) _loadOrders();
  }

  // Admin: ganti gambar produk. [value] = path file galeri ('file:...'),
  // URL gambar, atau path aset kategori. null = hapus override (kembali
  // ke gambar bawaan / foto Supabase). Foto galeri dan gambar aset hanya
  // tersimpan di HP ini. URL http yang ditempel DIIKUTKAN ke Supabase
  // bila pemilik sudah login, supaya semua pelanggan melihatnya.
  Future<void> _setImageOverride(String productId, String? value) async {
    final trimmed = value?.trim();
    setState(() {
      if (trimmed == null || trimmed.isEmpty) {
        _imageOverrides.remove(productId);
      } else {
        _imageOverrides[productId] = trimmed;
      }
    });
    _saveImageOverrides();
    if (trimmed != null && trimmed.startsWith('http') && _ownerEmail != null) {
      final ok = await _owner.updateProductImageUrl(productId, trimmed);
      if (!mounted) return;
      if (ok) {
        setState(() {
          _imageOverrides.remove(productId);
          _catalog = _catalog
              .map(
                (e) => e.id == productId
                    ? Product(
                        id: e.id,
                        name: e.name,
                        category: e.category,
                        price: e.price,
                        unitNote: e.unitNote,
                        badge: e.badge,
                        description: e.description,
                        specs: e.specs,
                        warranty: e.warranty,
                        imageUrl: trimmed,
                      )
                    : e,
              )
              .toList();
        });
        _saveImageOverrides();
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Gambar tersimpan di Supabase — semua pelanggan melihatnya.',
            ),
          ),
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Gambar hanya berubah di HP ini (gagal menyimpan ke Supabase).',
            ),
          ),
        );
      }
    }
  }

  // Login pemilik Supabase. Mengembalikan (pesanError, detailTeknis):
  // (null, null) bila berhasil. Detail teknis (jenis + isi exception)
  // ditampilkan kecil di bawah pesan error supaya kegagalan berikutnya
  // langsung bisa didiagnosis tanpa menebak.
  Future<(String?, String?)> _signInOwner(
    String email,
    String password,
  ) async {
    try {
      await _owner.signIn(email, password);
      if (mounted) setState(() => _ownerEmail = email.trim());
      // Baru login sebagai pemilik: muat ulang + rekonsiliasi supaya
      // harga/gambar dari web langsung berlaku di HP ini.
      _loadRemote();
      if (_tab == 2 && _isAdmin) _loadOrders();
      return (null, null);
    } catch (e) {
      // Detail menampilkan KEDUA jalur (relay dulu, lalu langsung) supaya
      // jelas jalur mana yang gagal dan kenapa — sebelumnya hanya error
      // terakhir yang terlihat.
      final relay = _owner.lastRelayError;
      final detail = relay == null
          ? '${e.runtimeType}: $e'
          : '$relay\nLangsung: ${e.runtimeType}: $e';
      return (ownerLoginErrorMessage(e), detail);
    }
  }

  Future<void> _signOutOwner() async {
    await _owner.signOut();
    if (mounted) setState(() => _ownerEmail = null);
  }

  // Upload foto produk ke Supabase Storage (semua pelanggan melihatnya).
  // Mengembalikan (berhasil, pesanError). (false, null) = dibatalkan.
  Future<(bool, String?)> _uploadImageToSupabase(Product p) async {
    try {
      final file = await pickGalleryImageFile();
      if (file == null) return (false, null);
      final url = await _owner.uploadProductImage(p.id, file);
      setState(() {
        // Hapus override lokal (foto HP ini) supaya foto Supabase yang tampil.
        _imageOverrides.remove(p.id);
        // Perbarui imageUrl di katalog lokal supaya langsung terlihat.
        _catalog = _catalog
            .map(
              (e) => e.id == p.id
                  ? Product(
                      id: e.id,
                      name: e.name,
                      category: e.category,
                      price: e.price,
                      unitNote: e.unitNote,
                      badge: e.badge,
                      description: e.description,
                      specs: e.specs,
                      warranty: e.warranty,
                      imageUrl: url,
                    )
                  : e,
            )
            .toList();
      });
      _saveImageOverrides();
      return (true, null);
    } on OwnerAuthError catch (e) {
      return (false, e.message);
    } catch (_) {
      return (false, 'Upload gagal — periksa koneksi dan coba lagi.');
    }
  }

  Future<void> _saveWa(String number) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('acpm_wa_number', number);
  }

  double? effectivePrice(Product p) =>
      _overrides.containsKey(p.id) ? _overrides[p.id] : p.price;

  String itemName(CartItem item) {
    if (item.kind == 'service') {
      for (final s in _serviceList) {
        if (s.id == item.id) return s.name;
      }
      return findService(item.id)?.name ?? item.id;
    }
    for (final p in _catalog) {
      if (p.id == item.id) return p.name;
    }
    return findProduct(item.id)?.name ?? item.id;
  }

  double? itemPrice(CartItem item) {
    if (item.kind == 'service') return null;
    for (final p in _catalog) {
      if (p.id == item.id) return effectivePrice(p);
    }
    final p = findProduct(item.id);
    return p == null ? null : effectivePrice(p);
  }

  void _addToCart(String kind, String id) {
    setState(() {
      final i = _cart.indexWhere((e) => e.key == '$kind:$id');
      if (i >= 0) {
        _cart[i].qty++;
      } else {
        _cart.add(CartItem(kind: kind, id: id, qty: 1));
      }
    });
    _saveCart();
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Ditambahkan ke keranjang.')));
  }

  void _changeQty(String key, int delta) {
    setState(() {
      final i = _cart.indexWhere((e) => e.key == key);
      if (i < 0) return;
      _cart[i].qty += delta;
      if (_cart[i].qty <= 0) _cart.removeAt(i);
    });
    _saveCart();
  }

  void _removeItem(String key) {
    setState(() => _cart.removeWhere((e) => e.key == key));
    _saveCart();
  }

  void _clearCart() {
    setState(() => _cart.clear());
    _saveCart();
  }

  // Harga admin: tersimpan lokal di HP ini, DAN dikirim ke Supabase bila
  // pemilik sudah login (token owner), supaya harga baru tampil di semua
  // HP pelanggan dan di web dashboard. Bila belum login pemilik, harga
  // hanya berubah di HP ini. Pelanggan tidak pernah sampai ke sini
  // (tombol edit hanya ada untuk admin).
  Future<void> _setPriceOverride(String productId, double? price) async {
    setState(() => _overrides[productId] = price);
    _saveOverrides();
    if (_ownerEmail == null) return;
    final ok = await _owner.updateProductPrice(productId, price);
    if (!mounted) return;
    if (ok) {
      setState(() {
        _overrides.remove(productId);
        _catalog = _catalog
            .map(
              (e) => e.id == productId
                  ? Product(
                      id: e.id,
                      name: e.name,
                      category: e.category,
                      price: price,
                      unitNote: e.unitNote,
                      badge: e.badge,
                      description: e.description,
                      specs: e.specs,
                      warranty: e.warranty,
                      imageUrl: e.imageUrl,
                    )
                  : e,
            )
            .toList();
      });
      _saveOverrides();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Harga tersimpan di Supabase — semua pelanggan melihat harga baru.',
          ),
        ),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Harga hanya berubah di HP ini (gagal menyimpan ke Supabase).',
          ),
        ),
      );
    }
  }

  void _resetPriceOverride(String productId) {
    setState(() => _overrides.remove(productId));
    _saveOverrides();
  }

  void _enterAdmin() {
    showAdminPinDialog(
      context,
      onUnlocked: (_) {
        setState(() => _isAdmin = true);
      },
    );
  }

  void _exitAdmin() {
    setState(() => _isAdmin = false);
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('Keluar dari Mode Admin.')));
  }

  void _resetAllPrices() {
    setState(() => _overrides.clear());
    _saveOverrides();
  }

  void _setWaNumber(String number) {
    setState(() => _waNumber = number);
    _saveWa(number);
  }

  void _openSettings() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => SettingsPage(
          isAdmin: _isAdmin,
          waNumber: _waNumber,
          onWaChanged: _setWaNumber,
          onResetAllPrices: _resetAllPrices,
          overrideCount: _overrides.length,
          onEnterAdmin: _enterAdmin,
          onExitAdmin: _exitAdmin,
          onSync: _syncNow,
          lastSyncText: _lastSync,
        ),
      ),
    ).then((_) => setState(() {}));
  }

  void _openDetail(Product p) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ProductDetailPage(
          product: p,
          price: effectivePrice(p),
          isOverridden: _overrides.containsKey(p.id),
          isAdmin: _isAdmin,
          imageOverride: _imageOverrides[p.id],
          waNumber: _waNumber,
          onAddToCart: () => _addToCart('product', p.id),
          onSetPrice: (v) => _setPriceOverride(p.id, v),
          onResetPrice: () => _resetPriceOverride(p.id),
          onSetImage: (v) => _setImageOverride(p.id, v),
          ownerEmail: _ownerEmail,
          onOwnerSignIn: _signInOwner,
          onOwnerSignOut: _signOutOwner,
          onUploadImageToSupabase: () => _uploadImageToSupabase(p),
        ),
      ),
    ).then((_) => setState(() {}));
  }

  @override
  Widget build(BuildContext context) {
    // Splash sebentar, lalu langsung masuk katalog sebagai tamu.
    if (_showingSplash) return const SplashScreen();
    final cartCount = _cart.fold<int>(0, (a, e) => a + e.qty);
    return Scaffold(
      appBar: AppBar(
        title: const Text('ACPM'),
        backgroundColor: const Color(0xFF0E6BA8),
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            icon: const Icon(Icons.settings),
            tooltip: 'Pengaturan (nomor WA & harga)',
            onPressed: _openSettings,
          ),
        ],
      ),
      body: !_loaded
          ? const Center(child: CircularProgressIndicator())
          : switch (_tab) {
              0 => CatalogScreen(
                items: _catalog,
                onOpenDetail: _openDetail,
                priceOf: effectivePrice,
                imageOverrides: _imageOverrides,
              ),
              1 => ServicesScreen(
                items: _serviceList,
                waNumber: _waNumber,
                onAddToCart: (id) => _addToCart('service', id),
              ),
              // Tab ke-3 beda per mode: tamu = Keranjang, admin = Pesanan.
              2 => _isAdmin
                  ? OrdersScreen(
                      orders: _orders,
                      loading: _ordersLoading,
                      error: _ordersError,
                      hasOwnerSession: _ownerEmail != null,
                      savedOwnerEmail: _ownerEmail,
                      onRefresh: _loadOrders,
                      onMarkDone: _markOrderDone,
                      onDelete: _deleteOrder,
                      onOwnerSignIn: _signInOwner,
                    )
                  : CartScreen(
                      cart: _cart,
                      nameOf: itemName,
                      priceOf: itemPrice,
                      waNumber: _waNumber,
                      customerName: _customerName,
                      customerPhone: _customerPhone,
                      onChangeQty: _changeQty,
                      onRemove: _removeItem,
                      onClear: _clearCart,
                      onOpenSettings: _openSettings,
                      onCheckout: _checkout,
                    ),
              _ => const SizedBox.shrink(),
            },
      bottomNavigationBar: BottomNavigationBar(
        currentIndex: _tab,
        onTap: _goToTab,
        selectedItemColor: const Color(0xFF0E6BA8),
        type: BottomNavigationBarType.fixed,
        items: navItems(isAdmin: _isAdmin, cartCount: cartCount),
      ),
    );
  }
}

// ---------------- SPLASH SCREEN ----------------
// Tampil sebentar saat aplikasi dibuka, lalu langsung masuk katalog
// sebagai tamu (pelanggan). Tanpa layar login — admin masuk lewat
// Pengaturan → Masuk sebagai Admin (PIN 4 digit).
class SplashScreen extends StatelessWidget {
  const SplashScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Image.asset(
                'assets/logo_full.webp',
                height: 150,
                fit: BoxFit.contain,
              ),
              const SizedBox(height: 24),
              const Text(
                'ACPM',
                style: TextStyle(
                  fontSize: 64,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF0B3D66),
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'SPESIALIS DEPOT AIR MINUM',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 2,
                  color: Color(0xFF0E6BA8),
                ),
              ),
              const SizedBox(height: 48),
              const CircularProgressIndicator(color: Color(0xFF0E6BA8)),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------- KATALOG ----------------

const List<String> categories = [
  'Semua',
  'Paket Depot',
  'Mesin RO',
  'Sparepart',
  'Pasir & Media',
];

class CatalogScreen extends StatefulWidget {
  const CatalogScreen({
    super.key,
    required this.items,
    required this.onOpenDetail,
    required this.priceOf,
    required this.imageOverrides,
  });
  final List<Product> items;
  final ValueChanged<Product> onOpenDetail;
  final double? Function(Product) priceOf;
  final Map<String, String> imageOverrides;
  @override
  State<CatalogScreen> createState() => _CatalogScreenState();
}

class _CatalogScreenState extends State<CatalogScreen> {
  String _query = '';
  String _category = 'Semua';

  @override
  Widget build(BuildContext context) {
    final shown = widget.items.where((p) {
      final okCat = _category == 'Semua' || p.category == _category;
      final q = _query.toLowerCase();
      final okQuery = q.isEmpty || p.name.toLowerCase().contains(q);
      return okCat && okQuery;
    }).toList();
    return Column(
      children: [
        Container(
          width: double.infinity,
          color: Colors.white,
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Image.asset(
            'assets/logo_full.webp',
            height: 84,
            fit: BoxFit.contain,
          ),
        ),
        Container(
          width: double.infinity,
          color: const Color(0xFF0E6BA8),
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: const Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Anugrah Cahaya Putra Mandiri',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
              SizedBox(height: 4),
              Text(
                'SPESIALIS DEPOT AIR MINUM — katalog produk & paket usaha: sparepart, mesin RO, pasir & media filter.',
                style: TextStyle(color: Colors.white70),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: TextField(
            decoration: const InputDecoration(
              hintText: 'Cari nama produk...',
              prefixIcon: Icon(Icons.search),
              border: OutlineInputBorder(),
            ),
            onChanged: (v) => setState(() => _query = v),
          ),
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: categories.map((c) {
              return Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  label: Text(c),
                  selected: _category == c,
                  onSelected: (_) => setState(() => _category = c),
                ),
              );
            }).toList(),
          ),
        ),
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Text(
            priceDisclaimer,
            style: TextStyle(color: Colors.orange, fontSize: 12),
          ),
        ),
        const SizedBox(height: 4),
        Expanded(
          child: shown.isEmpty
              ? const Center(child: Text('Produk tidak ditemukan.'))
              : ListView.builder(
                  padding: const EdgeInsets.all(16),
                  itemCount: shown.length,
                  itemBuilder: (context, i) {
                    final p = shown[i];
                    final price = widget.priceOf(p);
                    return Card(
                      child: ListTile(
                        leading: ProductImageView(
                          product: p,
                          overrideSource: widget.imageOverrides[p.id],
                          height: 56,
                          width: 56,
                          radius: 8,
                        ),
                        title: Text(p.name),
                        subtitle: Text(
                          '${p.category}${p.unitNote.isEmpty ? '' : ' • ${p.unitNote}'}${p.badge.isEmpty ? '' : '\n${p.badge}'}',
                        ),
                        isThreeLine: p.badge.isNotEmpty,
                        trailing: Text(
                          priceText(price),
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            color: price == null
                                ? Colors.orange
                                : const Color(0xFF0E6BA8),
                          ),
                        ),
                        onTap: () => widget.onOpenDetail(p),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

// ---------------- DETAIL PRODUK ----------------

// Gambar produk: override admin dulu, lalu foto Supabase, lalu ilustrasi kategori.
// [overrideSource] = 'file:<path>' (foto galeri di HP ini), URL gambar,
// atau path aset kategori. Dipakai di halaman detail (besar) dan di
// daftar katalog (kecil, 56x56). File galeri yang sudah tidak ada di HP
// otomatis jatuh kembali ke gambar bawaan.
class ProductImageView extends StatelessWidget {
  const ProductImageView({
    super.key,
    required this.product,
    this.overrideSource,
    this.height = 200,
    this.width,
    this.radius = 12,
  });
  final Product product;
  final String? overrideSource;
  final double height;
  final double? width;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final w = width ?? double.infinity;
    final categoryAsset =
        categoryImage[product.category] ?? 'assets/category_sparepart.webp';
    // Gambar produk sendiri dulu; bila gagal, gambar kategori; lalu ikon.
    final fallback = Image.asset(
      product.imageAsset,
      height: height,
      width: w,
      fit: BoxFit.cover,
      errorBuilder: (_, _, _) => Image.asset(
        categoryAsset,
        height: height,
        width: w,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => Container(
          height: height,
          width: w,
          color: const Color(0xFF0E6BA8),
          child: Icon(
            iconForCategory(product.category),
            color: Colors.white,
            size: 28,
          ),
        ),
      ),
    );
    Widget wrap(Widget child) =>
        ClipRRect(borderRadius: BorderRadius.circular(radius), child: child);
    final override = overrideSource;
    if (override != null && override.isNotEmpty) {
      if (override.startsWith('file:')) {
        final file = File(override.substring(5));
        if (file.existsSync()) {
          return wrap(
            Image.file(
              file,
              height: height,
              width: w,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => fallback,
            ),
          );
        }
        // File sudah tidak ada (mis. data aplikasi dihapus) -> fallback.
      } else if (override.startsWith('http')) {
        return wrap(
          Image.network(
            override,
            height: height,
            width: w,
            fit: BoxFit.cover,
            errorBuilder: (_, _, _) => fallback,
          ),
        );
      } else {
        return wrap(
          Image.asset(
            override,
            height: height,
            width: w,
            fit: BoxFit.cover,
            errorBuilder: (_, _, _) => fallback,
          ),
        );
      }
    }
    final url = product.imageUrl;
    if (url != null && url.isNotEmpty) {
      return wrap(
        Image.network(
          url,
          height: height,
          width: w,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => fallback,
        ),
      );
    }
    return wrap(fallback);
  }
}

class ProductDetailPage extends StatelessWidget {
  const ProductDetailPage({
    super.key,
    required this.product,
    required this.price,
    required this.isOverridden,
    required this.isAdmin,
    this.imageOverride,
    required this.waNumber,
    required this.onAddToCart,
    required this.onSetPrice,
    required this.onResetPrice,
    required this.onSetImage,
    this.ownerEmail,
    this.onOwnerSignIn,
    this.onOwnerSignOut,
    this.onUploadImageToSupabase,
  });
  final Product product;
  final double? price;
  final bool isOverridden;
  final bool isAdmin;
  final String? imageOverride;
  final String waNumber;
  final VoidCallback onAddToCart;
  final ValueChanged<double?> onSetPrice;
  final VoidCallback onResetPrice;
  final ValueChanged<String?> onSetImage;
  // Login pemilik Supabase (untuk upload foto ke Storage). Null = fitur
  // upload tidak tersedia (mis. di test yang tidak memasangnya).
  final String? ownerEmail;
  // Mengembalikan (pesanError, detailTeknis) bila login gagal,
  // (null, null) bila berhasil.
  final Future<(String?, String?)> Function(String email, String password)?
  onOwnerSignIn;
  final Future<void> Function()? onOwnerSignOut;
  // Mengembalikan (berhasil, pesanError). (false, null) = dibatalkan.
  final Future<(bool, String?)> Function()? onUploadImageToSupabase;

  Future<void> _changeImage(BuildContext context) async {
    // URL ditangkap via onChanged, bukan TextEditingController: controller
    // yang di-dispose manual setelah showDialog kembali bisa balapan dengan
    // rebuild saat animasi pop ("used after being disposed").
    var urlText = '';
    // Salinan lokal untuk dialog: berubah setelah login pemilik berhasil,
    // tanpa menunggu halaman detail di-build ulang.
    var ownerEmail = this.ownerEmail;
    var uploading = false;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Ubah Gambar'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: () async {
                      try {
                        final saved = await pickAndSaveProductImage(product.id);
                        if (!context.mounted) return;
                        if (saved == null) return; // pengguna membatalkan
                        onSetImage(saved);
                        Navigator.pop(ctx);
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('Gambar produk diubah dari galeri.'),
                          ),
                        );
                      } catch (_) {
                        if (!context.mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text(
                              'Tidak bisa membuka galeri — periksa izin aplikasi.',
                            ),
                          ),
                        );
                      }
                    },
                    icon: const Icon(Icons.photo_library),
                    label: const Text('Pilih Foto dari Galeri HP'),
                  ),
                ),
                const SizedBox(height: 4),
                const Text(
                  'Foto disimpan di HP ini saja.',
                  style: TextStyle(color: Colors.grey, fontSize: 12),
                ),
                const SizedBox(height: 12),
                const Text(
                  'Pilih gambar kategori:',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                ...categoryImage.entries.map(
                  (e) => ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: Image.asset(
                        e.value,
                        width: 48,
                        height: 48,
                        fit: BoxFit.cover,
                      ),
                    ),
                    title: Text(e.key),
                    onTap: () {
                      onSetImage(e.value);
                      Navigator.pop(ctx);
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Gambar produk diubah.')),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 12),
                const Text(
                  'Atau tempel URL gambar:',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                TextField(
                  onChanged: (v) => urlText = v,
                  keyboardType: TextInputType.url,
                  decoration: const InputDecoration(
                    labelText: 'https://...',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: () {
                      final v = urlText.trim();
                      if (v.isEmpty || !v.startsWith('http')) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('Tempel URL gambar yang valid.'),
                          ),
                        );
                        return;
                      }
                      onSetImage(v);
                      Navigator.pop(ctx);
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Gambar produk diubah.')),
                      );
                    },
                    child: const Text('Pakai URL Ini'),
                  ),
                ),
                const SizedBox(height: 16),
                const Divider(),
                const SizedBox(height: 8),
                const Text(
                  'Untuk semua pelanggan (Supabase):',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                if (ownerEmail != null) ...[
                  Text(
                    'Login sebagai $ownerEmail',
                    style: const TextStyle(color: Colors.green),
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: uploading
                          ? null
                          : () async {
                              final upload = onUploadImageToSupabase;
                              if (upload == null) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text(
                                      'Upload Supabase belum tersedia.',
                                    ),
                                  ),
                                );
                                return;
                              }
                              setDialogState(() => uploading = true);
                              final (ok, err) = await upload();
                              if (!context.mounted) return;
                              setDialogState(() => uploading = false);
                              if (!ok) {
                                if (err != null) {
                                  ScaffoldMessenger.of(
                                    context,
                                  ).showSnackBar(SnackBar(content: Text(err)));
                                }
                                return;
                              }
                              Navigator.pop(ctx);
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text(
                                    'Foto diunggah — semua pelanggan akan melihatnya.',
                                  ),
                                ),
                              );
                            },
                      icon: const Icon(Icons.cloud_upload),
                      label: Text(
                        uploading ? 'Mengunggah…' : 'Upload Foto ke Supabase',
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () async {
                      await onOwnerSignOut?.call();
                      if (!context.mounted) return;
                      setDialogState(() => ownerEmail = null);
                    },
                    child: const Text('Keluar dari Login Pemilik'),
                  ),
                ] else ...[
                  const Text(
                    'Foto yang diunggah tampil di semua HP pelanggan.',
                    style: TextStyle(color: Colors.grey, fontSize: 12),
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: () async {
                        final email = await _showOwnerLoginDialog(context);
                        if (email != null && context.mounted) {
                          setDialogState(() => ownerEmail = email);
                        }
                      },
                      icon: const Icon(Icons.login),
                      label: const Text('Login Pemilik Supabase'),
                    ),
                  ),
                ],
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: TextButton(
                    onPressed: () {
                      onSetImage(null);
                      Navigator.pop(ctx);
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text(
                            'Gambar dikembalikan ke gambar bawaan.',
                          ),
                        ),
                      );
                    },
                    child: const Text('Hapus Perubahan Gambar'),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Tutup'),
            ),
          ],
        ),
      ),
    );
  }

  // Dialog login pemilik Supabase. Mengembalikan email bila login berhasil,
  // null bila dibatalkan. Password tidak disimpan sebagai teks di mana pun.
  // Dialog login pemilik Supabase. Mengembalikan email bila login berhasil,
  // null bila dibatalkan. Password tidak disimpan sebagai teks di mana pun.
  Future<String?> _showOwnerLoginDialog(BuildContext context) {
    return showDialog<String>(
      context: context,
      builder: (ctx) => _OwnerLoginDialog(onSignIn: onOwnerSignIn),
    );
  }

  Future<void> _editPrice(BuildContext context) async {
    final ctrl = TextEditingController(
      text: price == null ? '' : price!.round().toString(),
    );
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Edit Harga'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: ctrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Harga baru (Rp)',
                hintText: 'Kosongkan = Hubungi Kami',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'Harga ini hanya berubah di HP ini (pemilik). Pelanggan melihat harga terbaru setelah Anda mengubahnya.',
              style: TextStyle(color: Colors.grey, fontSize: 12),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text),
            child: const Text('Simpan'),
          ),
        ],
      ),
    );
    if (result == null || !context.mounted) return;
    final trimmed = result.trim();
    if (trimmed.isEmpty) {
      onSetPrice(null);
    } else {
      final v = double.tryParse(
        trimmed.replaceAll('.', '').replaceAll(',', '.'),
      );
      if (v == null || v < 0) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Harga tidak valid.')));
        return;
      }
      onSetPrice(v);
    }
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('Harga diperbarui.')));
  }

  @override
  Widget build(BuildContext context) {
    final message = price == null
        ? 'Halo, saya tertarik dengan ${product.name}. Berapa harganya?'
        : 'Halo, saya tertarik dengan ${product.name} (${formatIDR(price!)}). Apakah masih tersedia?';
    return Scaffold(
      appBar: AppBar(
        title: Text(product.name),
        backgroundColor: const Color(0xFF0E6BA8),
        foregroundColor: Colors.white,
        // Tamu tidak melihat tombol edit sama sekali.
        actions: [
          if (isAdmin)
            IconButton(
              icon: const Icon(Icons.edit),
              tooltip: 'Edit Harga',
              onPressed: () => _editPrice(context),
            ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            ProductImageView(product: product, overrideSource: imageOverride),
            const SizedBox(height: 8),
            const Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.info_outline, size: 16, color: Colors.grey),
                SizedBox(width: 6),
                Expanded(
                  child: Text(
                    imageDisplayNote,
                    style: TextStyle(
                      color: Colors.grey,
                      fontSize: 12,
                      fontStyle: FontStyle.italic,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Chip(label: Text(product.category)),
                if (product.badge.isNotEmpty) ...[
                  const SizedBox(width: 8),
                  Chip(
                    label: Text(product.badge),
                    backgroundColor: Colors.orange.shade100,
                  ),
                ],
                if (isOverridden) ...[
                  const SizedBox(width: 8),
                  const Chip(label: Text('Harga diubah')),
                ],
              ],
            ),
            const SizedBox(height: 8),
            Text(
              product.name,
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            Text(
              priceText(price),
              style: const TextStyle(
                fontSize: 24,
                fontWeight: FontWeight.bold,
                color: Color(0xFF0E6BA8),
              ),
            ),
            if (product.unitNote.isNotEmpty) Text(product.unitNote),
            const SizedBox(height: 8),
            const Text(
              priceDisclaimer,
              style: TextStyle(color: Colors.orange, fontSize: 12),
            ),
            if (product.description.isNotEmpty) ...[
              const SizedBox(height: 16),
              const Text(
                'Deskripsi',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              Text(product.description),
            ],
            if (product.specs.isNotEmpty) ...[
              const SizedBox(height: 16),
              const Text(
                'Spesifikasi Lengkap',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              ...product.specs.map(
                (s) => ListTile(
                  dense: true,
                  leading: const Icon(Icons.check, color: Color(0xFF0E6BA8)),
                  title: Text(s),
                ),
              ),
            ],
            if (product.warranty.isNotEmpty) ...[
              const SizedBox(height: 8),
              Card(
                color: Colors.green.shade50,
                child: ListTile(
                  leading: const Icon(Icons.verified, color: Colors.green),
                  title: const Text('Jaminan Garansi'),
                  subtitle: Text(product.warranty),
                ),
              ),
            ],
            // Hanya admin yang melihat tombol edit harga & gambar.
            if (isAdmin) ...[
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => _editPrice(context),
                      icon: const Icon(Icons.edit),
                      label: const Text('Edit Harga'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (isOverridden)
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () {
                          onResetPrice();
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('Harga dikembalikan ke harga web.'),
                            ),
                          );
                        },
                        icon: const Icon(Icons.restore),
                        label: const Text('Reset ke Harga Web'),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: () => _changeImage(context),
                  icon: const Icon(Icons.image),
                  label: const Text('Ubah Gambar'),
                ),
              ),
            ],
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: onAddToCart,
                icon: const Icon(Icons.add_shopping_cart),
                label: const Text('Tambah ke Keranjang'),
              ),
            ),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: () => showWaDialog(context, waNumber, message),
                icon: const Icon(Icons.chat),
                label: const Text('Pesan via WhatsApp'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// Dialog login pemilik Supabase (widget tersendiri supaya controller
// TextField di-dispose oleh framework saat dialog dilepas, bukan manual
// setelah showDialog kembali — dispose manual bisa balapan dengan rebuild
// saat animasi pop dan memicu "used after being disposed").
class _OwnerLoginDialog extends StatefulWidget {
  const _OwnerLoginDialog({required this.onSignIn});
  // Mengembalikan (pesanError, detailTeknis) bila login gagal,
  // (null, null) bila berhasil.
  final Future<(String?, String?)> Function(String email, String password)?
  onSignIn;
  @override
  State<_OwnerLoginDialog> createState() => _OwnerLoginDialogState();
}

class _OwnerLoginDialogState extends State<_OwnerLoginDialog> {
  final _emailCtrl = TextEditingController(text: 'danryu655@gmail.com');
  final _passCtrl = TextEditingController();
  var _error = '';
  var _detail = '';

  @override
  void dispose() {
    _emailCtrl.dispose();
    _passCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Login Pemilik Supabase'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _emailCtrl,
            keyboardType: TextInputType.emailAddress,
            decoration: const InputDecoration(
              labelText: 'Email pemilik',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _passCtrl,
            obscureText: true,
            decoration: const InputDecoration(
              labelText: 'Password',
              border: OutlineInputBorder(),
            ),
          ),
          if (_error.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(_error, style: const TextStyle(color: Colors.red)),
            if (_detail.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                _detail,
                style: const TextStyle(color: Colors.grey, fontSize: 11),
              ),
            ],
          ],
          const SizedBox(height: 8),
          const Text(
            'Akun ini dibuat di dashboard Supabase (Authentication → Users). '
            'Login sekali saja — sesi tersimpan aman di HP ini.',
            style: TextStyle(color: Colors.grey, fontSize: 12),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Batal'),
        ),
        FilledButton(
          onPressed: () async {
            final email = _emailCtrl.text.trim();
            final pass = _passCtrl.text;
            if (email.isEmpty || pass.isEmpty) {
              setState(() => _error = 'Isi email dan password.');
              return;
            }
            final signIn = widget.onSignIn;
            if (signIn == null) {
              setState(() => _error = 'Login pemilik belum tersedia.');
              return;
            }
            final (err, detail) = await signIn(email, pass);
            if (!context.mounted) return;
            if (err != null) {
              setState(() {
                _error = err;
                _detail = detail ?? '';
              });
              return;
            }
            Navigator.pop(context, email);
          },
          child: const Text('Login'),
        ),
      ],
    );
  }
}

// ---------------- JASA ----------------

class ServicesScreen extends StatelessWidget {
  const ServicesScreen({
    super.key,
    required this.items,
    required this.waNumber,
    required this.onAddToCart,
  });
  final List<ServiceItem> items;
  final String waNumber;
  final ValueChanged<String> onAddToCart;
  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        // Gambar tampil penuh (rasio asli), tidak di-crop — teknisi dan
        // peralatan terlihat utuh.
        ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: Image.asset(
            serviceImage,
            width: double.infinity,
            fit: BoxFit.contain,
          ),
        ),
        const SizedBox(height: 8),
        const Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.info_outline, size: 16, color: Colors.grey),
            SizedBox(width: 6),
            Expanded(
              child: Text(
                imageDisplayNote,
                style: TextStyle(
                  color: Colors.grey,
                  fontSize: 12,
                  fontStyle: FontStyle.italic,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        const Text(
          'Jasa Pemasangan',
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 4),
        const Text(serviceNote, style: TextStyle(color: Colors.orange)),
        const SizedBox(height: 12),
        ...items.map(
          (s) => Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const CircleAvatar(
                      backgroundColor: Color(0xFF0E6BA8),
                      foregroundColor: Colors.white,
                      child: Icon(Icons.build),
                    ),
                    title: Text(
                      s.name,
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    subtitle: Text(s.description),
                    trailing: const Text(
                      'Hubungi Kami',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color: Colors.orange,
                      ),
                    ),
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () => onAddToCart(s.id),
                          icon: const Icon(Icons.add_shopping_cart),
                          label: const Text('Keranjang'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: () => showWaDialog(
                            context,
                            waNumber,
                            'Halo, saya mau tanya jasa ${s.name}. Berapa biayanya?',
                          ),
                          icon: const Icon(Icons.chat),
                          label: const Text('Tanya via WA'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

// ---------------- KERANJANG ----------------

// ---------------- KERANJANG ----------------
// Pelanggan wajib isi nama + nomor HP sebelum pesan — dipakai di pesan
// WhatsApp dan disimpan ke Supabase (tab Pesanan admin). Data tersimpan
// di HP supaya pesanan berikutnya tinggal tekan tombol.
class CartScreen extends StatefulWidget {
  const CartScreen({
    super.key,
    required this.cart,
    required this.nameOf,
    required this.priceOf,
    required this.waNumber,
    required this.customerName,
    required this.customerPhone,
    required this.onChangeQty,
    required this.onRemove,
    required this.onClear,
    required this.onOpenSettings,
    required this.onCheckout,
  });
  final List<CartItem> cart;
  final String Function(CartItem) nameOf;
  final double? Function(CartItem) priceOf;
  final String waNumber;
  final String customerName;
  final String customerPhone;
  final void Function(String key, int delta) onChangeQty;
  final ValueChanged<String> onRemove;
  final VoidCallback onClear;
  final VoidCallback onOpenSettings;
  final Future<void> Function(String name, String phone) onCheckout;

  @override
  State<CartScreen> createState() => _CartScreenState();
}

class _CartScreenState extends State<CartScreen> {
  late final TextEditingController _nameController;
  late final TextEditingController _phoneController;
  String? _formError;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.customerName);
    _phoneController = TextEditingController(text: widget.customerPhone);
  }

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    super.dispose();
  }

  Future<void> _tryCheckout() async {
    final error = validateCustomer(
      _nameController.text,
      _phoneController.text,
    );
    if (error != null) {
      setState(() => _formError = error);
      return;
    }
    setState(() => _formError = null);
    await widget.onCheckout(_nameController.text, _phoneController.text);
  }

  @override
  Widget build(BuildContext context) {
    final cart = widget.cart;
    double total = 0;
    var hasUnpriced = false;
    for (final item in cart) {
      final p = widget.priceOf(item);
      if (p == null) {
        hasUnpriced = true;
      } else {
        total += p * item.qty;
      }
    }
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text(
          'Keranjang',
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 4),
        const Text(
          'Keranjang tersimpan offline di HP.',
          style: TextStyle(color: Colors.grey),
        ),
        const SizedBox(height: 12),
        if (cart.isEmpty)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Center(
              child: Text(
                'Keranjang masih kosong.\nTambahkan produk dari Katalog atau jasa dari tab Jasa.',
              ),
            ),
          ),
        ...cart.map((item) {
          final p = widget.priceOf(item);
          return Card(
            child: ListTile(
              title: Text(widget.nameOf(item)),
              subtitle: Text(
                p == null
                    ? 'Hubungi Kami — harga dikonfirmasi via WA'
                    : '${formatIDR(p)} / item',
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    icon: const Icon(Icons.remove),
                    onPressed: () => widget.onChangeQty(item.key, -1),
                  ),
                  Text(
                    '${item.qty}',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  IconButton(
                    icon: const Icon(Icons.add),
                    onPressed: () => widget.onChangeQty(item.key, 1),
                  ),
                  IconButton(
                    icon: const Icon(Icons.delete, color: Colors.red),
                    onPressed: () => widget.onRemove(item.key),
                  ),
                ],
              ),
            ),
          );
        }),
        if (cart.isNotEmpty) ...[
          const SizedBox(height: 12),
          Card(
            color: const Color(0xFFE3F2FD),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Total (item berhaga):',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                      Text(
                        formatIDR(total),
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 18,
                        ),
                      ),
                    ],
                  ),
                  if (hasUnpriced)
                    const Text(
                      'Ada item "Hubungi Kami" — harganya dikonfirmasi via WA, tidak masuk total.',
                      style: TextStyle(color: Colors.orange, fontSize: 12),
                    ),
                  const SizedBox(height: 4),
                  const Text(
                    priceDisclaimer,
                    style: TextStyle(color: Colors.grey, fontSize: 12),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Data Pemesan',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'Wajib diisi — nama dan nomor HP dikirim ke penjual bersama pesanan.',
                    style: TextStyle(color: Colors.grey, fontSize: 12),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _nameController,
                    textCapitalization: TextCapitalization.words,
                    decoration: const InputDecoration(
                      labelText: 'Nama',
                      hintText: 'Nama Anda',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _phoneController,
                    keyboardType: TextInputType.phone,
                    decoration: const InputDecoration(
                      labelText: 'Nomor HP / WhatsApp',
                      hintText: '08xxxxxxxxxx',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  if (_formError != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      _formError!,
                      style: const TextStyle(color: Colors.red),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: _tryCheckout,
              icon: const Icon(Icons.chat),
              label: const Text('Pesan via WhatsApp'),
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: widget.onClear,
              icon: const Icon(Icons.delete_outline),
              label: const Text('Kosongkan Keranjang'),
            ),
          ),
        ],
        const SizedBox(height: 16),
        Card(
          child: ListTile(
            leading: const Icon(Icons.settings),
            title: const Text('Pengaturan WhatsApp'),
            subtitle: Text('Nomor WA saat ini: ${widget.waNumber}'),
            trailing: const Icon(Icons.chevron_right),
            onTap: widget.onOpenSettings,
          ),
        ),
      ],
    );
  }
}

// ---------------- PESANAN (MODE ADMIN) ----------------
// Daftar pesanan tamu dari Supabase — hanya terlihat di Mode Admin dan
// hanya setelah login sebagai pemilik (nomor HP pelanggan tidak boleh
// bisa dibaca tanpa login). Admin bisa menandai selesai, menghubungi
// pelanggan via WhatsApp, atau menghapus pesanan.
class OrdersScreen extends StatefulWidget {
  const OrdersScreen({
    super.key,
    required this.orders,
    required this.loading,
    required this.error,
    required this.hasOwnerSession,
    required this.savedOwnerEmail,
    required this.onRefresh,
    required this.onMarkDone,
    required this.onDelete,
    required this.onOwnerSignIn,
  });
  final List<CustomerOrder> orders;
  final bool loading;
  final String? error;
  final bool hasOwnerSession;
  final String? savedOwnerEmail;
  final VoidCallback onRefresh;
  final ValueChanged<CustomerOrder> onMarkDone;
  final ValueChanged<CustomerOrder> onDelete;
  final Future<(String?, String?)> Function(String email, String password)
  onOwnerSignIn;

  @override
  State<OrdersScreen> createState() => _OrdersScreenState();
}

class _OrdersScreenState extends State<OrdersScreen> {
  late final TextEditingController _emailController;
  late final TextEditingController _passwordController;
  String? _loginError;
  String? _loginDetail;
  bool _loggingIn = false;
  bool _showLogin = false;

  @override
  void initState() {
    super.initState();
    _emailController = TextEditingController(
      text: widget.savedOwnerEmail ?? '',
    );
    _passwordController = TextEditingController();
  }

  @override
  void didUpdateWidget(OrdersScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Selesai login -> kembali ke daftar pesanan.
    if (widget.hasOwnerSession && !oldWidget.hasOwnerSession) {
      _showLogin = false;
    }
  }

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _login() async {
    setState(() {
      _loggingIn = true;
      _loginError = null;
      _loginDetail = null;
    });
    final (err, detail) = await widget.onOwnerSignIn(
      _emailController.text,
      _passwordController.text,
    );
    if (mounted) {
      setState(() {
        _loggingIn = false;
        _loginError = err;
        _loginDetail = detail;
      });
    }
  }

  Future<void> _confirmDelete(CustomerOrder order) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Hapus pesanan?'),
        content: Text(
          'Pesanan dari ${order.customerName} (${order.customerPhone}) akan dihapus dari Supabase.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Hapus'),
          ),
        ],
      ),
    );
    if (ok == true) widget.onDelete(order);
  }

  @override
  Widget build(BuildContext context) {
    final showLoginForm = !widget.hasOwnerSession || _showLogin;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                'Pesanan',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
              ),
            ),
            if (widget.hasOwnerSession && !showLoginForm)
              IconButton(
                icon: const Icon(Icons.refresh),
                tooltip: 'Muat ulang pesanan',
                onPressed: widget.onRefresh,
              ),
          ],
        ),
        const SizedBox(height: 4),
        const Text(
          'Pesanan tamu yang masuk lewat aplikasi — nama dan nomor HP pelanggan tercatat di sini untuk follow-up.',
          style: TextStyle(color: Colors.grey),
        ),
        const SizedBox(height: 12),
        if (showLoginForm) _buildLoginCard() else _buildList(),
      ],
    );
  }

  Widget _buildLoginCard() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Login sebagai Pemilik',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 4),
            const Text(
              'Pesanan hanya bisa dilihat setelah login sebagai pemilik Supabase — nomor HP pelanggan tidak boleh bisa dibaca sembarang orang. Login memakai email akun pemilik (bukan username dashboard).',
              style: TextStyle(color: Colors.grey, fontSize: 12),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _emailController,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(
                labelText: 'Email pemilik',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _passwordController,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: 'Password',
                border: OutlineInputBorder(),
              ),
            ),
            if (_loginError != null) ...[
              const SizedBox(height: 8),
              Text(_loginError!, style: const TextStyle(color: Colors.red)),
              if (_loginDetail != null) ...[
                const SizedBox(height: 4),
                Text(
                  _loginDetail!,
                  style: const TextStyle(color: Colors.grey, fontSize: 11),
                ),
              ],
            ],
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: _loggingIn ? null : _login,
                child: Text(_loggingIn ? 'Memeriksa...' : 'Login'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildList() {
    if (widget.loading) {
      return const Padding(
        padding: EdgeInsets.all(32),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (widget.error != null) {
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(widget.error!),
              const SizedBox(height: 12),
              Row(
                children: [
                  FilledButton(
                    onPressed: widget.onRefresh,
                    child: const Text('Coba Lagi'),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton(
                    onPressed: () => setState(() => _showLogin = true),
                    child: const Text('Login Ulang'),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    }
    if (widget.orders.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(24),
        child: Center(
          child: Text(
            'Belum ada pesanan.\nPesanan tamu akan muncul di sini setelah mereka checkout.',
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    final newCount = widget.orders.where((o) => !o.isDone).length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${widget.orders.length} pesanan ($newCount baru)',
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 8),
        ...widget.orders.map(_buildOrderCard),
      ],
    );
  }

  Widget _buildOrderCard(CustomerOrder order) {
    final itemsText = order.items.map((e) => '${e.name} x${e.qty}').join(', ');
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    order.customerName,
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 16,
                    ),
                  ),
                ),
                Chip(
                  label: Text(order.isDone ? 'Selesai' : 'Baru'),
                  backgroundColor: order.isDone
                      ? Colors.green.shade100
                      : Colors.orange.shade100,
                ),
              ],
            ),
            const SizedBox(height: 4),
            InkWell(
              onTap: () => launchUrl(
                Uri.parse(
                  'https://wa.me/${normalizeWaPhone(order.customerPhone)}',
                ),
                mode: LaunchMode.externalApplication,
              ),
              child: Row(
                children: [
                  const Icon(Icons.phone, size: 16, color: Color(0xFF0E6BA8)),
                  const SizedBox(width: 4),
                  Text(
                    order.customerPhone,
                    style: const TextStyle(
                      color: Color(0xFF0E6BA8),
                      decoration: TextDecoration.underline,
                    ),
                  ),
                  const SizedBox(width: 4),
                  const Text(
                    '(ketuk untuk WA)',
                    style: TextStyle(color: Colors.grey, fontSize: 12),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 4),
            Text(itemsText),
            if (order.total != null)
              Text(
                'Total: ${formatIDR(order.total!)}',
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
            if (order.createdAt != null)
              Text(
                _formatDate(order.createdAt!.toLocal()),
                style: const TextStyle(color: Colors.grey, fontSize: 12),
              ),
            const SizedBox(height: 8),
            Row(
              children: [
                if (!order.isDone)
                  OutlinedButton.icon(
                    onPressed: () => widget.onMarkDone(order),
                    icon: const Icon(Icons.check, size: 18),
                    label: const Text('Tandai Selesai'),
                  ),
                if (!order.isDone) const SizedBox(width: 8),
                OutlinedButton.icon(
                  onPressed: () => _confirmDelete(order),
                  icon: const Icon(
                    Icons.delete_outline,
                    size: 18,
                    color: Colors.red,
                  ),
                  label: const Text(
                    'Hapus',
                    style: TextStyle(color: Colors.red),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  String _formatDate(DateTime d) {
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'Mei',
      'Jun',
      'Jul',
      'Agu',
      'Sep',
      'Okt',
      'Nov',
      'Des',
    ];
    final hh = d.hour.toString().padLeft(2, '0');
    final mm = d.minute.toString().padLeft(2, '0');
    return '${d.day} ${months[d.month - 1]} ${d.year} $hh:$mm';
  }
}

// ---------------- PENGATURAN ----------------

class SettingsPage extends StatefulWidget {
  const SettingsPage({
    super.key,
    required this.isAdmin,
    required this.waNumber,
    required this.onWaChanged,
    required this.onResetAllPrices,
    required this.overrideCount,
    required this.onEnterAdmin,
    required this.onExitAdmin,
    required this.onSync,
    required this.lastSyncText,
  });
  final bool isAdmin;
  final String waNumber;
  final ValueChanged<String> onWaChanged;
  final VoidCallback onResetAllPrices;
  final int overrideCount;
  final VoidCallback onEnterAdmin;
  final VoidCallback onExitAdmin;
  final Future<String> Function() onSync;
  final String? lastSyncText;
  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late final TextEditingController _wa = TextEditingController(
    text: widget.waNumber,
  );
  bool _syncing = false;

  @override
  void dispose() {
    _wa.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Pengaturan'),
        backgroundColor: const Color(0xFF0E6BA8),
        foregroundColor: Colors.white,
      ),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            // Tamu: nomor WA hanya tampil, tidak bisa diubah.
            // Admin: bisa mengubah nomor WA.
            const Text(
              'Nomor WhatsApp Toko',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            if (!widget.isAdmin) ...[
              Card(
                child: ListTile(
                  leading: const Icon(Icons.chat, color: Color(0xFF0E6BA8)),
                  title: Text(
                    widget.waNumber,
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  subtitle: const Text('Hubungi kami di nomor ini'),
                ),
              ),
            ] else ...[
              TextField(
                controller: _wa,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(
                  labelText: 'Nomor WA (format: 628xxx)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              Card(
                color: Colors.orange.shade50,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(
                    waWarning,
                    style: TextStyle(color: Colors.orange.shade900),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: () {
                    final v = _wa.text.trim();
                    if (v.isEmpty) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('Nomor WA tidak boleh kosong.'),
                        ),
                      );
                      return;
                    }
                    widget.onWaChanged(v);
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Nomor WA disimpan di HP ini.'),
                      ),
                    );
                  },
                  icon: const Icon(Icons.save),
                  label: const Text('Simpan Nomor WA'),
                ),
              ),
            ],
            const SizedBox(height: 24),
            const Text(
              'Harga Produk',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            const Text(priceDisclaimer),
            if (widget.isAdmin) ...[
              const SizedBox(height: 8),
              Text(
                'Harga bisa diubah pemilik di halaman detail produk (ikon pensil), tanpa rebuild. Saat ini ${widget.overrideCount} produk harganya diubah dari harga web.',
              ),
              const SizedBox(height: 8),
              const Text(
                'Harga yang tampil ke semua pelanggan berasal dari Supabase. Ubah harga lewat web dashboard admin atau dari aplikasi ini — bila sudah login sebagai pemilik, perubahan tersimpan ke Supabase dan tampil di semua HP pelanggan. Bila belum login pemilik, perubahan harga di aplikasi ini hanya berlaku di HP ini. Tamu tidak bisa mengubah apa pun.',
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: () {
                    widget.onResetAllPrices();
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Semua harga dikembalikan ke harga web.'),
                      ),
                    );
                    Navigator.pop(context);
                  },
                  icon: const Icon(Icons.restore),
                  label: const Text('Reset Semua Harga ke Harga Web'),
                ),
              ),
            ],
            const SizedBox(height: 24),
            const Text(
              'Sinkronisasi',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            const Text(
              'Ambil harga, gambar, dan katalog terbaru dari web dashboard (Supabase). Aplikasi juga mengambil data terbaru sendiri setiap kali dibuka atau kembali dari latar — tombol ini untuk memaksa sinkron sekarang dan melihat hasilnya.',
            ),
            const SizedBox(height: 8),
            Text(
              'Terakhir sinkron: ${widget.lastSyncText ?? 'belum pernah'}',
              style: const TextStyle(color: Colors.grey),
            ),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _syncing
                    ? null
                    : () async {
                        setState(() => _syncing = true);
                        final messenger = ScaffoldMessenger.of(context);
                        final msg = await widget.onSync();
                        if (!mounted) return;
                        setState(() => _syncing = false);
                        messenger.showSnackBar(
                          SnackBar(
                            content: Text(msg),
                            duration: const Duration(seconds: 5),
                          ),
                        );
                      },
                icon: _syncing
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.sync),
                label: Text(
                  _syncing ? 'Menyinkronkan…' : 'Sinkronkan Sekarang',
                ),
              ),
            ),
            const SizedBox(height: 24),
            const Text(
              'Tentang',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            const Text(
              'Anugrah Cahaya Putra Mandiri — Spesialis Depot Air Minum.\nAplikasi katalog offline: produk, jasa pemasangan, dan keranjang. Pesanan dikirim via WhatsApp.',
            ),
            const SizedBox(height: 8),
            const Text(
              priceDisclaimer,
              style: TextStyle(color: Colors.grey, fontSize: 12),
            ),
            const SizedBox(height: 24),
            const Text(
              'Mode Admin',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            if (widget.isAdmin) ...[
              const Card(
                color: Color(0xFFE3F2FD),
                child: ListTile(
                  leading: Icon(
                    Icons.admin_panel_settings,
                    color: Color(0xFF0E6BA8),
                  ),
                  title: Text('Mode Admin aktif'),
                  subtitle: Text(
                    'Anda bisa mengubah harga, gambar produk, dan nomor WA. Mode ini berakhir saat aplikasi ditutup.',
                  ),
                ),
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: () {
                    widget.onExitAdmin();
                    Navigator.pop(context);
                  },
                  icon: const Icon(Icons.logout),
                  label: const Text('Keluar dari Mode Admin'),
                ),
              ),
            ] else ...[
              const Text(
                'Anda sedang dalam Mode Tamu. Masuk sebagai Admin untuk mengubah harga, gambar produk, dan nomor WA.',
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: widget.onEnterAdmin,
                  icon: const Icon(Icons.lock),
                  label: const Text('Masuk sebagai Admin'),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
