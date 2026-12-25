import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../../core/constants.dart';
import '../../../core/theme.dart';

class ChatAvatar extends StatelessWidget {
  const ChatAvatar({
    super.key,
    required this.name,
    this.photoUrl,
    this.radius = 24,
    this.onDark = false,
  });

  final String name;
  final String? photoUrl;
  final double radius;

  /// Keeps the initials readable on a dark screen.
  final bool onDark;

  @override
  Widget build(BuildContext context) {
    final initials = initialsFromName(name);
    if (photoUrl != null && photoUrl!.isNotEmpty) {
      return CircleAvatar(
        radius: radius,
        backgroundImage: CachedNetworkImageProvider(photoUrl!),
      );
    }
    return CircleAvatar(
      radius: radius,
      backgroundColor:
          onDark ? AppColors.accent : AppColors.accent.withValues(alpha: 0.3),
      child: Text(
        initials,
        style: TextStyle(
          fontWeight: FontWeight.bold,
          fontSize: radius * 0.7,
          color: onDark ? Colors.white : AppColors.primary,
        ),
      ),
    );
  }
}
