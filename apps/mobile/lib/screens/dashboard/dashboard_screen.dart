import 'package:flutter/material.dart';

import '../../core/router.dart';
import '../../core/theme.dart';
import 'widgets/contact_list.dart';

class DashboardScreen extends StatelessWidget {
  const DashboardScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const FamilyLineLogo(size: 32),
      ),
      body: const ContactList(),
    );
  }
}
