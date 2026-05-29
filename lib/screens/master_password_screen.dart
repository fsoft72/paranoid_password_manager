import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../config/app_colors.dart';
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

class _MasterPasswordScreenState extends State<MasterPasswordScreen> with TickerProviderStateMixin {
  final RxString _password = ''.obs;
  final FocusNode _passwordFocus = FocusNode();

  /// Reactive lock message shown under the unlock button.
  final RxString _lockMessage = ''.obs;

  /// Ticks every second to update [_lockMessage] while the account is locked.
  Timer? _lockCountdownTimer;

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

    // ISSUE-15: start the per-second tick that updates the lockout countdown.
    _lockCountdownTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      if (appStore.isLoginLocked) {
        final rem = appStore.loginLockRemaining;
        _lockMessage.value = 'Too many failed attempts — try again in ${rem.inSeconds}s';
      } else {
        _lockMessage.value = '';
      }
    });
  }

  @override
  void dispose() {
    _lockCountdownTimer?.cancel();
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
                .then((value) async {
              if (value) {
                await appStore.getMasterPassword();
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
    // ISSUE-15: enforce rate-limiting lockout before allowing a new attempt.
    if (appStore.isLoginLocked) {
      final rem = appStore.loginLockRemaining;
      _lockMessage.value = 'Too many failed attempts — try again in ${rem.inSeconds}s';
      return;
    }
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
              prefixIcon: Icon(Icons.lock_outline, color: colorScheme.primary),
              filled: true,
              fillColor: AppColors.INPUT_FILL,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: BorderSide.none,
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: BorderSide(color: colorScheme.primary, width: 2),
              ),
              contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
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
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                ),
              ],
            ),
          ),
        ),

        // Biometric
        _biometricButton(),

        // ISSUE-15: lockout countdown message
        Obx(() {
          if (_lockMessage.value.isEmpty) return const SizedBox.shrink();
          return Padding(
            padding: const EdgeInsets.only(top: 16),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: Colors.red.withAlpha(25),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: Colors.red.withAlpha(80)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.timer_outlined, color: Colors.red, size: 18),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _lockMessage.value,
                      style: const TextStyle(color: Colors.red, fontSize: 13),
                    ),
                  ),
                ],
              ),
            ),
          );
        }),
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
    final topPadding = MediaQuery.of(context).padding.top;

    return FadeTransition(
      opacity: _fadeIn,
      child: SingleChildScrollView(
        child: Column(
          children: [
            // ── Top branding hero with gradient + particles ──
            AnimatedBuilder(
              animation: _particleController,
              builder: (context, child) {
                return Container(
                  width: double.infinity,
                  padding: EdgeInsets.only(
                    top: topPadding + 24,
                    bottom: 24,
                  ),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        AppColors.NAVY_DARK,
                        Color.lerp(AppColors.NAVY_BLUE, colorScheme.primary, 0.15)!,
                        AppColors.DEEP_DARK,
                      ],
                      stops: const [0.0, 0.6, 1.0],
                    ),
                  ),
                  child: Stack(
                    children: [
                      // Particles behind content
                      Positioned.fill(
                        child: CustomPaint(
                          painter: _ParticlePainter(
                            progress: _particleController.value,
                            color: colorScheme.primary,
                            particleCount: 25,
                          ),
                        ),
                      ),
                      // Branding content
                      Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            // Pulsing shield icon
                            AnimatedBuilder(
                              animation: _shieldPulse,
                              builder: (context, child) {
                                return Container(
                                  padding: const EdgeInsets.all(16),
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: colorScheme.primary.withAlpha(20),
                                    border: Border.all(
                                      color: colorScheme.primary.withAlpha((80 * _shieldPulse.value).round()),
                                      width: 2,
                                    ),
                                    boxShadow: [
                                      BoxShadow(
                                        color: colorScheme.primary.withAlpha((50 * _shieldPulse.value).round()),
                                        blurRadius: 30 * _shieldPulse.value,
                                        spreadRadius: 6 * _shieldPulse.value,
                                      ),
                                    ],
                                  ),
                                  child: Icon(
                                    Icons.shield_outlined,
                                    size: 44,
                                    color: colorScheme.primary.withAlpha((200 + 55 * _shieldPulse.value).round()),
                                  ),
                                );
                              },
                            ),

                            const SizedBox(height: 12),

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
                                fontSize: 14,
                                fontWeight: FontWeight.w300,
                                color: colorScheme.primary.withAlpha(200),
                                letterSpacing: 3,
                              ),
                            ),

                            const SizedBox(height: 10),

                            // Tagline pill
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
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
                    ],
                  ),
                );
              },
            ),

            // ── Bottom form section ──
            Container(
              color: AppColors.DEEP_DARK,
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
                AppColors.NAVY_DARK,
                Color.lerp(AppColors.NAVY_BLUE, colorScheme.primary, 0.15)!,
                AppColors.NAVY_DEEP,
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
                              color: colorScheme.primary.withAlpha((80 * _shieldPulse.value).round()),
                              width: 2,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: colorScheme.primary.withAlpha((60 * _shieldPulse.value).round()),
                                blurRadius: 40 * _shieldPulse.value,
                                spreadRadius: 8 * _shieldPulse.value,
                              ),
                            ],
                          ),
                          child: Icon(
                            Icons.shield_outlined,
                            size: 80,
                            color: colorScheme.primary.withAlpha((200 + 55 * _shieldPulse.value).round()),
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
                      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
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
                color: AppColors.DEEP_DARK,
                child: _buildDesktopFormPanel(context),
              ),
            ),
          ],
        ),
      );
    }

    // Mobile: portrait layout with top branding hero + bottom form
    return Scaffold(
      backgroundColor: AppColors.DEEP_DARK,
      body: _buildMobileLayout(context),
    );
  }
}

/// Size-independent, per-particle constants for [_ParticlePainter].
///
/// [fx]/[fy] are base positions as fractions of the canvas (0..1); the rest
/// describe the gentle orbit. All values come from a fixed-seed RNG, so they
/// are computed once and reused for every frame.
class _Particle {
  const _Particle({
    required this.fx,
    required this.fy,
    required this.speed,
    required this.radius,
    required this.orbitX,
    required this.orbitY,
    required this.phase,
  });

  final double fx;
  final double fy;
  final double speed;
  final double radius;
  final double orbitX;
  final double orbitY;
  final double phase;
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

  /// Per-count cache of precomputed particle constants. The RNG uses a fixed
  /// seed, so the same [particleCount] always yields the same layout — generate
  /// it once instead of reseeding and re-rolling on every repaint.
  static final Map<int, List<_Particle>> _cache = {};

  static List<_Particle> _particlesFor(int count) {
    return _cache.putIfAbsent(count, () {
      final rng = Random(42); // fixed seed for consistent positions
      return List<_Particle>.generate(count, (i) {
        // NB: keep this draw order identical to preserve the original layout.
        final fx = rng.nextDouble();
        final fy = rng.nextDouble();
        final speed = 0.3 + rng.nextDouble() * 0.7;
        final radius = 1.0 + rng.nextDouble() * 2.5;
        final orbitX = 10 + rng.nextDouble() * 20;
        final orbitY = 10 + rng.nextDouble() * 20;
        return _Particle(
          fx: fx,
          fy: fy,
          speed: speed,
          radius: radius,
          orbitX: orbitX,
          orbitY: orbitY,
          phase: i * 0.5,
        );
      });
    });
  }

  @override
  void paint(Canvas canvas, Size size) {
    final particles = _particlesFor(particleCount);
    final paint = Paint()..style = PaintingStyle.fill;

    for (int i = 0; i < particles.length; i++) {
      final p = particles[i];

      // Each particle orbits gently around its (fraction-of-canvas) base.
      final angle = (progress * 2 * pi * p.speed) + p.phase;
      final x = (p.fx * size.width + cos(angle) * p.orbitX) % size.width;
      final y = (p.fy * size.height + sin(angle) * p.orbitY) % size.height;

      final alpha = (80 + 80 * sin(progress * 2 * pi + i)).round().clamp(30, 180);

      paint.color = color.withAlpha(alpha);
      canvas.drawCircle(Offset(x, y), p.radius, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _ParticlePainter oldDelegate) {
    return oldDelegate.progress != progress;
  }
}
