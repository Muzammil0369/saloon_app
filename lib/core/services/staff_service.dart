import 'package:image_picker/image_picker.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:saloon_app/core/services/media_upload_service.dart';

/// Owner-side staff management. Public data lives in owners/{uid}.workers,
/// sensitive data in owner_private/{uid}.workers. Both lists are kept in sync
/// by matching on the worker's stable `id`, never on list position.
class StaffService {
  final _db = FirebaseFirestore.instance;

  DocumentReference _ownerRef(String uid) => _db.collection('owners').doc(uid);
  DocumentReference _privRef(String uid) => _db.collection('owner_private').doc(uid);

  String _newId() => 'staff_${DateTime.now().microsecondsSinceEpoch}';

  List<Map<String, dynamic>> _read(DocumentSnapshot snap) {
    final raw = (snap.data() as Map<String, dynamic>?)?['workers'] as List? ?? [];
    final out = <Map<String, dynamic>>[];
    for (var i = 0; i < raw.length; i++) {
      final w = Map<String, dynamic>.from(raw[i] as Map);
      w['id'] ??= 'staff_$i';          // legacy workers: keep the id they already have in bookings
      w['isActive'] ??= true;
      out.add(w);
    }
    return out;
  }

  /// Public view of the workers list: sensitive fields are removed, so
  /// older records that still hold them are never written back.
  static const _sensitiveKeys = ['cnic', 'fatherName'];

  List<Map<String, dynamic>> _readPublic(DocumentSnapshot snap) {
    return _read(snap).map((w) {
      final c = Map<String, dynamic>.from(w);
      for (final k in _sensitiveKeys) {
        c.remove(k);
      }
      return c;
    }).toList();
  }

  /// Add a new worker. Photo is optional.
  Future<void> addWorker(String uid, {
    required String name,
    required String fatherName,
    required String cnic,
    XFile? photo,
  }) async {
    final photoUrl = photo == null
        ? ''
        : (await MediaUploadService.uploadFile(photo, kind: 'worker')).url ?? '';
    final id = _newId();

    await _db.runTransaction((tx) async {
      final owner = await tx.get(_ownerRef(uid));
      final priv = await tx.get(_privRef(uid));
      final pub = _readPublic(owner)
        ..add({'id': id, 'name': name, 'profileImage': photoUrl,
          'rating': 0.0, 'reviewCount': 0, 'isActive': true});
      final sec = _read(priv)
        ..add({'id': id, 'name': name, 'fatherName': fatherName,
          'cnic': cnic, 'isActive': true});

      tx.set(_ownerRef(uid), {'workers': pub, 'hasCoworkers': true}, SetOptions(merge: true));
      tx.set(_privRef(uid), {'workers': sec}, SetOptions(merge: true));
    });
  }

  /// Edit an existing worker. The id never changes.
  Future<void> updateWorker(String uid, String id, {
    required String name,
    required String fatherName,
    required String cnic,
    XFile? newPhoto,
  }) async {
    final newPhotoUrl = newPhoto == null
        ? null
        : (await MediaUploadService.uploadFile(newPhoto, kind: 'worker')).url;

    await _db.runTransaction((tx) async {
      final owner = await tx.get(_ownerRef(uid));
      final priv = await tx.get(_privRef(uid));
      final pub = _readPublic(owner);
      final sec = _read(priv);

      final pi = pub.indexWhere((w) => w['id'] == id);
      if (pi < 0) throw StateError('Worker not found');
      pub[pi] = {
        ...pub[pi],
        'name': name,
        if (newPhotoUrl != null) 'profileImage': newPhotoUrl,
      };

      final si = sec.indexWhere((w) => w['id'] == id);
      final secEntry = {
        'id': id, 'name': name, 'fatherName': fatherName, 'cnic': cnic, 'isActive': true,
      };
      if (si < 0) {
        sec.add(secEntry);
      } else {
        sec[si] = {...sec[si], ...secEntry};
      }

      tx.set(_ownerRef(uid), {'workers': pub}, SetOptions(merge: true));
      tx.set(_privRef(uid), {'workers': sec}, SetOptions(merge: true));
    });
  }

  /// Save break times for one worker. Each break looks like
  /// {from: '13:00', to: '13:30', days: [1..7]}. Stored on the public
  /// owners/{uid}.workers entry, next to the worker's other public fields.
  Future<void> setWorkerBreaks(
      String uid,
      String id,
      List<Map<String, dynamic>> breaks,
      ) async {
    await _db.runTransaction((tx) async {
      final owner = await tx.get(_ownerRef(uid));
      final pub = _readPublic(owner);

      final pi = pub.indexWhere((w) => w['id'] == id);
      if (pi < 0) throw StateError('Worker not found');
      pub[pi] = {...pub[pi], 'breaks': breaks};

      tx.set(_ownerRef(uid), {'workers': pub}, SetOptions(merge: true));
    });
  }

  /// Save break times for the owner (Ustad) on owners/{uid}.ownerBreaks.
  Future<void> setOwnerBreaks(
      String uid,
      List<Map<String, dynamic>> breaks,
      ) {
    return _ownerRef(uid).set({'ownerBreaks': breaks}, SetOptions(merge: true));
  }

  /// Remove a worker. Returns false (and changes nothing) if they still have
  /// upcoming bookings — the owner must cancel or reassign those first.
  Future<bool> removeWorker(String uid, String id) async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);

    final upcoming = await _db
        .collection('bookings')
        .where('ownerId', isEqualTo: uid)
        .where('staffId', isEqualTo: id)
        .where('date', isGreaterThanOrEqualTo: Timestamp.fromDate(today))
        .get();
    const activeStatuses = {'pending', 'confirmed', 'in_progress'};
    final hasUpcoming = upcoming.docs.any((d) => activeStatuses.contains(d['status']));
    if (hasUpcoming) return false;

    await _db.runTransaction((tx) async {
      final owner = await tx.get(_ownerRef(uid));
      final priv = await tx.get(_privRef(uid));
      final pub = _readPublic(owner);
      final sec = _read(priv);

      for (final w in pub) {
        if (w['id'] == id) w['isActive'] = false;
      }
      for (final w in sec) {
        if (w['id'] == id) w['isActive'] = false;
      }
      final anyActive = pub.any((w) => w['isActive'] == true);

      tx.set(_ownerRef(uid), {'workers': pub, 'hasCoworkers': anyActive}, SetOptions(merge: true));
      tx.set(_privRef(uid), {'workers': sec}, SetOptions(merge: true));
    });
    return true;
  }
}