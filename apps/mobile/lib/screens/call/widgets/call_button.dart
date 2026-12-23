import 'package:flutter/material.dart';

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
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color color;
  final double size;

  /// For buttons that switch something on and off, whether it is on.
  final bool? isOn;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      button: true,
      toggled: isOn,
      label: label,
      onTap: onTap,
      excludeSemantics: true,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(size / 2),
          onTap: onTap,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Ink(
                width: size,
                height: size,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
                child: Icon(icon, color: Colors.white, size: size * 0.44),
              ),
              const SizedBox(height: 8),
              Text(
                label,
                style: const TextStyle(color: Colors.white, fontSize: 13),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
