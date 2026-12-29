// iOS values match ios/Runner/GoogleService-Info.plist, and Android values match
// android/app/google-services.json.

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
        return android;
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

  static const FirebaseOptions android = FirebaseOptions(
    apiKey: 'AIzaSyBJZPFrb0J2zCzh2EUm5K93l-75PN0q4Nc',
    appId: '1:6541454931:android:f3d92d3ab4bf139403e0a6',
    messagingSenderId: '6541454931',
    projectId: 'familyline-51af8',
    storageBucket: 'familyline-51af8.firebasestorage.app',
    databaseURL: 'https://familyline-51af8-default-rtdb.firebaseio.com',
  );

  static const FirebaseOptions ios = FirebaseOptions(
    apiKey: 'AIzaSyDNfHRgDdqf5KgrWySyiC_TGzYR3oYkJ0U',
    appId: '1:6541454931:ios:e7dd1fdabe56ff2203e0a6',
    messagingSenderId: '6541454931',
    projectId: 'familyline-51af8',
    storageBucket: 'familyline-51af8.firebasestorage.app',
    iosBundleId: 'com.ezetech.familyline',
    databaseURL: 'https://familyline-51af8-default-rtdb.firebaseio.com',
  );
}
