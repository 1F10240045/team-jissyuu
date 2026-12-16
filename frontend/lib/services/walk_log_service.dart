import 'dart:convert';
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:pedometer/pedometer.dart';
import 'package:permission_handler/permission_handler.dart';

import '../models/team.dart';
import '../models/walk_log.dart';
import 'ranking_service.dart';
import 'web_motion_helper.dart';

class WalkLogService {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  // アプリ内で共有する本日の最新歩数とプロフィール情報（localStorageに自動保存・自動復元）
  static String currentAccountId = '10000';
  static int currentTodaySteps = 0;
  static String currentUserName = 'ゲスト';
  static String currentUserDistrict = '渋谷区';
  static String currentUserAgeGroup = '70代';
  static int currentTargetSteps = 4000;
  static double? currentUserHeightCm;
  static double currentGpsDistanceMeters = 0.0;
  static String currentTeamId = ''; // 現在参加中のチームID（未参加時は ''）
  static bool _initializedFromStorage = false;

  /// フレンド一覧（実在する追加済みフレンドのみ保持＆localStorage保存）
  static List<Map<String, dynamic>> sharedFriendsList = [];

  /// チーム一覧（作成した実チームのみ保持＆localStorage保存）
  static List<Team> sharedTeamsList = [];

  /// 過去の日次歩行履歴（日付が変わった際に前日1日分の合計歩数を自動アーカイブ＆localStorage保存）
  static List<Map<String, dynamic>> pastHistoryLogs = [];

  static String _staticTodayString() {
    final now = DateTime.now();
    final y = now.year.toString().padLeft(4, '0');
    final m = now.month.toString().padLeft(2, '0');
    final d = now.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  /// アプリ起動時にスマホ本体（ブラウザのlocalStorage）から前回の状態を自動復元
  static void initFromLocalStorage() {
    if (_initializedFromStorage) return;
    _initializedFromStorage = true;

    String savedId = WebMotionHelper.loadLocalData('accountId');
    if (savedId.isEmpty || !RegExp(r'^\d{5}$').hasMatch(savedId)) {
      final randCode = 10000 + Random().nextInt(90000);
      savedId = '$randCode';
      WebMotionHelper.saveLocalData('accountId', savedId);
    }
    currentAccountId = savedId;

    final savedName = WebMotionHelper.loadLocalData('userName');
    if (savedName.isNotEmpty) currentUserName = savedName;

    final savedDistrict = WebMotionHelper.loadLocalData('userDistrict');
    if (savedDistrict.isNotEmpty && tokyo23Wards.contains(savedDistrict)) {
      currentUserDistrict = savedDistrict;
    }

    final savedAge = WebMotionHelper.loadLocalData('userAgeGroup');
    if (savedAge.isNotEmpty) currentUserAgeGroup = savedAge;

    final savedTarget = int.tryParse(
      WebMotionHelper.loadLocalData('targetSteps'),
    );
    final isCustomized =
        WebMotionHelper.loadLocalData('targetStepsCustomized') == 'true';
    if (savedTarget != null &&
        savedTarget > 0 &&
        (isCustomized || savedTarget != 8000)) {
      currentTargetSteps = savedTarget;
    }

    final savedHeight = double.tryParse(
      WebMotionHelper.loadLocalData('heightCm'),
    );
    if (savedHeight != null && savedHeight >= 100 && savedHeight <= 220) {
      currentUserHeightCm = savedHeight;
    }

    // 過去履歴の復元（旧ダミー日付を除外）
    final savedHistoryJson = WebMotionHelper.loadLocalData('historyJson');
    if (savedHistoryJson.isNotEmpty) {
      try {
        final decoded = jsonDecode(savedHistoryJson) as List<dynamic>;
        const legacyDummyDates = {'2026/11/24', '2026/11/23', '2026/11/22'};
        pastHistoryLogs = decoded
            .map((e) => Map<String, dynamic>.from(e as Map))
            .where((h) => !legacyDummyDates.contains(h['date'].toString()))
            .toList();
      } catch (_) {}
    }

    final todayKey = _staticTodayString();
    final savedDate = WebMotionHelper.loadLocalData('todayDate');
    final savedSteps =
        int.tryParse(WebMotionHelper.loadLocalData('todaySteps')) ?? 0;
    final savedGps =
        double.tryParse(WebMotionHelper.loadLocalData('gpsMeters')) ?? 0.0;

    if (savedDate.isNotEmpty && savedDate != todayKey) {
      // 日付が変わっていた場合：前日1日分の歩数を過去の歩行履歴に自動アーカイブし、今日を0歩から開始
      if (savedSteps > 0) {
        final prevDateSlash = savedDate.replaceAll('-', '/');
        final alreadyArchived = pastHistoryLogs.any(
          (h) => h['date'].toString() == prevDateSlash,
        );
        if (!alreadyArchived) {
          pastHistoryLogs.insert(0, {
            'date': prevDateSlash,
            'steps': savedSteps,
            'distance': WalkLog.calculateDistanceKm(
              savedSteps,
              gpsMeters: savedGps,
            ),
            'calories': WalkLog.calculateCalories(savedSteps),
            'duration': WalkLog.calculateEstimatedMinutes(savedSteps),
          });
        }
      }
      currentTodaySteps = 0;
      currentGpsDistanceMeters = 0.0;
      WebMotionHelper.saveLocalData('todayDate', todayKey);
      WebMotionHelper.saveLocalData('todaySteps', '0');
      WebMotionHelper.saveLocalData('gpsMeters', '0.0');
    } else {
      // 同じ日の場合：朝からの累計歩数をそのまま継続
      currentTodaySteps = savedSteps >= 0 ? savedSteps : 0;
      currentGpsDistanceMeters = savedGps >= 0 ? savedGps : 0.0;
      if (savedDate.isEmpty) {
        WebMotionHelper.saveLocalData('todayDate', todayKey);
      }
    }

    final savedTeamId = WebMotionHelper.loadLocalData('teamId');
    if (savedTeamId.isNotEmpty) {
      currentTeamId =
          (savedTeamId == '__none__' ||
              savedTeamId == 'team_001' ||
              savedTeamId == 'team_002')
          ? ''
          : savedTeamId;
    }

    // フレンドリストの復元（旧ダミーフレンドを除外）
    final savedFriendsJson = WebMotionHelper.loadLocalData('friendsJson');
    if (savedFriendsJson.isNotEmpty) {
      try {
        final decoded = jsonDecode(savedFriendsJson) as List<dynamic>;
        const legacyDummyFriendIds = {'hanako-11', 'satoru-12', 'ichiro-13'};
        sharedFriendsList = decoded
            .map((e) => Map<String, dynamic>.from(e as Map))
            .where(
              (f) => !legacyDummyFriendIds.contains(f['id'].toString()),
            )
            .toList();
      } catch (_) {}
    }

    // チームリストの復元（旧ダミーチームを除外）
    final savedTeamsJson = WebMotionHelper.loadLocalData('teamsJson');
    if (savedTeamsJson.isNotEmpty) {
      try {
        final decoded = jsonDecode(savedTeamsJson) as List<dynamic>;
        const legacyDummyTeamIds = {'team_001', 'team_002'};
        sharedTeamsList = decoded
            .map((e) => Map<String, dynamic>.from(e as Map))
            .where(
              (m) => !legacyDummyTeamIds.contains((m['teamId'] ?? '').toString()),
            )
            .map((m) {
              return Team(
                teamId: (m['teamId'] ?? '').toString(),
                name: (m['name'] ?? '').toString(),
                district: (m['district'] ?? '渋谷区').toString(),
                description: (m['description'] ?? '').toString(),
                managerUserId: (m['managerUserId'] ?? '').toString(),
                memberCount: (m['memberCount'] as num?)?.toInt() ?? 1,
                totalSteps: (m['totalSteps'] as num?)?.toInt() ?? 0,
                createdAt: DateTime.now(),
                updatedAt: DateTime.now(),
              );
            })
            .toList();
      } catch (_) {}
    }

    upsertRegisteredAccount({
      'accountId': currentAccountId,
      'name': currentUserName,
      'district': currentUserDistrict,
      'ageGroup': currentUserAgeGroup,
      'targetSteps': currentTargetSteps,
      'heightCm': currentUserHeightCm,
      'steps': currentTodaySteps,
    });
  }

  static void markTargetStepsCustomized() {
    WebMotionHelper.saveLocalData('targetStepsCustomized', 'true');
  }

  static void markProfileInitialized() {
    WebMotionHelper.saveLocalData('profileInitialized', 'true');
  }

  static void markTeamTutorialSeen() {
    WebMotionHelper.saveLocalData('teamTutorialSeen', 'true');
  }

  static bool hasSeenTeamTutorial() {
    return WebMotionHelper.loadLocalData('teamTutorialSeen') == 'true';
  }

  static void markTeamPromptSeen() {
    WebMotionHelper.saveLocalData('teamPromptSeen', 'true');
  }

  static bool hasSeenTeamPrompt() {
    return WebMotionHelper.loadLocalData('teamPromptSeen') == 'true';
  }

  /// ローカルのチーム一覧から指定チームのメンバー数を1名減らし、0名になったら削除する（削除時はtrue）
  static bool removeMemberFromLocalTeam(String teamId, int userSteps) {
    if (teamId.isEmpty) return false;
    final idx = sharedTeamsList.indexWhere((t) => t.teamId == teamId);
    if (idx < 0) return false;

    final target = sharedTeamsList[idx];
    final nextCount = (target.memberCount - 1).clamp(0, 9999);
    if (nextCount <= 0) {
      sharedTeamsList.removeAt(idx);
      return true;
    }

    sharedTeamsList[idx] = Team(
      teamId: target.teamId,
      name: target.name,
      district: target.district,
      description: target.description,
      managerUserId: target.managerUserId,
      memberCount: nextCount,
      totalSteps: (target.totalSteps - userSteps).clamp(0, 999999999),
      createdAt: target.createdAt,
      updatedAt: DateTime.now(),
    );
    return false;
  }

  static bool isProfileInitialized() {
    if (WebMotionHelper.loadLocalData('profileInitialized') == 'true') {
      return true;
    }
    final savedName = WebMotionHelper.loadLocalData('userName');
    return savedName.isNotEmpty &&
        savedName != 'ゲスト' &&
        savedName != 'テストユーザー';
  }

  /// 現在のプロフィール・歩数・フレンド・チーム状態をスマホ本体（localStorage）へ即座に自動保存
  static void persistToLocalStorage() {
    WebMotionHelper.saveLocalData('todayDate', _staticTodayString());
    WebMotionHelper.saveLocalData('accountId', currentAccountId);
    WebMotionHelper.saveLocalData('userName', currentUserName);
    WebMotionHelper.saveLocalData('userDistrict', currentUserDistrict);
    WebMotionHelper.saveLocalData('userAgeGroup', currentUserAgeGroup);
    WebMotionHelper.saveLocalData('targetSteps', currentTargetSteps.toString());
    WebMotionHelper.saveLocalData(
      'heightCm',
      currentUserHeightCm != null ? currentUserHeightCm.toString() : '',
    );
    WebMotionHelper.saveLocalData('todaySteps', currentTodaySteps.toString());
    WebMotionHelper.saveLocalData(
      'gpsMeters',
      currentGpsDistanceMeters.toString(),
    );
    WebMotionHelper.saveLocalData(
      'teamId',
      currentTeamId.isEmpty ? '__none__' : currentTeamId,
    );

    try {
      WebMotionHelper.saveLocalData(
        'friendsJson',
        jsonEncode(sharedFriendsList),
      );
      WebMotionHelper.saveLocalData(
        'historyJson',
        jsonEncode(pastHistoryLogs),
      );
      final teamsSerializable = sharedTeamsList
          .map(
            (t) => {
              'teamId': t.teamId,
              'name': t.name,
              'district': t.district,
              'description': t.description,
              'managerUserId': t.managerUserId,
              'memberCount': t.memberCount,
              'totalSteps': t.totalSteps,
            },
          )
          .toList();
      WebMotionHelper.saveLocalData(
        'teamsJson',
        jsonEncode(teamsSerializable),
      );
    } catch (_) {}

    upsertRegisteredAccount({
      'accountId': currentAccountId,
      'name': currentUserName,
      'district': currentUserDistrict,
      'ageGroup': currentUserAgeGroup,
      'targetSteps': currentTargetSteps,
      'heightCm': currentUserHeightCm,
      'steps': currentTodaySteps,
    });
  }

  /// ホーム画面の表彰台とランキング画面で共通使用するリアルタイム23区ランキング計算
  /// ダミーの23区データは使わず、実際のユーザーの距離・歩数のみを加算する
  static List<WardRanking> computeRealtimeWardRankings() {
    final mySteps = currentTodaySteps;
    final myDistrict = currentUserDistrict;
    final myDistKm = WalkLog.calculateDistanceKm(mySteps);
    final rawList = <WardRanking>[];

    for (final district in tokyo23Wards) {
      final isMyWard = district == myDistrict;
      final wardSteps = isMyWard ? mySteps : 0;
      final wardDistKm = isMyWard ? myDistKm : 0.0;
      final wardRate = isMyWard && currentTargetSteps > 0
          ? ((mySteps / currentTargetSteps) * 100.0).clamp(0.0, 100.0)
          : 0.0;

      rawList.add(
        WardRanking(
          rank: 0,
          district: district,
          achievementRate: wardRate,
          totalSteps: wardSteps,
          totalDistanceKm: wardDistKm,
          participantCount: isMyWard ? 1 : 0,
        ),
      );
    }

    rawList.sort((a, b) {
      final distCmp = b.totalDistanceKm.compareTo(a.totalDistanceKm);
      if (distCmp != 0) return distCmp;
      final stepCmp = b.totalSteps.compareTo(a.totalSteps);
      if (stepCmp != 0) return stepCmp;
      // 0km同士のときは自分の区を先頭に表示する
      if (a.district == myDistrict && b.district != myDistrict) return -1;
      if (b.district == myDistrict && a.district != myDistrict) return 1;
      return a.district.compareTo(b.district);
    });

    return [
      for (var i = 0; i < rawList.length; i++)
        WardRanking(
          rank: i + 1,
          district: rawList[i].district,
          achievementRate: rawList[i].achievementRate,
          totalSteps: rawList[i].totalSteps,
          totalDistanceKm: rawList[i].totalDistanceKm,
          participantCount: rawList[i].participantCount,
        ),
    ];
  }

  /// システムに登録されている実在ユーザーアカウント台帳（実ユーザーのみ保持）
  static final List<Map<String, dynamic>> registeredAccounts = [];

  /// アカウントIDまたは名前で実在する登録済みアカウントを検索（存在しない場合は null）
  static Future<Map<String, dynamic>?> findRegisteredAccount(
    String query,
  ) async {
    final normalized = query.trim().replaceAll('　', ' ');
    if (normalized.isEmpty) return null;
    final noSpaceQuery = normalized.replaceAll(' ', '').toLowerCase();

    try {
      final snap = await FirebaseFirestore.instance
          .collection('users')
          .get()
          .timeout(const Duration(milliseconds: 1000));
      for (final doc in snap.docs) {
        final data = doc.data();
        final id = (data['accountId'] ?? doc.id).toString();
        final name = (data['name'] ?? data['displayName'] ?? '').toString();
        if (id.toLowerCase() == noSpaceQuery ||
            name.replaceAll(' ', '').replaceAll('　', '').toLowerCase() ==
                noSpaceQuery) {
          final found = <String, dynamic>{
            'accountId': id,
            'name': name.isEmpty ? id : name,
            'district': (data['district'] ?? '渋谷区').toString(),
            'ageGroup': (data['ageGroup'] ?? '70代').toString(),
            'targetSteps': (data['targetSteps'] as num?)?.toInt() ?? 4000,
            'heightCm': (data['heightCm'] as num?)?.toDouble(),
            'steps': (data['todaySteps'] as num?)?.toInt() ?? 0,
          };
          upsertRegisteredAccount(found);
          return found;
        }
      }
    } catch (_) {}

    for (final acc in registeredAccounts) {
      final id = (acc['accountId'] ?? '').toString().toLowerCase();
      final name = (acc['name'] ?? '')
          .toString()
          .replaceAll(' ', '')
          .replaceAll('　', '')
          .toLowerCase();
      if (id == noSpaceQuery || name == noSpaceQuery) {
        return acc;
      }
    }

    return null;
  }

  static void upsertRegisteredAccount(Map<String, dynamic> account) {
    final id = account['accountId'].toString();
    final idx = registeredAccounts.indexWhere(
      (a) => a['accountId'].toString().toLowerCase() == id.toLowerCase(),
    );
    if (idx >= 0) {
      registeredAccounts[idx] = {...registeredAccounts[idx], ...account};
    } else {
      registeredAccounts.insert(0, account);
    }
  }

  Stream<StepCount> get stepCountStream => Pedometer.stepCountStream;

  Future<bool> requestPermission() async {
    try {
      PermissionStatus status = await Permission.activityRecognition.request();

      if (status.isDenied) {
        status = await Permission.sensors.request();
      }

      return status.isGranted;
    } catch (_) {
      return false;
    }
  }

  String get currentUserId => currentAccountId;

  String getTodayDateString() {
    final now = DateTime.now();
    final y = now.year.toString().padLeft(4, '0');
    final m = now.month.toString().padLeft(2, '0');
    final d = now.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  static WalkLog buildDummyEmptyLog() {
    return WalkLog(
      walkLogId: '',
      userId: currentAccountId,
      district: currentUserDistrict,
      date: _staticTodayString(),
      steps: currentTodaySteps,
      distanceKm: WalkLog.calculateDistanceKm(currentTodaySteps),
      caloriesKcal: WalkLog.calculateCalories(currentTodaySteps),
      durationMinutes: WalkLog.calculateEstimatedMinutes(currentTodaySteps),
      speedMetersPerMin: 0,
      createdAt: DateTime.now(),
    );
  }

  Future<WalkLog> saveWalkLog({
    required int steps,
    int? actualSeconds,
    String? district,
  }) async {
    currentTodaySteps = steps;
    persistToLocalStorage();

    final userId = currentUserId;
    final dateStr = getTodayDateString();
    final docId = '${userId}_$dateStr';

    final distanceKm = WalkLog.calculateDistanceKm(steps);
    final caloriesKcal = WalkLog.calculateCalories(steps);
    final durationMinutes = WalkLog.calculateEstimatedMinutes(
      steps,
      actualSeconds: actualSeconds,
    );
    final speedMetersPerMin = WalkLog.calculateSpeedMetersPerMin(
      distanceKm,
      durationMinutes,
    );

    final userDistrict = district ?? currentUserDistrict;

    final walkLog = WalkLog(
      walkLogId: docId,
      userId: userId,
      teamId: currentTeamId.isEmpty ? null : currentTeamId,
      district: userDistrict,
      date: dateStr,
      steps: steps,
      distanceKm: distanceKm,
      caloriesKcal: caloriesKcal,
      durationMinutes: durationMinutes,
      speedMetersPerMin: speedMetersPerMin,
      createdAt: DateTime.now(),
    );

    await _firestore
        .collection('walkLogs')
        .doc(docId)
        .set(walkLog.toMap(), SetOptions(merge: true));

    await _firestore.collection('users').doc(userId).set({
      'userId': userId,
      'accountId': currentAccountId,
      'name': currentUserName,
      'displayName': currentUserName,
      'district': userDistrict,
      'ageGroup': currentUserAgeGroup,
      'targetSteps': currentTargetSteps,
      'heightCm': currentUserHeightCm,
      'teamId': currentTeamId.isEmpty ? null : currentTeamId,
      'todaySteps': steps,
      'totalSteps': steps,
      'totalDistanceKm': double.parse(distanceKm.toStringAsFixed(2)),
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));

    return walkLog;
  }
}
