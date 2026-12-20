import 'dart:convert';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:get/get.dart';
import 'package:skeletonizer/skeletonizer.dart';
import 'package:saloon_app/core/theme/app_colors.dart';
import 'package:saloon_app/core/theme/app_text_styles.dart';
import 'package:saloon_app/core/theme/theme_helper.dart';
import 'package:saloon_app/core/controllers/user_controller.dart';
import 'package:saloon_app/features/customer/screens/notifications_screen.dart';
import 'package:saloon_app/features/customer/screens/customer_search_screen.dart';
import 'package:saloon_app/features/customer/screens/urgent_booking_screen.dart';
import 'package:saloon_app/features/customer/screens/salon_detail_screen.dart';
import 'package:saloon_app/shared/widgets/salon_card.dart';
import 'package:saloon_app/shared/widgets/ad_banner_card.dart';
import 'package:saloon_app/shared/widgets/notification_bell.dart';

import '../../../core/controllers/salon_controller.dart';
import '../../../core/controllers/search_radius_controller.dart';
import '../../../shared/widgets/radius_selector.dart';

double _numOf(Map<String, dynamic> s, String key) =>
    (s[key] as num?)?.toDouble() ?? 0;

class CustomerHomeScreen extends StatefulWidget {
  final Function(int) onTabChange;

  const CustomerHomeScreen({super.key, required this.onTabChange});

  @override
  State<CustomerHomeScreen> createState() => _CustomerHomeScreenState();
}

class _CustomerHomeScreenState extends State<CustomerHomeScreen> {
  final userController = Get.find<UserController>();
  // Same data source as Explore, so distances always match.
  final salonController = Get.find<SalonController>();
  final SearchRadiusController _radius = SearchRadiusController.instance;
  final List<Worker> _workers = [];

  List<Map<String, dynamic>> _nearbyAds = [];
  bool _isLoadingAds = true;

  static const int _maxAdsShown = 8;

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

  String get greeting {
    final hour = DateTime.now().hour;
    if (hour < 12) return 'good_morning'.tr;
    if (hour < 17) return 'good_afternoon'.tr;
    return 'good_evening'.tr;
  }

  @override
  void initState() {
    super.initState();
    // Ads depend on position and radius. Both come from shared state.
    _workers.add(ever(salonController.userPosition, (_) => _loadNearbyAds()));
    _workers.add(ever(_radius.km, (_) => _loadNearbyAds()));
    _loadNearbyAds();
  }

  @override
  void dispose() {
    for (final w in _workers) {
      w.dispose();
    }
    super.dispose();
  }

  Future<void> _loadNearbyAds() async {
    final pos = salonController.userPosition.value;
    try {
      final snapshot = await FirebaseFirestore.instance
          .collection('ads')
          .where('expiresAt', isGreaterThan: Timestamp.now())
          .get();

      final radiusKm = _radius.km.value.toDouble();
      final List<Map<String, dynamic>> ads = [];

      for (final doc in snapshot.docs) {
        final data = doc.data();
        final GeoPoint? loc = data['location'];
        // No position or no location: skip. Irrelevant ads are not shown.
        if (pos == null || loc == null) continue;

        final distanceKm = Geolocator.distanceBetween(
          pos.latitude,
          pos.longitude,
          loc.latitude,
          loc.longitude,
        ) /
            1000;

        if (!distanceKm.isFinite || distanceKm > radiusKm) continue;

        ads.add({
          ...data,
          'ownerId': doc.id,
          'distanceKm': distanceKm,
        });
      }

      ads.sort((a, b) {
        final paidCompare = (b['isPaid'] == true ? 1 : 0)
            .compareTo(a['isPaid'] == true ? 1 : 0);
        if (paidCompare != 0) return paidCompare;
        final distCompare = (a['distanceKm'] as double)
            .compareTo(b['distanceKm'] as double);
        if (distCompare != 0) return distCompare;
        return ((b['rating'] ?? 0.0) as num)
            .compareTo((a['rating'] ?? 0.0) as num);
      });

      if (!mounted) return;
      setState(() {
        _nearbyAds = ads.take(_maxAdsShown).toList();
        _isLoadingAds = false;
      });
    } catch (e) {
      debugPrint('Error loading ads: $e');
      if (mounted) setState(() => _isLoadingAds = false);
    }
  }

  Future<void> _onRefresh() async {
    await Future.wait([
      salonController.refreshLocation(),
      _loadNearbyAds(),
    ]);
  }

  Map<String, dynamic> _toCard(Map<String, dynamic> s) =>
      {...s, 'name': salonController.localName(s)};

  Widget _buildSalonImage(String? url, ThemeHelper theme, {double size = 64}) {
    if (url == null || url.isEmpty) return _recentPlaceholder(theme, size: size);

    if (url.startsWith('data:image')) {
      try {
        final bytes = base64Decode(url.split(',').last);
        return Image.memory(
          bytes,
          width: size,
          height: size,
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => _recentPlaceholder(theme, size: size),
        );
      } catch (_) {
        return _recentPlaceholder(theme, size: size);
      }
    }

    return CachedNetworkImage(
      imageUrl: url,
      width: size,
      height: size,
      fit: BoxFit.cover,
      placeholder: (context, url) => Container(
        width: size,
        height: size,
        color: theme.lightPinkColor,
        child: const Center(
          child: SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(
                strokeWidth: 2, color: AppColors.primaryPink),
          ),
        ),
      ),
      errorWidget: (context, url, error) => _recentPlaceholder(theme, size: size),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = ThemeHelper(context);

    return Scaffold(
      backgroundColor: theme.backgroundColor,
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _onRefresh,
          color: AppColors.primaryPink,
          backgroundColor: theme.cardColor,
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            child: Column(
              children: [
                // Custom Header
                Container(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
                  decoration: BoxDecoration(
                    color: theme.cardColor,
                    borderRadius:
                    const BorderRadius.vertical(bottom: Radius.circular(24)),
                    boxShadow: [theme.softShadow],
                  ),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(greeting,
                                    style: AppTextStyles.label
                                        .copyWith(color: theme.mutedTextColor)),
                                Obx(() => Text(
                                  '${userController.userName.value}!',
                                  style: AppTextStyles.displayMedium.copyWith(
                                      fontSize: 22,
                                      color: theme.textColor,
                                      fontWeight: FontWeight.w800),
                                )),
                              ],
                            ),
                          ),
                          NotificationBell(
                            userId: FirebaseAuth.instance.currentUser?.uid ?? '',
                            theme: theme,
                            onTap: () => Get.to(() => const NotificationsScreen()),
                          ),
                        ],
                      ),
                      const SizedBox(height: 20),
                      GestureDetector(
                        onTap: () => Navigator.of(context).push(searchRoute()),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 16, vertical: 12),
                          decoration: BoxDecoration(
                            color: theme.lightPinkColor,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: theme.borderColor),
                          ),
                          child: Row(
                            children: [
                              const Icon(Icons.search_rounded,
                                  color: AppColors.primaryPink, size: 20),
                              const SizedBox(width: 12),
                              Text('search_hint'.tr,
                                  style: AppTextStyles.bodyMedium
                                      .copyWith(color: theme.mutedTextColor)),
                              const Spacer(),
                              const Icon(Icons.tune_rounded,
                                  color: AppColors.primaryPink, size: 20),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                // Urgent booking entry
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 18, 20, 0),
                  child: GestureDetector(
                    onTap: () => Navigator.of(context).push(urgentRoute()),
                    child: Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(20),
                        gradient: const LinearGradient(
                          colors: [Color(0xFFFF6B35), AppColors.primaryPink],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: const Color(0xFFFF6B35).withValues(alpha: 0.30),
                            blurRadius: 14,
                            offset: const Offset(0, 6),
                          ),
                        ],
                      ),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.22),
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(Icons.bolt_rounded,
                                color: Colors.white, size: 26),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('urgent_title'.tr,
                                    style: AppTextStyles.bodyLarge.copyWith(
                                        color: Colors.white,
                                        fontWeight: FontWeight.w800)),
                                const SizedBox(height: 2),
                                Text('urgent_card_subtitle'.tr,
                                    style: TextStyle(
                                        color:
                                        Colors.white.withValues(alpha: 0.92),
                                        fontSize: 12.5)),
                              ],
                            ),
                          ),
                          const Icon(Icons.arrow_forward_ios_rounded,
                              color: Colors.white, size: 16),
                        ],
                      ),
                    ),
                  ),
                ),

                // Ads: skeleton while loading, then the nearest active ads
                if (_isLoadingAds)
                  _buildAdsSkeleton(theme)
                else if (_nearbyAds.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 16),
                    child: SizedBox(
                      height: 215,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        itemCount: _nearbyAds.length,
                        separatorBuilder: (_, __) => const SizedBox(width: 14),
                        itemBuilder: (context, index) {
                          final ad = _nearbyAds[index];
                          return AdBannerCard(
                            ad: ad,
                            width: MediaQuery.of(context).size.width - 60,
                            onTap: () => Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => SalonDetailScreen(
                                  ownerId: ad['ownerId'],
                                  initialTabIndex: 1,
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ),

                const SizedBox(height: 32),

                _buildRecentSalons(theme),

                const SizedBox(height: 32),

                _sectionHeader('top_rated_near'.tr, () => widget.onTabChange(1), theme),
                const SizedBox(height: 16),

                // Nearby salons: skeleton, empty state, or cards
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Obx(() {
                    final loading = salonController.isLoading.value &&
                        salonController.salons.isEmpty;
                    if (loading) return _buildSalonSkeleton();

                    final hasUser = salonController.userPosition.value != null;
                    final radiusKm = _radius.km.value.toDouble();

                    var salons = salonController.salons.toList();
                    if (hasUser) {
                      salons = salons
                          .where((s) => _numOf(s, 'distanceValue') <= radiusKm)
                          .toList();
                    }
                    salons.sort((a, b) => _numOf(a, 'distanceValue')
                        .compareTo(_numOf(b, 'distanceValue')));

                    if (salonController.salons.isEmpty) {
                      return _buildEmpty(theme, Icons.store_outlined,
                          'no_salons'.tr);
                    }
                    if (salons.isEmpty) {
                      return _buildEmpty(
                        theme,
                        Icons.radar_rounded,
                        '${'no_salons_in_radius'.tr} ${_radius.km.value} km',
                        showRadiusButton: true,
                        theme2: theme,
                      );
                    }

                    final display = salons.take(10).toList();
                    return Column(
                      children: display.map((salon) {
                        return SalonCard(
                          salon: _toCard(salon),
                          onTap: () {
                            salonController.addToRecent(salon);
                            Get.to(() => SalonDetailScreen(
                              ownerId: salon['ownerId'],
                              salon: _toCard(salon),
                            ));
                          },
                        );
                      }).toList(),
                    );
                  }),
                ),

                const SizedBox(height: 24),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ---------- Skeletons ----------

  Widget _buildSalonSkeleton() {
    return Skeletonizer(
      enabled: true,
      child: Column(
        children: List.generate(
          3,
              (_) => SalonCard(salon: _placeholderSalon, onTap: () {}),
        ),
      ),
    );
  }

  Widget _buildAdsSkeleton(ThemeHelper theme) {
    final width = MediaQuery.of(context).size.width - 60;
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: SizedBox(
        height: 215,
        child: Skeletonizer(
          enabled: true,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 20),
            children: [
              Container(
                width: width,
                decoration: BoxDecoration(
                  color: theme.cardColor,
                  borderRadius: BorderRadius.circular(20),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ---------- Empty state ----------

  Widget _buildEmpty(
      ThemeHelper theme,
      IconData icon,
      String message, {
        bool showRadiusButton = false,
        ThemeHelper? theme2,
      }) {
    return Padding(
      padding: const EdgeInsets.all(32),
      child: Center(
        child: Column(
          children: [
            Icon(icon, size: 48, color: theme.mutedTextColor),
            const SizedBox(height: 10),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(color: theme.mutedTextColor),
            ),
            if (showRadiusButton) ...[
              const SizedBox(height: 10),
              TextButton.icon(
                onPressed: () => showRadiusSheet(context),
                icon: const Icon(Icons.tune_rounded, size: 18),
                label: Text('increase_radius'.tr),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _sectionHeader(String title, VoidCallback onSeeAll, ThemeHelper theme) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(title,
              style: AppTextStyles.headingSmall.copyWith(color: theme.textColor)),
          GestureDetector(
            onTap: onSeeAll,
            child: Row(
              children: [
                Text('see_all'.tr, style: AppTextStyles.linkText),
                const SizedBox(width: 4),
                const Icon(Icons.arrow_forward_ios,
                    size: 12, color: AppColors.primaryPink),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRecentSalons(ThemeHelper theme) {
    return Obx(() {
      if (salonController.recentSalons.isEmpty) return const SizedBox();

      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.all(20),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('recent_salons'.tr,
                    style: AppTextStyles.headingSmall.copyWith(color: theme.textColor)),
                Text('scroll'.tr,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.linkText.copyWith(fontSize: 10)),
              ],
            ),
          ),
          const SizedBox(height: 16),
          SizedBox(
            height: 100,
            child: ListView.builder(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 20),
              itemCount: salonController.recentSalons.length,
              itemBuilder: (context, index) {
                final salon = salonController.recentSalons[index];
                return GestureDetector(
                  onTap: () {
                    salonController.addToRecent(Map<String, dynamic>.from(salon));
                    Get.to(() => SalonDetailScreen(
                      ownerId: salon['ownerId'],
                      salon: salon,
                    ));
                  },
                  child: Container(
                    width: 80,
                    margin: const EdgeInsets.only(right: 16),
                    child: Column(
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(16),
                          child: _buildSalonImage(salon['imageUrl'], theme),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          salon['name'] ?? salon['salonName'] ?? '',
                          style: AppTextStyles.label.copyWith(color: theme.textColor),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      );
    });
  }

  Widget _recentPlaceholder(ThemeHelper theme, {double size = 64}) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: theme.lightPinkColor,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Icon(Icons.store_rounded,
          color: AppColors.primaryPink, size: size * 0.45),
    );
  }
}