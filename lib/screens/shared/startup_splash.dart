import 'package:flutter/material.dart';

/// Brand background behind the logo, the same as the native launch screen.
const Color kongjaSplashBackground = Color(0xFFF4E7D4);

/// First app open: the Kongja logo while the saved login, language and
/// notifications load. It matches the native launch screen, so there is no
/// visible jump between the two.
class StartupSplashApp extends StatelessWidget {
  const StartupSplashApp({super.key});

  @override
  Widget build(BuildContext context) {
    return const MaterialApp(
      debugShowCheckedModeBanner: false,
      home: StartupSplash(),
    );
  }
}

class StartupSplash extends StatelessWidget {
  const StartupSplash({super.key});

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      backgroundColor: kongjaSplashBackground,
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Image(
              image: AssetImage('assets/branding/kongja-logo.png'),
              width: 160,
              height: 160,
            ),
            SizedBox(height: 12),
            Text(
              'Kongja',
              style: TextStyle(
                fontSize: 26,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.5,
                color: Color(0xFF6B4429),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
