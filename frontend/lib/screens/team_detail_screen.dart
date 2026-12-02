import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../models/team.dart';
import '../services/team_service.dart';
import '../services/walk_log_service.dart';
import '../theme/app_theme.dart';

class TeamDetailScreen extends StatefulWidget {
  final Team team;
  final String currentUserId;
  final VoidCallback? onTeamUpdated;

  const TeamDetailScreen({
    super.key,
    required this.team,
    required this.currentUserId,
    this.onTeamUpdated,
  });

  @override
  State<TeamDetailScreen> createState() => _TeamDetailScreenState();
}

class _TeamDetailScreenState extends State<TeamDetailScreen> {
  final TeamService _teamService = TeamService();
  final TextEditingController _chatController = TextEditingController();
  late Team _currentTeam;

  @override
  void initState() {
    super.initState();
    _currentTeam = widget.team;
  }

  @override
  void dispose() {
    _chatController.dispose();
    super.dispose();
  }

  Future<void> _sendChatMessage() async {
    final text = _chatController.text.trim();
    if (text.isEmpty) return;
    _chatController.clear();

    try {
      await FirebaseFirestore.instance
          .collection('teams')
          .doc(_currentTeam.teamId)
          .collection('messages')
          .add({
            'senderId': WalkLogService.currentAccountId,
            'senderName': WalkLogService.currentUserName,
            'text': text,
            'createdAt': FieldValue.serverTimestamp(),
          });
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('メッセージの送信に失敗しました'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  void _toggleJoinTeam() {
    final isJoined = WalkLogService.currentTeamId == _currentTeam.teamId;
    final mySteps = WalkLogService.currentTodaySteps;

    if (isJoined) {
      // 参加中のチームから退会する
      final updated = Team(
        teamId: _currentTeam.teamId,
        name: _currentTeam.name,
        district: _currentTeam.district,
        description: _currentTeam.description,
        managerUserId: _currentTeam.managerUserId,
        memberCount: (_currentTeam.memberCount - 1).clamp(0, 9999),
        totalSteps: (_currentTeam.totalSteps - mySteps).clamp(0, 999999999),
        createdAt: _currentTeam.createdAt,
        updatedAt: DateTime.now(),
      );

      setState(() {
        _currentTeam = updated;
        WalkLogService.currentTeamId = '';
      });
      _updateSharedList(updated);
      WalkLogService.persistToLocalStorage();
      widget.onTeamUpdated?.call();

      _teamService
          .leaveTeam(
            teamId: _currentTeam.teamId,
            userId: widget.currentUserId,
            userSteps: mySteps,
          )
          .catchError((_) {});

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('「${_currentTeam.name}」から退会しました'),
          backgroundColor: Colors.blueGrey,
        ),
      );
    } else {
      // 別のチームに参加していた場合は前のチームの人数を-1してから新チームに参加
      final prevTeamId = WalkLogService.currentTeamId;
      if (prevTeamId.isNotEmpty && prevTeamId != _currentTeam.teamId) {
        final prevIdx = WalkLogService.sharedTeamsList.indexWhere(
          (t) => t.teamId == prevTeamId,
        );
        if (prevIdx >= 0) {
          final prev = WalkLogService.sharedTeamsList[prevIdx];
          WalkLogService.sharedTeamsList[prevIdx] = Team(
            teamId: prev.teamId,
            name: prev.name,
            district: prev.district,
            description: prev.description,
            managerUserId: prev.managerUserId,
            memberCount: (prev.memberCount - 1).clamp(0, 9999),
            totalSteps: (prev.totalSteps - mySteps).clamp(0, 999999999),
            createdAt: prev.createdAt,
            updatedAt: DateTime.now(),
          );
        }
      }

      final updated = Team(
        teamId: _currentTeam.teamId,
        name: _currentTeam.name,
        district: _currentTeam.district,
        description: _currentTeam.description,
        managerUserId: _currentTeam.managerUserId,
        memberCount: _currentTeam.memberCount + 1,
        totalSteps: _currentTeam.totalSteps + mySteps,
        createdAt: _currentTeam.createdAt,
        updatedAt: DateTime.now(),
      );

      setState(() {
        _currentTeam = updated;
        WalkLogService.currentTeamId = _currentTeam.teamId;
      });
      _updateSharedList(updated);
      WalkLogService.persistToLocalStorage();
      widget.onTeamUpdated?.call();

      if (prevTeamId.isNotEmpty && prevTeamId != _currentTeam.teamId) {
        _teamService
            .leaveTeam(
              teamId: prevTeamId,
              userId: widget.currentUserId,
              userSteps: mySteps,
            )
            .catchError((_) {});
      }
      _teamService
          .joinTeam(
            teamId: _currentTeam.teamId,
            userId: widget.currentUserId,
            userSteps: mySteps,
          )
          .catchError((_) {});

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('✅ 「${_currentTeam.name}」に参加しました！'),
          backgroundColor: AppTheme.primaryColor,
        ),
      );
    }
  }

  void _updateSharedList(Team updated) {
    final idx = WalkLogService.sharedTeamsList.indexWhere(
      (t) => t.teamId == updated.teamId,
    );
    if (idx >= 0) {
      WalkLogService.sharedTeamsList[idx] = updated;
    }
  }

  @override
  Widget build(BuildContext context) {
    final isManager = _currentTeam.managerUserId == widget.currentUserId;
    final isJoined = WalkLogService.currentTeamId == _currentTeam.teamId;

    return Scaffold(
      appBar: AppBar(title: const Text('チーム詳細')),
      body: Column(
        children: [
          Expanded(
            child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
              stream: FirebaseFirestore.instance
                  .collection('users')
                  .where('teamId', isEqualTo: _currentTeam.teamId)
                  .snapshots(),
              builder: (context, memberSnap) {
                final members = memberSnap.data?.docs ?? [];
                final liveMemberCount =
                    memberSnap.hasData ? members.length : _currentTeam.memberCount;
                final liveTotalSteps = memberSnap.hasData
                    ? members.fold<int>(
                        0,
                        (acc, d) =>
                            acc +
                            ((d.data()['todaySteps'] as num?)?.toInt() ?? 0),
                      )
                    : _currentTeam.totalSteps;

                return ListView(
                  padding: const EdgeInsets.all(16.0),
                  children: [
                    // 1. チーム基本情報カード
                    Card(
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(18.0),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Expanded(
                                  child: Text(
                                    _currentTeam.name,
                                    style: const TextStyle(
                                      fontSize: 22,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                                if (isJoined)
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 4,
                                    ),
                                    decoration: BoxDecoration(
                                      color: AppTheme.primaryColor,
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    child: const Text(
                                      '参加中',
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontSize: 12,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  )
                                else if (isManager)
                                  const Chip(
                                    label: Text(
                                      '作成者',
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontSize: 12,
                                      ),
                                    ),
                                    backgroundColor: Colors.blue,
                                  ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(
                              '活動地域: ${_currentTeam.district}',
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: Colors.grey[700],
                              ),
                            ),
                            const Divider(height: 20),
                            Text(
                              _currentTeam.description,
                              style: const TextStyle(fontSize: 15),
                            ),
                            const Divider(height: 20),
                            Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      const Text(
                                        'メンバー数',
                                        style: TextStyle(
                                          color: Colors.grey,
                                          fontSize: 13,
                                        ),
                                      ),
                                      Text(
                                        '$liveMemberCount 名',
                                        style: const TextStyle(
                                          fontSize: 20,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      const Text(
                                        '本日のチーム合計歩数',
                                        style: TextStyle(
                                          color: Colors.grey,
                                          fontSize: 13,
                                        ),
                                      ),
                                      Text(
                                        '$liveTotalSteps 歩',
                                        style: const TextStyle(
                                          fontSize: 20,
                                          fontWeight: FontWeight.bold,
                                          color: Colors.green,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 16),
                            SizedBox(
                              width: double.infinity,
                              child: isJoined
                                  ? OutlinedButton.icon(
                                      onPressed: _toggleJoinTeam,
                                      icon: const Icon(Icons.check_circle),
                                      style: OutlinedButton.styleFrom(
                                        foregroundColor: Colors.red.shade700,
                                        side: BorderSide(
                                          color: Colors.red.shade300,
                                        ),
                                        padding: const EdgeInsets.symmetric(
                                          vertical: 12,
                                        ),
                                      ),
                                      label: const Text(
                                        '現在このチームに参加中（退会する）',
                                        style: TextStyle(
                                          fontSize: 15,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    )
                                  : ElevatedButton.icon(
                                      onPressed: _toggleJoinTeam,
                                      icon: const Icon(Icons.group_add),
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: AppTheme.primaryColor,
                                        foregroundColor: Colors.white,
                                        padding: const EdgeInsets.symmetric(
                                          vertical: 12,
                                        ),
                                      ),
                                      label: const Text(
                                        'このチームに参加する',
                                        style: TextStyle(
                                          fontSize: 16,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ),
                            ),
                          ],
                        ),
                      ),
                    ),

                    const SizedBox(height: 12),

                    // 2. 参加メンバー一覧カード
                    Card(
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(16.0),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '👥 参加メンバー（$liveMemberCount名）',
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            const SizedBox(height: 8),
                            if (members.isEmpty)
                              const Text(
                                'まだメンバーがいません',
                                style: TextStyle(
                                  fontSize: 14,
                                  color: Colors.black54,
                                ),
                              )
                            else
                              for (final doc in members)
                                Padding(
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 4),
                                  child: Row(
                                    children: [
                                      const Icon(
                                        Icons.person,
                                        size: 20,
                                        color: AppTheme.primaryColor,
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          '${doc.data()['name'] ?? doc.data()['displayName'] ?? 'ユーザー'}（${doc.data()['district'] ?? ''}）',
                                          style: const TextStyle(
                                            fontSize: 15,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ),
                                      Text(
                                        '${(doc.data()['todaySteps'] as num?)?.toInt() ?? 0}歩',
                                        style: const TextStyle(
                                          fontSize: 14,
                                          fontWeight: FontWeight.bold,
                                          color: AppTheme.primaryColor,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                          ],
                        ),
                      ),
                    ),

                    const SizedBox(height: 12),

                    // 3. チームチャット欄カード
                    Card(
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(16.0),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              '💬 チームチャット',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            const SizedBox(height: 8),
                            StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                              stream: FirebaseFirestore.instance
                                  .collection('teams')
                                  .doc(_currentTeam.teamId)
                                  .collection('messages')
                                  .orderBy('createdAt', descending: false)
                                  .snapshots(),
                              builder: (context, chatSnap) {
                                final docs = chatSnap.data?.docs ?? [];
                                if (docs.isEmpty) {
                                  return const Padding(
                                    padding: EdgeInsets.symmetric(vertical: 16),
                                    child: Center(
                                      child: Text(
                                        'まだメッセージはありません。\n最初のあいさつを送ってみましょう！',
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          fontSize: 13,
                                          color: Colors.black54,
                                        ),
                                      ),
                                    ),
                                  );
                                }
                                return Column(
                                  children: [
                                    for (final msgDoc in docs)
                                      _buildChatBubble(msgDoc.data()),
                                  ],
                                );
                              },
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),

          // 4. チャット入力バー（画面下部固定）
          SafeArea(
            top: false,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: Colors.white,
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.08),
                    blurRadius: 4,
                    offset: const Offset(0, -1),
                  ),
                ],
              ),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _chatController,
                      style: const TextStyle(fontSize: 15),
                      decoration: InputDecoration(
                        hintText: 'チームにメッセージを送る...',
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(24),
                        ),
                      ),
                      onSubmitted: (_) => _sendChatMessage(),
                    ),
                  ),
                  const SizedBox(width: 8),
                  CircleAvatar(
                    backgroundColor: AppTheme.primaryColor,
                    child: IconButton(
                      icon: const Icon(Icons.send, color: Colors.white),
                      onPressed: _sendChatMessage,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildChatBubble(Map<String, dynamic> data) {
    final senderId = (data['senderId'] ?? '').toString();
    final senderName = (data['senderName'] ?? 'ユーザー').toString();
    final text = (data['text'] ?? '').toString();
    final isMe = senderId == WalkLogService.currentAccountId;

    return Align(
      alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        constraints: const BoxConstraints(maxWidth: 260),
        decoration: BoxDecoration(
          color: isMe ? Colors.green.shade100 : Colors.grey.shade200,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          crossAxisAlignment:
              isMe ? CrossAxisAlignment.end : CrossAxisAlignment.start,
          children: [
            if (!isMe)
              Text(
                senderName,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                  color: Colors.grey.shade700,
                ),
              ),
            Text(
              text,
              style: const TextStyle(fontSize: 15, color: Colors.black87),
            ),
          ],
        ),
      ),
    );
  }
}
