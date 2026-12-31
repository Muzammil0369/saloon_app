import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:saloon_app/core/services/auth_service.dart';
import 'package:saloon_app/core/services/database_service.dart';
import 'package:saloon_app/core/services/media_upload_service.dart';
import 'package:image_picker/image_picker.dart';
import 'package:saloon_app/core/theme/app_colors.dart';
import 'package:saloon_app/core/theme/app_text_styles.dart';
import 'package:saloon_app/core/theme/theme_helper.dart';
import 'package:saloon_app/features/auth/auth_gate.dart';
import 'package:saloon_app/shared/widgets/app_button.dart';
import 'package:saloon_app/shared/widgets/progress_step_bar.dart';

import '../../../core/services/translation_service.dart';

class OwnerReviewScreen extends StatefulWidget {
  final Map<String, dynamic> salonData;
  const OwnerReviewScreen({super.key, required this.salonData});

  @override
  State<OwnerReviewScreen> createState() => _OwnerReviewScreenState();
}

class _OwnerReviewScreenState extends State<OwnerReviewScreen> {
  bool _isLoading = false;
  String _uploadStatus = '';

  /// Public photo: uploads to Supabase and returns the public URL.
  Future<String> _uploadPublic(String? path, String kind) async {
    if (path == null || path.isEmpty) return '';
    if (path.startsWith('http') || path.startsWith('data:')) return path; // already uploaded
    final result = await MediaUploadService.uploadFile(XFile(path), kind: kind);
    return result.url ?? '';
  }

  /// Private document (CNIC, licence): uploads and returns only the storage path.
  Future<String> _uploadPrivate(String? path, String kind) async {
    if (path == null || path.isEmpty) return '';
    final result = await MediaUploadService.uploadFile(XFile(path), kind: kind);
    return result.path;
  }

  /// Translation must never block registration: on failure, store an empty Urdu value.
  Future<String> _translateSafe(String text) async {
    if (text.trim().isEmpty) return '';
    try {
      return await Get.find<TranslationService>().translateEnToUr(text);
    } catch (_) {
      return '';
    }
  }

  Future<void> _submitVerification() async {
    if (_isLoading) return; // ignore double taps

    final uid = Get.find<AuthService>().uid;
    if (uid == null) {
      Get.snackbar('error'.tr, 'please_login_again'.tr);
      return;
    }

    final lat = widget.salonData['lat'];
    final lng = widget.salonData['lng'];
    if (lat == null || lng == null) {
      Get.snackbar('location_required'.tr, 'please_pin_location'.tr,
          backgroundColor: Colors.redAccent, colorText: Colors.white);
      return;
    }

    setState(() {
      _isLoading = true;
      _uploadStatus = 'Processing images...';
    });

    final dbService = Get.find<DatabaseService>();

    try {
      // Documents
      final cnicFrontFinal = await _uploadPrivate(widget.salonData['cnicFront'], 'cnic_front');
      final cnicBackFinal = await _uploadPrivate(widget.salonData['cnicBack'], 'cnic_back');
      final shopLicenseFinal = await _uploadPrivate(widget.salonData['shopLicense'], 'shop_license');
      final shopOutsideFinal = await _uploadPublic(widget.salonData['shopOutsidePhoto'], 'salon');
      final ownerProfileFinal = await _uploadPublic(widget.salonData['ownerProfileImage'], 'avatar');
      if (!mounted) return;

      // Salon photos
      final List<String> salonPhotosFinal = [];
      final rawPhotos = widget.salonData['salonPhotos'];
      if (rawPhotos is List && rawPhotos.isNotEmpty) {
        setState(() => _uploadStatus = 'Processing salon photos...');
        for (final path in rawPhotos) {
          salonPhotosFinal.add(await _uploadPublic(path.toString(), 'salon'));
        }
        if (!mounted) return;
      }

      // Worker photos, and split out CNIC / father's name
      final List<Map<String, dynamic>> workersPublic = [];
      final List<Map<String, dynamic>> workersPrivate = [];
      final rawWorkers = widget.salonData['workers'];
      if (rawWorkers is List && rawWorkers.isNotEmpty) {
        setState(() => _uploadStatus = 'Processing worker photos...');
        for (final worker in rawWorkers) {
          if (worker is Map) {
            final w = Map<String, dynamic>.from(worker);
            if (w['profileImage'] != null) {
              w['profileImage'] = await _uploadPublic(w['profileImage'].toString(), 'worker');
            }
            workersPrivate.add({
              'name': w['name'] ?? '',
              'fatherName': w['fatherName'] ?? '',
              'cnic': w['cnic'] ?? '',
            });
            workersPublic.add(Map<String, dynamic>.from(w)
              ..remove('cnic')
              ..remove('fatherName'));
          }
        }
        if (!mounted) return;
      }

      setState(() => _uploadStatus = 'Saving...');

      // Private documents first: if this fails, nothing public is written.
      await FirebaseFirestore.instance.collection('owner_private').doc(uid).set({
        'cnicFront': cnicFrontFinal,
        'cnicBack': cnicBackFinal,
        'shopLicense': shopLicenseFinal,
        'workers': workersPrivate,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      final location = GeoPoint((lat as num).toDouble(), (lng as num).toDouble());

      // Urdu text: reuse what the earlier screens stored, translate only what is missing.
      final salonName = (widget.salonData['salonName'] ?? '').toString();
      final address = (widget.salonData['address'] ?? '').toString();
      var salonNameUr = (widget.salonData['salonName_ur'] ?? '').toString();
      var addressUr = (widget.salonData['address_ur'] ?? '').toString();
      if (salonNameUr.isEmpty) salonNameUr = await _translateSafe(salonName);
      if (addressUr.isEmpty) addressUr = await _translateSafe(address);
      if (!mounted) return;

      await dbService.registerSalon(uid, {
        'ownerName': widget.salonData['ownerName'] ?? '',
        'salonName': salonName,
        'salonName_ur': salonNameUr,
        'phoneNumber': widget.salonData['phoneNumber'] ?? '',
        'address': address,
        'address_ur': addressUr,
        'fullName': widget.salonData['ownerName'] ?? '',
        'location': location,
        'lat': location.latitude,
        'lng': location.longitude,
        'services': widget.salonData['services'] ?? [],
        'workers': workersPublic, // no CNIC or father's name here
        'hasCoworkers': widget.salonData['hasCoworkers'] ?? false,
        'shopOutsidePhoto': shopOutsideFinal,
        'salonPhotos': salonPhotosFinal,
        'ownerProfileImage': ownerProfileFinal,
        'thumbnail': salonPhotosFinal.isNotEmpty ? salonPhotosFinal.first : null,
        'status': 'pending',
        'isActive': false,
        'showOnMap': false,
        'isOpenNow': false,
        'isCompleted': true,
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      }, location);

      await dbService.saveUserProfile(uid, {
        'role': 'owner',
        'status': 'pending',
        'name': widget.salonData['ownerName'] ?? '',
      });

      if (!mounted) return;
      setState(() => _isLoading = false);

      Get.dialog(
        barrierDismissible: false,
        AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: Column(
            children: [
              const Icon(Icons.check_circle, color: Colors.green, size: 60),
              const SizedBox(height: 12),
              Text('submitted'.tr, textAlign: TextAlign.center),
            ],
          ),
          content: Text('registration_sent_verification'.tr, textAlign: TextAlign.center),
          actions: [
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                // AuthGate sends a pending owner to the pending screen.
                onPressed: () => Get.offAll(() => const AuthGate()),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primaryPink,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                child: Text('ok'.tr, style: const TextStyle(color: Colors.white, fontSize: 16)),
              ),
            ),
          ],
        ),
      );
    } catch (e) {
      debugPrint('Registration error: $e');
      if (!mounted) return;
      setState(() => _isLoading = false);
      Get.snackbar(
        'error'.tr,
        'registration_failed_retry'.tr,
        backgroundColor: Colors.redAccent,
        colorText: Colors.white,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = ThemeHelper(context);
    final data = widget.salonData;
    final services = (data['services'] as List?) ?? const [];
    final workers = (data['workers'] as List?) ?? const [];
    final salonPhotos = (data['salonPhotos'] as List?) ?? const [];

    return PopScope(
      // Block leaving the screen while the upload is running.
      canPop: !_isLoading,
      child: Scaffold(
        backgroundColor: theme.backgroundColor,
        appBar: AppBar(
          automaticallyImplyLeading: false,
          backgroundColor: Colors.transparent,
          elevation: 0,
          title: Text('review'.tr, style: AppTextStyles.headingLarge.copyWith(color: theme.textColor)),
          leading: IconButton(
            icon: Icon(Icons.arrow_back_rounded, color: theme.textColor),
            onPressed: _isLoading ? null : () => Navigator.pop(context),
          ),
        ),
        bottomNavigationBar: SafeArea(
          child: Container(
            padding: const EdgeInsets.fromLTRB(24, 12, 24, 16),
            decoration: BoxDecoration(
              color: theme.backgroundColor,
              boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.05), blurRadius: 10, offset: const Offset(0, -2))],
            ),
            child: _isLoading
                ? Container(
              padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 16),
              decoration: BoxDecoration(
                color: theme.cardColor,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const SizedBox(
                    width: 20, height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2.5, color: AppColors.primaryPink),
                  ),
                  const SizedBox(width: 14),
                  Flexible(
                    child: Text(_uploadStatus,
                        style: TextStyle(color: theme.mutedTextColor),
                        overflow: TextOverflow.ellipsis),
                  ),
                ],
              ),
            )
                : AppButton(
              label: 'submit_verification'.tr,
              onTap: () => _submitVerification(),
            ),
          ),
        ),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: ProgressStepBar(totalSteps: 7, currentStep: 7),
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(24, 10, 24, 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Header
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [AppColors.primaryPink, Color(0xFFA0204A)],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Column(
                        children: [
                          const Icon(Icons.fact_check, color: Colors.white, size: 40),
                          const SizedBox(height: 12),
                          Text('review_details'.tr,
                              style: AppTextStyles.displayMedium.copyWith(color: Colors.white, fontSize: 22, height: 1.15),
                              textAlign: TextAlign.center),
                          const SizedBox(height: 4),
                          Text('verify_before_submit'.tr,
                              style: TextStyle(color: Colors.white.withValues(alpha: 0.8), fontSize: 13),
                              textAlign: TextAlign.center),
                        ],
                      ),
                    ),
                    const SizedBox(height: 24),

                    // Owner
                    _sectionHeader('owner_info'.tr, Icons.person),
                    const SizedBox(height: 12),
                    _buildCard([
                      _infoTile('full_name'.tr, _text(data['ownerName']), Icons.badge),
                      _infoTile('phone'.tr, _text(data['phoneNumber']), Icons.phone),
                    ]),
                    const SizedBox(height: 20),

                    // Salon
                    _sectionHeader('salon_info'.tr, Icons.store),
                    const SizedBox(height: 12),
                    _buildCard([
                      _infoTile('salon_name'.tr, _text(data['salonName']), Icons.storefront),
                      _infoTile('address'.tr, _text(data['address']), Icons.location_on),
                      _infoTile('location'.tr, 'pinned_on_map'.tr, Icons.map, valueColor: Colors.green),
                    ]),
                    const SizedBox(height: 20),

                    // Services
                    _sectionHeader('services'.tr, Icons.content_cut),
                    const SizedBox(height: 12),
                    _buildCard([
                      _infoTile('total_services'.tr, '${services.length} services', Icons.spa),
                      ...services.take(3).map((s) {
                        final name = s is Map ? (s['name'] ?? '').toString() : '';
                        final price = s is Map ? (s['price'] ?? '').toString() : '';
                        return _infoTile(name, 'Rs. $price', Icons.circle, valueColor: AppColors.primaryPink);
                      }),
                      if (services.length > 3)
                        _infoTile('more'.tr, '+${services.length - 3} services', Icons.more_horiz),
                    ]),
                    const SizedBox(height: 20),

                    // Team
                    _sectionHeader('team'.tr, Icons.group),
                    const SizedBox(height: 12),
                    _buildCard([
                      _infoTile(
                        'workers'.tr,
                        data['hasCoworkers'] == true
                            ? '${workers.length} ${'coworkers'.tr}'
                            : 'working_alone'.tr,
                        Icons.people,
                        valueColor: data['hasCoworkers'] == true ? AppColors.primaryPink : Colors.grey,
                      ),
                    ]),
                    const SizedBox(height: 20),

                    // Documents
                    _sectionHeader('documents'.tr, Icons.description),
                    const SizedBox(height: 12),
                    _buildCard([
                      _infoTile('cnic_front'.tr, data['cnicFront'] != null ? 'uploaded'.tr : 'missing'.tr,
                          Icons.credit_card,
                          valueColor: data['cnicFront'] != null ? Colors.green : Colors.red),
                      _infoTile('cnic_back'.tr, data['cnicBack'] != null ? 'uploaded'.tr : 'missing'.tr,
                          Icons.credit_card,
                          valueColor: data['cnicBack'] != null ? Colors.green : Colors.red),
                      _infoTile('shop_license'.tr, data['shopLicense'] != null ? 'uploaded'.tr : 'not_provided'.tr,
                          Icons.description,
                          valueColor: data['shopLicense'] != null ? Colors.green : Colors.grey),
                      _infoTile('salon_photos'.tr, '${salonPhotos.length} ${'photos_uploaded'.tr}',
                          Icons.photo_library,
                          valueColor: salonPhotos.isNotEmpty ? Colors.green : Colors.red),
                    ]),
                    const SizedBox(height: 16),

                    // Note
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: Colors.blue.withValues(alpha: 0.05),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: Colors.blue.withValues(alpha: 0.2)),
                      ),
                      child: Row(
                        children: [
                          Icon(Icons.info_outline, color: Colors.blue.shade600, size: 20),
                          const SizedBox(width: 12),
                          const Expanded(
                            child: Text(
                              'Your salon will be reviewed within 24-48 hours. You can login to check status.',
                              style: TextStyle(fontSize: 12, color: Colors.blue),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _text(dynamic value) {
    final s = value?.toString().trim() ?? '';
    return s.isEmpty ? 'N/A' : s;
  }

  Widget _sectionHeader(String title, IconData icon) {
    return Row(
      children: [
        Icon(icon, color: AppColors.primaryPink, size: 20),
        const SizedBox(width: 8),
        Text(title, style: AppTextStyles.headingSmall.copyWith(fontSize: 16, color: ThemeHelper(context).textColor)),
      ],
    );
  }

  Widget _buildCard(List<Widget> children) {
    final theme = ThemeHelper(context);
    return Container(
      decoration: BoxDecoration(
        color: theme.cardColor,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [theme.softShadow],
      ),
      child: Column(children: children),
    );
  }

  Widget _infoTile(String label, String value, IconData icon, {Color? valueColor}) {
    final theme = ThemeHelper(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: theme.borderColor.withValues(alpha: 0.5)),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 36, height: 36,
            decoration: BoxDecoration(
              color: AppColors.lightPink,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, color: AppColors.primaryPink, size: 18),
          ),
          const SizedBox(width: 12),
          Expanded(
            flex: 2,
            child: Text(label, style: TextStyle(fontSize: 14, color: theme.mutedTextColor)),
          ),
          const SizedBox(width: 8),
          Expanded(
            flex: 3,
            child: Text(
              value,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: valueColor ?? theme.textColor,
              ),
              textAlign: TextAlign.right,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}