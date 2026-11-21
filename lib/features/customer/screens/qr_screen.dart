// lib/features/customer/screens/qr_screen.dart
import 'dart:async';
import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:saloon_app/core/services/qr_service.dart';
import 'package:saloon_app/core/theme/app_colors.dart';
import 'package:saloon_app/core/theme/app_text_styles.dart';
import 'package:saloon_app/core/theme/theme_helper.dart';
import 'package:saloon_app/features/customer/customer_main_wrapper.dart';

class QRScreen extends StatefulWidget {
  final String bookingId;
  final String ownerId;

  const QRScreen({
    super.key,
    required this.bookingId,
    required this.ownerId,
  });

  @override
  State<QRScreen> createState() => _QRScreenState();
}

class _QRScreenState extends State<QRScreen> {
  String _qrData = '';
  bool _isLoading = true;
  int _secondsRemaining = 0;
  Timer? _ticker;
  StreamSubscription<DocumentSnapshot>? _bookingSub;
  bool _done = false;

  @override
  void initState() {
    super.initState();
    _listenForVerification();
    _loadQR();
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _bookingSub?.cancel();
    super.dispose();
  }

  // When the owner scans and verifies, leave this screen and show the booking.
  void _listenForVerification() {
    _bookingSub = FirebaseFirestore.instance
        .collection('bookings')
        .doc(widget.bookingId)
        .snapshots()
        .listen((snap) {
      if (snap.data()?['qrVerified'] == true) _onVerified();
    });
  }

  void _onVerified() {
    if (_done || !mounted) return;
    _done = true;
    _ticker?.cancel();
    _bookingSub?.cancel();

    Get.offAll(() => CustomerMainWrapper(
      initialIndex: 2, // My Bookings
      bookingsTab: 'completed',
      highlightBookingId: widget.bookingId,
    ));
    Get.snackbar('Verified', 'Your booking is verified.',
        snackPosition: SnackPosition.BOTTOM, duration: const Duration(seconds: 2));
  }

  // 1. Use a QR that is already made and still valid: instant, straight from Firestore.
  // 2. Otherwise ask the server for a new one.
  Future<void> _loadQR() async {
    if (mounted) setState(() => _isLoading = true);

    final cached = await _cachedQR();
    if (cached != null) {
      _show(cached.qr, cached.exp);
      return;
    }

    final qr = await QrService.generateQr(widget.bookingId);
    if (!mounted) return;
    final exp = qr == null ? null : _expOf(qr);
    if (qr == null || exp == null) {
      setState(() => _isLoading = false);
      return;
    }
    _show(qr, exp);
  }

  Future<({String qr, int exp})?> _cachedQR() async {
    try {
      final snap = await FirebaseFirestore.instance
          .collection('qr_tokens')
          .doc(widget.bookingId)
          .get();
      final d = snap.data();
      if (d == null || d['used'] == true || d['qr'] == null || d['exp'] == null) return null;
      final exp = (d['exp'] as num).toInt();
      if (exp - DateTime.now().millisecondsSinceEpoch < 60000) return null;
      return (qr: d['qr'] as String, exp: exp);
    } catch (_) {
      return null;
    }
  }

  int? _expOf(String qr) {
    try {
      final m = jsonDecode(utf8.decode(base64Decode(qr))) as Map<String, dynamic>;
      return (m['e'] as num).toInt();
    } catch (_) {
      return null;
    }
  }

  void _show(String qr, int exp) {
    if (!mounted) return;
    _ticker?.cancel();
    setState(() {
      _qrData = qr;
      _isLoading = false;
      _secondsRemaining = ((exp - DateTime.now().millisecondsSinceEpoch) / 1000).ceil();
    });
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      if (_secondsRemaining <= 1) {
        _ticker?.cancel();
        _loadQR();
      } else {
        setState(() => _secondsRemaining--);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = ThemeHelper(context);

    return Scaffold(
      backgroundColor: theme.backgroundColor,
      appBar: AppBar(
        title: Text('secure_qr'.tr, style: AppTextStyles.headingLarge.copyWith(color: theme.textColor)),
        backgroundColor: Colors.transparent,
        elevation: 0,
        centerTitle: true,
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: _loadQR,
          ),
        ],
      ),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                decoration: BoxDecoration(
                  color: Colors.green.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: Colors.green),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.lock, color: Colors.green, size: 16),
                    const SizedBox(width: 8),
                    Text('encrypted'.tr,
                        style: const TextStyle(color: Colors.green, fontSize: 12, fontWeight: FontWeight.w600)),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'show_qr_at_salon'.tr,
                style: AppTextStyles.bodyMedium.copyWith(color: theme.mutedTextColor),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 4),
              if (!_isLoading && _secondsRemaining > 0)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                  decoration: BoxDecoration(
                    color: (_secondsRemaining < 30 ? Colors.red : Colors.orange).withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    '${'expires'.tr} ${_secondsRemaining}s',
                    style: TextStyle(
                      color: _secondsRemaining < 30 ? Colors.red : Colors.orange,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              const SizedBox(height: 30),
              _isLoading
                  ? const CircularProgressIndicator(color: AppColors.primaryPink)
                  : Container(
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(24),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.1),
                      blurRadius: 20,
                      offset: const Offset(0, 10),
                    ),
                  ],
                ),
                child: _qrData.isEmpty
                    ? const SizedBox(
                  width: 220,
                  height: 220,
                  child: Center(child: Text('Could not load QR. Tap refresh.')),
                )
                    : QrImageView(
                  data: _qrData,
                  version: QrVersions.auto,
                  size: 220.0,
                  foregroundColor: AppColors.darkText,
                  errorCorrectionLevel: QrErrorCorrectLevel.H,
                ),
              ),
              const SizedBox(height: 30),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.red.withValues(alpha: 0.05),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Colors.red.withValues(alpha: 0.2)),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.warning_amber, color: Colors.red, size: 20),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'do_not_share'.tr,
                        style: TextStyle(color: Colors.red.withValues(alpha: 0.8), fontSize: 11),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}