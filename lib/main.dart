import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'src/app.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  const url = String.fromEnvironment('SUPABASE_URL');
  const anonKey = String.fromEnvironment('SUPABASE_ANON_KEY');
  if (url.startsWith('https://') && anonKey.isNotEmpty) {
    await Supabase.initialize(url: url, publishableKey: anonKey);
    supabaseReady = true;
  }
  runApp(const StockControlApp());
}
