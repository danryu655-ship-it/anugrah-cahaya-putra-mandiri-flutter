// Pesanan tamu ACPM (v1.0.0+14).
//
// Alur: pelanggan mengisi keranjang -> wajib isi nama + nomor HP ->
// pesanan dikirim via WhatsApp ke penjual DAN disimpan ke Supabase
// (tabel acpm_orders) agar admin bisa melihat + follow-up dari tab
// Pesanan (khusus Mode Admin).
//
// Privasi: nomor HP pelanggan hanya boleh dibaca pemilik (role
// authenticated) — policy RLS tabel hanya mengizinkan INSERT publik,
// SELECT/UPDATE/DELETE hanya authenticated.

/// Satu baris item dalam pesanan (nama + jumlah + harga satuan saat pesan).
class OrderItem {
  const OrderItem({
    required this.id,
    required this.name,
    required this.qty,
    required this.price,
  });
  final String id;
  final String name;
  final int qty;
  final double? price; // null = Hubungi Kami

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'qty': qty,
    'price': price,
  };

  factory OrderItem.fromJson(Map<String, dynamic> j) => OrderItem(
    id: j['id'] as String? ?? '',
    name: j['name'] as String? ?? '',
    qty: (j['qty'] as num? ?? 1).toInt(),
    price: (j['price'] as num?)?.toDouble(),
  );
}

/// Satu pesanan tamu.
class CustomerOrder {
  const CustomerOrder({
    this.id,
    required this.customerName,
    required this.customerPhone,
    required this.items,
    required this.total,
    this.status = 'baru',
    this.createdAt,
  });
  final String? id; // uuid dari Supabase (null sebelum tersimpan)
  final String customerName;
  final String customerPhone;
  final List<OrderItem> items;
  final double? total; // null bila semua item Hubungi Kami
  final String status; // 'baru' | 'selesai'
  final DateTime? createdAt;

  bool get isDone => status == 'selesai';

  /// Body untuk INSERT ke Supabase (id + created_at dibuat server).
  Map<String, dynamic> toInsertJson() => {
    'customer_name': customerName,
    'customer_phone': customerPhone,
    'items': items.map((e) => e.toJson()).toList(),
    'total': total,
  };

  factory CustomerOrder.fromJson(Map<String, dynamic> j) {
    final rawItems = j['items'];
    final items = rawItems is List
        ? rawItems
              .map((e) => OrderItem.fromJson(e as Map<String, dynamic>))
              .toList()
        : <OrderItem>[];
    return CustomerOrder(
      id: j['id'] as String?,
      customerName: j['customer_name'] as String? ?? '',
      customerPhone: j['customer_phone'] as String? ?? '',
      items: items,
      total: (j['total'] as num?)?.toDouble(),
      status: j['status'] as String? ?? 'baru',
      createdAt: j['created_at'] == null
          ? null
          : DateTime.tryParse(j['created_at'] as String),
    );
  }
}

/// Ubah nomor HP pelanggan ke format internasional untuk wa.me:
/// '0812...' -> '62812...', '+62812...' -> '62812...'.
String normalizeWaPhone(String phone) {
  final digits = phone.replaceAll(RegExp(r'[^0-9]'), '');
  if (digits.startsWith('0')) return '62${digits.substring(1)}';
  return digits;
}

/// Validasi data pemesan. Mengembalikan pesan error (Indonesia) atau null
/// bila sudah benar. Nama wajib diisi; nomor HP wajib angka (boleh diawali
/// + / 0) minimal 9 digit.
String? validateCustomer(String name, String phone) {
  if (name.trim().isEmpty) return 'Nama wajib diisi.';
  final digits = phone.replaceAll(RegExp(r'[^0-9]'), '');
  if (digits.isEmpty) return 'Nomor HP wajib diisi.';
  if (digits.length < 9) return 'Nomor HP tidak lengkap (minimal 9 digit).';
  return null;
}

/// Pesan WhatsApp pesanan — nama + nomor HP pemesan selalu di atas agar
/// penjual langsung tahu siapa yang memesan dan bisa follow-up.
/// `totalLine` sudah diformat pemanggil (mis. 'Total (item berhaga):
/// Rp18.000.000') atau null bila tidak ada item berhaga.
String buildOrderMessage({
  required String customerName,
  required String customerPhone,
  required List<String> itemLines,
  required String? totalLine,
  required bool hasUnpriced,
  required String priceDisclaimer,
}) {
  final lines = <String>[
    'Halo, saya mau pesan dari Anugrah Cahaya Putra Mandiri:',
    '',
    'Nama: $customerName',
    'No. HP: $customerPhone',
    '',
    ...itemLines,
  ];
  if (totalLine != null) lines.add(totalLine);
  if (hasUnpriced) {
    lines.add('Item "Hubungi Kami" harganya dikonfirmasi via WA.');
  }
  lines.add(priceDisclaimer);
  return lines.join('\n');
}
