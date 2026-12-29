import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'firebase_options.dart';
import 'app.dart';
import 'services/app_language.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  FlutterError.onError = (details) {
    FlutterError.presentError(details);
  };

  PlatformDispatcher.instance.onError = (error, stack) {
    // ignore: avoid_print
    print('Unhandled error: $error');
    return true;
  };

  try {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
  } catch (e) {
    // ignore: avoid_print
    print('Firebase initialization error: $e');
  }

  final savedLanguage = await AppLanguage.saved();
  runApp(
    ProviderScope(
      overrides: [savedLanguageProvider.overrideWithValue(savedLanguage)],
      child: const FamilyLineApp(),
    ),
  );
}
