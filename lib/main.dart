import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'live/api.dart';
import 'live/push.dart';
import 'live/resident.dart';

@pragma('vm:entry-point')
Future<void> firebaseBackgroundHandler(RemoteMessage message) async {
  await Firebase.initializeApp();
  await showAndroidBackgroundUpdate(message);
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await Firebase.initializeApp();
    FirebaseMessaging.onBackgroundMessage(firebaseBackgroundHandler);
  } catch (error) {
    debugPrint('MyHanns Firebase bootstrap: $error');
  }
  await Supabase.initialize(url: origin, publishableKey: supabaseKey);
  runApp(const CommunityServiceApp());
}
