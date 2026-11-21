// lib/core/services/qr_service.dart
// Talks to the Supabase qr-generate and qr-verify functions.
// The app no longer holds any QR signing key.
import 'dart:convert';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;

const String _qrGenerateUrl =
    'https://rzypfwjhngpwlxfbxtcg.supabase.co/functions/v1/qr-generate';
const String _qrVerifyUrl =
    'https://rzypfwjhngpwlxfbxtcg.supabase.co/functions/v1/qr-verify';
const String _supabasePublishableKey =
    'sb_publishable_iO6I9436lSKFoeq_9bDXgQ_p8hXXD2L';
const Duration _timeout = Duration(seconds: 30);

class QrService {
  static Future<String?> _idToken() async {
    return FirebaseAuth.instance.currentUser?.getIdToken();
  }

  /// Returns the QR string the customer should show, or null if it couldn't be made.
  static Future<String?> generateQr(String bookingId) async {
    try {
      final token = await _idToken();
      if (token == null) return null;

      final response = await http
          .post(
        Uri.parse(_qrGenerateUrl),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
          'apikey': _supabasePublishableKey,
        },
        body: jsonEncode({'bookingId': bookingId}),
      )
          .timeout(_timeout);

      if (response.statusCode != 200) return null;
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      return body['qr'] as String?;
    } catch (e) {
      print('QR generation failed: $e');
      return null;
    }
  }

  /// Sends a scanned QR to the server. The server decides whether it is valid.
  static Future<VerificationResult> verifyQr(String scannedData) async {
    try {
      final token = await _idToken();
      if (token == null) {
        return VerificationResult(
          success: false,
          message: 'Please log in again.',
          code: 'UNAUTHENTICATED',
        );
      }

      final response = await http
          .post(
        Uri.parse(_qrVerifyUrl),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
          'apikey': _supabasePublishableKey,
        },
        body: jsonEncode({'qr': scannedData}),
      )
          .timeout(_timeout);

      final body = jsonDecode(response.body) as Map<String, dynamic>;
      return VerificationResult(
        success: body['success'] == true,
        message: (body['message'] ?? 'Verification failed.').toString(),
        code: (body['code'] ?? 'ERROR').toString(),
        bookingId: body['bookingId'] as String?,
        customerId: body['customerId'] as String?,
      );
    } catch (e) {
      print('QR verification failed: $e');
      return VerificationResult(
        success: false,
        message: 'Network error. Try again.',
        code: 'ERROR',
      );
    }
  }
}

class VerificationResult {
  final bool success;
  final String message;
  final String code;
  final String? bookingId;
  final String? customerId;

  VerificationResult({
    required this.success,
    required this.message,
    required this.code,
    this.bookingId,
    this.customerId,
  });
}