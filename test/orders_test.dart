// Pengujian pesanan tamu (v1.0.0+14): model, validasi, pesan WA,
// normalisasi nomor HP, navbar admin 4 item, form checkout, dan
// tampilan tab Pesanan.
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anugrah_cahaya/data/orders.dart';
import 'package:anugrah_cahaya/main.dart';
import 'package:anugrah_cahaya/services/supabase_owner.dart';

void main() {
  test('CustomerOrder round-trip JSON', () {
    const order = CustomerOrder(
      id: 'abc',
      customerName: 'Budi',
      customerPhone: '081234567890',
      items: [
        OrderItem(
          id: 'karbon-filter',
          name: 'Karbon Filter',
          qty: 2,
          price: 65000,
        ),
        OrderItem(
          id: 'paket-ro',
          name: 'Paket Depot Air RO',
          qty: 1,
          price: null,
        ),
      ],
      total: 130000,
      status: 'baru',
    );
    final restored = CustomerOrder.fromJson({
      'id': 'abc',
      'customer_name': 'Budi',
      'customer_phone': '081234567890',
      'items': order.items.map((e) => e.toJson()).toList(),
      'total': 130000,
      'status': 'baru',
      'created_at': '2026-12-03T00:00:00Z',
    });
    expect(restored.customerName, 'Budi');
    expect(restored.items.length, 2);
    expect(restored.items.first.price, 65000);
    expect(restored.items.last.price, isNull);
    expect(restored.total, 130000);
    expect(restored.isDone, isFalse);
    expect(restored.createdAt, isNotNull);
  });

  test('toInsertJson tidak membawa id/status/created_at', () {
    const order = CustomerOrder(
      customerName: 'Budi',
      customerPhone: '081234567890',
      items: [OrderItem(id: 'x', name: 'X', qty: 1, price: 1000)],
      total: 1000,
    );
    final json = order.toInsertJson();
    expect(json.containsKey('id'), isFalse);
    expect(json['customer_name'], 'Budi');
    expect(json['items'], isNotEmpty);
  });

  test('validateCustomer: nama + HP wajib, HP minimal 9 digit', () {
    expect(validateCustomer('', '081234567890'), 'Nama wajib diisi.');
    expect(validateCustomer('Budi', ''), 'Nomor HP wajib diisi.');
    expect(validateCustomer('Budi', '0812'), contains('tidak lengkap'));
    expect(validateCustomer('Budi', '081234567890'), isNull);
    expect(validateCustomer('Budi', '+62 812-3456-7890'), isNull);
  });

  test('buildOrderMessage mencantumkan nama + HP di atas item', () {
    final msg = buildOrderMessage(
      customerName: 'Budi',
      customerPhone: '081234567890',
      itemLines: ['- Karbon Filter x2 = Rp130.000'],
      totalLine: 'Total (item berhaga): Rp130.000',
      hasUnpriced: false,
      priceDisclaimer: 'Harga dapat berubah.',
    );
    expect(
      msg.indexOf('Nama: Budi'),
      lessThan(msg.indexOf('- Karbon Filter')),
    );
    expect(msg, contains('No. HP: 081234567890'));
    expect(msg, contains('Total (item berhaga): Rp130.000'));
  });

  test('normalizeWaPhone: 08.. -> 62.., +62.. -> 62..', () {
    expect(normalizeWaPhone('081234567890'), '6281234567890');
    expect(normalizeWaPhone('+62 812-3456-7890'), '6281234567890');
    expect(normalizeWaPhone('6281234567890'), '6281234567890');
  });

  test('navbar: tamu = Katalog/Jasa/Keranjang, admin = Katalog/Jasa/Pesanan', () {
    final guest = navItems(isAdmin: false, cartCount: 2);
    expect(
      guest.map((e) => e.label as String).toList(),
      ['Katalog', 'Jasa', 'Keranjang (2)'],
    );
    final admin = navItems(isAdmin: true, cartCount: 2);
    expect(
      admin.map((e) => e.label as String).toList(),
      ['Katalog', 'Jasa', 'Pesanan'],
    );
  });

  testWidgets('checkout tanpa nama: error tampil, WA tidak dibuka', (
    tester,
  ) async {
    var checkoutCalled = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CartScreen(
            cart: [CartItem(kind: 'product', id: 'karbon-filter', qty: 1)],
            nameOf: (_) => 'Karbon Filter',
            priceOf: (_) => 65000,
            waNumber: '6281234567890',
            customerName: '',
            customerPhone: '',
            onChangeQty: (_, _) {},
            onRemove: (_) {},
            onClear: () {},
            onOpenSettings: () {},
            onCheckout: (_, _) async {
              checkoutCalled = true;
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Data Pemesan'), findsOneWidget);
    await tester.ensureVisible(find.text('Pesan via WhatsApp'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pesan via WhatsApp'));
    await tester.pumpAndSettle();
    expect(find.text('Nama wajib diisi.'), findsOneWidget);
    expect(checkoutCalled, isFalse);
  });

  test('ownerLoginErrorMessage membedakan timeout / tidak terjangkau', () {
    expect(
      ownerLoginErrorMessage(TimeoutException('lambat')),
      contains('terlalu lambat'),
    );
    expect(
      ownerLoginErrorMessage(const SocketException('gagal DNS')),
      contains('tidak ditemukan'),
    );
    expect(
      ownerLoginErrorMessage(
        OwnerAuthError('Email atau password pemilik salah.'),
      ),
      'Email atau password pemilik salah.',
    );
  });

  testWidgets('OrdersScreen: form login pemilik bila belum login', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: OrdersScreen(
          orders: const [],
          loading: false,
          error: null,
          hasOwnerSession: false,
          savedOwnerEmail: null,
          onRefresh: () {},
          onMarkDone: (_) {},
          onDelete: (_) {},
          onOwnerSignIn: (_, _) async => (null, null),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Pesanan'), findsOneWidget);
    expect(find.text('Login sebagai Pemilik'), findsOneWidget);
    expect(find.text('Email pemilik'), findsOneWidget);
  });

  testWidgets('OrdersScreen: login gagal tampilkan pesan + detail teknis', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: OrdersScreen(
          orders: const [],
          loading: false,
          error: null,
          hasOwnerSession: false,
          savedOwnerEmail: null,
          onRefresh: () {},
          onMarkDone: (_) {},
          onDelete: (_) {},
          onOwnerSignIn: (_, _) async => (
            'Email atau password pemilik salah.',
            "SocketException: Failed host lookup: 'acpm-supabase-relay.danryu655.workers.dev'",
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byType(TextField).first,
      'danryu655@gmail.com',
    );
    await tester.enterText(find.byType(TextField).last, 'salah');
    await tester.ensureVisible(find.text('Login'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Login'));
    await tester.pumpAndSettle();
    expect(find.text('Email atau password pemilik salah.'), findsOneWidget);
    expect(find.textContaining('SocketException'), findsOneWidget);
  });

  testWidgets('OrdersScreen: daftar pesanan tampil dengan nama + HP', (
    tester,
  ) async {
    const orders = [
      CustomerOrder(
        id: 'o1',
        customerName: 'Budi',
        customerPhone: '081234567890',
        items: [
          OrderItem(
            id: 'karbon-filter',
            name: 'Karbon Filter',
            qty: 2,
            price: 65000,
          ),
        ],
        total: 130000,
        status: 'baru',
      ),
    ];
    await tester.pumpWidget(
      MaterialApp(
        home: OrdersScreen(
          orders: orders,
          loading: false,
          error: null,
          hasOwnerSession: true,
          savedOwnerEmail: 'danryu655@gmail.com',
          onRefresh: () {},
          onMarkDone: (_) {},
          onDelete: (_) {},
          onOwnerSignIn: (_, _) async => (null, null),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Budi'), findsOneWidget);
    expect(find.text('081234567890'), findsOneWidget);
    expect(find.text('Baru'), findsOneWidget);
    expect(find.text('Tandai Selesai'), findsOneWidget);
    expect(find.text('1 pesanan (1 baru)'), findsOneWidget);
  });
}
