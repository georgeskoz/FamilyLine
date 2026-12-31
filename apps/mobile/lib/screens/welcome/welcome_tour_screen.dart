import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme.dart';
import '../../l10n/l10n.dart';
import '../../services/auth_service.dart';
import '../../services/welcome_tour.dart';
import '../../widgets/language_choice.dart';
import 'welcome_tour_pictures.dart';

/// Seven screens on what FamilyLine does. New people see them once before
/// signing in, and Settings opens them again.
class WelcomeTourScreen extends ConsumerStatefulWidget {
  const WelcomeTourScreen({super.key});

  @override
  ConsumerState<WelcomeTourScreen> createState() => _WelcomeTourScreenState();
}

class _WelcomeTourScreenState extends ConsumerState<WelcomeTourScreen> {
  final _pages = PageController();
  int _page = 0;

  static const _last = 6;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    TourPicture.loadPhotos(context);
  }

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  void _show(int page) {
    if (MediaQuery.disableAnimationsOf(context) || (page - _page).abs() > 1) {
      _pages.jumpToPage(page);
    } else {
      _pages.animateToPage(
        page,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeInOut,
      );
    }
  }

  void _leave({bool signUp = false}) {
    final router = GoRouter.of(context);
    ref.read(welcomeTourProvider.notifier).finish();
    router.go('/login');
    if (signUp) router.push('/signup');
  }

  @override
  Widget build(BuildContext context) {
    final signedIn = ref.watch(authStateProvider).valueOrNull != null;
    final texts = [
      (l10n.tourWelcomeTitle, l10n.tourWelcomeText),
      (l10n.tourCodeTitle, l10n.tourCodeText),
      (l10n.tourCallsTitle, l10n.tourCallsText(l10n.callEveryone)),
      (l10n.tourMessagesTitle, l10n.tourMessagesText),
      (l10n.tourMomentsTitle, l10n.tourMomentsText),
      (l10n.tourDoorbellTitle, l10n.tourDoorbellText(l10n.ringDoorbell)),
      (l10n.tourPrivacyTitle, l10n.tourPrivacyText),
    ];
    final screen = MediaQuery.sizeOf(context);
    final wordsHeight = MediaQuery.textScalerOf(context).scale(350);
    final pictureHeight = max(
      screen.height * 0.25,
      min(screen.height * 0.557, screen.height - wordsHeight),
    );
    final onDark = TourPicture.isDark(_page);

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: onDark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
      child: PopScope(
        canPop: _page == 0,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _show(_page - 1);
        },
        child: Scaffold(
          backgroundColor: AppColors.background,
          body: Stack(
            children: [
              Column(
                children: [
                  Expanded(
                    child: PageView.builder(
                      controller: _pages,
                      onPageChanged: (page) => setState(() => _page = page),
                      itemCount: texts.length,
                      itemBuilder: (_, page) => Column(
                        children: [
                          SizedBox(
                            height: pictureHeight,
                            width: double.infinity,
                            child: ExcludeSemantics(child: TourPicture(page)),
                          ),
                          Expanded(
                            child: _Words(
                              title: texts[page].$1,
                              text: texts[page].$2,
                              // People who can't read this find their language here.
                              below: page == 0 && !signedIn ? const LanguageChoice() : null,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  _Dots(page: _page, count: texts.length),
                  SafeArea(
                    top: false,
                    minimum: const EdgeInsets.only(bottom: 16),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 480),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: _buttons(signedIn),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              SafeArea(
                bottom: false,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Row(
                    children: [
                      if (_page > 0)
                        _TopButton(
                          label: l10n.back,
                          onDark: onDark,
                          onPressed: () => _show(_page - 1),
                        ),
                      const Spacer(),
                      if (signedIn)
                        _TopButton(
                          label: l10n.close,
                          onDark: onDark,
                          onPressed: () => context.pop(),
                        )
                      else if (_page < _last)
                        _TopButton(
                          label: l10n.skip,
                          onDark: onDark,
                          onPressed: () => _show(_last),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _buttons(bool signedIn) {
    if (_page < _last) {
      return [
        ElevatedButton(
          onPressed: () => _show(_page + 1),
          child: Text(_page == 0 ? l10n.seeHowItWorks : l10n.next),
        ),
      ];
    }
    if (signedIn) {
      return [
        ElevatedButton(onPressed: () => context.pop(), child: Text(l10n.done)),
      ];
    }
    return [
      ElevatedButton(
        onPressed: () => _leave(signUp: true),
        child: Text(l10n.createAnAccount),
      ),
      const SizedBox(height: 8),
      TextButton(
        style: TextButton.styleFrom(minimumSize: const Size(double.infinity, 48)),
        onPressed: _leave,
        child: Text(
          l10n.iAlreadyHaveAnAccount,
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
        ),
      ),
    ];
  }
}

class _Words extends StatelessWidget {
  const _Words({required this.title, required this.text, this.below});

  final String title;
  final String text;
  final Widget? below;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 24, 24, 8),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Column(
            children: [
              Semantics(
                header: true,
                child: _Title(title),
              ),
              const SizedBox(height: 10),
              Text(
                text,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 18, height: 26 / 18, color: Color(0xFF4B5563)),
              ),
              if (below != null) ...[const SizedBox(height: 16), below!],
            ],
          ),
        ),
      ),
    );
  }
}

/// Breaks the title into lines of about the same length, so that no word is
/// left alone on the last one.
class _Title extends StatefulWidget {
  const _Title(this.title);

  final String title;

  @override
  State<_Title> createState() => _TitleState();
}

class _TitleState extends State<_Title> {
  @override
  void initState() {
    super.initState();
    PaintingBinding.instance.systemFonts.addListener(_measureAgain);
  }

  @override
  void dispose() {
    PaintingBinding.instance.systemFonts.removeListener(_measureAgain);
    super.dispose();
  }

  /// The app's font loads just after the first screen is drawn.
  void _measureAgain() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final style =
        DefaultTextStyle.of(context).style.merge(Theme.of(context).textTheme.headlineMedium);
    return LayoutBuilder(
      builder: (context, box) {
        final painter = TextPainter(
          text: TextSpan(text: widget.title, style: style),
          textDirection: TextDirection.ltr,
          textScaler: MediaQuery.textScalerOf(context),
        )..layout(maxWidth: box.maxWidth);
        final height = painter.height;
        var width = box.maxWidth;
        while (width > 100) {
          painter.layout(maxWidth: width - 8);
          if (painter.height > height || painter.minIntrinsicWidth > width - 8) break;
          width -= 8;
        }
        painter.dispose();
        return SizedBox(
          width: width,
          child: Text(widget.title, textAlign: TextAlign.center, style: style),
        );
      },
    );
  }
}

class _Dots extends StatelessWidget {
  const _Dots({required this.page, required this.count});

  final int page;
  final int count;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: l10n.tourScreenOf(page + 1, count),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          for (var i = 0; i < count; i++)
            AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              margin: const EdgeInsets.symmetric(horizontal: 4),
              width: i == page ? 24 : 8,
              height: 8,
              decoration: BoxDecoration(
                color: i == page ? AppColors.accent : const Color(0xFFC5CBD3),
                borderRadius: BorderRadius.circular(4),
              ),
            ),
        ],
      ),
    );
  }
}

class _TopButton extends StatelessWidget {
  const _TopButton({required this.label, required this.onDark, required this.onPressed});

  final String label;
  final bool onDark;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return TextButton(
      style: TextButton.styleFrom(
        foregroundColor: onDark ? Colors.white : AppColors.primary,
        minimumSize: const Size(48, 48),
        textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
      ),
      onPressed: onPressed,
      child: Text(label),
    );
  }
}
