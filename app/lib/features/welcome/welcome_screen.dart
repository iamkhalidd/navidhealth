import 'dart:math' as math;

import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/tokens.dart';
import '../../widgets/common.dart';

class _Slide {
  const _Slide(this.title, this.body, this.icon, this.cardTitle, this.cardBody);
  final String title;
  final String body;
  final IconData icon;
  final String cardTitle;
  final String cardBody;
}

const _slides = [
  _Slide(
    'See a doctor in minutes, from anywhere',
    'Video, audio or chat consults with licensed doctors, day and night.',
    Symbols.videocam_rounded,
    'Dr. Kemi is online',
    'Ready for a video visit',
  ),
  _Slide(
    'Prescriptions sent straight to your pharmacy',
    'Get refills, lab requests and doctor notes in one place, without paperwork.',
    Symbols.prescriptions_rounded,
    'Refill approved',
    'Amlodipine 5 mg · 30 days',
  ),
  _Slide(
    'Your health records, private and secure',
    'Your records are encrypted and only shared with doctors you choose.',
    Symbols.shield_lock_rounded,
    'Records shared',
    'With Dr. Bello only',
  ),
];

class WelcomeScreen extends StatefulWidget {
  const WelcomeScreen({super.key});

  @override
  State<WelcomeScreen> createState() => _WelcomeScreenState();
}

class _WelcomeScreenState extends State<WelcomeScreen> {
  final _pages = PageController();
  int _index = 0;

  bool get _isLast => _index == _slides.length - 1;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  void _next() {
    if (_isLast) {
      context.go('/sign-in');
    } else {
      _pages.nextPage(
        duration: const Duration(milliseconds: 320),
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: NavidColors.forest,
      body: LayoutBuilder(
        builder: (context, box) {
          // The photo takes the top ~60% and fades into the forest page.
          final photo = math.min(box.maxHeight * 0.59, box.maxWidth * 1.3);
          return Stack(
            children: [
              const Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        NavidColors.forest,
                        NavidColors.forest,
                        Color(0xFF08170F),
                      ],
                      stops: [0, 0.6, 1],
                    ),
                  ),
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                height: photo,
                child: Image.asset(
                  'assets/images/welcome.jpg',
                  fit: BoxFit.cover,
                  alignment: const Alignment(-0.4, -0.2),
                  semanticLabel:
                      'A woman at home smiling at her phone during a video '
                      'consult with a doctor',
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                height: photo * 0.32,
                child: const IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Color(0xB308170F), Color(0x0008170F)],
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                top: photo * 0.52,
                height: photo * 0.49,
                child: const IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Color(0x00123222),
                          Color(0xD9123222),
                          NavidColors.forest,
                        ],
                        stops: [0, 0.55, 1],
                      ),
                    ),
                  ),
                ),
              ),
              SafeArea(
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 520),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(24, 12, 24, 0),
                          child: Row(
                            children: [
                              const NavidMark(size: 34),
                              const SizedBox(width: 10),
                              Text(
                                'Navid',
                                style: display(
                                  22,
                                  FontWeight.w600,
                                  color: Colors.white,
                                ),
                              ),
                              const Spacer(),
                              if (!_isLast)
                                TextButton(
                                  onPressed: () => context.go('/sign-in'),
                                  style: TextButton.styleFrom(
                                    minimumSize: const Size(44, 44),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 16,
                                    ),
                                    backgroundColor: Colors.white.withValues(
                                      alpha: 0.1,
                                    ),
                                    foregroundColor: const Color(0xFFE4F7C8),
                                    textStyle: jakarta(14, FontWeight.w700),
                                    shape: const StadiumBorder(),
                                  ),
                                  child: const Text('Skip'),
                                ),
                            ],
                          ),
                        ),
                        const Spacer(),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 24),
                          child: Semantics(
                            label: 'Page ${_index + 1} of ${_slides.length}',
                            child: Row(
                              children: [
                                for (var i = 0; i < _slides.length; i++)
                                  AnimatedContainer(
                                    duration: const Duration(milliseconds: 220),
                                    margin: const EdgeInsets.only(right: 6),
                                    width: i == _index ? 32 : 12,
                                    height: 6,
                                    decoration: BoxDecoration(
                                      color: i == _index
                                          ? NavidColors.lime
                                          : Colors.white.withValues(
                                              alpha: 0.28,
                                            ),
                                      borderRadius: BorderRadius.circular(3),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),
                        SizedBox(
                          height: 190,
                          child: PageView.builder(
                            controller: _pages,
                            itemCount: _slides.length,
                            onPageChanged: (i) => setState(() => _index = i),
                            itemBuilder: (context, i) =>
                                _SlideText(slide: _slides[i]),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(24, 8, 24, 6),
                          child: FilledButton(
                            onPressed: _next,
                            style: FilledButton.styleFrom(
                              minimumSize: const Size.fromHeight(58),
                              backgroundColor: NavidColors.lime,
                              foregroundColor: NavidColors.night,
                              textStyle: jakarta(16, FontWeight.w800),
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(_isLast ? 'Get started' : 'Next'),
                                const SizedBox(width: 8),
                                const Icon(
                                  Symbols.arrow_forward_rounded,
                                  size: 22,
                                ),
                              ],
                            ),
                          ),
                        ),
                        TextButton(
                          onPressed: () => showDemoNote(
                            context,
                            'Doctors use the Navid for Doctors app. It is built next.',
                          ),
                          style: TextButton.styleFrom(
                            minimumSize: const Size.fromHeight(48),
                            foregroundColor: const Color(0xFFD4EDAF),
                            textStyle: jakarta(14, FontWeight.w700),
                          ),
                          child: const Text("I'm a doctor or clinician"),
                        ),
                        const SizedBox(height: 12),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _SlideText extends StatelessWidget {
  const _SlideText({required this.slide});
  final _Slide slide;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            slide.title,
            style: display(
              34,
              FontWeight.w600,
              color: Colors.white,
              height: 1.08,
            ),
          ),
          const SizedBox(height: 14),
          Text(
            slide.body,
            style: jakarta(
              15,
              FontWeight.w400,
              color: const Color(0xFFCFE7B5),
              height: 1.55,
            ),
          ),
        ],
      ),
    );
  }
}
