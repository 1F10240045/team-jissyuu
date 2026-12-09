import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../constants/dummy_data.dart';
import '../models/walk_log.dart';
import '../services/ranking_service.dart';
import '../services/walk_log_service.dart';

class RankingScreen extends StatefulWidget {
  const RankingScreen({super.key});

  @override
  State<RankingScreen> createState() => _RankingScreenState();
}

class _RankingScreenState extends State<RankingScreen> {
  final RankingService _rankingService = RankingService();
  StreamSubscription<List<WardRanking>>? _wardSub;

  bool _isLoading = true;
  DateTime _selectedMonth = DateTime(DateTime.now().year, DateTime.now().month);
  List<WardRanking> _wardRankings = [];
  List<MemberRanking> _memberRankings = [];

  bool get _isCurrentMonth {
    final now = DateTime.now();
    return _selectedMonth.year == now.year &&
        _selectedMonth.month == now.month;
  }

  String _formatDate(DateTime dt) {
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  void _changeMonth(int delta) {
    final next = DateTime(_selectedMonth.year, _selectedMonth.month + delta);
    final now = DateTime.now();
    final currentMonth = DateTime(now.year, now.month);
    if (next.isAfter(currentMonth)) return;
    setState(() {
      _selectedMonth = next;
    });
    _loadRankings();
  }

  @override
  void initState() {
    super.initState();
    _loadRankings();
    _wardSub = _rankingService.watchTodayWardRankings().listen(
      (_) async {
        if (!mounted || !_isCurrentMonth) return;
        try {
          final startDate =
              DateTime(_selectedMonth.year, _selectedMonth.month, 1);
          final endDate =
              DateTime(_selectedMonth.year, _selectedMonth.month + 1, 0);
          final updated = await _rankingService
              .getWardRankings(startDate: startDate, endDate: endDate)
              .timeout(const Duration(seconds: 2));
          if (!mounted || !_isCurrentMonth || updated.isEmpty) return;
          setState(() {
            _wardRankings = updated;
          });
        } catch (_) {}
      },
      onError: (_) {},
    );
  }

  @override
  void dispose() {
    _wardSub?.cancel();
    super.dispose();
  }

  /// 選択された月（1日〜末日）の23区・フレンドランキングをFirestoreから算出
  Future<void> _loadRankings() async {
    setState(() {
      _isLoading = true;
    });

    final mySteps = WalkLogService.currentTodaySteps;
    final myDistrict = WalkLogService.currentUserDistrict;
    final myName = WalkLogService.currentUserName;
    final startDate = DateTime(_selectedMonth.year, _selectedMonth.month, 1);
    final endDate = DateTime(_selectedMonth.year, _selectedMonth.month + 1, 0);
    final startStr = _formatDate(startDate);
    final endStr = _formatDate(endDate);

    List<WardRanking> resolvedWards = [];
    List<MemberRanking> resolvedMembers = [];

    // 1. Firestoreから選択月の23区ランキングを取得
    try {
      final firestoreWards = await _rankingService
          .getWardRankings(startDate: startDate, endDate: endDate)
          .timeout(const Duration(seconds: 2));

      if (firestoreWards.isNotEmpty) {
        resolvedWards = firestoreWards;
      }
    } catch (_) {
      // 未接続時のフォールバック
    }

    // 2. 23区ランキングのフォールバック構築
    if (resolvedWards.isEmpty) {
      resolvedWards = _isCurrentMonth
          ? WalkLogService.computeRealtimeWardRankings()
          : [
              for (var i = 0; i < tokyo23Wards.length; i++)
                WardRanking(
                  rank: i + 1,
                  district: tokyo23Wards[i],
                  achievementRate: 0.0,
                  totalSteps: 0,
                  totalDistanceKm: 0.0,
                  participantCount: 0,
                ),
            ];
    }

    // 3. フレンド・メンバーランキングの構築（承認済みフレンド＋自分自身の選択月合計歩数）
    final myId = WalkLogService.currentAccountId;
    final friendsMap = <String, Map<String, dynamic>>{};

    for (final f in WalkLogService.sharedFriendsList) {
      final fid = (f['id'] ?? '').toString();
      if (fid.isNotEmpty && fid != myId) {
        friendsMap[fid] = {
          ...Map<String, dynamic>.from(f),
          'steps': 0,
        };
      }
    }

    int resolvedMyMonthSteps = _isCurrentMonth ? mySteps : 0;

    try {
      final reqSnap = await FirebaseFirestore.instance
          .collection('friendRequests')
          .where('participants', arrayContains: myId)
          .get()
          .timeout(const Duration(seconds: 2));

      for (final doc in reqSnap.docs) {
        final data = doc.data();
        if (data['status'] != 'accepted') continue;
        final fromId = (data['fromId'] ?? '').toString();
        final toId = (data['toId'] ?? '').toString();
        final isFromMe = fromId == myId;
        final partnerId = isFromMe ? toId : fromId;
        if (partnerId.isEmpty || partnerId == myId) continue;

        final partnerName =
            (isFromMe ? data['toName'] : data['fromName'] ?? partnerId)
                .toString();
        final partnerDistrict =
            (isFromMe ? data['toDistrict'] : data['fromDistrict'] ?? '渋谷区')
                .toString();

        friendsMap[partnerId] = {
          'id': partnerId,
          'name': partnerName,
          'district': partnerDistrict,
          'steps': 0,
        };
      }

      // 選択月の walkLogs を取得して各メンバーの月間合計歩数を算出
      final logsSnap = await FirebaseFirestore.instance
          .collection('walkLogs')
          .where('date', isGreaterThanOrEqualTo: startStr)
          .where('date', isLessThanOrEqualTo: endStr)
          .get()
          .timeout(const Duration(seconds: 2));

      final monthlyStepsByUser = <String, int>{};
      final todayStr = _formatDate(DateTime.now());
      int todayLoggedMySteps = 0;

      for (final doc in logsSnap.docs) {
        final d = doc.data();
        final uid = (d['userId'] ?? '').toString();
        final steps = (d['steps'] as num?)?.toInt() ?? 0;
        final date = (d['date'] ?? '').toString();
        monthlyStepsByUser[uid] = (monthlyStepsByUser[uid] ?? 0) + steps;
        if (uid == myId && date == todayStr) {
          todayLoggedMySteps = steps;
        }
      }

      if (_isCurrentMonth) {
        final baseMySteps = monthlyStepsByUser[myId] ?? 0;
        resolvedMyMonthSteps = mySteps > todayLoggedMySteps
            ? baseMySteps - todayLoggedMySteps + mySteps
            : (baseMySteps > mySteps ? baseMySteps : mySteps);
      } else {
        resolvedMyMonthSteps = monthlyStepsByUser[myId] ?? 0;
      }

      // 承認済みフレンドの最新名前・区と月間合計歩数を同期
      for (final fid in friendsMap.keys.toList()) {
        friendsMap[fid]!['steps'] = monthlyStepsByUser[fid] ?? 0;
        final userDoc = await FirebaseFirestore.instance
            .collection('users')
            .doc(fid)
            .get()
            .timeout(const Duration(seconds: 1));
        if (userDoc.exists && userDoc.data() != null) {
          final u = userDoc.data()!;
          final uName = (u['name'] ?? u['displayName'] ?? '').toString();
          if (uName.isNotEmpty) friendsMap[fid]!['name'] = uName;
          final uDist = (u['district'] ?? '').toString();
          if (uDist.isNotEmpty) friendsMap[fid]!['district'] = uDist;
        }
      }
    } catch (_) {}

    final tempMembers = <MemberRanking>[
      for (final friend in friendsMap.values)
        MemberRanking(
          rank: 0,
          userId: (friend['id'] ?? '').toString(),
          name: (friend['name'] ?? '').toString(),
          district: (friend['district'] ?? '渋谷区').toString(),
          steps: (friend['steps'] as num?)?.toInt() ?? 0,
        ),
      MemberRanking(
        rank: 0,
        userId: myId,
        name: '$myName（あなた）',
        district: myDistrict,
        steps: resolvedMyMonthSteps,
      ),
    ];

    tempMembers.sort((a, b) {
      final stepCmp = b.steps.compareTo(a.steps);
      if (stepCmp != 0) return stepCmp;
      // 同歩数のときは自分を上位に表示
      if (a.userId == myId && b.userId != myId) return -1;
      if (b.userId == myId && a.userId != myId) return 1;
      return a.name.compareTo(b.name);
    });

    resolvedMembers = [
      for (var i = 0; i < tempMembers.length; i++)
        MemberRanking(
          rank: i + 1,
          userId: tempMembers[i].userId,
          name: tempMembers[i].name,
          district: tempMembers[i].district,
          steps: tempMembers[i].steps,
        ),
    ];

    if (!mounted) return;
    setState(() {
      _wardRankings = resolvedWards;
      _memberRankings = resolvedMembers;
      _isLoading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text(
            'ランキング',
            style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
          ),
          backgroundColor: Colors.amber.shade700,
          foregroundColor: Colors.white,
          bottom: const TabBar(
            indicatorColor: Colors.white,
            indicatorWeight: 4,
            labelColor: Colors.white,
            unselectedLabelColor: Colors.white70,
            labelStyle: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
            tabs: [
              Tab(text: '23区対抗'),
              Tab(text: 'フレンド・メンバー'),
            ],
          ),
        ),
        backgroundColor: const Color(0xFFF4F6F9),
        body: Column(
          children: [
            // 月別切り替えバー
            Container(
              color: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  IconButton(
                    icon: const Icon(Icons.chevron_left, size: 28),
                    tooltip: '前の月',
                    onPressed: () => _changeMonth(-1),
                  ),
                  Text(
                    '${_selectedMonth.year}年${_selectedMonth.month}月${_isCurrentMonth ? '（今月）' : ''}',
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.bold,
                      color: Colors.black87,
                    ),
                  ),
                  IconButton(
                    icon: Icon(
                      Icons.chevron_right,
                      size: 28,
                      color: _isCurrentMonth ? Colors.grey.shade300 : null,
                    ),
                    tooltip: '次の月',
                    onPressed: _isCurrentMonth ? null : () => _changeMonth(1),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: _isLoading
                  ? const Center(child: CircularProgressIndicator())
                  : TabBarView(
                      children: [
                        _buildWardRankingTab(_wardRankings),
                        _buildMemberRankingTab(_memberRankings),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildWardRankingTab(List<WardRanking> wardList) {
    if (wardList.isEmpty) {
      return const Center(child: Text('ランキングデータがありません'));
    }

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _buildPodiumHeader(wardList),
        const SizedBox(height: 20),
        const Text(
          '全23区 順位一覧',
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 10),
        ...wardList.map((ward) => _buildWardTile(ward)),
      ],
    );
  }

  Widget _buildPodiumHeader(List<WardRanking> wardList) {
    if (wardList.length < 3) {
      return const SizedBox();
    }

    final first = wardList[0];
    final second = wardList[1];
    final third = wardList[2];
    final maxDist = first.totalDistanceKm;
    double calcBarH(double dist) {
      if (maxDist <= 0) return 44.0;
      return 44.0 + 76.0 * (dist / maxDist).clamp(0.0, 1.0);
    }

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: const [BoxShadow(color: Colors.black12, blurRadius: 4)],
      ),
      child: Column(
        children: [
          const Text(
            '🏆 23区 トップ3 🏆',
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.bold,
              color: Colors.amber,
            ),
          ),
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              _buildPodiumItem(
                second.district,
                '2位',
                Colors.grey.shade400,
                calcBarH(second.totalDistanceKm),
              ),
              _buildPodiumItem(
                first.district,
                '1位',
                Colors.amber,
                calcBarH(first.totalDistanceKm),
              ),
              _buildPodiumItem(
                third.district,
                '3位',
                Colors.brown.shade300,
                calcBarH(third.totalDistanceKm),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildPodiumItem(
    String name,
    String rankText,
    Color color,
    double height,
  ) {
    return Column(
      children: [
        Icon(Icons.emoji_events, color: color, size: height > 100 ? 36 : 28),
        const SizedBox(height: 4),
        SizedBox(
          width: 95,
          child: Text(
            name,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
          ),
        ),
        const SizedBox(height: 6),
        Container(
          width: 80,
          height: height,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.2),
            border: Border.all(color: color, width: 2),
            borderRadius: const BorderRadius.vertical(top: Radius.circular(8)),
          ),
          child: Text(
            rankText,
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.bold,
              color: color,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildWardTile(WardRanking ward) {
    final bool isMyWard = ward.district == WalkLogService.currentUserDistrict;

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      color: isMyWard ? Colors.amber.shade50 : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: isMyWard
            ? BorderSide(color: Colors.amber.shade700, width: 2)
            : BorderSide.none,
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            SizedBox(
              width: 52,
              child: Text(
                '${ward.rank}位',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: isMyWard ? Colors.amber.shade900 : Colors.black87,
                ),
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    isMyWard ? '${ward.district}（あなたの区）' : ward.district,
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '参加人数 ${ward.participantCount}人',
                    style: const TextStyle(fontSize: 13, color: Colors.grey),
                  ),
                ],
              ),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  '${ward.totalDistanceKm.toStringAsFixed(2)} km',
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: Colors.blueAccent,
                  ),
                ),
                Text(
                  '累計 ${ward.totalSteps}歩',
                  style: const TextStyle(fontSize: 14, color: Colors.grey),
                ),
                Text(
                  '達成率 ${ward.achievementRate.toStringAsFixed(1)}%',
                  style: const TextStyle(fontSize: 13, color: Colors.grey),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMemberRankingTab(List<MemberRanking> memberList) {
    if (memberList.isEmpty) {
      return const Center(child: Text('メンバーが登録されていません'));
    }

    final myId = WalkLogService.currentAccountId;
    final myEntry = memberList.firstWhere(
      (m) => m.userId == myId || m.userId == 'current_user',
      orElse: () => MemberRanking(
        rank: 1,
        userId: myId,
        name: WalkLogService.currentUserName,
        district: WalkLogService.currentUserDistrict,
        steps: WalkLogService.currentTodaySteps,
      ),
    );

    return Column(
      children: [
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: memberList.length,
            itemBuilder: (context, index) {
              final member = memberList[index];
              final isMe =
                  member.userId == myId || member.userId == 'current_user';

              return Card(
                margin: const EdgeInsets.only(bottom: 10),
                color: isMe ? Colors.lightBlue.shade50 : Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: isMe
                      ? BorderSide(color: Colors.blue.shade400, width: 2)
                      : BorderSide.none,
                ),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 48,
                        child: Text(
                          '${member.rank}位',
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      CircleAvatar(
                        backgroundColor: isMe
                            ? Colors.blue.shade300
                            : Colors.grey.shade300,
                        child: Icon(
                          Icons.person,
                          color: isMe ? Colors.white : Colors.grey.shade700,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              member.name,
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: isMe
                                    ? FontWeight.bold
                                    : FontWeight.normal,
                              ),
                            ),
                            Text(
                              member.district,
                              style: const TextStyle(
                                fontSize: 14,
                                color: Colors.grey,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Text(
                        '${member.steps} 歩',
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                          color: isMe ? Colors.blue.shade800 : Colors.black87,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
        // 下部固定バー：自分の現在の順位と歩数
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          color: Colors.blue.shade800,
          child: SafeArea(
            top: false,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'あなたの現在順位: ${myEntry.rank}位 (${myEntry.district})',
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                ),
                Text(
                  '${myEntry.steps} 歩',
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
