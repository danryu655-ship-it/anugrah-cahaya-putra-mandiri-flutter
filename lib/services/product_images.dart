// Gambar produk dari galeri HP (admin).
// Foto yang dipilih disalin ke folder dokumen aplikasi supaya tetap ada
// walau cache galeri dibersihkan — bukan sekadar menunjuk path cache.
// Override yang disimpan berbentuk 'file:<path absolut>' dan hanya
// berlaku di HP ini (sama seperti override harga & URL gambar).
import 'dart:io';

import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';

/// Pilih satu foto dari galeri HP (tanpa menyimpan). Null bila dibatalkan.
Future<File?> pickGalleryImageFile() async {
  final picker = ImagePicker();
  final picked = await picker.pickImage(
    source: ImageSource.gallery,
    maxWidth: 1200,
    imageQuality: 85,
  );
  if (picked == null) return null;
  return File(picked.path);
}

/// Pilih foto dari galeri HP lalu simpan salinannya di
/// <dokumen aplikasi>/acpm_images/<productId>.<ext>.
/// Mengembalikan 'file:<path>' untuk disimpan sebagai override gambar,
/// atau null bila pengguna membatalkan pemilihan.
Future<String?> pickAndSaveProductImage(String productId) async {
  final picked = await pickGalleryImageFile();
  if (picked == null) return null;
  final dir = await getApplicationDocumentsDirectory();
  final imagesDir = Directory('${dir.path}/acpm_images');
  if (!await imagesDir.exists()) await imagesDir.create(recursive: true);
  final ext = picked.path.split('.').last.toLowerCase();
  final safeExt = ['jpg', 'jpeg', 'png', 'webp'].contains(ext) ? ext : 'jpg';
  final target = File('${imagesDir.path}/$productId.$safeExt');
  await picked.copy(target.path);
  return 'file:${target.path}';
}
