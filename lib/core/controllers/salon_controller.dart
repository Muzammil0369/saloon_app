import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:get/get.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'language_controller.dart';

/// Replaces NaN/Infinity (not valid JSON) with null, recursively.
dynamic jsonSafe(dynamic v) {
  if (v is double && !v.isFinite) return null;
  if (v is Map) {
    return v.map((k, val) => MapEntry(k.toString(), jsonSafe(val)));
  }
  if (v is List) return v.map(jsonSafe).toList();
  return v;
}

class SalonController extends GetxController {
  // Supabase public storage. Stored image paths are turned into full URLs with this.
  static const String _supabaseUrl = 'https://rzypfwjhngpwlxfbxtcg.supabase.co';
  static const String _publicBucket = 'public-media';

  var salons = <Map<String, dynamic>>[].obs;
  var recentSalons = <Map<String, dynamic>>[].obs;
  var isLoading = true.obs;
  var userPosition = Rxn<Position>();

  // Search, Filter, Sort
  var searchQuery = ''.obs;
  var selectedCategory = 'All'.obs;
  var filteredSalons = <Map<String, dynamic>>[].obs;

  bool _locating = false;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _ownersSub;

  @override
  void onInit() {
    super.onInit();
    _resolveUserPosition();
    _listenToOwners();
    loadRecentSalons();

    everAll([searchQuery, selectedCategory, salons], (_) => _updateFilteredList());
  }

  @override
  void onClose() {
    _ownersSub?.cancel();
    super.onClose();
  }

  // ---------- Live data ----------

  /// Listens to the owners collection. Every Firestore change updates
  /// Home and Explore straight away.
  void _listenToOwners() {
    _ownersSub?.cancel();
    isLoading.value = true;

    _ownersSub = FirebaseFirestore.instance
        .collection('owners')
        .snapshots()
        .listen(
          (snapshot) {
        // Filter in Dart: a Firestore `!=` query would drop docs without the field.
        final list = snapshot.docs
            .where((doc) => doc.data()['showOnMap'] != false)
            .map(_salonFromDoc)
            .toList();

        _sortByDistance(list);
        salons.value = list;
        _updateFilteredList();
        isLoading.value = false;
      },
      onError: (e) {
        debugPrint('SalonController: Firestore error: $e');
        isLoading.value = false;
        // Try again shortly if the connection drops.
        Future.delayed(const Duration(seconds: 5), () {
          if (!isClosed) _listenToOwners();
        });
      },
    );
  }

  /// Kept for existing callers. The live listener already keeps data fresh.
  Future<void> fetchSalons({Position? userPos}) async {
    if (userPos != null) {
      updateUserPosition(userPos);
    } else if (userPosition.value == null) {
      _resolveUserPosition();
    }
    if (_ownersSub == null) _listenToOwners();
  }

  /// Pull-to-refresh: the list is live, so this only refreshes the location.
  Future<void> refreshLocation() async {
    await _resolveUserPosition();
  }

  // ---------- Names & images ----------

  /// Salon name in the current language.
  String localName(Map<String, dynamic> s) {
    final isUr = Get.find<LanguageController>().languageCode.value == 'ur';
    final ur = (s['salonName_ur'] ?? '').toString();
    if (isUr && ur.isNotEmpty) return ur;
    return (s['salonName'] ?? 'Unnamed Salon').toString();
  }

  /// Turns a stored value into a loadable URL:
  /// - full http(s) URL -> used as is
  /// - data:image base64 -> used as is
  /// - storage path (e.g. "uid/avatar/1.jpg") -> Supabase public URL
  static String? resolveImageUrl(dynamic value) {
    if (value is! String) return null;
    final v = value.trim();
    if (v.isEmpty) return null;
    if (v.startsWith('http://') ||
        v.startsWith('https://') ||
        v.startsWith('data:image')) {
      return v;
    }
    final path = v.startsWith('/') ? v.substring(1) : v;
    return '$_supabaseUrl/storage/v1/object/public/$_publicBucket/${Uri.encodeFull(path)}';
  }

  // ---------- Search / filter / sort ----------

  void _updateFilteredList() {
    final langCode = Get.find<LanguageController>().languageCode;
    filteredSalons.value = salons.where((salon) {
      final String nameToSearch = langCode.value == 'ur'
          ? (salon['salonName_ur'] ?? salon['salonName'] ?? '').toString()
          : (salon['salonName'] ?? '').toString();

      final matchesSearch = nameToSearch
          .toLowerCase()
          .contains(searchQuery.value.toLowerCase());
      final List<String> salonCategories =
          (salon['categories'] as List?)?.cast<String>() ?? const <String>[];
      final matchesCategory = selectedCategory.value == 'All' ||
          salonCategories.contains(selectedCategory.value);
      return matchesSearch && matchesCategory;
    }).toList();
  }

  void sortSalons(String criteria) {
    if (criteria == 'Nearest') {
      _sortByDistance(salons);
    } else if (criteria == 'Price (Low-High)') {
      salons.sort((a, b) => _priceOf(a).compareTo(_priceOf(b)));
    } else if (criteria == 'Price (High-Low)') {
      salons.sort((a, b) => _priceOf(b).compareTo(_priceOf(a)));
    }
    _updateFilteredList();
  }

  int _priceOf(Map<String, dynamic> s) => int.tryParse('${s['price']}') ?? 0;

  void _sortByDistance(List<Map<String, dynamic>> list) {
    list.sort((a, b) => ((a['distanceValue'] as num?) ?? 999)
        .compareTo((b['distanceValue'] as num?) ?? 999));
  }

  // ---------- Location & distance ----------

  /// Gets the user's position without blocking the salon list.
  Future<void> _resolveUserPosition() async {
    if (_locating) return;
    _locating = true;
    try {
      if (!await Geolocator.isLocationServiceEnabled()) return;

      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission != LocationPermission.always &&
          permission != LocationPermission.whileInUse) {
        return;
      }

      final last = await Geolocator.getLastKnownPosition();
      if (last != null) updateUserPosition(last);

      final fresh = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.medium,
          timeLimit: Duration(seconds: 15),
        ),
      );
      updateUserPosition(fresh);
    } catch (e) {
      debugPrint('SalonController: location error: $e');
    } finally {
      _locating = false;
    }
  }

  void updateUserPosition(Position pos) {
    userPosition.value = pos;
    _recalculateAllDistances();
  }

  void _recalculateAllDistances() {
    if (userPosition.value == null) return;

    final updated = salons.map(_calculateSingleDistance).toList();
    _sortByDistance(updated);
    salons.value = updated;

    recentSalons.value = recentSalons.map(_calculateSingleDistance).toList();
    _updateFilteredList();
  }

  Map<String, dynamic> _calculateSingleDistance(Map<String, dynamic> salon) {
    final pos = userPosition.value;
    final lat = salon['lat'];
    final lng = salon['lng'];
    if (pos == null || lat is! num || lng is! num) return salon;

    final double distInMeters = Geolocator.distanceBetween(
      pos.latitude,
      pos.longitude,
      lat.toDouble(),
      lng.toDouble(),
    );

    // Never store Infinity or NaN: they can't be saved as JSON and break sorting.
    if (!distInMeters.isFinite) {
      return {...salon, 'distance': 'N/A', 'distanceValue': 999.0};
    }

    final double distKm = distInMeters / 1000;
    final String distanceText = distKm > 1000
        ? '${(distKm / 1000).toStringAsFixed(1)}k km'
        : '${distKm.toStringAsFixed(1)} km';

    return {
      ...salon,
      'distance': distanceText,
      'distanceValue': distKm,
    };
  }

  // ---------- Firestore -> salon map ----------

  Map<String, dynamic> _salonFromDoc(
      QueryDocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data();
    final GeoPoint? location = data['location'] as GeoPoint?;
    final services = ((data['services'] as List?) ?? const [])
        .whereType<Map>()
        .toList();
    final photos = data['salonPhotos'] as List?;

    int minPrice = 0;
    if (services.isNotEmpty) {
      minPrice = services
          .map((s) => int.tryParse('${s['price'] ?? ''}') ?? 0)
          .reduce((a, b) => a < b ? a : b);
    }

    final List<String> categories =
    services.map((s) => '${s['name'] ?? ''}').toList();

    // First image that exists: logo, thumbnail, profile image, first photo.
    final String? imageUrl = resolveImageUrl(data['logo']) ??
        resolveImageUrl(data['thumbnail']) ??
        resolveImageUrl(data['profileImage']) ??
        (photos != null && photos.isNotEmpty
            ? resolveImageUrl(photos.first)
            : null);

    final salon = <String, dynamic>{
      'ownerId': doc.id,
      'salonName': data['salonName'] ?? 'Unnamed Salon',
      'salonName_ur': data['salonName_ur'] ?? '',
      'name': data['salonName'] ?? 'Unnamed Salon',
      'rating': (data['rating'] as num?)?.toDouble() ?? 4.5,
      'status': data['isOpenNow'] == true ? 'Open' : 'Closed',
      'acceptWalkIns': data['acceptWalkIns'] ?? true,
      'price': minPrice.toString(),
      'priceValue': minPrice.toDouble(),
      'categories': categories,
      'services': categories.map((n) => n.toLowerCase()).toList(),
      // Null when the salon has no location, so no fake distance.
      'lat': location?.latitude,
      'lng': location?.longitude,
      'address': data['address'] ?? '',
      'imageUrl': imageUrl,
      'logo': resolveImageUrl(data['logo']),
      'thumbnail': resolveImageUrl(data['thumbnail']),
      'reviewCount': data['reviewCount'] ?? 0,
      'showOnMap': data['showOnMap'] ?? false,
      'category': data['category'] ?? 'Haircut',
      'distance': 'N/A',
      'distanceValue': 999.0,
    };

    return _calculateSingleDistance(salon);
  }

  // ---------- Recent salons ----------

  Future<void> loadRecentSalons() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final String? recentJson = prefs.getString('recent_salons');
      if (recentJson != null) {
        final List<dynamic> list = jsonDecode(recentJson);
        recentSalons.value =
            list.map((e) => Map<String, dynamic>.from(e)).toList();
      }
    } catch (e) {
      debugPrint('SalonController: recent load error: $e');
    }
  }

  Future<void> addToRecent(Map<String, dynamic> salon) async {
    final prefs = await SharedPreferences.getInstance();

    recentSalons.removeWhere((s) => s['ownerId'] == salon['ownerId']);
    recentSalons.insert(0, salon);
    if (recentSalons.length > 5) {
      recentSalons.removeLast();
    }

    await prefs.setString(
      'recent_salons',
      jsonEncode(jsonSafe(recentSalons.toList())),
    );
  }
}