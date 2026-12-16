import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../constants/dummy_data.dart';
import '../main.dart';
import '../models/walk_log.dart';
import '../services/ranking_service.dart';
import '../services/walk_log_service.dart';
import '../services/web_motion_helper.dart';
import '../theme/app_theme.dart';
import 'exercise_screen.dart';
import 'friend_screen.dart';
import 'profile_screen.dart';
import 'ranking_screen.dart';
import 'record_screen.dart';
import 'team_main_navigation.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final WalkLogService _walkLogService = WalkLogService();
  final RankingService _rankingService = RankingService();
  StreamSubscription<List<WardRanking>>? _wardSub;

  int _todaySteps = WalkLogService.currentTodaySteps;
  int _targetSteps = WalkLogService.currentTargetSteps;
  String _userDistrict = WalkLogService.currentUserDistrict;
  String _userName = WalkLogService.currentUserName;
  late List<WardRanking> _topWards;
  bool _isLoadingRanking = false;
  int _nudgeIndex = 0;

  /// 1行にスリムに収まる応援ナッジメッセージ（タップで切替）
  String _getSlimNudgeText() {
    final remaining = (_targetSteps - _todaySteps).clamp(0, _targetSteps);
    final list = [
      _todaySteps >= _targetSteps
          ? '🔥 $_userDistrictの達成率が上昇中！さらに上位へ！'
          : '⚠️ 目標まであと$remaining歩！他区に抜かれないよう歩こう',
      '🤝 同じ$_userDistrictの仲間も歩行中！あなたの1歩が地域の力に',
      '👏 同年代（${WalkLogService.currentUserAgeGroup}）の仲間と無理なく健康寿命を延ばそう',
    ];
    return list[_nudgeIndex % list.length];
  }

  @override
  void initState() {
    super.initState();
    _topWards = _buildFallbackTopWards();
    _refreshHomeData();
    _wardSub = _rankingService.watchCurrentMonthWardRankings().listen(
      (rankings) {
        if (!mounted || rankings.isEmpty) return;
        final hasAnySteps = rankings.any((r) => r.totalSteps > 0);
        setState(() {
          _topWards = hasAnySteps
              ? rankings.take(3).toList()
              : _buildFallbackTopWards();
          _isLoadingRanking = false;
        });
      },
      onError: (_) {},
    );

    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      if (kIsWeb &&
          !WebMotionHelper.isStandaloneMode() &&
          WebMotionHelper.loadLocalData('hideAddToHomeGuide') != 'true') {
        await _showAddToHomeGuideDialog();
      }
      if (mounted) {
        if (!WalkLogService.isProfileInitialized()) {
          await _maybeShowInitialProfilePrompt();
        } else {
          await _maybeShowInitialTeamPrompt();
        }
      }
    });
  }

  Future<void> _maybeShowInitialProfilePrompt() async {
    if (WalkLogService.isProfileInitialized()) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return PopScope(
          canPop: false,
          child: AlertDialog(
            insetPadding:
                const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
            ),
            title: const Row(
              children: [
                Icon(Icons.person_pin, color: AppTheme.primaryColor, size: 28),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '最初にプロフィールを設定！',
                    style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
            content: const Text(
              'あなたの「お名前」と「所属する区」を設定すると、23区対抗ランキングや地域のチーム機能が使えるようになります。',
              style:
                  TextStyle(fontSize: 15, color: Colors.black87, height: 1.4),
            ),
            actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            actions: [
              SizedBox(
                width: double.infinity,
                height: 50,
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.primaryColor,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  icon: const Icon(Icons.edit),
                  label: const Text(
                    '設定をはじめる',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                  onPressed: () async {
                    Navigator.pop(dialogContext);
                    await _navigateAndRefresh(const ProfileScreen());
                    if (mounted) {
                      await _maybeShowInitialTeamPrompt();
                    }
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _maybeShowInitialTeamPrompt() async {
    if (!WalkLogService.isProfileInitialized()) return;
    if (WalkLogService.currentTeamId.isNotEmpty) return;
    if (WalkLogService.hasSeenTeamPrompt()) return;

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return AlertDialog(
          insetPadding:
              const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
          ),
          title: const Row(
            children: [
              Icon(Icons.groups, color: AppTheme.primaryColor, size: 30),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  '次は地域のチームへ！',
                  style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
          content: const Text(
            'プロフィール設定ありがとうございます！\n\n'
            '同じ区やご近所の仲間とチームを作ると、毎日の歩数を応援し合いながら楽しく続けられます。\n'
            'まずはチームの作り方を見て、参加・作成してみましょう！',
            style: TextStyle(fontSize: 15, color: Colors.black87, height: 1.45),
          ),
          actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          actions: [
            Row(
              children: [
                TextButton(
                  onPressed: () {
                    WalkLogService.markTeamPromptSeen();
                    Navigator.pop(dialogContext);
                  },
                  child: const Text(
                    'あとで',
                    style: TextStyle(color: Colors.grey, fontSize: 14),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: SizedBox(
                    height: 48,
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppTheme.primaryColor,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      icon: const Icon(Icons.group_add),
                      label: const Text(
                        'チームを見る・作る →',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      onPressed: () {
                        WalkLogService.markTeamPromptSeen();
                        Navigator.pop(dialogContext);
                        _navigateAndRefresh(const TeamMainNavigation());
                      },
                    ),
                  ),
                ),
              ],
            ),
          ],
        );
      },
    );
  }

  Future<void> _showAddToHomeGuideDialog() {
    return showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
          ),
          title: const Row(
            children: [
              Icon(Icons.add_to_home_screen, color: AppTheme.primaryColor, size: 28),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'ホーム画面に追加しよう！',
                  style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'スマホのホーム画面に追加すると、普通のアプリのようにアイコンからすぐ開けるようになります。',
                  style: TextStyle(fontSize: 14, color: Colors.black87),
                ),
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Colors.blue.shade50,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: Colors.blue.shade200),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        '🍎 iPhone（Safari）の方',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text.rich(
                        TextSpan(
                          style: const TextStyle(
                            fontSize: 13,
                            color: Colors.black87,
                            height: 1.5,
                          ),
                          children: [
                            const TextSpan(text: '1. 画面下の '),
                            WidgetSpan(
                              alignment: PlaceholderAlignment.middle,
                              child: Container(
                                padding: const EdgeInsets.all(3),
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(
                                    color: Colors.blue.shade200,
                                  ),
                                ),
                                child: Image.asset(
                                  'assets/images/ios_share_icon.png',
                                  width: 22,
                                  height: 22,
                                ),
                              ),
                            ),
                            const TextSpan(
                              text: ' を押す\n2.「ホーム画面に追加」を選ぶ',
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Colors.green.shade50,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: Colors.green.shade200),
                  ),
                  child: const Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '🤖 Android（Chrome）の方',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      SizedBox(height: 4),
                      Text(
                        '右上の「⋮」メニューを押して「ホーム画面に追加」または「アプリをインストール」を選びます。',
                        style: TextStyle(fontSize: 13, color: Colors.black87),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () {
                WebMotionHelper.saveLocalData('hideAddToHomeGuide', 'true');
                Navigator.pop(dialogContext);
              },
              child: const Text(
                '今後は表示しない',
                style: TextStyle(color: Colors.grey, fontSize: 14),
              ),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.primaryColor,
                foregroundColor: Colors.white,
              ),
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('わかった', style: TextStyle(fontSize: 15)),
            ),
          ],
        );
      },
    );
  }

  @override
  void dispose() {
    _wardSub?.cancel();
    super.dispose();
  }

  List<WardRanking> _buildFallbackTopWards() {
    return WalkLogService.computeRealtimeWardRankings().take(3).toList();
  }

  Future<void> _refreshHomeData() async {
    setState(() {
      _todaySteps = WalkLogService.currentTodaySteps;
      _targetSteps = WalkLogService.currentTargetSteps;
      _userDistrict = WalkLogService.currentUserDistrict;
      _userName = WalkLogService.currentUserName;
      _topWards = _buildFallbackTopWards();
      _isLoadingRanking = true;
    });

    try {
      final uid =
          FirebaseAuth.instance.currentUser?.uid ?? _walkLogService.currentUserId;
      final userDoc = await FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .get()
          .timeout(const Duration(seconds: 2));

      if (userDoc.exists && userDoc.data() != null) {
        final data = userDoc.data()!;
        final name = (data['name'] ?? data['displayName']) as String?;
        final district = data['district'] as String?;
        final target = (data['targetSteps'] as num?)?.toInt();
        final todayStepsInUser = (data['todaySteps'] as num?)?.toInt();

        if (mounted) {
          setState(() {
            if (name != null && name.isNotEmpty) _userName = name;
            if (district != null && district.isNotEmpty) {
              _userDistrict = district;
            }
            if (target != null && target > 0) _targetSteps = target;
            if (todayStepsInUser != null && todayStepsInUser > _todaySteps) {
              _todaySteps = todayStepsInUser;
              WalkLogService.currentTodaySteps = todayStepsInUser;
            }
          });
        }
      }

      final todayStr = _walkLogService.getTodayDateString();
      final logDoc = await FirebaseFirestore.instance
          .collection('walkLogs')
          .doc('${uid}_$todayStr')
          .get()
          .timeout(const Duration(seconds: 2));

      if (logDoc.exists && logDoc.data() != null) {
        final steps = (logDoc.data()!['steps'] as num?)?.toInt() ?? 0;
        if (mounted && steps > _todaySteps) {
          setState(() {
            _todaySteps = steps;
            WalkLogService.currentTodaySteps = steps;
          });
        }
      }
    } catch (_) {}

    try {
      final now = DateTime.now();
      final monthStart = DateTime(now.year, now.month, 1);
      final monthEnd = DateTime(now.year, now.month + 1, 0);
      final rankings = await _rankingService
          .getWardRankings(startDate: monthStart, endDate: monthEnd)
          .timeout(const Duration(seconds: 2));

      final hasAnySteps = rankings.any((r) => r.totalSteps > 0);
      if (mounted) {
        setState(() {
          _topWards = hasAnySteps
              ? rankings.take(3).toList()
              : _buildFallbackTopWards();
          _isLoadingRanking = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _topWards = _buildFallbackTopWards();
          _isLoadingRanking = false;
        });
      }
    }
  }

  Future<void> _navigateAndRefresh(Widget screen) async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (context) => screen),
    );
    if (!mounted) return;
    _refreshHomeData();
  }

  @override
  Widget build(BuildContext context) {
    final distanceKm = WalkLog.calculateDistanceKm(_todaySteps);
    final progress = (_todaySteps / _targetSteps).clamp(0.0, 1.0);
    final progressPercent = (progress * 100).round();

    return Scaffold(
      backgroundColor: const Color(0xFFE8F1F8),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14.0, vertical: 8.0),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              // 1. 上部ヘッダー（プロフ設定 ＋ 文字サイズ切替ボタン ＋ 所属区バッジ）
              Row(
                children: [
                  Expanded(
                    child: GestureDetector(
                      onTap: () => _navigateAndRefresh(const ProfileScreen()),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.account_circle,
                            size: 40,
                            color: AppTheme.primaryColor,
                          ),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Text(
                                  'プロフ設定',
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 14,
                                  ),
                                ),
                                Text(
                                  _userName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: Colors.grey.shade700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  InkWell(
                    onTap: () {
                      setState(() {
                        MyApp.cycleFontScale();
                      });
                    },
                    borderRadius: BorderRadius.circular(16),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.amber.shade100,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: Colors.amber.shade700,
                          width: 1.5,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.text_fields,
                            size: 16,
                            color: Colors.amber.shade900,
                          ),
                          const SizedBox(width: 3),
                          Text(
                            '文字:${MyApp.fontScaleLabel}',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: Colors.amber.shade900,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      boxShadow: const [
                        BoxShadow(
                          color: Colors.black12,
                          blurRadius: 3,
                          offset: Offset(0, 1),
                        ),
                      ],
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.location_on,
                          color: AppTheme.primaryColor,
                          size: 16,
                        ),
                        const SizedBox(width: 2),
                        Text(
                          _userDistrict,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                            color: Colors.black87,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 8),

              // 2. 上部のエリア（チームボタン + 23区対抗表彰台 トップ3）
              // 「今日の歩数」と同じ高さ（flex: 3）に揃えて配置
              Expanded(
                flex: 3,
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    boxShadow: const [
                      BoxShadow(
                        color: Colors.black12,
                        blurRadius: 4,
                        offset: Offset(0, 2),
                      ),
                    ],
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      // チームボタン（未参加時は緑塗りで目立たせ、参加中は参加中バッジを表示）
                      Builder(
                        builder: (context) {
                          final hasTeam =
                              WalkLogService.currentTeamId.isNotEmpty;
                          return InkWell(
                            onTap: () =>
                                _navigateAndRefresh(const TeamMainNavigation()),
                            borderRadius: BorderRadius.circular(14),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 12,
                              ),
                              decoration: BoxDecoration(
                                color: hasTeam
                                    ? Colors.green.shade50
                                    : AppTheme.primaryColor,
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: AppTheme.primaryColor,
                                  width: 2,
                                ),
                                boxShadow: hasTeam
                                    ? null
                                    : const [
                                        BoxShadow(
                                          color: Colors.black12,
                                          blurRadius: 4,
                                          offset: Offset(0, 2),
                                        ),
                                      ],
                              ),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(
                                    Icons.groups,
                                    size: 32,
                                    color: hasTeam
                                        ? AppTheme.primaryColor
                                        : Colors.white,
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    'チーム',
                                    style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.bold,
                                      color: hasTeam
                                          ? AppTheme.primaryColor
                                          : Colors.white,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                      vertical: 1,
                                    ),
                                    decoration: BoxDecoration(
                                      color: hasTeam
                                          ? AppTheme.primaryColor
                                              .withValues(alpha: 0.15)
                                          : Colors.white
                                              .withValues(alpha: 0.25),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Text(
                                      hasTeam ? '参加中' : '作ろう！',
                                      style: TextStyle(
                                        fontSize: 10,
                                        fontWeight: FontWeight.bold,
                                        color: hasTeam
                                            ? AppTheme.primaryColor
                                            : Colors.white,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),

                      const SizedBox(width: 8),

                      // 表彰台（上位3区・スマホ向けにコンパクト＆文字溢れ防止）
                      Expanded(
                        child: GestureDetector(
                          onTap: () =>
                              _navigateAndRefresh(const RankingScreen()),
                          child: MediaQuery.withClampedTextScaling(
                            maxScaleFactor: 1.15,
                            child: LayoutBuilder(
                              builder: (context, constraints) {
                                final availH =
                                    (constraints.maxHeight - 24).clamp(
                                  44.0,
                                  96.0,
                                );
                                // 案1：1位の距離を基準にした比例計算＋最低高さ保証
                                final maxDist = _topWards.isNotEmpty
                                    ? _topWards[0].totalDistanceKm
                                    : 0.0;
                                final minBarH =
                                    (availH * 0.22).clamp(16.0, 20.0);
                                final maxExtraH =
                                    (availH * 0.42).clamp(24.0, 36.0);
                                double calcBarHeight(double distKm) {
                                  if (maxDist <= 0) return minBarH;
                                  return minBarH +
                                      maxExtraH *
                                          (distKm / maxDist).clamp(0.0, 1.0);
                                }

                                return Column(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        const Icon(
                                          Icons.emoji_events,
                                          color: Colors.amber,
                                          size: 16,
                                        ),
                                        const SizedBox(width: 4),
                                        Flexible(
                                          child: Text(
                                            '23区対抗 トップ3（${DateTime.now().month}月）',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.bold,
                                              color: Colors.black87,
                                            ),
                                          ),
                                        ),
                                        if (_isLoadingRanking) ...[
                                          const SizedBox(width: 6),
                                          const SizedBox(
                                            width: 10,
                                            height: 10,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                    Expanded(
                                      child: Row(
                                        mainAxisAlignment:
                                            MainAxisAlignment.spaceEvenly,
                                        crossAxisAlignment:
                                            CrossAxisAlignment.end,
                                        children: [
                                          if (_topWards.length > 1)
                                            Expanded(
                                              child: _buildPodiumBlock(
                                                _topWards[1].district,
                                                _topWards[1].rank,
                                                _topWards[1].totalDistanceKm,
                                                calcBarHeight(
                                                  _topWards[1].totalDistanceKm,
                                                ),
                                              ),
                                            ),
                                          const SizedBox(width: 4),
                                          if (_topWards.isNotEmpty)
                                            Expanded(
                                              child: _buildPodiumBlock(
                                                _topWards[0].district,
                                                _topWards[0].rank,
                                                _topWards[0].totalDistanceKm,
                                                calcBarHeight(
                                                  _topWards[0].totalDistanceKm,
                                                ),
                                              ),
                                            ),
                                          const SizedBox(width: 4),
                                          if (_topWards.length > 2)
                                            Expanded(
                                              child: _buildPodiumBlock(
                                                _topWards[2].district,
                                                _topWards[2].rank,
                                                _topWards[2].totalDistanceKm,
                                                calcBarHeight(
                                                  _topWards[2].totalDistanceKm,
                                                ),
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                  ],
                                );
                              },
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              const SizedBox(height: 10),

              // 3. 本日の歩数・目標達成ゲージ ＋ 応援ナッジ（23区対抗と同じ大きさ flex: 3）
              Expanded(
                flex: 3,
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16.0,
                    vertical: 10.0,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: AppTheme.primaryColor.withValues(alpha: 0.6),
                      width: 2.0,
                    ),
                    boxShadow: const [
                      BoxShadow(
                        color: Colors.black12,
                        blurRadius: 4,
                        offset: Offset(0, 2),
                      ),
                    ],
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: GestureDetector(
                          onTap: () =>
                              _navigateAndRefresh(const ExerciseScreen()),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                            children: [
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  const Row(
                                    children: [
                                      Icon(
                                        Icons.directions_walk,
                                        color: AppTheme.primaryColor,
                                        size: 24,
                                      ),
                                      SizedBox(width: 4),
                                      Text(
                                        '今日の歩数',
                                        style: TextStyle(
                                          fontSize: 16,
                                          fontWeight: FontWeight.bold,
                                          color: Colors.black87,
                                        ),
                                      ),
                                    ],
                                  ),
                                  Text(
                                    '$distanceKm km ($progressPercent%)',
                                    style: const TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.bold,
                                      color: AppTheme.primaryColor,
                                    ),
                                  ),
                                ],
                              ),
                              Flexible(
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    crossAxisAlignment:
                                        CrossAxisAlignment.baseline,
                                    textBaseline: TextBaseline.alphabetic,
                                    children: [
                                      Text(
                                        '$_todaySteps',
                                        style: const TextStyle(
                                          fontSize: 42,
                                          fontWeight: FontWeight.bold,
                                          color: AppTheme.primaryColor,
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      const Text(
                                        '歩',
                                        style: TextStyle(
                                          fontSize: 20,
                                          fontWeight: FontWeight.bold,
                                          color: Colors.black87,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              ClipRRect(
                                borderRadius: BorderRadius.circular(8),
                                child: LinearProgressIndicator(
                                  value: progress,
                                  minHeight: 14,
                                  backgroundColor: Colors.grey.shade200,
                                  valueColor:
                                      const AlwaysStoppedAnimation<Color>(
                                    AppTheme.primaryColor,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      // 1行スリム応援ナッジ（タップでメッセージ切替）
                      GestureDetector(
                        onTap: () {
                          setState(() {
                            _nudgeIndex = (_nudgeIndex + 1) % 3;
                          });
                        },
                        child: Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 7,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.orange.shade50,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  _getSlimNudgeText(),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.bold,
                                    color: Colors.black87,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 4),
                              Icon(
                                Icons.autorenew,
                                size: 15,
                                color: Colors.orange.shade800,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              const SizedBox(height: 10),

              // 4. 2x2 メニューボタン（画面いっぱいに大きく押しやすく配置）
              Expanded(
                flex: 4,
                child: Column(
                  children: [
                    Expanded(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(
                            child: _buildMenuButton(
                              context,
                              label: '運動',
                              icon: Icons.directions_run,
                              onTap: () =>
                                  _navigateAndRefresh(const ExerciseScreen()),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: _buildMenuButton(
                              context,
                              label: '記録',
                              icon: Icons.edit_note,
                              onTap: () =>
                                  _navigateAndRefresh(const RecordScreen()),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    Expanded(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(
                            child: _buildMenuButton(
                              context,
                              label: 'ランキング',
                              icon: Icons.emoji_events,
                              onTap: () =>
                                  _navigateAndRefresh(const RankingScreen()),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: _buildMenuButton(
                              context,
                              label: 'フレンド',
                              icon: Icons.people,
                              onTap: () =>
                                  _navigateAndRefresh(const FriendScreen()),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPodiumBlock(
    String district,
    int rank,
    double totalDistanceKm,
    double height,
  ) {
    final color = rank == 1
        ? Colors.amber.shade300
        : rank == 2
        ? Colors.grey.shade300
        : Colors.brown.shade200;

    return Column(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        Text(
          district,
          textAlign: TextAlign.center,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
        ),
        Text(
          '${totalDistanceKm.toStringAsFixed(1)}km',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.w600,
            color: Colors.grey.shade700,
          ),
        ),
        const SizedBox(height: 2),
        Container(
          width: double.infinity,
          height: height,
          decoration: BoxDecoration(
            color: color,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(6)),
          ),
          child: Center(
            child: Text(
              '$rank位',
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildMenuButton(
    BuildContext context, {
    required String label,
    required IconData icon,
    required VoidCallback onTap,
  }) {
    return ElevatedButton(
      style: ElevatedButton.styleFrom(
        backgroundColor: Colors.white,
        foregroundColor: Colors.black,
        elevation: 2,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      onPressed: onTap,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Flexible(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                label,
                maxLines: 1,
                style: const TextStyle(fontSize: 19, fontWeight: FontWeight.bold),
              ),
            ),
          ),
          const SizedBox(width: 6),
          Icon(icon, size: 28, color: AppTheme.primaryColor),
        ],
      ),
    );
  }
}
