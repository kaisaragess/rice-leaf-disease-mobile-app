import 'package:flutter/material.dart';

class WelcomeScreen extends StatelessWidget {
  final VoidCallback onGetStarted;
  final String brandName;
  final String headline;
  final String subtitle;
  final String buttonLabel;

  const WelcomeScreen({
    super.key,
    required this.onGetStarted,
    this.brandName = 'RiceLeaf AI',
    this.headline = 'Klasifikasi Cerdas\nPenyakit Daun Padi',
    this.subtitle =
        'Identifikasi Bacterial leaf blight, Brown spot, dan Leaf smut secara cerdas dengan Pipeline P1 & Ensemble Voting.',
    this.buttonLabel = 'Mulai Analisis',
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFEAF6FF),
      body: Stack(
        fit: StackFit.expand,
        children: [
          // 1. Full-bleed custom rice paddy & farmer scanning wallpaper
          Positioned.fill(
            child: Image.asset(
              'assets/images/welcome_bg.png',
              fit: BoxFit.cover,
              alignment: Alignment.bottomCenter,
              errorBuilder: (_, _, _) => Container(
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      Color(0xFFF0F9FF),
                      Color(0xFFB5E3FF),
                      Color(0xFF2D7D50),
                      Color(0xFF8C4F35),
                    ],
                    stops: [0.0, 0.42, 0.78, 1.0],
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                  ),
                ),
              ),
            ),
          ),

          // 2. Subtle top gradient veil so headline & subtitle stay crystal clear
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: MediaQuery.of(context).size.height * 0.42,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      const Color(0xFFF3FAFF).withValues(alpha: 0.92),
                      const Color(0xFFEBF7FF).withValues(alpha: 0.65),
                      const Color(0xFFEBF7FF).withValues(alpha: 0.0),
                    ],
                    stops: const [0.0, 0.55, 1.0],
                  ),
                ),
              ),
            ),
          ),

          // 3. Foreground content matching AgroPulse clean editorial layout
          SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 480),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Brand logo badge + app name
                      Row(
                        children: [
                          Container(
                            width: 44,
                            height: 44,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: Colors.white,
                              boxShadow: [
                                BoxShadow(
                                  color: const Color(0xFF0F172A).withValues(alpha: 0.10),
                                  blurRadius: 12,
                                  offset: const Offset(0, 4),
                                ),
                              ],
                            ),
                            child: ClipOval(
                              child: Image.asset(
                                'assets/images/app_logo.png',
                                fit: BoxFit.cover,
                                errorBuilder: (_, _, _) => const Icon(
                                  Icons.eco_rounded,
                                  color: Color(0xFF1B6B44),
                                  size: 24,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Text(
                            brandName,
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF0F172A),
                              letterSpacing: -0.2,
                            ),
                          ),
                        ],
                      ),

                      const SizedBox(height: 28),

                      // Bold Editorial Headline
                      Text(
                        headline,
                        style: const TextStyle(
                          fontSize: 33,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF0B1220),
                          height: 1.13,
                          letterSpacing: -0.7,
                        ),
                      ),

                      const SizedBox(height: 14),

                      // Concise Subtitle
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 320),
                        child: Text(
                          subtitle,
                          style: const TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w500,
                            color: Color(0xFF334155),
                            height: 1.45,
                          ),
                        ),
                      ),

                      const Spacer(),

                      // Floating Full-Width Pill CTA Button (AgroPulse style)
                      SizedBox(
                        width: double.infinity,
                        height: 58,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(32),
                            gradient: const LinearGradient(
                              colors: [Color(0xFFFFFFFF), Color(0xFFE3FBFF)],
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.22),
                                blurRadius: 18,
                                offset: const Offset(0, 8),
                              ),
                            ],
                          ),
                          child: Material(
                            color: Colors.transparent,
                            child: InkWell(
                              onTap: onGetStarted,
                              borderRadius: BorderRadius.circular(32),
                              child: Center(
                                child: Text(
                                  buttonLabel,
                                  style: const TextStyle(
                                    fontSize: 16.5,
                                    fontWeight: FontWeight.w700,
                                    color: Color(0xFF0F172A),
                                    letterSpacing: 0.1,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
