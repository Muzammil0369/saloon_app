import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:saloon_app/core/services/auth_service.dart';
import 'package:saloon_app/core/theme/app_colors.dart';
import 'package:saloon_app/features/auth/screens/login_screen.dart';
import 'package:saloon_app/features/customer/screens/customer_home_screen.dart';
import 'package:saloon_app/features/customer/screens/explore_screen.dart';
import 'package:saloon_app/features/customer/screens/customer_profile_screen.dart';
import 'package:saloon_app/features/customer/screens/my_bookings_screen.dart';

import '../../core/controllers/language_controller.dart';
import '../../core/controllers/salon_controller.dart';
import '../auth/auth_gate.dart';

class CustomerMainWrapper extends StatefulWidget {
  final int initialIndex;
  final String bookingsTab;
  final String? highlightBookingId;

  const CustomerMainWrapper({
    super.key,
    this.initialIndex = 0,
    this.bookingsTab = 'upcoming',
    this.highlightBookingId,
  });

  @override
  State<CustomerMainWrapper> createState() => _CustomerMainWrapperState();
}

class _CustomerMainWrapperState extends State<CustomerMainWrapper> {
  late int _selectedIndex;

  final List<Map<String, dynamic>> _navItems = [
    {'icon': Icons.home_rounded, 'activeIcon': Icons.home, 'label': 'home'.tr, 'color': AppColors.primaryPink},
    {'icon': Icons.search_rounded, 'activeIcon': Icons.explore, 'label': 'explore'.tr, 'color': const Color(0xFF4ECDC4)},
    {'icon': Icons.calendar_today_rounded, 'activeIcon': Icons.calendar_month, 'label': 'my_bookings'.tr, 'color': const Color(0xFFA78BFA)},
    {'icon': Icons.person_rounded, 'activeIcon': Icons.person, 'label': 'profile'.tr, 'color': const Color(0xFF6EE7B7)},
  ];

  @override
  void initState() {
    super.initState();
    _selectedIndex = widget.initialIndex;
    Get.put(SalonController());
  }

  void _changeTab(int index) {
    setState(() => _selectedIndex = index);
  }

  @override
  Widget build(BuildContext context) {
    final bottomPadding = MediaQuery.of(context).padding.bottom;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    // Rebuilds when the user signs in or out, so the guest prompts switch to real tabs.
    return Obx(() {
      final guest = Get.find<AuthService>().user.value == null;

      final List<Widget> screens = [
        CustomerHomeScreen(onTabChange: _changeTab),
        ExploreScreen(isActive: _selectedIndex == 1),
        guest
            ? const _SignInPrompt(message: 'Sign in to see your bookings.')
            : MyBookingsScreen(
          initialTab: widget.bookingsTab,
          highlightBookingId: widget.highlightBookingId,
        ),
        guest
            ? const _SignInPrompt(message: 'Sign in to manage your profile.')
            : const CustomerProfileScreen(),
      ];

      return Directionality(
        textDirection: Get.find<LanguageController>().languageCode.value == 'ur'
            ? TextDirection.rtl
            : TextDirection.ltr,
        child: Scaffold(
          body: IndexedStack(
            index: _selectedIndex,
            children: screens,
          ),
          floatingActionButton: _selectedIndex == 0
              ? FloatingActionButton(
            onPressed: () => setState(() => _selectedIndex = 2),
            backgroundColor: AppColors.primaryPink,
            child: const Icon(Icons.calendar_today_rounded, color: Colors.white),
          )
              : null,
          bottomNavigationBar: Container(
            height: 70 + bottomPadding,
            padding: EdgeInsets.only(bottom: bottomPadding),
            decoration: BoxDecoration(
              color: isDark ? AppColors.darkSurface : AppColors.surface,
              border: Border(
                top: BorderSide(
                  color: isDark ? AppColors.darkBorder : AppColors.border,
                  width: 0.5,
                ),
              ),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: List.generate(_navItems.length, (index) {
                final isSelected = _selectedIndex == index;
                final item = _navItems[index];
                final Color activeColor = item['color'] as Color;

                return GestureDetector(
                  onTap: () => _changeTab(index),
                  behavior: HitTestBehavior.opaque,
                  child: Container(
                    width: 64,
                    padding: const EdgeInsets.only(top: 8),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 250),
                          margin: EdgeInsets.only(bottom: isSelected ? 8 : 0),
                          width: isSelected ? 24 : 0,
                          height: 3,
                          decoration: BoxDecoration(
                            color: isSelected ? activeColor : Colors.transparent,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                        Icon(
                          isSelected ? item['activeIcon'] as IconData : item['icon'] as IconData,
                          size: 22,
                          color: isSelected
                              ? activeColor
                              : (isDark ? AppColors.darkMutedText : AppColors.mutedText),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          item['label'] as String,
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: isSelected ? FontWeight.w600 : FontWeight.w400,
                            color: isSelected
                                ? activeColor
                                : (isDark ? AppColors.darkMutedText : AppColors.mutedText),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }),
            ),
          ),
        ),
      );
    });
  }
}

/// Shown on guest-only tabs. Sign-in returns here automatically.
class _SignInPrompt extends StatelessWidget {
  final String message;
  const _SignInPrompt({required this.message});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.lock_outline_rounded, size: 56, color: AppColors.primaryPink),
            const SizedBox(height: 16),
            Text(message, textAlign: TextAlign.center, style: const TextStyle(fontSize: 15)),
            const SizedBox(height: 20),
            ElevatedButton(
              onPressed: () async {
                final ok = await Get.to<bool>(() => const LoginScreen(returnForResult: true));
                if (ok == true) Get.offAll(() => const AuthGate());
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primaryPink,
                foregroundColor: Colors.white,
              ),
              child: const Text('Sign in'),
            ),
          ],
        ),
      ),
    );
  }
}