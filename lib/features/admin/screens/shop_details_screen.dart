// lib/features/admin/screens/shop_details_screen.dart
// Admin view of a verified shop. Opens when an admin taps a shop card.

import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:saloon_app/core/services/media_upload_service.dart';

class ShopDetailsScreen extends StatefulWidget {
  final String ownerId;
  const ShopDetailsScreen({super.key, required this.ownerId});

  @override
  State<ShopDetailsScreen> createState() => _ShopDetailsScreenState();
}

class _ShopData {
  final Map<String, dynamic> owner;
  final Map<String, dynamic> user;
  final Map<String, dynamic> priv;
  final List<Map<String, dynamic>> services;
  const _ShopData({required this.owner, required this.user, required this.priv, required this.services});
}

class _ShopDetailsScreenState extends State<ShopDetailsScreen> {
  late final Future<_ShopData> _future = _load();

  Future<_ShopData> _load() async {
    final db = FirebaseFirestore.instance;
    final ownerSnap = await db.collection('owners').doc(widget.ownerId).get();
    final userSnap = await db.collection('users').doc(widget.ownerId).get();
    final privSnap = await db.collection('owner_private').doc(widget.ownerId).get();
    final servicesSnap = await db.collection('services').where('ownerId', isEqualTo: widget.ownerId).get();
    return _ShopData(
      owner: ownerSnap.data() ?? {},
      user: userSnap.data() ?? {},
      priv: privSnap.data() ?? {},
      services: servicesSnap.docs.map((d) => d.data()).toList(),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF7F7FA),
      appBar: AppBar(
        title: const Text('Shop details'),
        backgroundColor: Colors.white,
        foregroundColor: Colors.black87,
        elevation: 0,
      ),
      body: FutureBuilder<_ShopData>(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snap.hasError || snap.data == null) {
            return const Center(child: Text('Could not load this shop.'));
          }
          final d = snap.data!;
          if (d.owner['status'] != 'approved') {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Text(
                  'This shop is not verified yet.\nStatus: ${d.owner['status'] ?? 'unknown'}',
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 15, color: Colors.grey),
                ),
              ),
            );
          }
          return _content(d);
        },
      ),
    );
  }

  Widget _content(_ShopData d) {
    final lat = d.owner['lat'] as num?;
    final lng = d.owner['lng'] as num?;
    final address = (d.owner['address'] ?? d.owner['salonAddress'] ?? '').toString();

    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        _card(
          child: Row(
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  gradient: LinearGradient(colors: [Colors.blue.shade400, Colors.blue.shade600]),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: const Icon(Icons.store, color: Colors.white, size: 28),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(d.owner['salonName']?.toString() ?? 'Unnamed shop',
                        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 18)),
                    const SizedBox(height: 4),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: Colors.green.shade50,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: Colors.green.shade200),
                      ),
                      child: Text('Verified', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Colors.green.shade700)),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        _section('Owner', [
          _row('Name', d.owner['fullName']?.toString() ?? '-'),
          _row('Email', d.user['email']?.toString() ?? '-'),
          _row('Phone', (d.user['phone'] ?? d.owner['phone'] ?? '-').toString()),
        ]),

        _section('Location', [
          _row('Address', address.isEmpty ? '-' : address),
          if (lat != null && lng != null) ...[
            _row('Coordinates', '${lat.toStringAsFixed(6)}, ${lng.toStringAsFixed(6)}'),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: () => launchUrl(
                  Uri.parse('https://www.google.com/maps/search/?api=1&query=$lat,$lng'),
                  mode: LaunchMode.externalApplication,
                ),
                icon: const Icon(Icons.map, size: 16),
                label: const Text('Open in Google Maps'),
              ),
            ),
          ],
        ]),

        _section('Services (${d.services.length})', [
          if (d.services.isEmpty) const Text('No services added.', style: TextStyle(color: Colors.grey)),
          for (final s in d.services)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  const Icon(Icons.content_cut, size: 16, color: Colors.grey),
                  const SizedBox(width: 8),
                  Expanded(child: Text((s['name'] ?? s['serviceName'] ?? 'Service').toString(),
                      style: const TextStyle(fontWeight: FontWeight.w600))),
                  Text('Rs. ${s['price'] ?? '-'}'),
                  const SizedBox(width: 10),
                  Text('${s['duration'] ?? s['durationMinutes'] ?? '-'} min',
                      style: const TextStyle(color: Colors.grey, fontSize: 12)),
                ],
              ),
            ),
        ]),

        _section('Opening hours', [
          _hours(d.owner['workingHours'] ?? d.owner['openingHours']),
        ]),

        _section('Documents', [
          _docTile('CNIC front', d.priv['cnicFront'] ?? d.owner['cnicFront']),
          const SizedBox(height: 12),
          _docTile('CNIC back', d.priv['cnicBack'] ?? d.owner['cnicBack']),
          const SizedBox(height: 12),
          _docTile('Shop licence', d.priv['shopLicense'] ?? d.owner['shopLicense']),
          const SizedBox(height: 12),
          _docTile('Shop outside photo', d.owner['shopOutsidePhoto']),
        ]),
        const SizedBox(height: 30),
      ],
    );
  }

  // ---------- helpers ----------

  Widget _card({required Widget child}) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.grey.shade200),
      ),
      child: child,
    );
  }

  Widget _section(String title, List<Widget> children) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: _card(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
            const SizedBox(height: 10),
            ...children,
          ],
        ),
      ),
    );
  }

  Widget _row(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 110, child: Text(label, style: const TextStyle(fontSize: 12, color: Colors.grey))),
          Expanded(child: Text(value, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500))),
        ],
      ),
    );
  }

  Widget _hours(dynamic hours) {
    if (hours is Map) {
      return Column(
        children: hours.entries.map((e) => _row(e.key.toString(), e.value.toString())).toList(),
      );
    }
    return Text(hours?.toString() ?? 'Not set', style: const TextStyle(fontSize: 13));
  }

  Widget _docTile(String label, dynamic path) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Colors.grey)),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: _image(path?.toString()),
        ),
      ],
    );
  }

  Widget _image(String? path) {
    if (path == null || path.isEmpty) return _placeholder('No file uploaded');
    if (path.startsWith('http')) {
      return Image.network(path, height: 180, width: double.infinity, fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => _placeholder('Could not load'));
    }
    // Private documents are stored as paths; get a short-lived link for them.
    return FutureBuilder<String>(
      future: MediaUploadService.signedUrlFor(path),
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) return _placeholder('Loading...', loading: true);
        if (snap.hasError || snap.data == null) return _placeholder('Could not load');
        return Image.network(snap.data!, height: 180, width: double.infinity, fit: BoxFit.cover,
            errorBuilder: (_, __, ___) => _placeholder('Could not load'));
      },
    );
  }

  Widget _placeholder(String text, {bool loading = false}) {
    return Container(
      height: 180,
      width: double.infinity,
      color: Colors.grey.shade100,
      child: Center(
        child: loading
            ? const CircularProgressIndicator(strokeWidth: 2)
            : Text(text, style: const TextStyle(color: Colors.grey, fontSize: 12)),
      ),
    );
  }
}