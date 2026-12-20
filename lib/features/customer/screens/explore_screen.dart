import 'dart:async';
import 'dart:math' as math;
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:skeletonizer/skeletonizer.dart';
import '../../../core/controllers/language_controller.dart';
import '../../../core/controllers/salon_controller.dart';
import '../../../core/controllers/search_radius_controller.dart';
import '../../../shared/widgets/radius_selector.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/theme/theme_helper.dart';
import '../../../shared/widgets/salon_card.dart';
import 'salon_detail_screen.dart';

double _numOf(Map<String, dynamic> s, String key) =>
    (s[key] as num?)?.toDouble() ?? 0;

class ExploreScreen extends StatefulWidget {
  /// True while this tab is the one on screen. The map is created on the
  /// first visit only, so it doesn't load while the app starts.
  final bool isActive;
  const ExploreScreen({super.key, this.isActive = false});

  @override
  State<ExploreScreen> createState() => _ExploreScreenState();
}

class _ExploreScreenState extends State<ExploreScreen> {
  // Same data source as the home screen, so distances always match.
  final SalonController _salons = Get.find<SalonController>();
  final SearchRadiusController _radius = SearchRadiusController.instance;
  final TextEditingController _searchController = TextEditingController();

  Timer? _searchDebounce;
  final List<Worker> _workers = [];
  GoogleMapController? _mapCtrl;
  bool _mapShown = false;

  String _searchQuery = '';
  String _selectedFilter = 'All';
  final List<String> _filters = ['All', 'Haircut', 'Beard', 'Facial', 'Bridal', 'Nails'];
  final Set<String> _selectedPriceTiers = {};
  bool _offersOnly = false;
  Set<String> _ownerIdsWithActiveOffers = {};

  String _selectedSort = 'Rating: High to Low';
  final List<String> _sortOptions = [
    'Nearest to Far',
    'Far to Nearest',
    'Price: Low to High',
    'Price: High to Low',
    'Rating: High to Low',
    'Rating: Low to High',
  ];

  final Map<String, IconData> _sortIcons = {
    'Nearest to Far': Icons.near_me,
    'Far to Nearest': Icons.airplanemode_active,
    'Price: Low to High': Icons.trending_up,
    'Price: High to Low': Icons.trending_down,
    'Rating: High to Low': Icons.star,
    'Rating: Low to High': Icons.star_border,
  };

  static const CameraPosition _defaultPosition = CameraPosition(
    target: LatLng(34.0151, 71.5249),
    zoom: 13,
  );

  // Shown while salons are loading. Same keys as a real salon card.
  static const Map<String, dynamic> _placeholderSalon = {
    'ownerId': 'placeholder',
    'name': 'Salon name here',
    'distance': '0.0 km',
    'distanceValue': 0.0,
    'rating': 4.5,
    'reviewCount': 10,
    'status': 'Open',
    'price': '500',
    'imageUrl': null,
  };

  @override
  void initState() {
    super.initState();
    _loadActiveOffers();
    _workers.add(ever(_radius.km, (_) => _animateToUser()));
    _workers.add(ever(_salons.userPosition, (_) => _animateToUser()));
  }

  @override
  void dispose() {
    for (final w in _workers) {
      w.dispose();
    }
    _searchDebounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  // ---------- Helpers ----------

  Future<void> _loadActiveOffers() async {
    try {
      final snapshot = await FirebaseFirestore.instance
          .collection('ads')
          .where('expiresAt', isGreaterThan: Timestamp.now())
          .get();
      if (mounted) {
        setState(() => _ownerIdsWithActiveOffers =
            snapshot.docs.map((d) => d.id).toSet());
      }
    } catch (e) {
      debugPrint('Error loading active offers: $e');
    }
  }

  String _priceTierFor(double price) {
    if (price < 500) return '\$';
    if (price < 1500) return '\$\$';
    return '\$\$\$';
  }

  double _zoomForRadius() {
    final r = _radius.km.value.toDouble();
    return (14 - math.log(r / 2) / math.ln2).clamp(9.5, 14.0);
  }

  void _animateToUser() {
    final pos = _salons.userPosition.value;
    if (pos == null || _mapCtrl == null) return;
    _mapCtrl!.animateCamera(CameraUpdate.newCameraPosition(
      CameraPosition(
        target: LatLng(pos.latitude, pos.longitude),
        zoom: _zoomForRadius(),
      ),
    ));
  }

  String _localName(Map<String, dynamic> s) {
    final isUr = Get.find<LanguageController>().languageCode.value == 'ur';
    final ur = (s['salonName_ur'] ?? '').toString();
    if (isUr && ur.isNotEmpty) return ur;
    return (s['salonName'] ?? 'Unnamed Salon').toString();
  }

  Map<String, dynamic> _toCard(Map<String, dynamic> s) =>
      {...s, 'name': _localName(s)};

  // ---------- Filtering / sorting ----------

  List<Map<String, dynamic>> _visibleSalons() {
    final q = _searchQuery.toLowerCase();
    final hasUser = _salons.userPosition.value != null;
    final radiusKm = _radius.km.value.toDouble();

    final filtered = _salons.salons.toList().where((s) {
      final name = _localName(s).toLowerCase();
      final services =
          (s['services'] as List?)?.cast<String>() ?? const <String>[];

      final matchesSearch = q.isEmpty ||
          name.contains(q) ||
          services.any((x) => x.contains(q));
      final matchesFilter = _selectedFilter == 'All' ||
          services.contains(_selectedFilter.toLowerCase());
      final matchesPrice = _selectedPriceTiers.isEmpty ||
          _selectedPriceTiers
              .contains(_priceTierFor(_numOf(s, 'priceValue')));
      final matchesOffers = !_offersOnly ||
          _ownerIdsWithActiveOffers.contains(s['ownerId']);
      final matchesRadius =
          !hasUser || _numOf(s, 'distanceValue') <= radiusKm;

      return matchesSearch &&
          matchesFilter &&
          matchesPrice &&
          matchesOffers &&
          matchesRadius;
    }).map(_toCard).toList();

    return _sortSalons(filtered);
  }

  List<Map<String, dynamic>> _sortSalons(List<Map<String, dynamic>> salons) {
    final list = List<Map<String, dynamic>>.from(salons);
    switch (_selectedSort) {
      case 'Nearest to Far':
        list.sort((a, b) =>
            _numOf(a, 'distanceValue').compareTo(_numOf(b, 'distanceValue')));
        break;
      case 'Far to Nearest':
        list.sort((a, b) =>
            _numOf(b, 'distanceValue').compareTo(_numOf(a, 'distanceValue')));
        break;
      case 'Price: Low to High':
        list.sort((a, b) =>
            _numOf(a, 'priceValue').compareTo(_numOf(b, 'priceValue')));
        break;
      case 'Price: High to Low':
        list.sort((a, b) =>
            _numOf(b, 'priceValue').compareTo(_numOf(a, 'priceValue')));
        break;
      case 'Rating: High to Low':
        list.sort((a, b) => _numOf(b, 'rating').compareTo(_numOf(a, 'rating')));
        break;
      case 'Rating: Low to High':
        list.sort((a, b) => _numOf(a, 'rating').compareTo(_numOf(b, 'rating')));
        break;
    }
    return list;
  }

  // ---------- Sort sheet ----------

  void _showSortBottomSheet(ThemeHelper theme) {
    final List<String> translatedOptions = _sortOptions.map((option) {
      switch (option) {
        case 'Nearest to Far':
          return 'sort_nearest'.tr;
        case 'Far to Nearest':
          return 'sort_far'.tr;
        case 'Price: Low to High':
          return 'sort_price_low'.tr;
        case 'Price: High to Low':
          return 'sort_price_high'.tr;
        case 'Rating: High to Low':
          return 'sort_rating_high'.tr;
        case 'Rating: Low to High':
          return 'sort_rating_low'.tr;
        default:
          return option;
      }
    }).toList();

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (context) => StatefulBuilder(
        builder: (context, setModalState) => Container(
          decoration: BoxDecoration(
            color: theme.cardColor,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
          ),
          padding: EdgeInsets.only(
            left: 20,
            right: 20,
            top: 20,
            bottom: MediaQuery.of(context).viewInsets.bottom + 20,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: Colors.grey[300],
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                Text(
                  'sort_by'.tr,
                  style: AppTextStyles.headingMedium.copyWith(
                    color: theme.textColor,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 16),
                ...List.generate(translatedOptions.length, (index) {
                  final option = translatedOptions[index];
                  final isSelected = _selectedSort == _sortOptions[index];
                  return InkWell(
                    onTap: () {
                      setState(() => _selectedSort = _sortOptions[index]);
                      Navigator.pop(context);
                    },
                    child: Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 12),
                      decoration: BoxDecoration(
                        color: isSelected
                            ? AppColors.primaryPink.withValues(alpha: 0.1)
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: isSelected
                              ? AppColors.primaryPink
                              : theme.borderColor,
                          width: isSelected ? 1.5 : 1,
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            _sortIcons[_sortOptions[index]],
                            size: 20,
                            color: isSelected
                                ? AppColors.primaryPink
                                : theme.mutedTextColor,
                          ),
                          const SizedBox(width: 12),
                          Text(
                            option,
                            style: AppTextStyles.bodyMedium.copyWith(
                              color: isSelected
                                  ? AppColors.primaryPink
                                  : theme.textColor,
                              fontWeight: isSelected
                                  ? FontWeight.w600
                                  : FontWeight.normal,
                            ),
                          ),
                          const Spacer(),
                          if (isSelected)
                            const Icon(Icons.check_circle,
                                color: AppColors.primaryPink, size: 20),
                        ],
                      ),
                    ),
                  );
                }),
                const SizedBox(height: 24),
                Text('price'.tr,
                    style: AppTextStyles.headingMedium.copyWith(
                        color: theme.textColor, fontWeight: FontWeight.bold)),
                const SizedBox(height: 12),
                Row(
                  children: ['\$', '\$\$', '\$\$\$'].map((tier) {
                    final isSelected = _selectedPriceTiers.contains(tier);
                    return Padding(
                      padding: const EdgeInsets.only(right: 10),
                      child: ChoiceChip(
                        label: Text(tier),
                        selected: isSelected,
                        selectedColor: AppColors.primaryPink,
                        labelStyle: TextStyle(
                          color: isSelected ? Colors.white : theme.textColor,
                          fontWeight: FontWeight.w600,
                        ),
                        onSelected: (selected) => setModalState(() {
                          if (selected) {
                            _selectedPriceTiers.add(tier);
                          } else {
                            _selectedPriceTiers.remove(tier);
                          }
                        }),
                      ),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 24),
                Text('offers'.tr,
                    style: AppTextStyles.headingMedium.copyWith(
                        color: theme.textColor, fontWeight: FontWeight.bold)),
                const SizedBox(height: 4),
                CheckboxListTile(
                  value: _offersOnly,
                  onChanged: (value) =>
                      setModalState(() => _offersOnly = value ?? false),
                  title: Text('has_active_offer'.tr,
                      style: AppTextStyles.bodyMedium
                          .copyWith(color: theme.textColor)),
                  activeColor: AppColors.primaryPink,
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                ),
                const SizedBox(height: 24),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: () {
                      setState(() {});
                      Navigator.pop(context);
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primaryPink,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12)),
                    ),
                    child: Text('apply'.tr,
                        style: const TextStyle(
                            color: Colors.white, fontWeight: FontWeight.bold)),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ---------- Build ----------

  @override
  Widget build(BuildContext context) {
    final theme = ThemeHelper(context);

    return Scaffold(
      backgroundColor: theme.backgroundColor,
      appBar: AppBar(
        automaticallyImplyLeading: false,
        centerTitle: true,
        title: Text('find_salons'.tr,
            style: AppTextStyles.headingLarge.copyWith(color: theme.textColor)),
      ),
      body: SafeArea(
        child: Column(
          children: [
            _buildSearchBar(theme),
            _buildFilterChips(theme),
            const SizedBox(height: 8),
            _buildMap(theme),
            Expanded(
              // Only this part rebuilds when salons, location or radius change.
              child: Obx(() {
                final list = _visibleSalons();
                final loading =
                    _salons.isLoading.value && _salons.salons.isEmpty;
                return Column(
                  children: [
                    _buildSortRow(theme, loading ? 0 : list.length),
                    Expanded(child: _buildSalonList(theme, list, loading)),
                  ],
                );
              }),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSearchBar(ThemeHelper theme) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
      child: Container(
        height: 48,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        decoration: BoxDecoration(
          color: theme.cardColor,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: theme.borderColor),
        ),
        child: Row(
          children: [
            Icon(Icons.search_rounded, color: theme.mutedTextColor, size: 20),
            const SizedBox(width: 10),
            Expanded(
              child: TextField(
                controller: _searchController,
                onChanged: (value) {
                  _searchDebounce?.cancel();
                  _searchDebounce = Timer(const Duration(milliseconds: 400), () {
                    if (mounted && _searchQuery != value) {
                      setState(() => _searchQuery = value);
                    }
                  });
                },
                decoration: InputDecoration(
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  hintText: 'search_hint'.tr,
                  hintStyle: AppTextStyles.bodyMedium
                      .copyWith(color: theme.mutedTextColor),
                  isDense: true,
                  contentPadding: EdgeInsets.zero,
                ),
                style: AppTextStyles.bodyMedium.copyWith(color: theme.textColor),
              ),
            ),
            if (_searchQuery.isNotEmpty)
              GestureDetector(
                onTap: () {
                  _searchDebounce?.cancel();
                  _searchController.clear();
                  setState(() => _searchQuery = '');
                },
                child: Icon(Icons.close, color: theme.mutedTextColor, size: 18),
              )
            else
              const Icon(Icons.tune_rounded,
                  color: AppColors.primaryPink, size: 20),
          ],
        ),
      ),
    );
  }

  Widget _buildFilterChips(ThemeHelper theme) {
    final translated = _filters.map((filter) {
      switch (filter) {
        case 'All':
          return 'all'.tr;
        case 'Haircut':
          return 'haircut'.tr;
        case 'Beard':
          return 'beard'.tr;
        case 'Facial':
          return 'facial'.tr;
        case 'Bridal':
          return 'bridal'.tr;
        case 'Nails':
          return 'nails'.tr;
        default:
          return filter;
      }
    }).toList();

    return SizedBox(
      height: 50,
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.only(left: 20),
        itemCount: translated.length,
        itemBuilder: (context, index) {
          final isSelected = _selectedFilter == _filters[index];
          return GestureDetector(
            onTap: () {
              if (_selectedFilter != _filters[index]) {
                setState(() => _selectedFilter = _filters[index]);
              }
            },
            child: Container(
              margin: const EdgeInsets.only(right: 8),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              decoration: BoxDecoration(
                color: isSelected ? AppColors.primaryPink : theme.cardColor,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                    color: isSelected ? AppColors.primaryPink : theme.borderColor),
              ),
              child: Center(
                child: Text(
                  translated[index],
                  style: AppTextStyles.label.copyWith(
                    color: isSelected ? Colors.white : theme.mutedTextColor,
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildMap(ThemeHelper theme) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Obx(() {
        final pos = _salons.userPosition.value;
        final user = pos == null ? null : LatLng(pos.latitude, pos.longitude);
        final radiusKm = _radius.km.value.toDouble();

        final markers = <Marker>{};
        if (user != null) {
          markers.add(Marker(
            markerId: const MarkerId('user'),
            position: user,
            icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueRose),
            infoWindow: InfoWindow(title: 'you_are_here'.tr),
            zIndex: 2.0,
          ));
        }
        for (final s in _salons.salons) {
          final lat = s['lat'];
          final lng = s['lng'];
          if (s['showOnMap'] != true || lat is! num || lng is! num) continue;
          if (user != null && _numOf(s, 'distanceValue') > radiusKm) continue;
          markers.add(Marker(
            markerId: MarkerId('salon_${s['ownerId']}'),
            position: LatLng(lat.toDouble(), lng.toDouble()),
            icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueMagenta),
            infoWindow: InfoWindow(
              title: _localName(s),
              snippet: s['distance']?.toString(),
            ),
          ));
        }

        final circles = <Circle>{};
        if (user != null) {
          circles.add(Circle(
            circleId: const CircleId('search_radius'),
            center: user,
            radius: radiusKm * 1000,
            fillColor: AppColors.primaryPink.withValues(alpha: 0.08),
            strokeColor: AppColors.primaryPink.withValues(alpha: 0.6),
            strokeWidth: 2,
          ));
        }

        // Create the map the first time the tab is opened, then keep it.
        if (widget.isActive) _mapShown = true;

        return Container(
          height: 180,
          decoration: BoxDecoration(
            color: theme.cardColor,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: theme.borderColor),
          ),
          child: _mapShown
              ? GoogleMap(
            key: const ValueKey('explore_map'),
            initialCameraPosition: user != null
                ? CameraPosition(target: user, zoom: _zoomForRadius())
                : _defaultPosition,
            markers: markers,
            circles: circles,
            gestureRecognizers: <Factory<OneSequenceGestureRecognizer>>{
              Factory<OneSequenceGestureRecognizer>(
                      () => EagerGestureRecognizer()),
            },
            onMapCreated: (controller) {
              _mapCtrl = controller;
              _animateToUser();
            },
            myLocationEnabled: true,
            myLocationButtonEnabled: true,
            zoomControlsEnabled: true,
            compassEnabled: true,
          )
              : Center(
            child: Icon(Icons.map_outlined, color: theme.mutedTextColor),
          ),
        );
      }),
    );
  }

  Widget _buildSortRow(ThemeHelper theme, int salonCount) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              Text(
                'salon_near_you'.tr,
                style: AppTextStyles.headingSmall.copyWith(
                  color: theme.textColor,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: AppColors.primaryPink.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  '$salonCount',
                  style: AppTextStyles.label.copyWith(
                    color: AppColors.primaryPink,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          GestureDetector(
            onTap: () => _showSortBottomSheet(theme),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: theme.cardColor,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: theme.borderColor),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.swap_vert, size: 16, color: theme.mutedTextColor),
                  const SizedBox(width: 4),
                  Text('sort'.tr,
                      style: AppTextStyles.label
                          .copyWith(color: theme.mutedTextColor)),
                  const SizedBox(width: 2),
                  Icon(Icons.arrow_drop_down,
                      size: 16, color: theme.mutedTextColor),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSalonList(
      ThemeHelper theme,
      List<Map<String, dynamic>> list,
      bool loading,
      ) {
    // Skeleton cards, same layout as the real cards.
    if (loading) {
      return Skeletonizer(
        enabled: true,
        child: ListView.builder(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          itemCount: 4,
          itemBuilder: (_, __) => SalonCard(
            salon: _placeholderSalon,
            onTap: () {},
          ),
        ),
      );
    }

    if (list.isEmpty) {
      final hasUser = _salons.userPosition.value != null;
      return RefreshIndicator(
        onRefresh: () => _salons.refreshLocation(),
        color: AppColors.primaryPink,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            SizedBox(
              height: MediaQuery.of(context).size.height * 0.4,
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.radar_rounded,
                        size: 52, color: theme.mutedTextColor),
                    const SizedBox(height: 12),
                    Text(
                      hasUser
                          ? '${'no_salons_in_radius'.tr} ${_radius.km.value} km'
                          : 'no_salons'.tr,
                      textAlign: TextAlign.center,
                      style: TextStyle(color: theme.textColor),
                    ),
                    if (hasUser) ...[
                      const SizedBox(height: 12),
                      OutlinedButton.icon(
                        onPressed: () => showRadiusSheet(context),
                        icon: const Icon(Icons.tune_rounded,
                            color: AppColors.primaryPink, size: 18),
                        label: Text('increase_radius'.tr,
                            style: const TextStyle(
                                color: AppColors.primaryPink)),
                        style: OutlinedButton.styleFrom(
                          side: const BorderSide(color: AppColors.primaryPink),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14)),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: () => _salons.fetchSalons(),
      color: AppColors.primaryPink,
      child: ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 20),
        itemCount: list.length,
        itemBuilder: (context, index) {
          final salon = list[index];
          return SalonCard(
            salon: salon,
            onTap: () => Get.to(() => SalonDetailScreen(
              ownerId: salon['ownerId'],
              salon: salon,
            )),
          );
        },
      ),
    );
  }
}