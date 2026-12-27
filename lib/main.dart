import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'live/api.dart';
import 'live/resident.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Supabase.initialize(url: origin, publishableKey: supabaseKey);
  runApp(const CommunityServiceApp());
}
