import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:get/get.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';
import 'package:saloon_app/features/admin/theme/admin_colors.dart';
import 'package:saloon_app/features/admin/controllers/admin_controller.dart';
import 'package:saloon_app/features/admin/widgets/admin_scaffold.dart';
import 'package:saloon_app/core/services/media_upload_service.dart';

class SalonVerificationScreen extends StatelessWidget {
  const SalonVerificationScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final adminController = Get.find<AdminController>();

    return AdminScaffold(
      title: "Salon Verification",
      body: StreamBuilder<QuerySnapshot>(
        stream: FirebaseFirestore.instance
            .collection('owners')
            .where('status', isEqualTo: 'pending')
            .where('isCompleted', isEqualTo: true)
            .snapshots(),
        builder: (context, snapshot) {
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final pendingOwners = snapshot.data!.docs;
          if (pendingOwners.isEmpty) {
            return const Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.verified_user, size: 64, color: Colors.grey),
                  SizedBox(height: 16),
                  Text('No pending verifications', style: TextStyle(color: Colors.grey, fontSize: 16)),
                  SizedBox(height: 4),
                  Text('New salon registrations will appear here', style: TextStyle(color: Colors.grey, fontSize: 12)),
                ],
              ),
            );
          }

          return ListView.builder(
            padding: const EdgeInsets.all(24),
            itemCount: pendingOwners.length,
            itemBuilder: (context, index) {
              final data = pendingOwners[index].data() as Map<String, dynamic>;
              return _buildVerificationCard(context, adminController, pendingOwners[index].id, data);
            },
          );
        },
      ),
    );
  }

  // Helper to get image widget from any source
  Widget _getImageWidget(String? imagePath, {double? width, double? height, BoxFit fit = BoxFit.cover}) {
    if (imagePath == null || imagePath.isEmpty) {
      return Container(
        width: width, height: height,
        color: Colors.grey.shade200,
        child: Icon(Icons.image, size: (width ?? 40) * 0.5, color: Colors.grey),
      );
    }

    // Private documents are stored as storage paths: fetch a short-lived signed link.
    if (!imagePath.startsWith('http') && !imagePath.startsWith('data:image')) {
      return FutureBuilder<String>(
        future: MediaUploadService.signedUrlFor(imagePath),
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return Container(width: width, height: height, color: Colors.grey.shade200,
                child: const Center(child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))));
          }
          if (snap.hasError || snap.data == null) {
            return Container(width: width, height: height, color: Colors.grey.shade200, child: const Icon(Icons.broken_image, color: Colors.grey));
          }
          return Image.network(snap.data!, width: width, height: height, fit: fit,
              errorBuilder: (c, e, s) => Container(width: width, height: height, color: Colors.grey.shade200, child: const Icon(Icons.broken_image, color: Colors.grey)));
        },
      );
    }

    if (imagePath.startsWith('http')) {
      return Image.network(imagePath, width: width, height: height, fit: fit,
          errorBuilder: (c, e, s) => Container(width: width, height: height, color: Colors.grey.shade200, child: const Icon(Icons.broken_image, color: Colors.grey)));
    }

    if (imagePath.startsWith('data:image')) {
      try {
        final base64String = imagePath.contains(',') ? imagePath.split(',').last : imagePath;
        final bytes = base64Decode(base64String);
        return Image.memory(bytes, width: width, height: height, fit: fit,
            errorBuilder: (c, e, s) => Container(width: width, height: height, color: Colors.grey.shade200, child: const Icon(Icons.broken_image, color: Colors.grey)));
      } catch (e) {
        return Container(width: width, height: height, color: Colors.grey.shade200, child: const Icon(Icons.broken_image, color: Colors.grey));
      }
    }

    return Container(width: width, height: height, color: Colors.grey.shade200, child: const Icon(Icons.image, color: Colors.grey));
  }

  Widget _buildVerificationCard(BuildContext context, AdminController controller, String docId, Map<String, dynamic> data) {
    // ✅ FIX: Get values with proper fallbacks
    final salonName = data['salonName'] ?? data['name'] ?? 'Unknown Salon';
    final ownerName = data['ownerName'] ?? data['fullName'] ?? data['name'] ?? 'Unknown Owner';
    final phoneNumber = data['phoneNumber'] ?? data['phone'] ?? 'N/A';
    final address = data['address'] ?? data['location'] ?? 'N/A';

    // Get services safely
    List services = [];
    if (data['services'] != null && data['services'] is List) {
      services = data['services'] as List;
    }

    // Get workers safely
    List workers = [];
    if (data['workers'] != null && data['workers'] is List) {
      workers = data['workers'] as List;
    }

    // Get salon photos safely
    List salonPhotos = [];
    if (data['salonPhotos'] != null && data['salonPhotos'] is List) {
      salonPhotos = data['salonPhotos'] as List;
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 20),
      decoration: BoxDecoration(
        color: AdminColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AdminColors.border),
        boxShadow: [
          BoxShadow(color: Colors.black.withValues(alpha: 0.03), blurRadius: 10, offset: const Offset(0, 4)),
        ],
      ),
      child: ExpansionTile(
        initiallyExpanded: true, // ✅ Set to true to show details immediately
        leading: Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: AdminColors.primary.withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(12),
          ),
          child: const Icon(Icons.store, color: AdminColors.primary, size: 24),
        ),
        title: Text(
          salonName,
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Owner: $ownerName'),
            if (phoneNumber != 'N/A')
              Text('📞 $phoneNumber', style: const TextStyle(fontSize: 12)),
          ],
        ),
        childrenPadding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        children: [
          const Divider(),
          const SizedBox(height: 12),

          // ── OWNER INFO ──
          _sectionTitle('👤 Owner Information'),
          const SizedBox(height: 8),
          // Owner Profile Photo
          if (data['ownerProfileImage'] != null) ...[
            Center(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: _getImageWidget(data['ownerProfileImage'], width: 120, height: 120),
              ),
            ),
            const SizedBox(height: 12),
          ],
          _infoRow('Name', ownerName),
          if (phoneNumber != 'N/A') _infoRow('Phone', phoneNumber),
          _infoRow('Address', address),

          if (phoneNumber != 'N/A' && phoneNumber.isNotEmpty) ...[
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: () => _callOwner(phoneNumber),
                icon: const Icon(Icons.call, size: 16),
                label: Text('Call $phoneNumber'),
                style: OutlinedButton.styleFrom(foregroundColor: Colors.green, side: const BorderSide(color: Colors.green)),
              ),
            ),
          ],

          const SizedBox(height: 20),

          // ── SERVICES ──
          if (services.isNotEmpty) ...[
            _sectionTitle('💇 Services (${services.length})'),
            const SizedBox(height: 8),
            ...services.map((service) {
              if (service is Map) {
                final serviceName = service['name'] ?? 'Service';
                final price = service['price'] ?? 0;
                final duration = service['duration'] ?? 0;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Row(
                    children: [
                      const Icon(Icons.cut, size: 14, color: Colors.grey),
                      const SizedBox(width: 8),
                      Text('$serviceName - Rs. $price ($duration min)',
                          style: const TextStyle(fontSize: 13)),
                    ],
                  ),
                );
              }
              return const SizedBox();
            }),
            const SizedBox(height: 16),
          ],

          // ── CO-WORKERS ──
          if (workers.isNotEmpty) ...[
            _sectionTitle('👥 Co-Workers (${workers.length})'),
            const SizedBox(height: 8),
            ...workers.map((worker) {
              if (worker is Map) {
                final workerName = worker['name'] ?? 'Unknown';
                final fatherName = worker['fatherName'] ?? 'N/A';
                final cnic = worker['cnic'] ?? '';
                final profileImage = worker['profileImage'];

                return Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(color: Colors.grey.shade50, borderRadius: BorderRadius.circular(8)),
                  child: Row(
                    children: [
                      ClipOval(
                        child: _getImageWidget(profileImage, width: 40, height: 40),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(workerName, style: const TextStyle(fontWeight: FontWeight.w600)),
                            Text('Father: $fatherName', style: const TextStyle(fontSize: 11, color: Colors.grey)),
                            if (cnic.isNotEmpty)
                              Text('CNIC: $cnic', style: const TextStyle(fontSize: 11, color: Colors.grey)),
                          ],
                        ),
                      ),
                    ],
                  ),
                );
              }
              return const SizedBox();
            }),
            const SizedBox(height: 16),
          ],

          // ── DOCUMENTS ──
          _sectionTitle('📄 Documents'),
          const SizedBox(height: 12),

          FutureBuilder<DocumentSnapshot<Map<String, dynamic>>>(
            future: FirebaseFirestore.instance.collection('owner_private').doc(docId).get(),
            builder: (context, snap) {
              if (snap.connectionState == ConnectionState.waiting) {
                return const Padding(
                  padding: EdgeInsets.all(12),
                  child: Center(child: CircularProgressIndicator()),
                );
              }
              // Falls back to the old public fields for owners registered earlier
              final priv = snap.data?.data() ?? <String, dynamic>{};
              final cnicFront = priv['cnicFront'] ?? data['cnicFront'];
              final cnicBack = priv['cnicBack'] ?? data['cnicBack'];
              final shopLicense = priv['shopLicense'] ?? data['shopLicense'];
              return Column(
                children: [
                  Row(
                    children: [
                      if (cnicFront != null) Expanded(child: _documentPreview('CNIC Front', cnicFront, context)),
                      if (cnicFront != null && cnicBack != null) const SizedBox(width: 10),
                      if (cnicBack != null) Expanded(child: _documentPreview('CNIC Back', cnicBack, context)),
                    ],
                  ),
                  const SizedBox(height: 10),
                  if (shopLicense != null) _documentPreview('Shop License', shopLicense, context),
                ],
              );
            },
          ),
          const SizedBox(height: 10),
          if (data['shopOutsidePhoto'] != null) _documentPreview('Shop Outside', data['shopOutsidePhoto'], context),

          const SizedBox(height: 16),

          // ── SALON PHOTOS ──
          if (salonPhotos.isNotEmpty) ...[
            _sectionTitle('📸 Salon Photos (${salonPhotos.length})'),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8, runSpacing: 8,
              children: salonPhotos.map((photo) {
                return GestureDetector(
                  onTap: () => _viewFullImage(photo.toString(), context),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: _getImageWidget(photo.toString(), width: 80, height: 80),
                  ),
                );
              }).toList(),
            ),
            const SizedBox(height: 16),
          ],

          // ── MAP ──
          if (data['lat'] != null && data['lng'] != null) ...[
            _sectionTitle('🗺️ Location'),
            const SizedBox(height: 4),
            Text('Lat: ${data['lat'].toStringAsFixed(6)}, Lng: ${data['lng'].toStringAsFixed(6)}', style: const TextStyle(fontSize: 11, color: Colors.grey)),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: () => _openInMaps(data['lat'], data['lng']),
                icon: const Icon(Icons.map, size: 16),
                label: const Text('Open in Google Maps'),
              ),
            ),
            const SizedBox(height: 16),
          ],

          const Divider(),
          const SizedBox(height: 12),

          if ((data['docFix'] as Map?)?['status'] == 'resubmitted') ...[
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              margin: const EdgeInsets.only(bottom: 12),
              decoration: BoxDecoration(color: Colors.blue.shade50, borderRadius: BorderRadius.circular(8)),
              child: const Text(
                'The owner has re-uploaded the requested documents. Please review them.',
                style: TextStyle(fontSize: 13),
              ),
            ),
          ],

          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: () => _requestDocuments(context, docId),
              icon: const Icon(Icons.upload_file),
              label: const Text('Ask owner to re-upload documents'),
            ),
          ),
          const SizedBox(height: 12),

          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: () => _sendOwnerMessage(context, docId),
              icon: const Icon(Icons.mail_outline),
              label: const Text('Message owner'),
            ),
          ),
          const SizedBox(height: 12),
          // ── APPROVE / REJECT ──
          Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: () => controller.verifySalon(docId, true),
                  icon: const Icon(Icons.check, color: Colors.white),
                  label: const Text('APPROVE', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                  style: ElevatedButton.styleFrom(backgroundColor: Colors.green, padding: const EdgeInsets.symmetric(vertical: 14), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _showRejectDialog(context, controller, docId),
                  icon: const Icon(Icons.close, color: Colors.red),
                  label: const Text('REJECT', style: TextStyle(color: Colors.red, fontWeight: FontWeight.bold)),
                  style: OutlinedButton.styleFrom(side: const BorderSide(color: Colors.red), padding: const EdgeInsets.symmetric(vertical: 14), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  static const _documentFixUrl = 'https://rzypfwjhngpwlxfbxtcg.supabase.co/functions/v1/document-fix';

  // Document key (as stored in the app) -> label shown to the admin.
  static const _fixDocs = {
    'cnicFront': 'CNIC front',
    'cnicBack': 'CNIC back',
    'shopLicense': 'Shop licence',
  };

  Future<void> _requestDocuments(BuildContext context, String ownerId) async {
    final selected = <String>{};
    final reasonCtrl = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Ask owner to re-upload'),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Choose the documents', style: TextStyle(fontWeight: FontWeight.w600)),
                ..._fixDocs.entries.map((e) => CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  controlAffinity: ListTileControlAffinity.leading,
                  title: Text(e.value),
                  value: selected.contains(e.key),
                  onChanged: (v) {
                    setDialogState(() {
                      if (v == true) {
                        selected.add(e.key);
                      } else {
                        selected.remove(e.key);
                      }
                    });
                  },
                )),
                const SizedBox(height: 12),
                TextField(
                  controller: reasonCtrl,
                  maxLines: 3,
                  maxLength: 300,
                  decoration: const InputDecoration(
                    labelText: 'Reason (the owner will see this)',
                    hintText: 'e.g. The CNIC photo is blurry. Please take a clearer one.',
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            ElevatedButton(
              onPressed: selected.isEmpty ? null : () => Navigator.pop(ctx, true),
              child: const Text('Send link'),
            ),
          ],
        ),
      ),
    );
    final reason = reasonCtrl.text.trim();
    final docs = selected.toList();
    reasonCtrl.dispose();

    if (confirmed != true) return;
    if (reason.isEmpty) {
      Get.snackbar('Missing reason', 'Write a reason for the owner.');
      return;
    }

    try {
      final token = await FirebaseAuth.instance.currentUser?.getIdToken();
      final res = await http.post(
        Uri.parse(_documentFixUrl),
        headers: {'Content-Type': 'application/json', 'Authorization': 'Bearer $token'},
        body: jsonEncode({'action': 'request', 'ownerId': ownerId, 'docs': docs, 'reason': reason}),
      );
      if (res.statusCode == 200) {
        Get.snackbar('Sent', 'The owner has been emailed a link to upload the documents.');
      } else {
        final body = jsonDecode(res.body) as Map<String, dynamic>;
        Get.snackbar('Not sent', 'Error: ${body['error'] ?? 'http_${res.statusCode}'}');
      }
    } catch (e) {
      Get.snackbar('Not sent', 'Network error. Please try again.');
    }
  }

  Future<void> _sendOwnerMessage(BuildContext context, String ownerId) async {
    final subjectCtrl = TextEditingController(text: 'Action needed on your Salonify registration');
    final messageCtrl = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Message owner'),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: subjectCtrl, decoration: const InputDecoration(labelText: 'Subject')),
              const SizedBox(height: 12),
              TextField(
                controller: messageCtrl,
                maxLines: 5,
                decoration: const InputDecoration(
                  labelText: 'Message',
                  hintText: 'e.g. Your CNIC photo is blurry. Please upload it again in the app.',
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Send')),
        ],
      ),
    );
    final subject = subjectCtrl.text.trim();
    final message = messageCtrl.text.trim();
    subjectCtrl.dispose();
    messageCtrl.dispose();

    if (confirmed != true) return;
    if (subject.isEmpty || message.isEmpty) {
      Get.snackbar('Missing text', 'Write a subject and a message.');
      return;
    }

    try {
      final token = await FirebaseAuth.instance.currentUser?.getIdToken();
      final res = await http.post(
        Uri.parse('https://rzypfwjhngpwlxfbxtcg.supabase.co/functions/v1/send-owner-message'),
        headers: {'Content-Type': 'application/json', 'Authorization': 'Bearer $token'},
        body: jsonEncode({'ownerId': ownerId, 'subject': subject, 'message': message}),
      );
      if (res.statusCode == 200) {
        Get.snackbar('Sent', 'The owner has been emailed.');
      } else {
        final body = jsonDecode(res.body) as Map<String, dynamic>;
        Get.snackbar('Not sent', 'Error: ${body['error'] ?? 'http_${res.statusCode}'}');
      }
    } catch (e) {
      Get.snackbar('Not sent', 'Network error. Please try again.');
    }
  }

  Widget _sectionTitle(String title) => Text(title, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700));

  Widget _infoRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(width: 60, child: Text('$label:', style: const TextStyle(fontSize: 12, color: Colors.grey))),
        Expanded(child: Text(value, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500))),
      ]),
    );
  }

  Widget _documentPreview(String title, String imagePath, BuildContext context) {
    return GestureDetector(
      onTap: () => _viewFullImage(imagePath, context),
      child: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(color: Colors.grey.shade50, borderRadius: BorderRadius.circular(8), border: Border.all(color: Colors.grey.shade300)),
        child: Column(children: [
          ClipRRect(borderRadius: BorderRadius.circular(6), child: _getImageWidget(imagePath, height: 120, width: double.infinity)),
          const SizedBox(height: 6),
          Text(title, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600), textAlign: TextAlign.center),
          const Text('Tap to view', style: TextStyle(fontSize: 9, color: Colors.grey)),
        ]),
      ),
    );
  }

  void _viewFullImage(String imagePath, BuildContext context) {
    showDialog(
      context: context,
      builder: (context) => Dialog(
        backgroundColor: Colors.black,
        child: Stack(
          children: [
            InteractiveViewer(child: _getImageWidget(imagePath, fit: BoxFit.contain)),
            Positioned(top: 8, right: 8,
              child: IconButton(icon: const Icon(Icons.close, color: Colors.white, size: 28), onPressed: () => Navigator.pop(context)),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _callOwner(String phone) async {
    // Clean phone number
    final cleanPhone = phone.replaceAll(RegExp(r'[^0-9+]'), '');
    final url = Uri.parse('tel:$cleanPhone');
    if (await canLaunchUrl(url)) {
      await launchUrl(url);
    } else {
      Get.snackbar('Error', 'Could not launch phone call');
    }
  }

  Future<void> _openInMaps(double lat, double lng) async {
    final url = Uri.parse('https://www.google.com/maps/search/?api=1&query=$lat,$lng');
    if (await canLaunchUrl(url)) {
      await launchUrl(url);
    } else {
      Get.snackbar('Error', 'Could not open maps');
    }
  }

  void _showRejectDialog(BuildContext context, AdminController controller, String docId) {
    final reasonCtrl = TextEditingController();
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Reject Salon?'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('Please provide a reason for rejection:'),
          const SizedBox(height: 12),
          TextField(
            controller: reasonCtrl,
            maxLines: 3,
            decoration: InputDecoration(
                hintText: 'Reason for rejection...',
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(8))
            ),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text('cancel'.tr)),
          ElevatedButton(
            onPressed: () {
              controller.verifySalon(docId, false);
              Navigator.pop(context);
            },
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            child: Text('reject'.tr, style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }
}