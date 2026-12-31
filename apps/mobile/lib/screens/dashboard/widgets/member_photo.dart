import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../../core/constants.dart';
import '../../../core/theme.dart';
import '../../../models/family_member_model.dart';

/// Someone's picture, or their initials on a soft colour when they have none.
class MemberPhoto extends StatelessWidget {
  const MemberPhoto({super.key, required this.member, required this.initialsSize});

  final FamilyMemberModel member;
  final double initialsSize;

  static const _colors = [
    Color(0xFFF6DDD5),
    AppColors.softBlue,
    AppColors.softGreen,
    Color(0xFFFBEBC8),
  ];

  @override
  Widget build(BuildContext context) {
    final initials = ColoredBox(
      // The same person keeps the same colour.
      color: _colors[member.uid.codeUnits.fold(0, (sum, c) => sum + c) % _colors.length],
      child: Center(
        child: ExcludeSemantics(
          child: Text(
            initialsFromName(member.displayName),
            textScaler: TextScaler.noScaling,
            style: TextStyle(fontSize: initialsSize, fontWeight: FontWeight.w700),
          ),
        ),
      ),
    );
    final url = member.photoURL ?? '';
    if (url.isEmpty) return initials;
    return CachedNetworkImage(
      imageUrl: url,
      fit: BoxFit.cover,
      // Faces sit in the upper part of most pictures.
      alignment: const Alignment(0, -0.5),
      placeholder: (_, __) => initials,
      errorWidget: (_, __, ___) => initials,
    );
  }
}
