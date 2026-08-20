// File generated manually for familyline-51af8.
// Run `flutterfire configure --project=familyline-51af8` after adding
// GoogleService-Info.plist to regenerate with the correct iOS app ID.

import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, kIsWeb, TargetPlatform;

class DefaultFirebaseOptions {
  static FirebaseOptions get currentPlatform {
    if (kIsWeb) {
      return web;
    }
    switch (defaultTargetPlatform) {
      case TargetPlatform.iOS:
        return ios;
      case TargetPlatform.android:
        throw UnsupportedError('Android is not configured for FamilyLine.');
      default:
        throw UnsupportedError(
          'DefaultFirebaseOptions are not supported for this platform.',
        );
    }
  }

  static const FirebaseOptions web = FirebaseOptions(
    apiKey: 'AIzaSyBO85ZahIoSdQ-LteyyrIS5bYxJHDwZMYE',
    appId: '1:6541454931:web:693007852c6b90e903e0a6',
    messagingSenderId: '6541454931',
    projectId: 'familyline-51af8',
    authDomain: 'familyline-51af8.firebaseapp.com',
    storageBucket: 'familyline-51af8.firebasestorage.app',
    measurementId: 'G-GDBXEPCN9G',
    databaseURL: 'https://familyline-51af8-default-rtdb.firebaseio.com',
  );

  /// Replace appId after running flutterfire configure with iOS app registered
  /// in Firebase Console (com.ezeteching.familyline).
  static const FirebaseOptions ios = FirebaseOptions(
    apiKey: 'AIzaSyBO85ZahIoSdQ-LteyyrIS5bYxJHDwZMYE',
    appId: '1:6541454931:ios:PLACEHOLDER_RUN_FLUTTERFIRE_CONFIGURE',
    messagingSenderId: '6541454931',
    projectId: 'familyline-51af8',
    storageBucket: 'familyline-51af8.firebasestorage.app',
    iosBundleId: 'com.ezeteching.familyline',
    databaseURL: 'https://familyline-51af8-default-rtdb.firebaseio.com',
  );
}
