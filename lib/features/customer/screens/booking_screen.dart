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

const String _notifyNewBookingUrl =
    'https://rzypfwjhngpwlxfbxtcg.supabase.co/functions/v1/notify-new-booking';
const String _supabasePublishableKey =
    'sb_publishable_iO6I9436lSKFoeq_9bDXgQ_p8hXXD2L';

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
  String? _selectedTime;
  bool _isLoading = false;
  bool _isLoadingSlots = false;

  // Real business hours read from the salon's own settings — falls back to
  // 10 AM–8 PM / every day only if the owner hasn't set hours yet (e.g. an
  // older account created before this feature existed).
  late final Map<String, dynamic>? _businessHours =
  widget.salon['businessHours'] as Map<String, dynamic>?;
  late final List<String> _allTimeSlots = _generateTimeSlots();
  late final Set<int> _workingDays = Set<int>.from(
    (_businessHours?['workingDays'] as List?)?.map((e) => e as int) ??
        [1, 2, 3, 4, 5, 6, 7],
  );

  // For the selected day: timeSlot -> set of staffIds already booked at that time
  Map<String, Set<String>> _bookedStaffBySlot = {};

  // Full staff pool for this salon: owner (Ustad) + any workers, each with a stable id.
  // Sorted by each staff member's own rating (highest first) once that data exists —
  // defaults to 0 for everyone until the staff-rating feature is writing real values.
  late final List<Map<String, dynamic>> _staffPool = _buildStaffPool();

  String? _selectedStaffId;

  List<String> _generateTimeSlots() {
    final openStr = _businessHours?['openTime'] as String? ?? '10:00';
    final closeStr = _businessHours?['closeTime'] as String? ?? '20:00';

    final openParts = openStr.split(':');
    final closeParts = closeStr.split(':');
    final startMinutes = int.parse(openParts[0]) * 60 + int.parse(openParts[1]);
    var endMinutes = int.parse(closeParts[0]) * 60 + int.parse(closeParts[1]);

    // FIX: midnight (00:00) stores as the smallest possible value, which
    // looks "before" the opening time — but a salon open 8 AM to midnight
    // is a normal 16-hour day, not zero hours. Whenever closing time is at
    // or before opening time, treat it as rolling into the next day.
    if (endMinutes <= startMinutes) {
      endMinutes += 24 * 60;
    }

    final List<String> slots = [];
    for (int minutes = startMinutes; minutes < endMinutes; minutes += 30) {
      final displayMinutes = minutes % (24 * 60);
      final hour24 = displayMinutes ~/ 60;
      final minute = displayMinutes % 60;
      final period = hour24 >= 12 ? 'PM' : 'AM';
      final hour12 = hour24 > 12 ? hour24 - 12 : (hour24 == 0 ? 12 : hour24);
      final minuteStr = minute.toString().padLeft(2, '0');
      slots.add('${hour12.toString().padLeft(2, '0')}:$minuteStr $period');
    }
    return slots;
  }

  // Groups the flat slot list into Morning / Afternoon / Evening sections for display
  Map<String, List<String>> get _groupedSlots {
    final Map<String, List<String>> groups = {
      'morning': [],
      'afternoon': [],
      'evening': [],
    };
    for (var slot in _allTimeSlots) {
      final isPM = slot.contains('PM');
      final hour = int.parse(slot.split(':')[0]);
      if (!isPM) {
        groups['morning']!.add(slot);
      } else if (hour == 12 || hour < 4) {
        groups['afternoon']!.add(slot);
      } else {
        groups['evening']!.add(slot);
      }
    }
    return groups;
  }

  bool _isWorkingDay(DateTime day) => _workingDays.contains(day.weekday);

  List<Map<String, dynamic>> _buildStaffPool() {
    final List<Map<String, dynamic>> pool = [];

    pool.add({
      'id': 'owner',
      'name':
      widget.salon['ownerName'] ?? widget.salon['fullName'] ?? 'owner'.tr,
      'imageUrl': widget.salon['ownerProfileImage'],
      'isOwner': true,
      'phone': widget.salon['phoneNumber'],
      'rating': (widget.salon['ownerStaffRating'] ?? 0.0).toDouble(),
    });

    final workers = widget.salon['workers'] as List? ?? [];
    for (var i = 0; i < workers.length; i++) {
      final w = workers[i] as Map<String, dynamic>;
      if (w['isActive'] == false) continue;
      pool.add({
        'id': w['id'] ?? 'staff_$i',
        'name': w['name'] ?? 'Staff ${i + 1}',
        'imageUrl': w['profileImage'],
        'isOwner': false,
        'fatherName': w['fatherName'],
        'cnic': w['cnic'],
        'rating': (w['rating'] ?? 0.0).toDouble(),
      });
    }

    // Highest-rated staff first. Everyone defaults to 0 until real ratings exist,
    // in which case they keep their original (owner-first) order.
    pool.sort(
          (a, b) => (b['rating'] as double).compareTo(a['rating'] as double),
    );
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
    print(
      'DEBUG: BookingScreen initialized. Current discountRate: ${_bookingController.discountRate.value}',
    );
    _selectedDay = DateTime.now();
    _loadBookedSlotsForDay(_selectedDay!);
  }

  Future<void> _loadBookedSlotsForDay(DateTime day) async {
    setState(() {
      _isLoadingSlots = true;
      _selectedTime = null;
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
          .where(
        'status',
        whereIn: [
          'pending',
          'confirmed',
          'in_progress',
          'completed',
          'paid',
          'verified',
        ],
      )
          .get();

      final Map<String, Set<String>> bookedMap = {};
      for (var doc in snapshot.docs) {
        final data = doc.data();
        final String slot = data['timeSlot'] ?? '';
        // Legacy bookings made before staff selection existed have no staffId.
        // Treat those as occupying the owner's slot by default.
        final String staffId = data['staffId'] ?? 'owner';
        if (slot.isEmpty) continue;
        bookedMap.putIfAbsent(slot, () => <String>{}).add(staffId);
      }

      if (mounted) {
        setState(() {
          _bookedStaffBySlot = bookedMap;
          _isLoadingSlots = false;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _isLoadingSlots = false);
      debugPrint('Error loading booked slots: $e');
    }
  }

  bool _isSlotFullyBooked(String slot) {
    final bookedIds = _bookedStaffBySlot[slot] ?? <String>{};
    return bookedIds.length >= _staffPool.length;
  }

  @override
  Widget build(BuildContext context) {
    final theme = ThemeHelper(context);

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
            const SizedBox(height: 16),

            if (_isLoadingSlots)
              const Center(
                child: CircularProgressIndicator(color: AppColors.primaryPink),
              )
            else if (_selectedDay != null && !_isWorkingDay(_selectedDay!))
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: theme.cardColor,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: theme.borderColor),
                ),
                child: Row(
                  children: [
                    Icon(Icons.event_busy_rounded, color: theme.mutedTextColor),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'closed_on_this_day'.tr,
                        style: TextStyle(color: theme.mutedTextColor),
                      ),
                    ),
                  ],
                ),
              )
            else
              ..._groupedSlots.entries.where((e) => e.value.isNotEmpty).map((
                  entry,
                  ) {
                final sectionIcon = switch (entry.key) {
                  'morning' => Icons.wb_twilight_rounded,
                  'afternoon' => Icons.wb_sunny_rounded,
                  _ => Icons.nightlight_round,
                };
                return Padding(
                  padding: const EdgeInsets.only(bottom: 20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            sectionIcon,
                            size: 16,
                            color: AppColors.primaryPink,
                          ),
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
                        children: entry.value.map((time) {
                          final isSelected = _selectedTime == time;
                          final isFull = _isSlotFullyBooked(time);

                          return GestureDetector(
                            onTap: isFull
                                ? null
                                : () => setState(() {
                              _selectedTime = time;
                              _selectedStaffId = null;
                            }),
                            child: Container(
                              width: 96,
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              decoration: BoxDecoration(
                                color: isFull
                                    ? theme.borderColor.withValues(alpha: 0.2)
                                    : (isSelected
                                    ? AppColors.primaryPink
                                    : theme.cardColor),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: isSelected
                                      ? AppColors.primaryPink
                                      : theme.borderColor,
                                ),
                                boxShadow: isSelected
                                    ? [
                                  BoxShadow(
                                    color: AppColors.primaryPink
                                        .withValues(alpha: 0.3),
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
                                    time,
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      color: isFull
                                          ? theme.mutedTextColor
                                          : (isSelected
                                          ? Colors.white
                                          : theme.textColor),
                                      fontWeight: FontWeight.w600,
                                      fontSize: 13,
                                    ),
                                  ),
                                  if (isFull) ...[
                                    const SizedBox(height: 2),
                                    Text(
                                      'slot_booked'.tr,
                                      style: TextStyle(
                                        fontSize: 9,
                                        color: theme.mutedTextColor,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                    ],
                  ),
                );
              }),

            // Staff selection — only shown once a time slot is picked
            if (_selectedTime != null) ...[
              const SizedBox(height: 10),
              Text('select_staff'.tr, style: AppTextStyles.headingMedium),
              const SizedBox(height: 16),
              ..._staffPool.map((staff) {
                final bookedIds =
                    _bookedStaffBySlot[_selectedTime!] ?? <String>{};
                final isBusy = bookedIds.contains(staff['id']);
                final isSelected = _selectedStaffId == staff['id'];
                final String? imageUrl = staff['imageUrl'];

                return GestureDetector(
                  onTap: isBusy
                      ? null
                      : () => setState(() => _selectedStaffId = staff['id']),
                  child: Opacity(
                    opacity: isBusy ? 0.5 : 1.0,
                    child: Container(
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: theme.cardColor,
                        borderRadius: BorderRadius.circular(16),
                        boxShadow: [theme.softShadow],
                        border: isSelected
                            ? Border.all(color: AppColors.primaryPink, width: 2)
                            : (staff['isOwner'] == true
                            ? Border.all(
                          color: AppColors.primaryPink.withValues(alpha:
                          0.4,
                          ),
                          width: 1,
                        )
                            : null),
                      ),
                      child: Row(
                        children: [
                          // Profile image, same style as owner_staff_screen
                          Container(
                            width: 52,
                            height: 52,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: staff['isOwner'] == true
                                    ? AppColors.primaryPink
                                    : theme.borderColor,
                                width: 2,
                              ),
                              image:
                              (imageUrl != null &&
                                  imageUrl.isNotEmpty &&
                                  _getImageProvider(imageUrl) != null)
                                  ? DecorationImage(
                                image: _getImageProvider(imageUrl)!,
                                fit: BoxFit.cover,
                              )
                                  : null,
                            ),
                            child:
                            (imageUrl == null ||
                                imageUrl.isEmpty ||
                                _getImageProvider(imageUrl) == null)
                                ? Icon(
                              staff['isOwner'] == true
                                  ? Icons.star
                                  : Icons.person,
                              color: staff['isOwner'] == true
                                  ? AppColors.primaryPink
                                  : theme.mutedTextColor,
                            )
                                : null,
                          ),
                          const SizedBox(width: 14),

                          // Name + role + optional father/cnic
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Flexible(
                                      child: Text(
                                        staff['name'],
                                        style: AppTextStyles.bodyLarge
                                            .copyWith(
                                          fontWeight: FontWeight.bold,
                                          color: theme.textColor,
                                        ),
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    if (staff['isOwner'] == true) ...[
                                      const SizedBox(width: 6),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 6,
                                          vertical: 1,
                                        ),
                                        decoration: BoxDecoration(
                                          color: AppColors.primaryPink
                                              .withValues(alpha: 0.1),
                                          borderRadius: BorderRadius.circular(
                                            6,
                                          ),
                                        ),
                                        child: Text(
                                          'ustad'.tr,
                                          style: const TextStyle(
                                            fontSize: 9,
                                            color: AppColors.primaryPink,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  staff['isOwner'] == true
                                      ? 'ustad_owner'.tr
                                      : 'shagird_worker'.tr,
                                  style: AppTextStyles.label.copyWith(
                                    color: theme.mutedTextColor,
                                    fontSize: 11,
                                  ),
                                ),
                                if ((staff['rating'] as double) > 0) ...[
                                  const SizedBox(height: 2),
                                  Row(
                                    children: [
                                      const Icon(
                                        Icons.star_rounded,
                                        size: 12,
                                        color: Colors.amber,
                                      ),
                                      const SizedBox(width: 2),
                                      Text(
                                        (staff['rating'] as double)
                                            .toStringAsFixed(1),
                                        style: TextStyle(
                                          fontSize: 11,
                                          color: theme.mutedTextColor,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ],
                            ),
                          ),

                          // Free / Busy / Selected status
                          if (isSelected)
                            const Icon(
                              Icons.check_circle,
                              color: AppColors.primaryPink,
                            )
                          else
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color:
                                (isBusy ? Colors.redAccent : Colors.green)
                                    .withValues(alpha: 0.1),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color:
                                  (isBusy ? Colors.redAccent : Colors.green)
                                      .withValues(alpha: 0.3),
                                ),
                              ),
                              child: Text(
                                isBusy ? 'busy'.tr : 'free'.tr,
                                style: TextStyle(
                                  color: isBusy
                                      ? Colors.redAccent
                                      : Colors.green,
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
              }),
            ],

            const SizedBox(height: 30),
            // Price Summary Section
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
                            .fold(
                          0.0,
                              (sum, s) => sum + (s['price'] as int),
                        ) *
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
                onTap:
                (_selectedDay != null &&
                    _selectedTime != null &&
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

  void _submitBooking() async {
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
      'timeSlot': _selectedTime,
      'staffId': _selectedStaffId,
      'staffName': selectedStaff['name'],
      'status': 'pending',
      'createdAt': FieldValue.serverTimestamp(),
    };

    try {
      // Reserve the slot(s) and create the booking atomically, so two
      // customers can never both get the same staff member at the same time.
      final timeParts = _selectedTime!.split(' ');
      final hm = timeParts[0].split(':');
      var startHour = int.parse(hm[0]) % 12;
      if (timeParts[1].toUpperCase() == 'PM') startHour += 12;
      final startMinute = startHour * 60 + int.parse(hm[1]);
      final totalMinutes = _bookingController.totalDuration;
      final slotCount = ((totalMinutes <= 0 ? 30 : totalMinutes) / 30).ceil();

      await BookingLockService.createBookingWithLocks(
        bookingRef: bookingRef,
        bookingData: bookingData,
        ownerId: widget.ownerId,
        day: _selectedDay!,
        staffId: _selectedStaffId!,
        startMinute: startMinute,
        slotCount: slotCount,
      );
      setState(() => _isLoading = false);
      _bookingController.discountRate.value = 0.0; // Reset discount

      // Notify the owner (in-app + push) — fire-and-forget, never blocks
      // the booking success flow even if the notification fails.
      NotificationWriter.newBooking(bookingRef.id); // instant in-app
      _notifyOwnerOfNewBooking(bookingRef.id); // push

      Get.to(
            () => SuccessScreen(
          bookingId: bookingRef.id,
          dateTime:
          '${_selectedDay!.toString().split(' ')[0]} · $_selectedTime',
        ),
      );
    } on SlotTakenException {
      setState(() => _isLoading = false);
      Get.snackbar('error'.tr, 'slot_just_taken'.tr,
          backgroundColor: Colors.redAccent, colorText: Colors.white);
      _loadBookedSlotsForDay(_selectedDay!); // refresh so it shows as taken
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
          _bookingController.discountRate.value = 0.0;
          NotificationWriter.newBooking(bookingRef.id);
          _notifyOwnerOfNewBooking(bookingRef.id);
          Get.to(
                () => SuccessScreen(
              bookingId: bookingRef.id,
              dateTime:
              '${_selectedDay!.toString().split(' ')[0]} · $_selectedTime',
            ),
          );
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