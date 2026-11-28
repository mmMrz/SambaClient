import 'package:flutter/material.dart';

import 'ui/home_page.dart';

void main() {
  runApp(const SambaClientApp());
}

class SambaClientApp extends StatelessWidget {
  const SambaClientApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Samba Client',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorSchemeSeed: const Color(0xFF2563EB),
        useMaterial3: true,
        brightness: Brightness.light,
      ),
      home: const HomePage(),
    );
  }
}
