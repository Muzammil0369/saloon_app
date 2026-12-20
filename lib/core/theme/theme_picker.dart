// lib/core/theme/theme_picker.dart
import 'package:flutter/material.dart';
import 'package:get/get.dart';

import 'app_colors.dart';
import 'theme_controller.dart';
import 'theme_helper.dart';

const _options = <(AppThemeChoice, String, String, IconData)>[
  (AppThemeChoice.system, 'System default', "Follows your phone's setting", Icons.brightness_auto_rounded),
  (AppThemeChoice.light, 'Light', 'Bright and clean', Icons.light_mode_rounded),
  (AppThemeChoice.dark, 'Dark', 'Easy on the eyes at night', Icons.dark_mode_rounded),
  (AppThemeChoice.blush, 'Blush', 'Soft pink tones', Icons.favorite_rounded),
  (AppThemeChoice.midnight, 'Midnight', 'Deep plum with pink accents', Icons.nights_stay_rounded),
];

/// Opens the theme picker. Call it from any tap, e.g. onTap: () => showThemePicker().
Future<void> showThemePicker() {
  final themeController = Get.find<ThemeController>();
  return showModalBottomSheet<void>(
    context: Get.context!,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (context) {
      final theme = ThemeHelper(context);
      return SafeArea(
        child: Container(
          margin: const EdgeInsets.all(12),
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
          decoration: BoxDecoration(
            color: theme.cardColor,
            borderRadius: BorderRadius.circular(24),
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
                      color: theme.borderColor,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  'Choose theme',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: theme.textColor),
                ),
                const SizedBox(height: 16),
                Obx(() => Column(
                  children: [
                    for (final (choice, title, subtitle, icon) in _options)
                      _tile(context, theme, themeController, choice, title, subtitle, icon),
                  ],
                )),
              ],
            ),
          ),
        ),
      );
    },
  );
}

Widget _tile(
    BuildContext context,
    ThemeHelper theme,
    ThemeController themeController,
    AppThemeChoice choice,
    String title,
    String subtitle,
    IconData icon,
    ) {
  final selected = themeController.choice.value == choice;
  return Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: () {
        themeController.setTheme(choice);
        Navigator.of(context).pop();
      },
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: selected ? AppColors.primaryPink.withValues(alpha: 0.08) : Colors.transparent,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: selected ? AppColors.primaryPink : theme.borderColor,
            width: selected ? 1.5 : 1,
          ),
        ),
        child: Row(
          children: [
            Icon(icon, color: AppColors.primaryPink),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15, color: theme.textColor)),
                  const SizedBox(height: 2),
                  Text(subtitle,
                      style: TextStyle(fontSize: 12, color: theme.mutedTextColor)),
                ],
              ),
            ),
            if (selected)
              const Icon(Icons.check_circle_rounded, color: AppColors.primaryPink),
          ],
        ),
      ),
    ),
  );
}