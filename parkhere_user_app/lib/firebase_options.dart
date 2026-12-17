// Generated Firebase configuration for the ServiceHub Firebase project.
// Keep this file limited to public client configuration. Server credentials
// belong only in FCM_SERVICE_ACCOUNT_JSON on the backend.
import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, kIsWeb, TargetPlatform;

class DefaultFirebaseOptions {
  static FirebaseOptions get currentPlatform {
    if (kIsWeb) return web;
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return android;
      case TargetPlatform.iOS:
        return ios;
      default:
        throw UnsupportedError(
          'Firebase is not configured for this platform.',
        );
    }
  }

  static const web = FirebaseOptions(
    apiKey: 'AIzaSyBUur0ELh83PpmAdPCLq5RCJbejqZGl6uM',
    appId: '1:1072257967539:web:2c502778af748c210d17c6',
    messagingSenderId: '1072257967539',
    projectId: 'servicehubstore',
    authDomain: 'servicehubstore.firebaseapp.com',
    storageBucket: 'servicehubstore.firebasestorage.app',
    measurementId: 'G-61FL84Y5K3',
  );

  static const android = FirebaseOptions(
    apiKey: 'AIzaSyA0n-eeQmzTfHh1di74LKNyEdVBTms3RdQ',
    appId: '1:1072257967539:android:bbfdf0d4024fb5230d17c6',
    messagingSenderId: '1072257967539',
    projectId: 'servicehubstore',
    storageBucket: 'servicehubstore.firebasestorage.app',
  );

  static const ios = FirebaseOptions(
    apiKey: 'AIzaSyDWrZwFUXptlz5S3kTSBaZq29U-YRL7CXQ',
    appId: '1:1072257967539:ios:ce720b58a9fa0d800d17c6',
    messagingSenderId: '1072257967539',
    projectId: 'servicehubstore',
    storageBucket: 'servicehubstore.firebasestorage.app',
    iosBundleId: 'br.com.rptech.parkhereUserApp',
  );
}
