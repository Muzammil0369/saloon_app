// lib/features/owner/screens/owner_staff_screen.dart
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:image_picker/image_picker.dart';
import 'package:saloon_app/core/theme/app_colors.dart';
import 'package:saloon_app/core/theme/app_text_styles.dart';
import 'package:saloon_app/core/theme/theme_helper.dart';
import 'package:saloon_app/core/services/auth_service.dart';
import 'package:saloon_app/core/services/staff_service.dart';
import 'package:saloon_app/core/services/slot_availability.dart';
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
        title: Text(
          'my_team'.tr,
          style: AppTextStyles.headingLarge.copyWith(color: theme.textColor),
        ),
        backgroundColor: Colors.transparent,
        elevation: 0,
      ),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: AppColors.primaryPink,
        icon: const Icon(Icons.person_add_rounded, color: Colors.white),
        label: const Text('Add staff', style: TextStyle(color: Colors.white)),
        onPressed: _busy ? null : _addStaff,
      ),
      // While a staff change is saving, the list shows skeleton placeholders
      // and the Add button is disabled.
      body: Skeletonizer(
        enabled: _busy,
        child: StreamBuilder<DocumentSnapshot>(
          stream: FirebaseFirestore.instance
              .collection('owners')
              .doc(_ownerId)
              .snapshots(),
          builder: (context, snapshot) {
            if (!snapshot.hasData) {
              return _loadingPlaceholder(theme);
            }
            final data =
                snapshot.data!.data() as Map<String, dynamic>? ?? <String, dynamic>{};

            return StreamBuilder<DocumentSnapshot>(
              stream: FirebaseFirestore.instance
                  .collection('owner_private')
                  .doc(_ownerId)
                  .snapshots(),
              builder: (context, privSnap) {
                final privData =
                privSnap.data?.data() as Map<String, dynamic>?;
                final privateWorkers = privData?['workers'] as List? ?? [];
                return _buildList(data, privateWorkers, theme);
              },
            );
          },
        ),
      ),
    );
  }

  /// Placeholder cards use the same fields as real cards, so the skeleton
  /// has the same height and layout as the loaded list.
  Widget _loadingPlaceholder(ThemeHelper theme) {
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

  Widget _buildList(
      Map<String, dynamic> data,
      List privateWorkers,
      ThemeHelper theme,
      ) {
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

    final showWorkers = data['hasCoworkers'] == true && workers.isNotEmpty;

    final ownerName =
    (data['ownerName'] ?? data['fullName'] ?? 'owner'.tr).toString();
    final ownerBreaks = breaksFromData(data['ownerBreaks']);

    final workerCards = showWorkers
        ? workers.map((w) => _workerCard(w, privById, theme)).toList()
        : <Widget>[];

    // The owner card is always shown, so the owner's breaks stay reachable
    // even when the salon has no other staff.
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 100), // room for the Add button
      children: [
        _buildStaffCard(
          name: ownerName,
          role: 'ustad_owner'.tr,
          phone: data['phoneNumber']?.toString() ?? 'N/A',
          imageUrl: (data['logo'] ?? data['ownerProfileImage'])?.toString(),
          isOwner: true,
          rating: (data['ownerStaffRating'] ?? 0.0).toDouble(),
          reviewCount: (data['ownerStaffReviewCount'] ?? 0) as int,
          breaks: ownerBreaks,
          theme: theme,
          trailing: IconButton(
            tooltip: 'Breaks',
            icon: const Icon(
              Icons.free_breakfast_outlined,
              color: AppColors.primaryPink,
            ),
            onPressed: _busy
                ? null
                : () => _editBreaks(name: ownerName, breaks: ownerBreaks),
          ),
        ),
        if (!showWorkers) _emptyHint(theme),
        ...workerCards,
      ],
    );
  }

  Widget _emptyHint(ThemeHelper theme) {
    return Padding(
      padding: const EdgeInsets.only(top: 24),
      child: Center(
        child: Column(
          children: [
            Icon(Icons.people_outline, size: 60, color: theme.mutedTextColor),
            const SizedBox(height: 12),
            Text(
              'no_staff_members'.tr,
              style: TextStyle(fontSize: 16, color: theme.textColor),
            ),
            const SizedBox(height: 6),
            Text(
              'you_are_working_alone'.tr,
              style: TextStyle(color: theme.mutedTextColor),
            ),
          ],
        ),
      ),
    );
  }

  Widget _workerCard(
      Map<String, dynamic> worker,
      Map<String, Map<String, dynamic>> privById,
      ThemeHelper theme,
      ) {
    final id = worker['id'] as String;
    final priv = privById[id] ?? <String, dynamic>{};
    final name = (worker['name'] ?? 'Unknown').toString();
    final breaks = breaksFromData(worker['breaks']);

    return _buildStaffCard(
      name: name,
      role: 'shagird_worker'.tr,
      fatherName: priv['fatherName']?.toString(),
      cnic: priv['cnic']?.toString(),
      imageUrl: worker['profileImage']?.toString(),
      isOwner: false,
      rating: (worker['rating'] ?? 0.0).toDouble(),
      reviewCount: (worker['reviewCount'] ?? 0) as int,
      breaks: breaks,
      theme: theme,
      trailing: PopupMenuButton<String>(
        enabled: !_busy,
        onSelected: (action) {
          if (action == 'edit') {
            _editStaff(
              id,
              name,
              priv['fatherName']?.toString() ?? '',
              priv['cnic']?.toString() ?? '',
            );
          } else if (action == 'breaks') {
            _editBreaks(workerId: id, name: name, breaks: breaks);
          } else if (action == 'remove') {
            _removeStaff(id, name);
          }
        },
        itemBuilder: (_) => [
          PopupMenuItem(value: 'edit', child: Text('urgent_edit'.tr)),
          PopupMenuItem(value: 'breaks', child: Text('Breaks')),
          PopupMenuItem(
            value: 'remove',
            child: Text('remove'.tr, style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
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

  Future<void> _editStaff(
      String id,
      String name,
      String fatherName,
      String cnic,
      ) async {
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
        content: Text(
          '$name will no longer appear for new bookings. Past bookings are kept.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text('cancel'.tr),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text('remove'.tr, style: TextStyle(color: Colors.white)),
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

  /// Opens the break editor. workerId == null means the owner (Ustad).
  Future<void> _editBreaks({
    String? workerId,
    required String name,
    required List<Map<String, dynamic>> breaks,
  }) async {
    final result = await showModalBottomSheet<List<Map<String, dynamic>>>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => _BreaksSheet(name: name, initial: breaks),
    );
    if (result == null) return;

    await _run(() => workerId == null
        ? _staff.setOwnerBreaks(_ownerId, result)
        : _staff.setWorkerBreaks(_ownerId, workerId, result));
  }

  /// Runs a Firestore/upload action with a busy flag and an error message.
  Future<void> _run(Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
    } catch (e) {
      Get.snackbar(
        'Error',
        'Could not save changes: $e',
        backgroundColor: Colors.redAccent,
        colorText: Colors.white,
      );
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
    List<Map<String, dynamic>> breaks = const [],
    required ThemeHelper theme,
    Widget? trailing,
  }) {
    final imageProvider = (imageUrl != null && imageUrl.isNotEmpty)
        ? _getImageProvider(imageUrl)
        : null;

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: theme.cardColor,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [theme.softShadow],
        border:
        isOwner ? Border.all(color: AppColors.primaryPink, width: 2) : null,
      ),
      child: Row(
        children: [
          Container(
            width: 60,
            height: 60,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: isOwner ? AppColors.primaryPink : theme.borderColor,
                width: 2,
              ),
              image: imageProvider != null
                  ? DecorationImage(image: imageProvider, fit: BoxFit.cover)
                  : null,
            ),
            child: imageProvider == null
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
                      child: Text(
                        name,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.bodyLarge.copyWith(
                          fontWeight: FontWeight.bold,
                          color: theme.textColor,
                        ),
                      ),
                    ),
                    if (isOwner) ...[
                      const SizedBox(width: 8),
                      Container(
                        padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(
                          color: AppColors.primaryPink.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          'ustad'.tr,
                          style: const TextStyle(
                            fontSize: 10,
                            color: AppColors.primaryPink,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  role,
                  style: AppTextStyles.label.copyWith(color: theme.mutedTextColor),
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Icon(
                      Icons.star_rounded,
                      size: 14,
                      color: reviewCount > 0
                          ? Colors.amber
                          : theme.mutedTextColor.withValues(alpha: 0.4),
                    ),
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
                      Text(
                        ' ($reviewCount)',
                        style: TextStyle(fontSize: 12, color: theme.mutedTextColor),
                      ),
                  ],
                ),
                if (breaks.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      const Icon(Icons.free_breakfast_outlined,
                          size: 12, color: Colors.orange),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          _breaksLabel(breaks),
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 11, color: theme.mutedTextColor),
                        ),
                      ),
                    ],
                  ),
                ],
                if (phone != null) ...[
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Icon(Icons.phone, size: 12, color: theme.mutedTextColor),
                      const SizedBox(width: 4),
                      Text(
                        phone,
                        style: TextStyle(fontSize: 12, color: theme.mutedTextColor),
                      ),
                    ],
                  ),
                ],
                if (fatherName != null && fatherName.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    '${'son_of'.tr}: $fatherName',
                    style: TextStyle(fontSize: 11, color: theme.mutedTextColor),
                  ),
                ],
                if (cnic != null && cnic.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    '${'cnic'.tr}: $cnic',
                    style: TextStyle(fontSize: 11, color: theme.mutedTextColor),
                  ),
                ],
              ],
            ),
          ),
          if (trailing != null) trailing,
        ],
      ),
    );
  }

  /// "01:00 PM-01:30 PM, 04:00 PM-04:15 PM"
  String _breaksLabel(List<Map<String, dynamic>> breaks) {
    return breaks.map((b) {
      final from = minutesToLabel(hhmmToMinutes(b['from'] as String));
      final to = minutesToLabel(hhmmToMinutes(b['to'] as String));
      return '$from-$to';
    }).join(', ');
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
  final XFile? photo;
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
  late final TextEditingController _name =
  TextEditingController(text: widget.name);
  late final TextEditingController _father =
  TextEditingController(text: widget.fatherName);
  late final TextEditingController _cnic =
  TextEditingController(text: widget.cnic);
  XFile? _photo;
  Uint8List? _previewBytes;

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
    if (x != null) {
      final bytes = await x.readAsBytes();
      setState(() {
        _photo = x;
        _previewBytes = bytes;
      });
    }
  }

  String? _required(String? v) =>
      (v == null || v.trim().isEmpty) ? 'Required' : null;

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
                  backgroundImage: _previewBytes != null ? MemoryImage(_previewBytes!) : null,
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
          child: Text('cancel'.tr),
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
          child: Text('save'.tr),
        ),
      ],
    );
  }
}

// ───────────── Breaks editor ─────────────

class _BreakRow {
  TimeOfDay from;
  TimeOfDay to;
  Set<int> days;
  _BreakRow({required this.from, required this.to, required this.days});
}

class _BreaksSheet extends StatefulWidget {
  final String name;
  final List<Map<String, dynamic>> initial;
  const _BreaksSheet({required this.name, required this.initial});

  @override
  State<_BreaksSheet> createState() => _BreaksSheetState();
}

class _BreaksSheetState extends State<_BreaksSheet> {
  static const _dayLetters = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];
  final List<_BreakRow> _rows = [];

  @override
  void initState() {
    super.initState();
    for (final b in widget.initial) {
      _rows.add(_BreakRow(
        from: _parse(b['from'] as String),
        to: _parse(b['to'] as String),
        days: ((b['days'] as List?) ?? [1, 2, 3, 4, 5, 6, 7])
            .map((e) => (e as num).toInt())
            .toSet(),
      ));
    }
  }

  TimeOfDay _parse(String hhmm) {
    final p = hhmm.split(':');
    return TimeOfDay(hour: int.parse(p[0]), minute: int.parse(p[1]));
  }

  String _fmt(TimeOfDay t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  void _toast(String msg) {
    Get.snackbar('Breaks', msg, snackPosition: SnackPosition.BOTTOM);
  }

  Future<void> _pick(_BreakRow row, {required bool isFrom}) async {
    final picked = await showTimePicker(
      context: context,
      initialTime: isFrom ? row.from : row.to,
    );
    if (picked == null) return;
    setState(() {
      if (isFrom) {
        row.from = picked;
      } else {
        row.to = picked;
      }
    });
  }

  void _save() {
    final out = <Map<String, dynamic>>[];
    for (final r in _rows) {
      final from = r.from.hour * 60 + r.from.minute;
      final to = r.to.hour * 60 + r.to.minute;
      if (to <= from) {
        _toast('A break must end after it starts.');
        return;
      }
      if (r.days.isEmpty) {
        _toast('Pick at least one day for each break.');
        return;
      }
      out.add({
        'from': _fmt(r.from),
        'to': _fmt(r.to),
        'days': r.days.toList()..sort(),
      });
    }
    Navigator.pop(context, out);
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          16,
          20,
          MediaQuery.of(context).viewInsets.bottom + 20,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Breaks for ${widget.name}',
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 4),
            Text(
              'Fixed clock times. Customers cannot book during these.',
              style: TextStyle(fontSize: 12, color: ThemeHelper(context).mutedTextColor),
            ),
            const SizedBox(height: 16),
            Flexible(
              child: _rows.isEmpty
                  ? const Center(child: Text('No breaks set.'))
                  : ListView.builder(
                shrinkWrap: true,
                itemCount: _rows.length,
                itemBuilder: (_, i) => _rowTile(_rows[i], i),
              ),
            ),
            const SizedBox(height: 8),
            TextButton.icon(
              onPressed: () => setState(() => _rows.add(_BreakRow(
                from: const TimeOfDay(hour: 13, minute: 0),
                to: const TimeOfDay(hour: 13, minute: 30),
                days: {1, 2, 3, 4, 5, 6, 7},
              ))),
              icon: const Icon(Icons.add),
              label: const Text('Add break'),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.pop(context),
                    child: Text('cancel'.tr),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primaryPink,
                    ),
                    onPressed: _save,
                    child: Text(
                      'save'.tr,
                      style: TextStyle(color: Colors.white),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _rowTile(_BreakRow r, int index) {
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                TextButton(
                  onPressed: () => _pick(r, isFrom: true),
                  child: Text('From ${r.from.format(context)}'),
                ),
                const Text('to'),
                TextButton(
                  onPressed: () => _pick(r, isFrom: false),
                  child: Text(r.to.format(context)),
                ),
                const Spacer(),
                IconButton(
                  icon: const Icon(Icons.delete_outline, color: Colors.red),
                  onPressed: () => setState(() => _rows.removeAt(index)),
                ),
              ],
            ),
            Wrap(
              spacing: 6,
              children: [
                for (int d = 1; d <= 7; d++)
                  FilterChip(
                    label: Text(_dayLetters[d - 1]),
                    selected: r.days.contains(d),
                    selectedColor: AppColors.primaryPink.withValues(alpha: 0.2),
                    onSelected: (on) => setState(() {
                      if (on) {
                        r.days.add(d);
                      } else {
                        r.days.remove(d);
                      }
                    }),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}