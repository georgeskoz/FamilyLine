import 'package:flutter/material.dart';

import '../../core/router.dart';
import '../../core/theme.dart';
import '../../l10n/l10n.dart';

const _peach = Color(0xFFF6E3DA);
const _blue = Color(0xFFDFE8F3);
const _sampleCode = 'K7M4TR';

/// The picture at the top of one screen of the welcome tour.
///
/// Drawn on a 390 by 470 board that is scaled to fit. The coral line leaves
/// each picture at the height where it enters the next, so it runs through the
/// whole tour as you swipe.
class TourPicture extends StatelessWidget {
  const TourPicture(this.page, {super.key});

  final int page;

  static const _grounds = [
    AppColors.primary, _peach, AppColors.primary, _blue, _peach, _blue, AppColors.primary, //
  ];

  /// Reads every photo ahead, so that none pops in after a swipe.
  static void loadPhotos(BuildContext context) {
    for (final name in const [
      'rose', 'marcus', 'emma', 'theo', 'henry', 'lina', 'clara', //
      'grandma', 'selfie', 'cookies', 'cake', 'puppy', 'dinner',
    ]) {
      precacheImage(_file(name), context);
    }
  }

  static bool isDark(int page) => _grounds[page] == AppColors.primary;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: _grounds[page],
      child: FittedBox(
        child: SizedBox(
          width: 390,
          height: 470,
          // The words here are part of the picture, so they scale with it.
          child: MediaQuery.withNoTextScaling(
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned.fill(child: CustomPaint(painter: _LinePainter(page))),
                ...switch (page) {
                  0 => _welcome(),
                  1 => _code(),
                  2 => _calls(),
                  3 => _messages(),
                  4 => _moments(),
                  5 => _doorbell(),
                  _ => _privacy(),
                },
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _welcome() => [
        const Positioned(
          left: 167,
          top: 84,
          child: FamilyLineLogo(size: 56, showText: false, onDark: true),
        ),
        _face('rose', 195, 215, 128),
        _face('marcus', 74, 385, 92),
        _face('emma', 195, 385, 92),
        _face('theo', 316, 385, 92),
      ];

  List<Widget> _code() => [
        _card(
          const Rect.fromLTWH(36, 108, 318, 149),
          Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _heavy(l10n.tourSampleFamily, 20),
              const SizedBox(height: 10),
              _text(l10n.familyCode, 15, color: const Color(0xFF5B6472)),
              _heavy(_sampleCode, 38, spacing: 7),
            ],
          ),
          align: Alignment.center,
        ),
        for (final (name, x) in const [('henry', 84.0), ('lina', 195.0), ('clara', 306.0)]) ...[
          _face(name, x, 385, 84),
          Positioned(
            left: x + 16,
            top: 401,
            child: Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: AppColors.voiceCallText,
                shape: BoxShape.circle,
                border: Border.all(color: _peach, width: 3),
              ),
              child: const Icon(Icons.check, size: 18, color: Colors.white),
            ),
          ),
        ],
      ];

  List<Widget> _calls() => [
        _photo('grandma', const Rect.fromLTWH(75, 96, 240, 350), radius: 28, border: 5),
        _photo('selfie', const Rect.fromLTWH(268, 120, 82, 110), radius: 14),
        const Positioned(
          left: 97,
          top: 366,
          width: 196,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _CallDot(Icons.mic, Color(0xB8111827)),
              _CallDot(Icons.videocam, Colors.white, iconColor: AppColors.primary),
              _CallDot(Icons.call_end, Color(0xFFDC2626)),
            ],
          ),
        ),
      ];

  List<Widget> _messages() => [
        _face('rose', 46, 144, 48, border: 3),
        _bubble(l10n.tourSampleMessage, left: 80, top: 104),
        _photo('cookies', const Rect.fromLTWH(80, 188, 176, 140), radius: 16, border: 7),
        _bubble(l10n.tourSampleReply, right: 24, top: 342),
        const Positioned(
          left: 80,
          top: 404,
          child: _Bubble(
            child: FittedBox(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.play_arrow, color: AppColors.primary),
                  SizedBox(width: 8),
                  CustomPaint(size: Size(112, 24), painter: _VoicePainter()),
                  SizedBox(width: 10),
                  Text('0:12', style: TextStyle(fontSize: 15)),
                ],
              ),
            ),
          ),
        ),
      ];

  List<Widget> _moments() => [
        _card(
          const Rect.fromLTWH(30, 100, 330, 176),
          color: AppColors.announcementFill,
          border: Border.all(color: AppColors.announcementBorder, width: 2),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _heavy(l10n.tourSampleNews, 22),
                const SizedBox(height: 4),
                _text(l10n.tourSampleNewsDetails, 16, color: const Color(0xFF4B5563)),
                const SizedBox(height: 14),
                _text(l10n.areYouComing, 16, weight: FontWeight.w600),
                const SizedBox(height: 9),
                Row(
                  children: [
                    _Answer(l10n.yes, chosen: true),
                    _Answer(l10n.no),
                    _Answer(l10n.maybe),
                  ],
                ),
              ],
            ),
          ),
        ),
        _photo('cake', const Rect.fromLTWH(30, 300, 160, 146)),
        _photo('puppy', const Rect.fromLTWH(200, 300, 160, 146)),
      ];

  List<Widget> _doorbell() => [
        _badge(Icons.notifications, const Rect.fromLTWH(127, 154, 136, 136), 72, 6),
        _card(
          const Rect.fromLTWH(36, 362, 318, 80),
          Row(
            children: [
              const SizedBox(width: 16),
              CircleAvatar(radius: 26, backgroundImage: _file('theo')),
              const SizedBox(width: 14),
              Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _heavy(l10n.tourSamplePerson, 18),
                  _text(l10n.tourSampleAtTheDoor, 16, color: const Color(0xFF4B5563)),
                ],
              ),
            ],
          ),
        ),
      ];

  List<Widget> _privacy() => [
        _photo('dinner', const Rect.fromLTWH(35, 96, 320, 280), radius: 24, border: 5),
        _face('henry', 87, 376, 72),
        _face('clara', 141, 376, 72),
        _face('lina', 249, 376, 72),
        _face('marcus', 303, 376, 72),
        _badge(Icons.lock, const Rect.fromLTWH(155, 336, 80, 80), 36, 4),
      ];
}

Widget _heavy(String text, double size, {double spacing = 0}) => Builder(
      builder: (context) => Text(
        text,
        style: Theme.of(context)
            .textTheme
            .headlineMedium
            ?.copyWith(fontSize: size, letterSpacing: spacing),
      ),
    );

AssetImage _file(String name) => AssetImage('assets/images/onboarding/$name.jpg');

Widget _text(
  String text,
  double size, {
  FontWeight? weight,
  Color color = AppColors.primary,
}) =>
    Text(text, style: TextStyle(fontSize: size, fontWeight: weight, color: color));

Widget _face(String name, double x, double y, double size, {double border = 4}) => _photo(
      name,
      Rect.fromCircle(center: Offset(x, y), radius: size / 2),
      radius: size / 2,
      border: border,
    );

Widget _photo(String name, Rect at, {double radius = 12, double border = 4}) => Positioned.fromRect(
      rect: at,
      child: Container(
        padding: EdgeInsets.all(border),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(radius),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(radius - border),
          child: Image(image: _file(name), fit: BoxFit.cover),
        ),
      ),
    );

const _shadow = [
  BoxShadow(color: Color(0x241E3A5F), blurRadius: 20, offset: Offset(0, 6)),
];

Widget _card(
  Rect at,
  Widget child, {
  Color color = Colors.white,
  Border? border,
  Alignment align = Alignment.centerLeft,
}) =>
    Positioned.fromRect(
      rect: at,
      child: Container(
        decoration: BoxDecoration(
          color: color,
          border: border,
          borderRadius: BorderRadius.circular(12),
          boxShadow: _shadow,
        ),
        // Shrinks words that are too long for the card, such as in another font.
        child: FittedBox(fit: BoxFit.scaleDown, alignment: align, child: child),
      ),
    );

Widget _badge(IconData icon, Rect at, double iconSize, double border) => Positioned.fromRect(
      rect: at,
      child: Container(
        decoration: BoxDecoration(
          color: AppColors.accent,
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white, width: border),
        ),
        child: Icon(icon, size: iconSize, color: Colors.white),
      ),
    );

Widget _bubble(String text, {double? left, double? right, required double top}) => Positioned(
      left: left,
      right: right,
      top: top,
      child: _Bubble(
        mine: right != null,
        child: Text(
          text,
          style: TextStyle(
            fontSize: 17,
            height: 24 / 17,
            color: right != null ? Colors.white : AppColors.primary,
          ),
        ),
      ),
    );

class _Bubble extends StatelessWidget {
  const _Bubble({required this.child, this.mine = false});

  final Widget child;
  final bool mine;

  @override
  Widget build(BuildContext context) {
    const round = Radius.circular(16);
    const corner = Radius.circular(4);
    return Container(
      constraints: const BoxConstraints(maxWidth: 236),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: mine ? AppColors.primary : Colors.white,
        borderRadius: BorderRadius.only(
          topLeft: round,
          topRight: round,
          bottomLeft: mine ? round : corner,
          bottomRight: mine ? corner : round,
        ),
        boxShadow: _shadow,
      ),
      child: child,
    );
  }
}

class _CallDot extends StatelessWidget {
  const _CallDot(this.icon, this.color, {this.iconColor = Colors.white});

  final IconData icon;
  final Color color;
  final Color iconColor;

  @override
  Widget build(BuildContext context) => CircleAvatar(
      radius: 26, backgroundColor: color, child: Icon(icon, size: 28, color: iconColor));
}

class _Answer extends StatelessWidget {
  const _Answer(this.label, {this.chosen = false});

  final String label;
  final bool chosen;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(right: 8),
      padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 8),
      decoration: BoxDecoration(
        color: chosen ? AppColors.primary : Colors.white,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.primary),
      ),
      child: _text(
        label,
        16,
        weight: FontWeight.w600,
        color: chosen ? Colors.white : AppColors.primary,
      ),
    );
  }
}

class _VoicePainter extends CustomPainter {
  const _VoicePainter();

  static const _heights = [6, 12, 20, 14, 8, 16, 24, 18, 10, 14, 20, 12, 6, 10, 16, 8];

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = AppColors.primary
      ..strokeWidth = 3.5
      ..strokeCap = StrokeCap.round;
    for (final (i, height) in _heights.indexed) {
      final half = (height - 3.5) / 2;
      final x = i * 7 + 2.0;
      canvas.drawLine(
        Offset(x, size.height / 2 - half),
        Offset(x, size.height / 2 + half),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_VoicePainter oldDelegate) => false;
}

class _LinePainter extends CustomPainter {
  const _LinePainter(this.page);

  final int page;

  /// Where the line crosses the edges, and how far it runs past them so that it
  /// reaches the sides of a tablet.
  static const _y = 262.0;
  static const _past = 2000.0;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path();
    if (page > 0) {
      path
        ..moveTo(-_past, _y)
        ..lineTo(0, _y);
    }
    switch (page) {
      case 0:
        path
          ..moveTo(195, 250)
          ..lineTo(195, 372)
          ..moveTo(195, 305)
          ..cubicTo(195, 335, 74, 318, 74, 372)
          ..moveTo(195, 305)
          ..cubicTo(195, 335, 316, 318, 316, 372)
          ..cubicTo(352, 366, 352, _y, 390, _y);
      case 1:
        path
          ..cubicTo(20, _y, 18, 200, 40, 200)
          ..moveTo(195, 250)
          ..lineTo(195, 372)
          ..moveTo(195, 322)
          ..cubicTo(195, 345, 84, 334, 84, 372)
          ..moveTo(195, 322)
          ..cubicTo(195, 345, 306, 334, 306, 372)
          ..cubicTo(340, 372, 350, _y, 390, _y);
      case 5:
        path
          ..cubicTo(50, _y, 40, 222, 90, 222)
          ..lineTo(300, 222)
          ..cubicTo(350, 222, 340, _y, 390, _y);
      case 6:
        path.cubicTo(24, _y, 28, 236, 40, 236);
      default:
        path.lineTo(390, _y);
    }
    if (page < 6) path.lineTo(390 + _past, _y);

    final paint = Paint()
      ..color = AppColors.accent
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(path, paint);

    if (page == 5) {
      paint.strokeWidth = 3;
      for (final (radius, strength) in const [(92.0, 0.6), (116.0, 0.35)]) {
        paint.color = AppColors.accent.withValues(alpha: strength);
        canvas.drawCircle(const Offset(195, 222), radius, paint);
      }
    }
  }

  @override
  bool shouldRepaint(_LinePainter oldDelegate) => oldDelegate.page != page;
}
