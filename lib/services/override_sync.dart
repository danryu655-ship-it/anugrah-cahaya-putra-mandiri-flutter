// Rekonsiliasi override lokal admin dengan katalog Supabase.
// Supabase adalah sumber kebenaran (web dashboard + APK membaca dari
// sana). Override lokal dipertahankan hanya bila nilainya sudah sama
// dengan Supabase (sudah sinkron) atau produknya tidak ada di katalog
// Supabase. Bila berbeda, nilai Supabase yang menang — jadi harga/gambar
// yang diubah dari web dashboard tampil di APK.
// Foto galeri lokal ('file:...') SELALU dipertahankan: foto itu hanya
// ada di HP ini, tidak ada salinannya di Supabase.
import '../data/products.dart';

Map<String, double?> reconcilePriceOverrides(
  Map<String, double?> overrides,
  List<Product> remote,
) {
  final remoteById = {for (final p in remote) p.id: p};
  return {
    for (final e in overrides.entries)
      if (!remoteById.containsKey(e.key) || remoteById[e.key]!.price == e.value)
        e.key: e.value,
  };
}

Map<String, String> reconcileImageOverrides(
  Map<String, String> overrides,
  List<Product> remote,
) {
  final remoteById = {for (final p in remote) p.id: p};
  return {
    for (final e in overrides.entries)
      if (e.value.startsWith('file:') ||
          !remoteById.containsKey(e.key) ||
          remoteById[e.key]!.imageUrl == e.value)
        e.key: e.value,
  };
}
