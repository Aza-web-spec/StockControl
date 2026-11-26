import 'package:flutter/material.dart';

import 'login_page.dart';

bool supabaseReady = false;

class StockControlApp extends StatelessWidget {
  const StockControlApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'StockControl',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xff176b5b)),
      scaffoldBackgroundColor: const Color(0xfff5f7f6),
      cardTheme: const CardThemeData(elevation: 0, margin: EdgeInsets.zero),
    ),
    home: supabaseReady ? const LoginPage() : const SetupPage(),
  );
}

class SetupPage extends StatelessWidget {
  const SetupPage({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: Padding(
        padding: EdgeInsets.all(32),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: 560),
          child: Card(
            child: Padding(
              padding: EdgeInsets.all(28),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.inventory_2_outlined, size: 44),
                  SizedBox(height: 16),
                  Text(
                    'Connect StockControl to Supabase',
                    style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
                  ),
                  SizedBox(height: 12),
                  Text(
                    'Run with --dart-define=SUPABASE_URL=... and --dart-define=SUPABASE_ANON_KEY=... after applying the migrations. No example records or local mock data are shown.',
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
