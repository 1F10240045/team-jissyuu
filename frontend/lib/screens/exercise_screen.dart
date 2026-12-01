import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:pedometer/pedometer.dart';

import '../models/walk_log.dart';
import '../services/walk_log_service.dart';
import '../services/web_motion_helper.dart';
import '../theme/app_theme.dart';

class ExerciseScreen extends StatefulWidget {
  const ExerciseScreen({super.key});

  @override
  State<ExerciseScreen> createState() => _ExerciseScreenState();
}

class _ExerciseScreenState extends State<ExerciseScreen> {
  final WalkLogService _walkLogService = WalkLogService();
  StreamSubscription<StepCount>? _stepSubscription;
  Timer? _autoSaveDebounce;
  Timer? _webMotionPollTimer;

  int _steps = WalkLogService.currentTodaySteps;
  int? _initialSensorSteps;
  int _lastWebRawSteps = 0;
  bool _webSensorActive = false;

  @override
  void initState() {
    super.initState();
    _initPedometer();
  }

  @override
  void dispose() {
    _stepSubscription?.cancel();
    _autoSaveDebounce?.cancel();
    _webMotionPollTimer?.cancel();
    super.dispose();
  }

  Future<void> _initPedometer() async {
    if (kIsWeb) {
      return;
    }

    bool granted = await _walkLogService.requestPermission();
    if (!granted || !mounted) {
      return;
    }

    _stepSubscription = _walkLogService.stepCountStream.listen(
      (StepCount event) {
        if (!mounted) return;
        final todayKey = _walkLogService.getTodayDateString();
        final savedBaseDate =
            WebMotionHelper.loadLocalData('androidBaseDate');
        final savedBaseSteps = int.tryParse(
          WebMotionHelper.loadLocalData('androidBaseSteps'),
        );

        int baseSteps;
        if (savedBaseDate == todayKey &&
            savedBaseSteps != null &&
            event.steps >= savedBaseSteps) {
          baseSteps = savedBaseSteps;
        } else {
          // 当日の初回取得時（または端末再起動でカウンターがリセットされた場合）に基準値を保存
          baseSteps = (event.steps - _steps) >= 0 ? (event.steps - _steps) : 0;
          WebMotionHelper.saveLocalData('androidBaseDate', todayKey);
          WebMotionHelper.saveLocalData('androidBaseSteps', '$baseSteps');
        }

        setState(() {
          _initialSensorSteps = baseSteps;
          final calculated = event.steps - _initialSensorSteps!;
          _steps = calculated >= 0 ? calculated : event.steps;
          WalkLogService.currentTodaySteps = _steps;
        });
        WalkLogService.persistToLocalStorage();
        _scheduleAutoSave();
      },
      onError: (_) {},
    );
  }

  /// スマホブラウザのモーションセンサーを有効化して歩行カウントを開始
  Future<void> _enableWebMotionSensor() async {
    final result = await WebMotionHelper.requestPermission();
    if (!mounted) return;

    if (result == 'granted') {
      _lastWebRawSteps = WebMotionHelper.getStepCount();
      setState(() {
        _webSensorActive = true;
      });

      _webMotionPollTimer?.cancel();
      _webMotionPollTimer = Timer.periodic(
        const Duration(milliseconds: 250),
        (_) {
          if (!mounted) return;
          final currentRaw = WebMotionHelper.getStepCount();
          final gpsMeters = WebMotionHelper.getGpsDistanceMeters();
          final diff = currentRaw - _lastWebRawSteps;
          final gpsChanged =
              (gpsMeters - WalkLogService.currentGpsDistanceMeters).abs() >= 1.0;

          if (diff > 0 || gpsChanged) {
            _lastWebRawSteps = currentRaw;
            setState(() {
              if (diff > 0) _steps += diff;
              WalkLogService.currentTodaySteps = _steps;
              WalkLogService.currentGpsDistanceMeters = gpsMeters;
            });
            WalkLogService.persistToLocalStorage();
            _scheduleAutoSave();
          }
        },
      );
    } else if (result == 'denied') {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('センサーが拒否されました。ページを再読み込みして許可してください。'),
        ),
      );
    }
  }

  /// 歩数が連続で増えた際に通信が集中しないよう、1.5秒後に自動で保存する
  void _scheduleAutoSave() {
    _autoSaveDebounce?.cancel();
    _autoSaveDebounce = Timer(const Duration(milliseconds: 1500), () {
      _saveToFirestore();
    });
  }

  Future<void> _saveToFirestore() async {
    if (!mounted) return;
    try {
      await _walkLogService
          .saveWalkLog(steps: _steps)
          .timeout(const Duration(milliseconds: 1200));
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final targetSteps = WalkLogService.currentTargetSteps;
    final distanceKm = WalkLog.calculateDistanceKm(_steps);
    final caloriesKcal = WalkLog.calculateCalories(_steps);
    final durationMin = WalkLog.calculateEstimatedMinutes(_steps);

    return Scaffold(
      appBar: AppBar(title: const Text('運動・歩数計測')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // スマホWeb用：計測開始ボタン
            if (kIsWeb) ...[
              ElevatedButton.icon(
                icon: Icon(
                  _webSensorActive
                      ? Icons.directions_walk
                      : Icons.play_arrow_rounded,
                  size: 24,
                ),
                label: Text(
                  _webSensorActive
                      ? '計測中！（画面を開いたまま歩いてみましょう）'
                      : '歩数計測をはじめる',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: _webSensorActive
                      ? Colors.teal.shade700
                      : Colors.blue.shade700,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(
                    vertical: 14,
                    horizontal: 12,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                onPressed: _enableWebMotionSensor,
              ),
              const SizedBox(height: 14),
            ],

            // 1. メインの歩数表示カード
            Card(
              elevation: 3,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(vertical: 28, horizontal: 20),
                child: Column(
                  children: [
                    const Text(
                      '本日の歩数（自動計測）',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                        color: Colors.black87,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        Text(
                          '$_steps',
                          style: const TextStyle(
                            fontSize: 56,
                            fontWeight: FontWeight.bold,
                            color: AppTheme.primaryColor,
                          ),
                        ),
                        const SizedBox(width: 8),
                        const Text(
                          '歩',
                          style: TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      _steps >= targetSteps
                          ? '🎉 本日の目標（$targetSteps歩）を達成しました！'
                          : '目標 $targetSteps歩 まで あと ${targetSteps - _steps} 歩',
                      style: TextStyle(
                        fontSize: 16,
                        color: _steps >= targetSteps
                            ? AppTheme.primaryColor
                            : Colors.grey[700],
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 12),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: LinearProgressIndicator(
                        value: (_steps / targetSteps).clamp(0.0, 1.0),
                        minHeight: 14,
                        backgroundColor: Colors.grey[200],
                        valueColor: const AlwaysStoppedAnimation<Color>(
                          AppTheme.primaryColor,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),

            const SizedBox(height: 16),

            // 2. 距離・カロリー・歩行速度（ロコモ予防指標）の3指標カード
            Row(
              children: [
                Expanded(
                  child: _buildStatCard(
                    icon: Icons.place,
                    label: '歩行距離',
                    value: '$distanceKm',
                    unit: 'km',
                    color: Colors.blue,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _buildStatCard(
                    icon: Icons.local_fire_department,
                    label: '消費カロリー',
                    value: '$caloriesKcal',
                    unit: 'kcal',
                    color: Colors.orange,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _buildStatCard(
                    icon: Icons.timer,
                    label: '歩いた時間',
                    value: '$durationMin',
                    unit: '分',
                    color: Colors.teal,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStatCard({
    required IconData icon,
    required String label,
    required String value,
    required String unit,
    required Color color,
  }) {
    return Card(
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 8),
        child: Column(
          children: [
            Icon(icon, color: color, size: 28),
            const SizedBox(height: 6),
            Text(
              label,
              style: const TextStyle(fontSize: 13, color: Colors.black54),
            ),
            const SizedBox(height: 4),
            Text(
              value,
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.bold,
                color: color,
              ),
            ),
            Text(
              unit,
              style: const TextStyle(fontSize: 12, color: Colors.black54),
            ),
          ],
        ),
      ),
    );
  }
}
