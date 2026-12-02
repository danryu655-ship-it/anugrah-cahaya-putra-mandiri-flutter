// Cache katalog Supabase terakhir yang berhasil dimuat.
// Tujuannya: APK pelanggan menampilkan DISPLAY DARI WEB — bahkan saat
// offline, yang tampil adalah snapshot web terakhir, bukan data bawaan
// lama yang dikemas di dalam APK. Setiap kali katalog Supabase berhasil
// dimuat, snapshot ini diperbarui.
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../data/products.dart';

const String _kRemoteProducts = 'acpm_remote_products';
const String _kRemoteServices = 'acpm_remote_services';

String encodeProducts(List<Product> items) =>
    jsonEncode(items.map((p) => p.toJson()).toList());

String encodeServices(List<ServiceItem> items) =>
    jsonEncode(items.map((s) => s.toJson()).toList());

List<Product>? decodeProducts(String? raw) {
  if (raw == null || raw.isEmpty) return null;
  try {
    final list = jsonDecode(raw) as List;
    final items = list
        .map((e) => Product.fromJson(e as Map<String, dynamic>))
        .where((p) => p.id.isNotEmpty && p.name.isNotEmpty)
        .toList();
    return items.isEmpty ? null : items;
  } catch (_) {
    return null;
  }
}

List<ServiceItem>? decodeServices(String? raw) {
  if (raw == null || raw.isEmpty) return null;
  try {
    final list = jsonDecode(raw) as List;
    final items = list
        .map((e) => ServiceItem.fromJson(e as Map<String, dynamic>))
        .where((s) => s.id.isNotEmpty && s.name.isNotEmpty)
        .toList();
    return items.isEmpty ? null : items;
  } catch (_) {
    return null;
  }
}

Future<void> saveRemoteProducts(
  SharedPreferences prefs,
  List<Product> items,
) async {
  await prefs.setString(_kRemoteProducts, encodeProducts(items));
}

Future<void> saveRemoteServices(
  SharedPreferences prefs,
  List<ServiceItem> items,
) async {
  await prefs.setString(_kRemoteServices, encodeServices(items));
}

List<Product>? loadCachedProducts(SharedPreferences prefs) =>
    decodeProducts(prefs.getString(_kRemoteProducts));

List<ServiceItem>? loadCachedServices(SharedPreferences prefs) =>
    decodeServices(prefs.getString(_kRemoteServices));
