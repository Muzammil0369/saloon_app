// lib/core/services/media_upload_service.dart
// Uploads images through the Supabase `upload-media` Edge Function.
// Works on Android, iOS and web (uses XFile from image_picker, not dart:io File).

import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';

class MediaUploadException implements Exception {
  final String code; // e.g. 'unauthenticated', 'too_large', 'network'
  MediaUploadException(this.code);
  @override
  String toString() => 'MediaUploadException($code)';
}

class MediaUploadResult {
  final String bucket;
  final String path;
  final String? url; // only for public kinds
  const MediaUploadResult({required this.bucket, required this.path, this.url});
}

class MediaUploadService {
  MediaUploadService._();

  static const _endpoint =
      'https://rzypfwjhngpwlxfbxtcg.supabase.co/functions/v1/upload-media';

  /// Shown to everyone (salon photos, avatars, ads, QR, gallery, worker photos).
  static const publicKinds = {'avatar', 'salon', 'gallery', 'ad', 'qr', 'worker'};

  /// Visible only to admins (CNIC, licence, owner verification photo).
  static const privateKinds = {'cnic_front', 'cnic_back', 'shop_license', 'owner_photo'};

  static const _maxBytes = 3 * 1024 * 1024;

  /// Uploads an image. Returns a public URL for public kinds, or a path only
  /// for private kinds. Store the result in Firestore, never the image itself.
  static Future<MediaUploadResult> uploadFile(XFile file, {required String kind}) async {
    if (!publicKinds.contains(kind) && !privateKinds.contains(kind)) {
      throw MediaUploadException('bad_kind');
    }
    final bytes = await file.readAsBytes();
    if (bytes.isEmpty) throw MediaUploadException('empty');
    if (bytes.length > _maxBytes) throw MediaUploadException('too_large');

    final mime = _mimeFromBytes(bytes);
    if (mime == null) throw MediaUploadException('bad_type');

    final res = await _call({
      'action': 'upload',
      'kind': kind,
      'contentType': mime,
      'data': base64Encode(bytes),
    });
    return MediaUploadResult(
      bucket: res['bucket'] as String,
      path: res['path'] as String,
      url: res['url'] as String?,
    );
  }

  /// Admin only: a link that works for 5 minutes, for viewing a private document.
  static Future<String> signedUrlFor(String path) async {
    final res = await _call({'action': 'signed-url', 'path': path});
    return res['url'] as String;
  }

  // ---------------------------------------------------------------- internals

  /// Detects JPEG, PNG or WebP from the file's first bytes. Works on web,
  /// where file names and paths do not carry an extension.
  static String? _mimeFromBytes(List<int> b) {
    if (b.length >= 3 && b[0] == 0xFF && b[1] == 0xD8 && b[2] == 0xFF) return 'image/jpeg';
    if (b.length >= 4 && b[0] == 0x89 && b[1] == 0x50 && b[2] == 0x4E && b[3] == 0x47) return 'image/png';
    if (b.length >= 12 &&
        b[0] == 0x52 && b[1] == 0x49 && b[2] == 0x46 && b[3] == 0x46 &&
        b[8] == 0x57 && b[9] == 0x45 && b[10] == 0x42 && b[11] == 0x50) {
      return 'image/webp';
    }
    return null;
  }

  static Future<Map<String, dynamic>> _call(Map<String, dynamic> body) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) throw MediaUploadException('unauthenticated');
    final token = await user.getIdToken();

    final http.Response res;
    try {
      res = await http
          .post(
        Uri.parse(_endpoint),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
        body: jsonEncode(body),
      )
          .timeout(const Duration(seconds: 30));
    } catch (_) {
      throw MediaUploadException('network');
    }

    final map = res.body.isEmpty
        ? <String, dynamic>{}
        : jsonDecode(res.body) as Map<String, dynamic>;

    if (res.statusCode >= 300) {
      throw MediaUploadException(map['error']?.toString() ?? 'http_${res.statusCode}');
    }
    return map;
  }
}