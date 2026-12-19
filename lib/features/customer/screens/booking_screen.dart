import 'package:saloon_app/core/services/notification_writer.dart';
import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:firebase_auth/firebase_auth.dart';
import 'package:table_calendar/table_calendar.dart';
import 'package:saloon_app/core/theme/app_colors.dart';
import 'package:saloon_app/core/theme/app_text_styles.dart';
import 'package:saloon_app/core/theme/theme_helper.dart';
import 'package:saloon_app/core/controllers/booking_controller.dart';
import 'package:saloon_app/shared/widgets/app_button.dart';
import 'package:saloon_app/features/customer/screens/success_screen.dart';
import 'package:saloon_app/core/controllers/user_controller.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/services/booking_lock_service.dart';
import '../../../core/services/slot_availability.dart';

const String _notifyNewBookingUrl =
    'https://rzypfwjhngpwlxfbxtcg.supabase.co/functions/v1/notify-new-booking';
const String _supabasePublishableKey =
    'sb_publishable_iO6I9436lSKFoeq_9bDXgQ_p8hXXD2L';

// Statuses that keep a slot occupied.
const List<String> _occupyingStatuses = [
  'pending',
  'confirmed',
  'in_progress',
  'paid',
  'verified',
  'completed',
];

class BookingScreen extends StatefulWidget {
  final Map<String, dynamic> salon;
  final String ownerId;

  const BookingScreen({super.key, required this.salon, required this.ownerId});

  @override
  State<BookingScreen> createState() => _BookingScreenState();
}

class _BookingScreenState extends State<BookingScreen> {
  final BookingController _bookingController = Get.find<BookingController>();
  DateTime _focusedDay = DateTime.now();
  DateTime? _selectedDay;
  int? _selectedStartMin; // chosen start time, minutes from midnight
  String? _selectedStaffId;
  bool _isLoading = false;
  bool _isLoadingSlots = false;

  late final Map<String, dynamic>? _businessHours =
  widget.salon['businessHours'] as Map<String, dynamic>?;
  late final Set<int> _workingDays = Set<int>.from(
    (_businessHours?['workingDays'] as List?)?.map((e) => e as int) ??
        [1, 2, 3, 4, 5, 6, 7],
  );
  late final int _openMin =
  hhmmToMinutes(_businessHours?['openTime'] as String? ?? '10:00');
  late final int _closeMin = () {
    final c = hhmmToMinutes(_businessHours?['closeTime'] as String? ?? '20:00');
    return c <= _openMin ? c + 1440 : c; // salon closes after midnight
  }();

  // Full staff pool: owner (Ustad) + active workers, each with breaks.
  late final List<Map<String, dynamic>> _staffPool = _buildStaffPool();

  // staffId -> occupied spans on the selected day
  Map<String, List<Span>> _busyByStaff = {};

  int get _durationMin {
    final d = _bookingController.totalDuration;
    return d <= 0 ? 30 : d.round();
  }

  List<int> get _allStarts => [
    for (int m = _openMin; m + _durationMin <= _closeMin; m += kSlotStepMinutes) m,
  ];

  bool _isWorkingDay(DateTime day) => _workingDays.contains(day.weekday);

  int? get _nowMinutesIfToday {
    final day = _selectedDay;
    final now = DateTime.now();
    if (day == null || !isSameDay(day, now)) return null;
    return now.hour * 60 + now.minute;
  }

  List<Map<String, dynamic>> _buildStaffPool() {
    final List<Map<String, dynamic>> pool = [];

    pool.add({
      'id': 'owner',
      'name': widget.salon['ownerName'] ?? widget.salon['fullName'] ?? 'owner'.tr,
      'imageUrl': widget.salon['ownerProfileImage'],
      'isOwner': true,
      'rating': (widget.salon['ownerStaffRating'] ?? 0.0).toDouble(),
      'breaks': breaksFromData(widget.salon['ownerBreaks']),
    });

    final workers = widget.salon['workers'] as List? ?? [];
    for (var i = 0; i < workers.length; i++) {
      final w = Map<String, dynamic>.from(workers[i] as Map);
      if (w['isActive'] == false) continue;
      pool.add({
        'id': w['id'] ?? 'staff_$i',
        'name': w['name'] ?? 'Staff ${i + 1}',
        'imageUrl': w['profileImage'],
        'isOwner': false,
        'rating': (w['rating'] ?? 0.0).toDouble(),
        'breaks': breaksFromData(w['breaks']),
      });
    }

    pool.sort((a, b) => (b['rating'] as double).compareTo(a['rating'] as double));
    return pool;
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

  @override
  void initState() {
    super.initState();
    _selectedDay = DateTime.now();
    _loadBookedSlotsForDay(_selectedDay!);
  }

  Future<void> _loadBookedSlotsForDay(DateTime day) async {
    setState(() {
      _isLoadingSlots = true;
      _selectedStartMin = null;
      _selectedStaffId = null;
    });

    final startOfDay = DateTime(day.year, day.month, day.day);
    final endOfDay = startOfDay.add(const Duration(days: 1));

    try {
      final snapshot = await FirebaseFirestore.instance
          .collection('bookings')
          .where('ownerId', isEqualTo: widget.ownerId)
          .where('date', isGreaterThanOrEqualTo: Timestamp.fromDate(startOfDay))
          .where('date', isLessThan: Timestamp.fromDate(endOfDay))
          .where('status', whereIn: _occupyingStatuses)
          .get();

      final Map<String, List<Span>> busy = {};
      for (final doc in snapshot.docs) {
        final d = doc.data();
        final span = spanFromBooking(d);
        if (span == null) continue;
        // Legacy bookings made before staff selection have no staffId.
        final staffId = (d['staffId'] as String?) ?? 'owner';
        busy.putIfAbsent(staffId, () => []).add(span);
      }

      if (mounted) {
        setState(() {
          _busyByStaff = busy;
          _isLoadingSlots = false;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _isLoadingSlots = false);
      debugPrint('Error loading booked slots: $e');
    }
  }

  /// staffId -> (slot start -> state) for the selected day.
  Map<String, Map<int, SlotInfo>> _computeGrid() {
    final day = _selectedDay ?? DateTime.now();
    final now = _nowMinutesIfToday;
    final out = <String, Map<int, SlotInfo>>{};
    for (final staff in _staffPool) {
      final id = staff['id'] as String;
      final slots = slotsForStaff(
        openMin: _openMin,
        closeMin: _closeMin,
        durationMin: _durationMin,
        busy: _busyByStaff[id] ?? const <Span>[],
        breaks: breaksForDay(staff['breaks'] as List, day),
        nowMinutes: now,
      );
      out[id] = {for (final s in slots) s.start: s};
    }
    return out;
  }

  /// State of a start time when ANY staff member may be picked.
  SlotInfo _anyStaffState(int start, Map<String, Map<int, SlotInfo>> grid) {
    final states = grid.values
        .map((g) => g[start])
        .whereType<SlotInfo>()
        .toList();
    final free = states.where((s) => s.state == SlotState.free);
    if (free.isNotEmpty) return free.first;
    final blocked = states
        .where((s) => s.state == SlotState.busy || s.state == SlotState.onBreak)
        .toList();
    if (blocked.isEmpty) return SlotInfo(start, SlotState.past);
    // Show the one that frees up soonest.
    return blocked.reduce((a, b) => (a.until ?? 0) <= (b.until ?? 0) ? a : b);
  }

  @override
  Widget build(BuildContext context) {
    final theme = ThemeHelper(context);
    final grid = _computeGrid();

    return Scaffold(
      backgroundColor: theme.backgroundColor,
      appBar: AppBar(title: Text('book_appointment'.tr)),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('select_date'.tr, style: AppTextStyles.headingMedium),
            TableCalendar(
              firstDay: DateTime.now(),
              lastDay: DateTime.now().add(const Duration(days: 30)),
              focusedDay: _focusedDay,
              headerStyle: const HeaderStyle(
                formatButtonVisible: false,
                titleCentered: true,
              ),
              selectedDayPredicate: (day) => isSameDay(_selectedDay, day),
              enabledDayPredicate: _isWorkingDay,
              onDaySelected: (selectedDay, focusedDay) {
                setState(() {
                  _selectedDay = selectedDay;
                  _focusedDay = focusedDay;
                });
                _loadBookedSlotsForDay(selectedDay);
              },
              calendarStyle: CalendarStyle(
                selectedDecoration: const BoxDecoration(
                  color: AppColors.primaryPink,
                  shape: BoxShape.circle,
                ),
                todayDecoration: BoxDecoration(
                  color: AppColors.primaryPink.withValues(alpha: 0.5),
                  shape: BoxShape.circle,
                ),
              ),
            ),
            const SizedBox(height: 30),
            Text('select_time'.tr, style: AppTextStyles.headingMedium),
            const SizedBox(height: 6),
            _durationNote(theme),
            const SizedBox(height: 16),
            if (_isLoadingSlots)
              const Center(
                child: CircularProgressIndicator(color: AppColors.primaryPink),
              )
            else if (_selectedDay != null && !_isWorkingDay(_selectedDay!))
              _infoBox(Icons.event_busy_rounded, 'closed_on_this_day'.tr, theme)
            else
              _buildTimeGrid(theme, grid),
            if (_selectedStartMin != null) _buildStaffSection(theme, grid),
            const SizedBox(height: 30),
            Obx(
                  () => Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: theme.cardColor,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: theme.borderColor),
                ),
                child: Column(
                  children: [
                    _priceRow(
                      'subtotal'.tr,
                      _bookingController.services
                          .where((s) => s['isSelected'] == true)
                          .fold(0.0, (sum, s) => sum + (s['price'] as int)),
                      false,
                    ),
                    if (_bookingController.discountRate.value > 0)
                      _priceRow(
                        '${'discount'.tr} (${_bookingController.discountRate.value.toInt()}%)',
                        _bookingController.services
                            .where((s) => s['isSelected'] == true)
                            .fold(0.0, (sum, s) => sum + (s['price'] as int)) *
                            (_bookingController.discountRate.value / 100),
                        true,
                      ),
                    const Divider(),
                    _priceRow(
                      'total'.tr,
                      _bookingController.totalPrice,
                      false,
                      isTotal: true,
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 40),
            Obx(
                  () => AppButton(
                label:
                '${'confirm_booking'.tr} (Rs. ${_bookingController.totalPrice.toInt()})',
                onTap: (_selectedDay != null &&
                    _selectedStartMin != null &&
                    _selectedStaffId != null)
                    ? _submitBooking
                    : () => Get.snackbar('required'.tr, 'please_select'.tr),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ───────────── Time grid ─────────────

  Widget _durationNote(ThemeHelper theme) {
    final start = _selectedStartMin;
    final text = start == null
        ? 'Your services take $_durationMin min. Slots are 15 min apart.'
        : 'Your services take $_durationMin min: '
        '${minutesToLabel(start)} to ${minutesToLabel(start + _durationMin)}';
    return Text(text, style: TextStyle(fontSize: 12, color: theme.mutedTextColor));
  }

  Widget _buildTimeGrid(ThemeHelper theme, Map<String, Map<int, SlotInfo>> grid) {
    final visible = _allStarts
        .map((m) => _anyStaffState(m, grid))
        .where((s) => s.state != SlotState.past)
        .toList();

    if (visible.isEmpty) {
      return _infoBox(
        Icons.schedule_rounded,
        'No slots left today. Please pick another date.',
        theme,
      );
    }

    final groups = <String, List<SlotInfo>>{
      'morning': [],
      'afternoon': [],
      'evening': [],
    };
    for (final s in visible) {
      final key = s.start < 720 ? 'morning' : (s.start < 960 ? 'afternoon' : 'evening');
      groups[key]!.add(s);
    }
    const icons = {
      'morning': Icons.wb_twilight_rounded,
      'afternoon': Icons.wb_sunny_rounded,
      'evening': Icons.nightlight_round,
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final entry in groups.entries.where((e) => e.value.isNotEmpty)) ...[
          Row(
            children: [
              Icon(icons[entry.key], size: 16, color: AppColors.primaryPink),
              const SizedBox(width: 6),
              Text(
                entry.key.tr,
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: theme.mutedTextColor,
                  fontSize: 13,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [for (final s in entry.value) _slotTile(s, theme)],
          ),
          const SizedBox(height: 20),
        ],
      ],
    );
  }

  Widget _slotTile(SlotInfo s, ThemeHelper theme) {
    final selected = _selectedStartMin == s.start;
    final blocked = s.state != SlotState.free;
    final String? tag = switch (s.state) {
      SlotState.busy => 'Booked',
      SlotState.onBreak => 'Break',
      _ => null,
    };

    return GestureDetector(
      onTap: blocked
          ? null
          : () => setState(() {
        _selectedStartMin = s.start;
        _selectedStaffId = null;
      }),
      child: Container(
        width: 96,
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          color: blocked
              ? theme.borderColor.withValues(alpha: 0.2)
              : (selected ? AppColors.primaryPink : theme.cardColor),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected ? AppColors.primaryPink : theme.borderColor,
          ),
          boxShadow: selected
              ? [
            BoxShadow(
              color: AppColors.primaryPink.withValues(alpha: 0.3),
              blurRadius: 8,
              offset: const Offset(0, 3),
            ),
          ]
              : null,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              minutesToLabel(s.start),
              style: TextStyle(
                color: blocked
                    ? theme.mutedTextColor
                    : (selected ? Colors.white : theme.textColor),
                fontWeight: FontWeight.w600,
                fontSize: 13,
              ),
            ),
            if (tag != null) ...[
              const SizedBox(height: 2),
              Text(tag, style: TextStyle(fontSize: 9, color: theme.mutedTextColor)),
            ],
          ],
        ),
      ),
    );
  }

  // ───────────── Staff ─────────────

  Widget _buildStaffSection(ThemeHelper theme, Map<String, Map<int, SlotInfo>> grid) {
    final start = _selectedStartMin!;
    final freeCount = _staffPool
        .where((st) => grid[st['id']]?[start]?.state == SlotState.free)
        .length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 10),
        Text('select_staff'.tr, style: AppTextStyles.headingMedium),
        const SizedBox(height: 10),
        _infoBox(
          Icons.groups_rounded,
          '$freeCount of ${_staffPool.length} staff are free at ${minutesToLabel(start)}.',
          theme,
        ),
        const SizedBox(height: 6),
        ..._staffPool.map((staff) => _staffCard(staff, theme, grid)),
      ],
    );
  }

  Widget _staffCard(
      Map<String, dynamic> staff,
      ThemeHelper theme,
      Map<String, Map<int, SlotInfo>> grid,
      ) {
    final id = staff['id'] as String;
    final start = _selectedStartMin!;
    final info = grid[id]?[start];
    final state = info?.state ?? SlotState.busy;
    final isFree = state == SlotState.free;
    final isSelected = _selectedStaffId == id;
    final isOwner = staff['isOwner'] == true;
    final name = staff['name'].toString();

    late final String statusText;
    late final Color statusColor;
    switch (state) {
      case SlotState.free:
        statusText = 'Free';
        statusColor = Colors.green;
      case SlotState.busy:
        statusText = 'Busy until ${minutesToLabel(info?.until ?? start)}';
        statusColor = Colors.redAccent;
      case SlotState.onBreak:
        statusText = 'Break until ${minutesToLabel(info?.until ?? start)}';
        statusColor = Colors.orange;
      case SlotState.past:
        statusText = 'Passed';
        statusColor = Colors.grey;
    }

    return GestureDetector(
      onTap: () {
        if (isFree) {
          setState(() => _selectedStaffId = id);
        } else {
          Get.snackbar(
            name,
            '$name is not available at ${minutesToLabel(start)}. '
                '$statusText. Please choose another staff member.',
            snackPosition: SnackPosition.BOTTOM,
          );
        }
      },
      child: Opacity(
        opacity: isFree ? 1.0 : 0.6,
        child: Container(
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: theme.cardColor,
            borderRadius: BorderRadius.circular(16),
            boxShadow: [theme.softShadow],
            border: isSelected
                ? Border.all(color: AppColors.primaryPink, width: 2)
                : null,
          ),
          child: Row(
            children: [
              _avatar(staff['imageUrl'] as String?, isOwner, theme),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.bodyLarge.copyWith(
                        fontWeight: FontWeight.bold,
                        color: theme.textColor,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      isOwner ? 'ustad_owner'.tr : 'shagird_worker'.tr,
                      style: AppTextStyles.label.copyWith(
                        color: theme.mutedTextColor,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
              if (isSelected)
                const Icon(Icons.check_circle, color: AppColors.primaryPink)
              else
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: statusColor.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: statusColor.withValues(alpha: 0.3)),
                  ),
                  child: Text(
                    statusText,
                    style: TextStyle(
                      color: statusColor,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _avatar(String? imageUrl, bool isOwner, ThemeHelper theme) {
    final provider = (imageUrl != null && imageUrl.isNotEmpty)
        ? _getImageProvider(imageUrl)
        : null;
    return Container(
      width: 52,
      height: 52,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(
          color: isOwner ? AppColors.primaryPink : theme.borderColor,
          width: 2,
        ),
        image: provider != null
            ? DecorationImage(image: provider, fit: BoxFit.cover)
            : null,
      ),
      child: provider == null
          ? Icon(
        isOwner ? Icons.star : Icons.person,
        color: isOwner ? AppColors.primaryPink : theme.mutedTextColor,
      )
          : null,
    );
  }

  Widget _infoBox(IconData icon, String text, ThemeHelper theme) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: theme.cardColor,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: theme.borderColor),
      ),
      child: Row(
        children: [
          Icon(icon, color: theme.mutedTextColor),
          const SizedBox(width: 12),
          Expanded(
            child: Text(text, style: TextStyle(color: theme.mutedTextColor)),
          ),
        ],
      ),
    );
  }

  Widget _priceRow(
      String label,
      double price,
      bool isDiscount, {
        bool isTotal = false,
      }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: TextStyle(
              fontWeight: isTotal ? FontWeight.bold : FontWeight.normal,
              color: isDiscount ? Colors.green : null,
            ),
          ),
          Text(
            '${isDiscount ? '-' : ''}Rs. ${price.toInt()}',
            style: TextStyle(
              fontWeight: isTotal ? FontWeight.bold : FontWeight.normal,
              color: isDiscount
                  ? Colors.green
                  : (isTotal ? AppColors.primaryPink : null),
            ),
          ),
        ],
      ),
    );
  }

  // ───────────── Submit ─────────────

  void _submitBooking() async {
    final startMin = _selectedStartMin!;
    final duration = _durationMin;
    final endMin = startMin + duration;
    final timeLabel = minutesToLabel(startMin);

    setState(() => _isLoading = true);

    final authService = Get.find<AuthService>();
    final bookingRef = FirebaseFirestore.instance.collection('bookings').doc();
    final selectedStaff = _staffPool.firstWhere(
          (s) => s['id'] == _selectedStaffId,
    );

    final bookingData = {
      'bookingId': bookingRef.id,
      'customerId': authService.uid,
      'customerName': Get.find<UserController>().userName.value,
      'customerImage': Get.find<UserController>().userProfileImage.value,
      'ownerId': widget.ownerId,
      'salonName':
      widget.salon['salonName'] ?? widget.salon['name'] ?? 'Unnamed Salon',
      'services': _bookingController.selectedServices,
      'totalPrice': _bookingController.totalPrice.toInt(),
      'date': Timestamp.fromDate(
        DateTime(_selectedDay!.year, _selectedDay!.month, _selectedDay!.day),
      ),
      'timeSlot': timeLabel,
      'startMin': startMin,
      'endMin': endMin,
      'durationMin': duration,
      'staffId': _selectedStaffId,
      'staffName': selectedStaff['name'],
      'status': 'pending',
      'createdAt': FieldValue.serverTimestamp(),
    };

    void goToSuccess() {
      _bookingController.discountRate.value = 0.0;
      NotificationWriter.newBooking(bookingRef.id);
      _notifyOwnerOfNewBooking(bookingRef.id);
      Get.to(
            () => SuccessScreen(
          bookingId: bookingRef.id,
          dateTime: '${_selectedDay!.toString().split(' ')[0]} · $timeLabel',
        ),
      );
    }

    try {
      await BookingLockService.createBookingWithLocks(
        bookingRef: bookingRef,
        bookingData: bookingData,
        ownerId: widget.ownerId,
        day: _selectedDay!,
        staffId: _selectedStaffId!,
        startMinute: startMin,
        slotCount: (duration / kSlotStepMinutes).ceil(),
      );
      setState(() => _isLoading = false);
      goToSuccess();
    } on SlotTakenException {
      setState(() => _isLoading = false);
      Get.snackbar('error'.tr, 'slot_just_taken'.tr,
          backgroundColor: Colors.redAccent, colorText: Colors.white);
      _loadBookedSlotsForDay(_selectedDay!); // refresh the grid and staff status
    } on FirebaseException catch (e) {
      if (e.code == 'unavailable') {
        // The write may have succeeded even though the response was lost.
        bool saved = false;
        try {
          final doc = await bookingRef.get(const GetOptions(source: Source.server));
          saved = doc.exists;
        } catch (_) {
          saved = false;
        }
        if (saved) {
          setState(() => _isLoading = false);
          goToSuccess();
          return;
        }
      }
      setState(() => _isLoading = false);
      Get.snackbar(
        'error'.tr,
        'Connection lost. Check My Bookings before trying again.',
        backgroundColor: Colors.redAccent,
        colorText: Colors.white,
      );
    } catch (e) {
      setState(() => _isLoading = false);
      Get.snackbar(
        'error'.tr,
        '${'failed_to_book'.tr}: $e',
        backgroundColor: Colors.redAccent,
        colorText: Colors.white,
      );
    }
  }

  Future<void> _notifyOwnerOfNewBooking(String bookingId) async {
    try {
      final idToken = await FirebaseAuth.instance.currentUser?.getIdToken();
      if (idToken == null) return;

      await http.post(
        Uri.parse(_notifyNewBookingUrl),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $idToken',
          'apikey': _supabasePublishableKey,
        },
        body: jsonEncode({'bookingId': bookingId}),
      );
    } catch (e) {
      debugPrint(
        'Owner notification failed (booking itself still succeeded): $e',
      );
    }
  }
}