import 'package:flutter/material.dart';

import '../../../core/theme.dart';

/// A round call button with its name underneath. Tapping either works, and
/// VoiceOver reads them as one button.
class CallButton extends StatelessWidget {
  const CallButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.color = Colors.white24,
    this.size = 56,
    this.isOn,
    this.dimmed = false,
  });

  final IconData icon;
  final String label;

  /// Null while the button can't be used yet.
  final VoidCallback? onTap;
  final Color color;
  final double size;

  /// For buttons that switch something on and off, whether it is on. An on
  /// button is white with a dark icon.
  final bool? isOn;

  /// Looks unavailable but can still be tapped, to say why.
  final bool dimmed;

  @override
  Widget build(BuildContext context) {
    final on = isOn ?? false;
    return Semantics(
      container: true,
      button: true,
      enabled: onTap != null,
      toggled: isOn,
      label: label,
      onTap: onTap,
      excludeSemantics: true,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(size / 2),
          onTap: onTap,
          child: Opacity(
            opacity: onTap == null || dimmed ? 0.4 : 1,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Ink(
                  width: size,
                  height: size,
                  decoration: BoxDecoration(
                    color: on ? Colors.white : color,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    icon,
                    color: on ? AppColors.primary : Colors.white,
                    size: size * 0.44,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textScaler: MediaQuery.textScalerOf(context)
                      .clamp(maxScaleFactor: 1.5),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
