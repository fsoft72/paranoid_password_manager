import 'dart:math';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../config/env.dart';
import '../config/version.dart';
import 'package:paranoid_password_manager/screens/loading_screen.dart';
import '../config/store.dart';

/// The main unlock screen, showing a split-panel layout on desktop
/// and a single-panel layout on mobile.
class MasterPasswordScreen extends StatefulWidget {
  const MasterPasswordScreen({super.key});

  @override
  State<MasterPasswordScreen> createState() => _MasterPasswordScreenState();
}

class _MasterPasswordScreenState extends State<MasterPasswordScreen>
    with TickerProviderStateMixin {
  final RxString _password = ''.obs;
  final FocusNode _passwordFocus = FocusNode();

  late final AnimationController _shieldController;
  late final Animation<double> _shieldPulse;

  late final AnimationController _fadeController;
  late final Animation<double> _fadeIn;

  late final AnimationController _particleController;

  @override
  void initState() {
    super.initState();

    // Pulsing glow on the shield icon
    _shieldController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2400),
    )..repeat(reverse: true);
    _shieldPulse = Tween<double>(begin: 0.6, end: 1.0).animate(
      CurvedAnimation(parent: _shieldController, curve: Curves.easeInOut),
    );

    // Fade-in for entire form panel
    _fadeController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    )..forward();
    _fadeIn = CurvedAnimation(parent: _fadeController, curve: Curves.easeOut);

    // Particle animation controller
    _particleController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 20),
    )..repeat();
  }

  @override
  void dispose() {
    _shieldController.dispose();
    _fadeController.dispose();
    _particleController.dispose();
    _passwordFocus.dispose();
    super.dispose();
  }

  /// Attempts biometric authentication.
  Widget _biometricButton() {
    if (appStore.supportsBiometric.value == false ||
        appStore.enableBiometric.value == false ||
        appStore.isMasterPasswordSaved() == false) {
      return const SizedBox();
    }

    return Column(children: [
      const SizedBox(height: 24),
      Container(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          boxShadow: [
            BoxShadow(
              color: Theme.of(context).colorScheme.primary.withAlpha(77),
              blurRadius: 16,
              spreadRadius: 2,
            ),
          ],
        ),
        child: ElevatedButton(
          style: ElevatedButton.styleFrom(
            shape: const CircleBorder(),
            padding: const EdgeInsets.all(18),
            backgroundColor: Theme.of(context).colorScheme.primary,
          ),
          child: const Icon(Icons.fingerprint, size: 36.0, color: Colors.white),
          onPressed: () async {
            appStore.auth
                .authenticate(
              localizedReason: 'Please authenticate to unlock your vault',
            )
                .then((value) {
              if (value) {
                appStore.getMasterPassword();
                Get.off(() => const LoadingScreen());
              }
            });
          },
        ),
      ),
      const SizedBox(height: 10),
      Text(
        'Use Biometric Login',
        style: TextStyle(
          color: Colors.grey[500],
          fontSize: 13,
        ),
      ),
    ]);
  }

  /// Logs in with the provided master password.
  void _login(String pwd) {
    appStore.setPassword(pwd);
    Get.off(() => const LoadingScreen());
  }

  /// Builds the password + unlock button form controls (shared by both layouts).
  Widget _buildFormControls(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Password field
        Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            boxShadow: [
              BoxShadow(
                color: colorScheme.primary.withAlpha(25),
                blurRadius: 20,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: TextField(
            focusNode: _passwordFocus,
            autofocus: IS_DESKTOP,
            decoration: InputDecoration(
              hintText: 'Master password',
              prefixIcon:
                  Icon(Icons.lock_outline, color: colorScheme.primary),
              filled: true,
              fillColor: const Color(0xFF252530),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: BorderSide.none,
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide:
                    BorderSide(color: colorScheme.primary, width: 2),
              ),
              contentPadding: const EdgeInsets.symmetric(
                  horizontal: 20, vertical: 18),
            ),
            obscureText: true,
            style: const TextStyle(fontSize: 16, letterSpacing: 2),
            onChanged: (value) => _password.value = value,
            onSubmitted: _login,
          ),
        ),

        const SizedBox(height: 24),

        // Unlock button
        SizedBox(
          width: double.infinity,
          height: 52,
          child: ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: colorScheme.primary,
              foregroundColor: colorScheme.onPrimary,
              elevation: 6,
              shadowColor: colorScheme.primary.withAlpha(100),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
            ),
            onPressed: () => _login(_password.value),
            child: const Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.lock_open_rounded, size: 20),
                SizedBox(width: 10),
                Text(
                  'Unlock Vault',
                  style: TextStyle(
                      fontSize: 16, fontWeight: FontWeight.w600),
                ),
              ],
            ),
          ),
        ),

        // Biometric
        _biometricButton(),
      ],
    );
  }

  /// Builds the desktop right-side form panel.
  Widget _buildDesktopFormPanel(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return FadeTransition(
      opacity: _fadeIn,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 400),
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 48),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  'Welcome Back',
                  style: TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.w700,
                    color: colorScheme.onSurface,
                    letterSpacing: 0.5,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Enter your master password to unlock the vault',
                  style: TextStyle(
                    fontSize: 14,
                    color: Colors.grey[500],
                  ),
                ),
                const SizedBox(height: 40),

                _buildFormControls(context),

                const SizedBox(height: 32),

                // Version
                Text(
                  'v$APP_VERSION',
                  style: TextStyle(
                    color: Colors.grey[700],
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Builds the mobile portrait layout with a top branding hero
  /// and a bottom form section.
  Widget _buildMobileLayout(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final screenHeight = MediaQuery.of(context).size.height;
    final topPadding = MediaQuery.of(context).padding.top;
    final heroHeight = screenHeight * 0.36;

    return FadeTransition(
      opacity: _fadeIn,
      child: SingleChildScrollView(
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: screenHeight),
          child: Column(
            children: [
              // ── Top branding hero with gradient + particles ──
              ClipRect(
                child: SizedBox(
                  height: heroHeight,
                  child: Stack(
                    children: [
                      // Gradient background
                      AnimatedBuilder(
                        animation: _particleController,
                        builder: (context, child) {
                          return Container(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [
                                  const Color(0xFF0D1030),
                                  Color.lerp(const Color(0xFF1A1A4E),
                                      colorScheme.primary, 0.15)!,
                                  const Color(0xFF161620),
                                ],
                                stops: const [0.0, 0.6, 1.0],
                              ),
                            ),
                            child: CustomPaint(
                              size: Size.infinite,
                              painter: _ParticlePainter(
                                progress: _particleController.value,
                                color: colorScheme.primary,
                                particleCount: 25,
                              ),
                            ),
                          );
                        },
                      ),

                      // Decorative blurred circles
                      Positioned(
                        top: -40,
                        right: -50,
                        child: Container(
                          width: 150,
                          height: 150,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: colorScheme.primary.withAlpha(15),
                          ),
                        ),
                      ),
                      Positioned(
                        bottom: 30,
                        left: -30,
                        child: Container(
                          width: 100,
                          height: 100,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: colorScheme.primary.withAlpha(10),
                          ),
                        ),
                      ),

                      // Centered branding content
                      Positioned.fill(
                        top: topPadding + 12,
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          // Pulsing shield icon
                          AnimatedBuilder(
                            animation: _shieldPulse,
                            builder: (context, child) {
                              return Container(
                                padding: const EdgeInsets.all(18),
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: colorScheme.primary.withAlpha(20),
                                  border: Border.all(
                                    color: colorScheme.primary.withAlpha(
                                        (80 * _shieldPulse.value).round()),
                                    width: 2,
                                  ),
                                  boxShadow: [
                                    BoxShadow(
                                      color: colorScheme.primary.withAlpha(
                                          (50 * _shieldPulse.value).round()),
                                      blurRadius: 30 * _shieldPulse.value,
                                      spreadRadius: 6 * _shieldPulse.value,
                                    ),
                                  ],
                                ),
                                child: Icon(
                                  Icons.shield_outlined,
                                  size: 48,
                                  color: colorScheme.primary.withAlpha(
                                      (200 + 55 * _shieldPulse.value).round()),
                                ),
                              );
                            },
                          ),

                          const SizedBox(height: 14),

                          // App title
                          Text(
                            'Paranoid',
                            style: TextStyle(
                              fontSize: 26,
                              fontWeight: FontWeight.w800,
                              color: colorScheme.onSurface,
                              letterSpacing: 2,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Password Manager',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w300,
                              color: colorScheme.primary.withAlpha(200),
                              letterSpacing: 3,
                            ),
                          ),

                          const SizedBox(height: 10),

                          // Tagline pill
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 16, vertical: 6),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                color: colorScheme.primary.withAlpha(50),
                              ),
                            ),
                            child: Text(
                              'Your secrets. Your control.',
                              style: TextStyle(
                                fontSize: 11,
                                color: Colors.grey[500],
                                letterSpacing: 1.2,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),

            // ── Bottom form section ──
            Container(
              constraints: BoxConstraints(
                minHeight: screenHeight - heroHeight,
              ),
              color: const Color(0xFF161620),
              padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 32),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 400),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Subtitle
                      Text(
                        'Unlock your vault',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w600,
                          color: colorScheme.onSurface,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Enter your master password to continue',
                        style: TextStyle(
                          fontSize: 13,
                          color: Colors.grey[600],
                        ),
                      ),
                      const SizedBox(height: 28),

                      _buildFormControls(context),

                      const SizedBox(height: 28),

                      // Version
                      Text(
                        'v$APP_VERSION',
                        style: TextStyle(
                          color: Colors.grey[700],
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
        ),
      ),
    );
  }

  /// Builds the left branding panel for desktop (with animated particles).
  Widget _buildBrandingPanel(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return AnimatedBuilder(
      animation: _particleController,
      builder: (context, child) {
        return Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                const Color(0xFF0D1030),
                Color.lerp(const Color(0xFF1A1A4E), colorScheme.primary, 0.15)!,
                const Color(0xFF0A0E2A),
              ],
              stops: const [0.0, 0.5, 1.0],
            ),
          ),
          child: Stack(
            children: [
              // Animated floating particles
              CustomPaint(
                size: Size.infinite,
                painter: _ParticlePainter(
                  progress: _particleController.value,
                  color: colorScheme.primary,
                ),
              ),

              // Decorative circles
              Positioned(
                top: -60,
                left: -60,
                child: Container(
                  width: 200,
                  height: 200,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: colorScheme.primary.withAlpha(15),
                  ),
                ),
              ),
              Positioned(
                bottom: -40,
                right: -40,
                child: Container(
                  width: 160,
                  height: 160,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: colorScheme.primary.withAlpha(10),
                  ),
                ),
              ),

              // Main content
              Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Pulsing shield icon
                    AnimatedBuilder(
                      animation: _shieldPulse,
                      builder: (context, child) {
                        return Container(
                          padding: const EdgeInsets.all(28),
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: colorScheme.primary.withAlpha(20),
                            border: Border.all(
                              color: colorScheme.primary
                                  .withAlpha((80 * _shieldPulse.value).round()),
                              width: 2,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: colorScheme.primary
                                    .withAlpha((60 * _shieldPulse.value).round()),
                                blurRadius: 40 * _shieldPulse.value,
                                spreadRadius: 8 * _shieldPulse.value,
                              ),
                            ],
                          ),
                          child: Icon(
                            Icons.shield_outlined,
                            size: 80,
                            color: colorScheme.primary
                                .withAlpha((200 + 55 * _shieldPulse.value).round()),
                          ),
                        );
                      },
                    ),

                    const SizedBox(height: 32),

                    // App title
                    Text(
                      'Paranoid',
                      style: TextStyle(
                        fontSize: 36,
                        fontWeight: FontWeight.w800,
                        color: colorScheme.onSurface,
                        letterSpacing: 2,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Password Manager',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w300,
                        color: colorScheme.primary.withAlpha(200),
                        letterSpacing: 4,
                      ),
                    ),

                    const SizedBox(height: 24),

                    // Tagline
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 20, vertical: 8),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: colorScheme.primary.withAlpha(60),
                        ),
                      ),
                      child: Text(
                        'Your secrets. Your control.',
                        style: TextStyle(
                          fontSize: 13,
                          color: Colors.grey[500],
                          letterSpacing: 1.5,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    // Desktop: split-panel layout
    if (IS_DESKTOP) {
      return Scaffold(
        body: Row(
          children: [
            // Left branding panel
            Expanded(
              flex: 5,
              child: _buildBrandingPanel(context),
            ),
            // Subtle vertical divider
            Container(
              width: 1,
              color: Theme.of(context).colorScheme.primary.withAlpha(40),
            ),
            // Right form panel
            Expanded(
              flex: 4,
              child: Container(
                color: const Color(0xFF161620),
                child: _buildDesktopFormPanel(context),
              ),
            ),
          ],
        ),
      );
    }

    // Mobile: portrait layout with top branding hero + bottom form
    return Scaffold(
      body: _buildMobileLayout(context),
    );
  }
}

/// Custom painter that draws floating particles for the branding panel.
class _ParticlePainter extends CustomPainter {
  _ParticlePainter({
    required this.progress,
    required this.color,
    this.particleCount = 40,
  });

  final double progress;
  final Color color;
  final int particleCount;

  @override
  void paint(Canvas canvas, Size size) {
    final rng = Random(42); // fixed seed for consistent positions

    for (int i = 0; i < particleCount; i++) {
      final baseX = rng.nextDouble() * size.width;
      final baseY = rng.nextDouble() * size.height;
      final speed = 0.3 + rng.nextDouble() * 0.7;
      final radius = 1.0 + rng.nextDouble() * 2.5;

      // Each particle orbits gently
      final angle = (progress * 2 * pi * speed) + (i * 0.5);
      final offsetX = cos(angle) * (10 + rng.nextDouble() * 20);
      final offsetY = sin(angle) * (10 + rng.nextDouble() * 20);

      final x = (baseX + offsetX) % size.width;
      final y = (baseY + offsetY) % size.height;

      final alpha = (80 + 80 * sin(progress * 2 * pi + i)).round().clamp(30, 180);

      final paint = Paint()
        ..color = color.withAlpha(alpha)
        ..style = PaintingStyle.fill;

      canvas.drawCircle(Offset(x, y), radius, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _ParticlePainter oldDelegate) {
    return oldDelegate.progress != progress;
  }
}
