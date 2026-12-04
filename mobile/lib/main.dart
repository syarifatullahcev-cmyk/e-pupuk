import 'package:flutter/material.dart';
import 'config/theme.dart';
import 'models/user_model.dart';
import 'screens/landing/landing_screen.dart';
import 'screens/petani/petani_dashboard_screen.dart';
import 'screens/ppl/ppl_dashboard_screen.dart';
import 'services/auth_service.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Cek apakah user sudah pernah login sebelumnya
  final currentUser = await AuthService.getCurrentUser();

  runApp(EPupukApp(initialUser: currentUser));
}

class EPupukApp extends StatelessWidget {
  final UserModel? initialUser;

  const EPupukApp({super.key, this.initialUser});

  Widget _getHome() {
    if (initialUser == null) return const LandingScreen();
    if (initialUser!.role == 'PPL') {
      return PPLDashboardScreen(user: initialUser!);
    }
    return PetaniDashboardScreen(user: initialUser!);
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'e-Pupuk Mobile',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: AppTheme.primaryGreen,
          primary: AppTheme.primaryGreen,
        ),
        scaffoldBackgroundColor: AppTheme.background,
        fontFamily: 'sans-serif',
        visualDensity: VisualDensity.adaptivePlatformDensity,
        appBarTheme: const AppBarTheme(
          backgroundColor: AppTheme.cardBg,
          foregroundColor: AppTheme.textPrimary,
          elevation: 0,
          centerTitle: false,
        ),
        inputDecorationTheme: const InputDecorationTheme(
          filled: true,
          fillColor: AppTheme.cardBg,
          contentPadding: EdgeInsets.symmetric(horizontal: 14, vertical: 13),
          border: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(AppTheme.radiusMd)), borderSide: BorderSide(color: AppTheme.border)),
          enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(AppTheme.radiusMd)), borderSide: BorderSide(color: AppTheme.border)),
          focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(AppTheme.radiusMd)), borderSide: BorderSide(color: AppTheme.primaryGreen, width: 1.5)),
          errorBorder: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(AppTheme.radiusMd)), borderSide: BorderSide(color: AppTheme.dangerRed)),
        ),
        elevatedButtonTheme: const ElevatedButtonThemeData(
          style: ButtonStyle(
            shape: WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(AppTheme.radiusMd)))),
          ),
        ),
        cardTheme: const CardThemeData(
          color: AppTheme.cardBg,
          elevation: 0,
          margin: EdgeInsets.zero,
        ),
      ),
      home: _getHome(),
      routes: {
        '/landing': (context) => const LandingScreen(),
      },
    );
  }
}
