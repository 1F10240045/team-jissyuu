import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';

import 'screens/home_screen.dart';
import 'services/walk_log_service.dart';
import 'services/web_motion_helper.dart';
import 'theme/app_theme.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // スマホ本体（ブラウザのlocalStorage）から前回の続き（ID・名前・区・歩数・文字サイズ）を自動復元
  WalkLogService.initFromLocalStorage();
  final savedScale = double.tryParse(
    WebMotionHelper.loadLocalData('fontScale'),
  );
  if (savedScale != null && savedScale >= 1.3 && savedScale <= 1.65) {
    MyApp.fontScaleNotifier.value = savedScale;
  }

  // 本番 Firebase (walk-26) へ接続
  await Firebase.initializeApp(
    options: const FirebaseOptions(
      apiKey: "AIzaSyCosDEsWltbkznsqP3MYdou7b1EOrba0Zg",
      authDomain: "walk-26.firebaseapp.com",
      projectId: "walk-26",
      storageBucket: "walk-26.firebasestorage.app",
      messagingSenderId: "101380333113",
      appId: "1:101380333113:web:21d625627d35c64b48b7e8",
    ),
  );

  // 起動時に現在ユーザーの歩数・所属区をバックグラウンドで Firestore に同期
  WalkLogService()
      .saveWalkLog(steps: WalkLogService.currentTodaySteps)
      .catchError((_) => WalkLogService.buildDummyEmptyLog());

  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  /// シニア向け文字サイズ倍率（1.3: 標準, 1.45: 大, 1.6: 特大）
  static final ValueNotifier<double> fontScaleNotifier =
      ValueNotifier<double>(1.3);

  static String get fontScaleLabel {
    final s = fontScaleNotifier.value;
    if (s >= 1.55) return '特大';
    if (s >= 1.4) return '大';
    return '標準';
  }

  static void cycleFontScale() {
    final s = fontScaleNotifier.value;
    if (s < 1.4) {
      fontScaleNotifier.value = 1.45; // 大
    } else if (s < 1.55) {
      fontScaleNotifier.value = 1.6; // 特大
    } else {
      fontScaleNotifier.value = 1.3; // 標準
    }
    WebMotionHelper.saveLocalData(
      'fontScale',
      fontScaleNotifier.value.toString(),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<double>(
      valueListenable: fontScaleNotifier,
      builder: (context, scale, _) {
        return MaterialApp(
          debugShowCheckedModeBanner: false,
          title: '23区対抗WALK',
          theme: AppTheme.lightTheme,
          builder: (context, child) {
            final mediaQuery = MediaQuery.of(context);
            return MediaQuery(
              data: mediaQuery.copyWith(
                textScaler: TextScaler.linear(scale),
              ),
              child: child ?? const SizedBox.shrink(),
            );
          },
          home: const HomeScreen(),
        );
      },
    );
  }
}
