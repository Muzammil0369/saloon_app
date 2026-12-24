import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:saloon_app/core/theme/app_colors.dart';
import 'package:saloon_app/core/theme/app_text_styles.dart';
import 'package:saloon_app/core/theme/theme_helper.dart';
import 'package:saloon_app/core/services/auth_service.dart';
import 'package:saloon_app/features/auth/auth_gate.dart';
import 'package:saloon_app/features/customer/registration/customer_profile_setup_screen.dart';
import 'package:saloon_app/features/owner/registration/owner_basic_info_screen.dart';

class LoginScreen extends StatefulWidget {
  /// true when opened from a guest action (e.g. Book): pop with true on success
  /// so the caller can continue, instead of restarting the app flow.
  final bool returnForResult;
  const LoginScreen({super.key, this.returnForResult = false});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final TextEditingController _emailController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  final FocusNode _passwordFocus = FocusNode();
  bool _isLoading = false;
  bool _isPasswordVisible = false;

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    _passwordFocus.dispose();
    super.dispose();
  }

  void _showError(String title, String message) {
    Get.snackbar(
      title,
      message,
      backgroundColor: Colors.redAccent,
      colorText: Colors.white,
      snackPosition: SnackPosition.BOTTOM,
    );
  }

  Future<void> _handleLogin() async {
    if (_isLoading) return;

    final email = _emailController.text.trim();
    // Do not trim the password: a space can be part of it.
    final password = _passwordController.text;

    if (email.isEmpty || password.isEmpty) {
      _showError('error'.tr, 'please_enter_email_password'.tr);
      return;
    }

    setState(() => _isLoading = true);

    try {
      final result = await Get.find<AuthService>()
          .signInWithEmail(email: email, password: password);
      if (!mounted) return;

      if (!result.success) {
        setState(() => _isLoading = false);
        _showError('login_failed'.tr, result.error ?? 'please_try_again'.tr);
        return;
      }

      if (widget.returnForResult) {
        Get.back(result: true);
        return;
      }
      // AuthGate decides: email verification, unfinished registration, role, approval.
      Get.offAll(() => const AuthGate());
    } catch (_) {
      if (mounted) setState(() => _isLoading = false);
      _showError('login_failed'.tr, 'please_try_again'.tr);
    }
  }

  Future<void> _handleGoogleSignIn() async {
    if (_isLoading) return;
    setState(() => _isLoading = true);

    final authService = Get.find<AuthService>();

    try {
      final result = await authService.signInWithGoogle();
      if (!mounted) return;

      if (result.cancelled) {
        setState(() => _isLoading = false);
        return;
      }
      if (!result.success) {
        setState(() => _isLoading = false);
        _showError('error'.tr, result.error ?? 'google_sign_in_failed'.tr);
        return;
      }

      if (!result.isNewUser) {
        // Existing Salonify account: AuthGate routes by role / owner approval.
        if (widget.returnForResult) {
          Get.back(result: true);
          return;
        }
        Get.offAll(() => const AuthGate());
        return;
      }

      // First time with Google: ask what kind of account to create.
      setState(() => _isLoading = false);
      final role = await _askRole();
      if (!mounted) return;

      if (role == null) {
        // Backed out: leave no half-created account behind.
        await authService.logout();
        return;
      }

      setState(() => _isLoading = true);
      final ok = await authService.completeGoogleSignup(role);
      if (!mounted) return;

      if (!ok) {
        setState(() => _isLoading = false);
        await authService.logout();
        _showError('error'.tr, 'google_sign_in_failed'.tr);
        return;
      }

      if (role == 'customer') {
        Get.offAll(() => const CustomerProfileSetupScreen());
      } else {
        Get.offAll(() => const OwnerBasicInfoScreen());
      }
    } catch (_) {
      if (mounted) setState(() => _isLoading = false);
      _showError('error'.tr, 'google_sign_in_failed'.tr);
    }
  }

  Future<String?> _askRole() {
    final theme = ThemeHelper(context);
    Widget option(String role, IconData icon, String title, String subtitle) {
      return InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () => Navigator.of(context).pop(role),
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            border: Border.all(color: theme.borderColor),
            borderRadius: BorderRadius.circular(18),
          ),
          child: Row(children: [
            Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                color: theme.lightPinkColor,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(icon, color: AppColors.primaryPink, size: 24),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title,
                    style: AppTextStyles.bodyMedium
                        .copyWith(fontWeight: FontWeight.w700, color: theme.textColor)),
                const SizedBox(height: 2),
                Text(subtitle,
                    style: AppTextStyles.bodySmall.copyWith(color: theme.mutedTextColor)),
              ]),
            ),
            Icon(Icons.chevron_right_rounded, color: theme.mutedTextColor),
          ]),
        ),
      );
    }

    return showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: theme.cardColor,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (_) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: theme.borderColor,
                borderRadius: BorderRadius.circular(4),
              ),
            ),
            const SizedBox(height: 20),
            Text('google_choose_account_type'.tr,
                style: AppTextStyles.headingMedium.copyWith(color: theme.textColor)),
            const SizedBox(height: 16),
            option('customer', Icons.person_rounded, 'customer'.tr, 'customer_desc'.tr),
            const SizedBox(height: 12),
            option('owner', Icons.storefront_rounded, 'salon_owner'.tr, 'owner_desc'.tr),
          ]),
        ),
      ),
    );
  }

  // ───────────────────────── UI ─────────────────────────

  InputDecoration _fieldDecoration(ThemeHelper theme, String hint, IconData icon,
      {Widget? suffix}) {
    OutlineInputBorder border(Color c, [double w = 1]) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(16),
      borderSide: BorderSide(color: c, width: w),
    );
    return InputDecoration(
      hintText: hint,
      hintStyle: TextStyle(color: theme.mutedTextColor),
      prefixIcon: Icon(icon, color: theme.mutedTextColor, size: 20),
      suffixIcon: suffix,
      filled: true,
      fillColor: theme.backgroundColor,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      border: border(theme.borderColor),
      enabledBorder: border(theme.borderColor),
      focusedBorder: border(AppColors.primaryPink, 1.5),
    );
  }

  Widget _header() {
    return Container(
      width: double.infinity,
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [AppColors.primaryPink, AppColors.darkPink],
        ),
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(36)),
      ),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 28, 24, 72),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 84,
                height: 84,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(26),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.18),
                      blurRadius: 22,
                      offset: const Offset(0, 10),
                    ),
                  ],
                ),
                child: Image.asset(
                  'assets/app_icon.png',
                  errorBuilder: (_, __, ___) => const Icon(Icons.content_cut_rounded,
                      color: AppColors.primaryPink, size: 36),
                ),
              ),
              const SizedBox(height: 14),
              const Text(
                'Salonify',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 30,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.5,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'sign_in_to_continue'.tr,
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white.withValues(alpha: 0.85), fontSize: 14),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _primaryButton(String label, VoidCallback? onTap) {
    return SizedBox(
      width: double.infinity,
      height: 56,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: const LinearGradient(colors: [AppColors.primaryPink, AppColors.darkPink]),
          borderRadius: BorderRadius.circular(16),
          boxShadow: [
            BoxShadow(
              color: AppColors.primaryPink.withValues(alpha: 0.35),
              blurRadius: 16,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: onTap,
            child: Center(
              child: _isLoading
                  ? const SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(
                    strokeWidth: 2.5, color: Colors.white),
              )
                  : Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    label,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(width: 8),
                  const Icon(Icons.arrow_forward_rounded,
                      color: Colors.white, size: 18),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _googleButton(ThemeHelper theme) {
    return SizedBox(
      width: double.infinity,
      height: 56,
      child: OutlinedButton(
        onPressed: _isLoading ? null : _handleGoogleSignIn,
        style: OutlinedButton.styleFrom(
          backgroundColor: theme.cardColor,
          side: BorderSide(color: theme.borderColor, width: 1.2),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Image.asset(
              'assets/google.png',
              width: 22,
              height: 22,
              errorBuilder: (_, __, ___) => const Text('G',
                  style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF4285F4))),
            ),
            const SizedBox(width: 12),
            Text(
              'continue_with_google'.tr,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: theme.textColor,
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = ThemeHelper(context);

    return Scaffold(
      backgroundColor: theme.backgroundColor,
      body: SingleChildScrollView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        child: Column(
          children: [
            _header(),

            // Card overlaps the header so the title above stays fully visible.
            Transform.translate(
              offset: const Offset(0, -48),
              child: Container(
                margin: const EdgeInsets.symmetric(horizontal: 20),
                padding: const EdgeInsets.fromLTRB(22, 28, 22, 26),
                decoration: BoxDecoration(
                  color: theme.cardColor,
                  borderRadius: BorderRadius.circular(28),
                  border: Border.all(color: theme.borderColor),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.08),
                      blurRadius: 30,
                      offset: const Offset(0, 14),
                    ),
                  ],
                ),
                child: AutofillGroup(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${'welcome_back'.tr} 👋',
                        style: TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.w800,
                          color: theme.textColor,
                        ),
                      ),
                      const SizedBox(height: 22),

                      TextField(
                        controller: _emailController,
                        keyboardType: TextInputType.emailAddress,
                        textInputAction: TextInputAction.next,
                        autocorrect: false,
                        autofillHints: const [AutofillHints.email],
                        onSubmitted: (_) => _passwordFocus.requestFocus(),
                        style: TextStyle(color: theme.textColor),
                        decoration:
                        _fieldDecoration(theme, 'email'.tr, Icons.mail_outline_rounded),
                      ),
                      const SizedBox(height: 14),

                      TextField(
                        controller: _passwordController,
                        focusNode: _passwordFocus,
                        obscureText: !_isPasswordVisible,
                        textInputAction: TextInputAction.done,
                        autofillHints: const [AutofillHints.password],
                        onSubmitted: (_) => _handleLogin(),
                        style: TextStyle(color: theme.textColor),
                        decoration: _fieldDecoration(
                          theme,
                          'password'.tr,
                          Icons.lock_outline_rounded,
                          suffix: IconButton(
                            tooltip: _isPasswordVisible
                                ? 'hide_password'.tr
                                : 'show_password'.tr,
                            icon: Icon(
                              _isPasswordVisible
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined,
                              color: theme.mutedTextColor,
                              size: 20,
                            ),
                            onPressed: () =>
                                setState(() => _isPasswordVisible = !_isPasswordVisible),
                          ),
                        ),
                      ),
                      const SizedBox(height: 24),

                      _primaryButton('sign_in'.tr, _isLoading ? null : _handleLogin),

                      const SizedBox(height: 22),
                      Row(children: [
                        Expanded(child: Divider(color: theme.borderColor)),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          child: Text('or'.tr,
                              style: TextStyle(color: theme.mutedTextColor, fontSize: 13)),
                        ),
                        Expanded(child: Divider(color: theme.borderColor)),
                      ]),
                      const SizedBox(height: 22),

                      _googleButton(theme),
                    ],
                  ),
                ),
              ),
            ),

            // Registration
            Transform.translate(
              offset: const Offset(0, -24),
              child: Column(
                children: [
                  Text(
                    'no_account'.tr,
                    style: TextStyle(color: theme.mutedTextColor, fontSize: 13),
                  ),
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: _isLoading ? null : () => Get.toNamed('/role-select'),
                    style: TextButton.styleFrom(
                      foregroundColor: AppColors.primaryPink,
                      textStyle: const TextStyle(
                          fontSize: 15, fontWeight: FontWeight.w700),
                    ),
                    child: Text('${'create_account'.tr}'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
          ],
        ),
      ),
    );
  }
}