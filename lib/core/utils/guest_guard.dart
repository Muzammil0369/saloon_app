import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:saloon_app/core/services/auth_service.dart';
import 'package:saloon_app/core/theme/app_colors.dart';
import 'package:saloon_app/features/auth/screens/login_screen.dart';
import 'package:saloon_app/features/customer/registration/customer_registration_screen.dart';

/// True when nobody is signed in (guest browsing).
bool get isGuest => Get.find<AuthService>().uid == null;

/// Runs [action] now if signed in. Otherwise shows the login prompt,
/// and runs [action] only after a successful sign-in.
Future<void> requireLogin(Future<void> Function() action) async {
  if (!isGuest) {
    await action();
    return;
  }

  final choice = await _showLoginPrompt();

  if (choice == _LoginChoice.login) {
    final signedIn = await Get.to<bool>(() => const LoginScreen(returnForResult: true));
    if (signedIn == true && !isGuest) {
      await action();
    }
  } else if (choice == _LoginChoice.register) {
    await Get.to(() => const CustomerRegistrationScreen());
  }
}

enum _LoginChoice { login, register }

Future<_LoginChoice?> _showLoginPrompt() {
  return showGeneralDialog<_LoginChoice>(
    context: Get.context!,
    barrierDismissible: true,
    barrierLabel: 'Login required',
    barrierColor: Colors.black.withValues(alpha: 0.45),
    transitionDuration: const Duration(milliseconds: 300),
    pageBuilder: (context, _, __) => const _LoginPrompt(),
    transitionBuilder: (context, animation, _, child) {
      final curved = CurvedAnimation(parent: animation, curve: Curves.easeOutBack, reverseCurve: Curves.easeIn);
      return FadeTransition(
        opacity: CurvedAnimation(parent: animation, curve: Curves.easeOut),
        child: ScaleTransition(scale: curved, child: child),
      );
    },
  );
}

class _LoginPrompt extends StatelessWidget {
  const _LoginPrompt();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Center(
      child: Material(
        color: Colors.transparent,
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 28),
          padding: const EdgeInsets.fromLTRB(24, 28, 24, 16),
          decoration: BoxDecoration(
            color: scheme.surface,
            borderRadius: BorderRadius.circular(28),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.4 : 0.15),
                blurRadius: 30,
                offset: const Offset(0, 12),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 64,
                height: 64,
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    colors: [AppColors.primaryPink, AppColors.darkPink],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.lock_rounded, color: Colors.white, size: 28),
              ),
              const SizedBox(height: 18),
              Text(
                'Login required',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: scheme.onSurface),
              ),
              const SizedBox(height: 8),
              Text(
                'To book a service, you need an account.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 14, color: scheme.onSurface.withValues(alpha: 0.7)),
              ),
              const SizedBox(height: 20),
              _step(context, 1, 'Already have an account? Tap "Log in".'),
              const SizedBox(height: 10),
              _step(context, 2, 'New here? Tap "Register as customer" first, then log in.'),
              const SizedBox(height: 24),
              SizedBox(
                width: double.infinity,
                height: 50,
                child: ElevatedButton(
                  onPressed: () => Navigator.of(context).pop(_LoginChoice.login),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primaryPink,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  ),
                  child: const Text('Log in'),
                ),
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                height: 50,
                child: OutlinedButton(
                  onPressed: () => Navigator.of(context).pop(_LoginChoice.register),
                  style: OutlinedButton.styleFrom(
                    textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                    side: const BorderSide(color: AppColors.primaryPink, width: 1.5),
                    foregroundColor: AppColors.primaryPink,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  ),
                  child: const Text('Register as customer'),
                ),
              ),
              const SizedBox(height: 4),
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                style: TextButton.styleFrom(
                  textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                ),
                child: Text('Not now', style: TextStyle(color: scheme.onSurface.withValues(alpha: 0.6))),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _step(BuildContext context, int number, String text) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 24,
          height: 24,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: AppColors.primaryPink.withValues(alpha: isDark ? 0.25 : 0.12),
            shape: BoxShape.circle,
          ),
          child: Text(
            '$number',
            style: const TextStyle(color: AppColors.primaryPink, fontWeight: FontWeight.w800, fontSize: 12),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            text,
            style: TextStyle(fontSize: 14, height: 1.4, color: scheme.onSurface),
          ),
        ),
      ],
    );
  }
}