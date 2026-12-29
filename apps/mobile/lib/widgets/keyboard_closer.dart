import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../l10n/l10n.dart';

/// Lets people close the keyboard on every screen.
///
/// The iPhone number keyboard has no Done or Return key, and in a long text
/// Return starts a new line. For those a Done bar sits on top of the keyboard.
/// Tapping an empty part of any screen closes it too.
class KeyboardCloser extends StatefulWidget {
  const KeyboardCloser({super.key, required this.child});

  final Widget child;

  @override
  State<KeyboardCloser> createState() => _KeyboardCloserState();
}

class _KeyboardCloserState extends State<KeyboardCloser> {
  static const _barHeight = 48.0;

  bool _needsDone = false;

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addListener(_onFocusChange);
  }

  @override
  void dispose() {
    FocusManager.instance.removeListener(_onFocusChange);
    super.dispose();
  }

  void _onFocusChange() {
    final needsDone = _hasNoClosingKey(FocusManager.instance.primaryFocus);
    if (needsDone != _needsDone && mounted) setState(() => _needsDone = needsDone);
  }

  static bool _hasNoClosingKey(FocusNode? focus) {
    final field = focus?.context?.findAncestorWidgetOfExactType<EditableText>();
    if (field == null) return false;
    final keyboard = field.keyboardType.index;
    if (keyboard == TextInputType.phone.index || keyboard == TextInputType.number.index) {
      return true;
    }
    final action = field.textInputAction;
    return action == TextInputAction.newline ||
        (action == null && keyboard == TextInputType.multiline.index);
  }

  static void _close() => FocusManager.instance.primaryFocus?.unfocus();

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final keyboardHeight = media.viewInsets.bottom;
    final showBar = _needsDone && keyboardHeight > 0;

    return Stack(
      children: [
        // Buttons and fields take their own taps; this gets only the rest.
        GestureDetector(
          behavior: HitTestBehavior.translucent,
          excludeFromSemantics: true,
          onTap: _close,
          child: MediaQuery(
            // Screens make room for the bar as if the keyboard were taller.
            data: showBar
                ? media.copyWith(
                    viewInsets: media.viewInsets.copyWith(bottom: keyboardHeight + _barHeight),
                  )
                : media,
            child: widget.child,
          ),
        ),
        if (showBar)
          Positioned(
            left: 0,
            right: 0,
            bottom: keyboardHeight,
            height: _barHeight,
            child: Material(
              color: const Color(0xFFE5E7EB),
              child: Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: _close,
                  style: TextButton.styleFrom(
                    foregroundColor: AppColors.primary,
                    minimumSize: const Size(88, _barHeight),
                    textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                  ),
                  child: Text(l10n.done),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
