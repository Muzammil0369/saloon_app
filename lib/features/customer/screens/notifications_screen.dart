import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:saloon_app/core/services/auth_service.dart';
import 'package:saloon_app/core/theme/app_colors.dart';
import 'package:saloon_app/core/utils/guest_guard.dart';
import 'package:saloon_app/shared/widgets/notification_list.dart';

import '../../../core/theme/theme_helper.dart';

class NotificationsScreen extends StatelessWidget {
  const NotificationsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = ThemeHelper(context);
    final uid = Get.find<AuthService>().uid ?? "";

    return Scaffold(
      backgroundColor: theme.backgroundColor,
      body: SafeArea(
        child: uid.isEmpty
            ? Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.notifications_none_rounded, size: 56, color: AppColors.primaryPink),
                const SizedBox(height: 16),
                Text(
                  'Sign in to see your notifications.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: theme.textColor, fontSize: 15),
                ),
                const SizedBox(height: 20),
                ElevatedButton(
                  onPressed: () => requireLogin(() async {}),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primaryPink,
                    foregroundColor: Colors.white,
                  ),
                  child: const Text('Log In'),
                ),
              ],
            ),
          ),
        )
            : NotificationsList(userId: uid),
      ),
    );
  }
}