// lib/features/owner/screens/owner_staff_screen.dart
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:image_picker/image_picker.dart';
import 'package:saloon_app/core/theme/app_colors.dart';
import 'package:saloon_app/core/theme/app_text_styles.dart';
import 'package:saloon_app/core/theme/theme_helper.dart';
import 'package:saloon_app/core/services/auth_service.dart';
import 'package:saloon_app/core/services/staff_service.dart';
import 'package:skeletonizer/skeletonizer.dart';

class OwnerStaffScreen extends StatefulWidget {
  const OwnerStaffScreen({super.key});

  @override
  State<OwnerStaffScreen> createState() => _OwnerStaffScreenState();
}

class _OwnerStaffScreenState extends State<OwnerStaffScreen> {
  final StaffService _staff = StaffService();
  bool _busy = false;

  String get _ownerId => Get.find<AuthService>().uid ?? '';

  @override
  Widget build(BuildContext context) {
    final theme = ThemeHelper(context);

    return Scaffold(
      backgroundColor: theme.backgroundColor,
      appBar: AppBar(
        title: Text('my_team'.tr, style: AppTextStyles.headingLarge.copyWith(color: theme.textColor)),
        backgroundColor: Colors.transparent,
        elevation: 0,
      ),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: AppColors.primaryPink,
        icon: const Icon(Icons.person_add_rounded, color: Colors.white),
        label: const Text('Add staff', style: TextStyle(color: Colors.white)),
        onPressed: _busy ? null : _addStaff,
      ),
      // While a staff change is saving, the list shows skeleton bones
      // (tile screen), and the Add button is disabled.
      body: Skeletonizer(
        enabled: _busy,
        child: StreamBuilder<DocumentSnapshot>(
          stream: FirebaseFirestore.instance.collection('owners').doc(_ownerId).snapshots(),
          builder: (context, snapshot) {
            if (!snapshot.hasData) {
              // Placeholder cards use the same fields as real cards, so the
              // skeleton has the same height and layout as the loaded list.
              return Skeletonizer(
                enabled: true,
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(20, 20, 20, 100),
                  children: List.generate(
                    4,
                        (_) => _buildStaffCard(
                      name: 'Staff member name',
                      role: 'shagird_worker'.tr,
                      phone: '03000000000',
                      fatherName: 'Father name',
                      cnic: '00000-0000000-0',
                      isOwner: false,
                      theme: theme,
                      trailing: const SizedBox(width: 40),
                    ),
                  ),
                ),
              );
            }
            final data = snapshot.data!.data() as Map<String, dynamic>;

            return StreamBuilder<DocumentSnapshot>(
              stream: FirebaseFirestore.instance.collection('owner_private').doc(_ownerId).snapshots(),
              builder: (context, privSnap) {
                final privData = privSnap.data?.data() as Map<String, dynamic>?;
                final privateWorkers = privData?['workers'] as List? ?? [];
                return _buildList(data, privateWorkers, theme);
              },
            );
          },
        ),
      ),
    );
  }

  Widget _buildList(Map<String, dynamic> data, List privateWorkers, ThemeHelper theme) {
    // Active workers only, each with a stable id (legacy workers get staff_<index>).
    final List<Map<String, dynamic>> workers = [];
    final rawWorkers = data['workers'] as List? ?? [];
    for (var i = 0; i < rawWorkers.length; i++) {
      final w = Map<String, dynamic>.from(rawWorkers[i] as Map);
      if (w['isActive'] == false) continue;
      w['id'] ??= 'staff_$i';
      workers.add(w);
    }

    // Sensitive details, matched by id (never by list position).
    final Map<String, Map<String, dynamic>> privById = {};
    for (var i = 0; i < privateWorkers.length; i++) {
      final p = Map<String, dynamic>.from(privateWorkers[i] as Map);
      final id = (p['id'] ?? 'staff_$i') as String;
      privById[id] = p;
    }

    final hasCoworkers = data['hasCoworkers'] ?? false;
    if (!hasCoworkers || workers.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.people_outline, size: 80, color: theme.mutedTextColor),
            const SizedBox(height: 16),
            Text('no_staff_members'.tr, style: TextStyle(fontSize: 18, color: theme.textColor)),
            const SizedBox(height: 8),
            Text('you_are_working_alone'.tr, style: TextStyle(color: theme.mutedTextColor)),
          ],
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 100), // room for the Add button
      itemCount: workers.length + 1,
      itemBuilder: (context, index) {
        if (index == 0) {
          return _buildStaffCard(
            name: data['ownerName'] ?? data['fullName'] ?? 'owner'.tr,
            role: 'ustad_owner'.tr,
            phone: data['phoneNumber'] ?? 'N/A',
            imageUrl: data['logo'] ?? data['ownerProfileImage'],
            isOwner: true,
            rating: (data['ownerStaffRating'] ?? 0.0).toDouble(),
            reviewCount: data['ownerStaffReviewCount'] ?? 0,
            theme: theme,
          );
        }

        final worker = workers[index - 1];
        final id = worker['id'] as String;
        final priv = privById[id] ?? <String, dynamic>{};

        return _buildStaffCard(
          name: worker['name'] ?? 'Unknown',
          role: 'shagird_worker'.tr,
          fatherName: priv['fatherName'],
          cnic: priv['cnic'],
          imageUrl: worker['profileImage'],
          isOwner: false,
          rating: (worker['rating'] ?? 0.0).toDouble(),
          reviewCount: worker['reviewCount'] ?? 0,
          theme: theme,
          trailing: PopupMenuButton<String>(
            enabled: !_busy,
            onSelected: (action) {
              if (action == 'edit') {
                _editStaff(id, worker['name'] ?? '', priv['fatherName'] ?? '', priv['cnic'] ?? '');
              } else if (action == 'remove') {
                _removeStaff(id, worker['name'] ?? 'this worker');
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'edit', child: Text('Edit')),
              PopupMenuItem(value: 'remove', child: Text('Remove', style: TextStyle(color: Colors.red))),
            ],
          ),
        );
      },
    );
  }

  // ───────────── Actions ─────────────

  Future<void> _addStaff() async {
    final result = await _showWorkerForm(title: 'Add staff member');
    if (result == null) return;
    await _run(() => _staff.addWorker(
      _ownerId,
      name: result.name,
      fatherName: result.fatherName,
      cnic: result.cnic,
      photo: result.photo,
    ));
  }

  Future<void> _editStaff(String id, String name, String fatherName, String cnic) async {
    final result = await _showWorkerForm(
      title: 'Edit staff member',
      name: name,
      fatherName: fatherName,
      cnic: cnic,
    );
    if (result == null) return;
    await _run(() => _staff.updateWorker(
      _ownerId,
      id,
      name: result.name,
      fatherName: result.fatherName,
      cnic: result.cnic,
      newPhoto: result.photo,
    ));
  }

  Future<void> _removeStaff(String id, String name) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Remove staff member?'),
        content: Text('$name will no longer appear for new bookings. Past bookings are kept.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Remove', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    await _run(() async {
      final removed = await _staff.removeWorker(_ownerId, id);
      if (!removed) {
        Get.snackbar(
          'Cannot remove',
          '$name still has upcoming bookings. Cancel or reassign them first.',
          backgroundColor: Colors.redAccent,
          colorText: Colors.white,
        );
      }
    });
  }

  /// Runs a Firestore/upload action with a busy flag and an error message.
  Future<void> _run(Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
    } catch (e) {
      Get.snackbar('Error', 'Could not save changes: $e',
          backgroundColor: Colors.redAccent, colorText: Colors.white);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<_WorkerFormResult?> _showWorkerForm({
    required String title,
    String name = '',
    String fatherName = '',
    String cnic = '',
  }) {
    return showDialog<_WorkerFormResult>(
      context: context,
      builder: (_) => _WorkerFormDialog(
        title: title,
        name: name,
        fatherName: fatherName,
        cnic: cnic,
      ),
    );
  }

  // ───────────── Card ─────────────

  Widget _buildStaffCard({
    required String name,
    required String role,
    String? phone,
    String? fatherName,
    String? cnic,
    String? imageUrl,
    required bool isOwner,
    double rating = 0.0,
    int reviewCount = 0,
    required ThemeHelper theme,
    Widget? trailing,
  }) {
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: theme.cardColor,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [theme.softShadow],
        border: isOwner ? Border.all(color: AppColors.primaryPink, width: 2) : null,
      ),
      child: Row(
        children: [
          Container(
            width: 60,
            height: 60,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: isOwner ? AppColors.primaryPink : theme.borderColor, width: 2),
              image: _getImageProvider(imageUrl?.toString() ?? '') != null
                  ? DecorationImage(
                image: _getImageProvider(imageUrl!.toString())!,
                fit: BoxFit.cover,
              )
                  : null,
            ),
            child: _getImageProvider(imageUrl?.toString() ?? '') == null
                ? Icon(
              isOwner ? Icons.star : Icons.person,
              size: 30,
              color: isOwner ? AppColors.primaryPink : theme.mutedTextColor,
            )
                : null,
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(name,
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyles.bodyLarge.copyWith(
                              fontWeight: FontWeight.bold, color: theme.textColor)),
                    ),
                    if (isOwner) ...[
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(
                          color: AppColors.primaryPink.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text('ustad'.tr,
                            style: TextStyle(
                                fontSize: 10, color: AppColors.primaryPink, fontWeight: FontWeight.w600)),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 4),
                Text(role, style: AppTextStyles.label.copyWith(color: theme.mutedTextColor)),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Icon(Icons.star_rounded,
                        size: 14,
                        color: reviewCount > 0 ? Colors.amber : theme.mutedTextColor.withValues(alpha: 0.4)),
                    const SizedBox(width: 3),
                    Text(
                      reviewCount > 0 ? rating.toStringAsFixed(1) : 'no_ratings_yet'.tr,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: reviewCount > 0 ? theme.textColor : theme.mutedTextColor,
                      ),
                    ),
                    if (reviewCount > 0)
                      Text(' ($reviewCount)', style: TextStyle(fontSize: 12, color: theme.mutedTextColor)),
                  ],
                ),
                if (phone != null) ...[
                  const SizedBox(height: 4),
                  Row(children: [
                    Icon(Icons.phone, size: 12, color: theme.mutedTextColor),
                    const SizedBox(width: 4),
                    Text(phone, style: TextStyle(fontSize: 12, color: theme.mutedTextColor)),
                  ]),
                ],
                if (fatherName != null && fatherName.toString().isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text('${'son_of'.tr}: $fatherName',
                      style: TextStyle(fontSize: 11, color: theme.mutedTextColor)),
                ],
                if (cnic != null && cnic.toString().isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text('${'cnic'.tr}: $cnic', style: TextStyle(fontSize: 11, color: theme.mutedTextColor)),
                ],
              ],
            ),
          ),
          if (trailing != null) trailing,
        ],
      ),
    );
  }

  ImageProvider? _getImageProvider(String url) {
    if (url.startsWith('http')) return NetworkImage(url);
    if (url.startsWith('data:image')) {
      try {
        final bytes = base64Decode(url.split(',').last);
        return MemoryImage(bytes);
      } catch (_) {
        return null;
      }
    }
    return null;
  }
}

// ───────────── Add / edit form ─────────────

class _WorkerFormResult {
  final String name;
  final String fatherName;
  final String cnic;
  final File? photo;
  const _WorkerFormResult({
    required this.name,
    required this.fatherName,
    required this.cnic,
    this.photo,
  });
}

class _WorkerFormDialog extends StatefulWidget {
  final String title;
  final String name;
  final String fatherName;
  final String cnic;
  const _WorkerFormDialog({
    required this.title,
    required this.name,
    required this.fatherName,
    required this.cnic,
  });

  @override
  State<_WorkerFormDialog> createState() => _WorkerFormDialogState();
}

class _WorkerFormDialogState extends State<_WorkerFormDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name = TextEditingController(text: widget.name);
  late final TextEditingController _father = TextEditingController(text: widget.fatherName);
  late final TextEditingController _cnic = TextEditingController(text: widget.cnic);
  File? _photo;

  @override
  void dispose() {
    _name.dispose();
    _father.dispose();
    _cnic.dispose();
    super.dispose();
  }

  Future<void> _pickPhoto() async {
    final x = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      imageQuality: 80,
      maxWidth: 500,
      maxHeight: 500,
    );
    if (x != null) setState(() => _photo = File(x.path));
  }

  String? _required(String? v) => (v == null || v.trim().isEmpty) ? 'Required' : null;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              GestureDetector(
                onTap: _pickPhoto,
                child: CircleAvatar(
                  radius: 36,
                  backgroundImage: _photo != null ? FileImage(_photo!) : null,
                  child: _photo == null ? const Icon(Icons.camera_alt) : null,
                ),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _name,
                decoration: const InputDecoration(labelText: 'Full name *'),
                validator: _required,
              ),
              TextFormField(
                controller: _father,
                decoration: const InputDecoration(labelText: 'Father name *'),
                validator: _required,
              ),
              TextFormField(
                controller: _cnic,
                decoration: const InputDecoration(labelText: 'CNIC (optional)'),
                keyboardType: TextInputType.number,
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          onPressed: () {
            if (_formKey.currentState!.validate()) {
              Navigator.pop(
                context,
                _WorkerFormResult(
                  name: _name.text.trim(),
                  fatherName: _father.text.trim(),
                  cnic: _cnic.text.trim(),
                  photo: _photo,
                ),
              );
            }
          },
          child: const Text('Save'),
        ),
      ],
    );
  }
}