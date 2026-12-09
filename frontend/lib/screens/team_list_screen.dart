import 'package:flutter/material.dart';

import '../models/team.dart';
import '../services/walk_log_service.dart';
import '../theme/app_theme.dart';
import '../widgets/team_tutorial_dialog.dart';

class TeamListScreen extends StatefulWidget {
  final List<Team> teams;
  final Function(Team) onSelectTeam;
  final VoidCallback onCreateNew;

  const TeamListScreen({
    super.key,
    required this.teams,
    required this.onSelectTeam,
    required this.onCreateNew,
  });

  @override
  State<TeamListScreen> createState() => _TeamListScreenState();
}

class _TeamListScreenState extends State<TeamListScreen> {
  @override
  void initState() {
    super.initState();
    // 初回表示時のみチームの作り方チュートリアルを自動表示する
    if (!WalkLogService.hasSeenTeamTutorial()) {
      WalkLogService.markTeamTutorialSeen();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        TeamTutorialDialog.show(
          context,
          onStartCreate: widget.onCreateNew,
        );
      });
    }
  }

  void _openTutorial() {
    TeamTutorialDialog.show(
      context,
      onStartCreate: widget.onCreateNew,
    );
  }

  @override
  Widget build(BuildContext context) {
    final teams = widget.teams;
    return Scaffold(
      appBar: AppBar(
        title: const Text('チーム一覧'),
        actions: [
          TextButton.icon(
            onPressed: _openTutorial,
            icon: const Icon(Icons.help_outline, color: Colors.white),
            label: const Text(
              '作り方',
              style: TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.add),
            onPressed: widget.onCreateNew,
            tooltip: '新規作成',
          ),
        ],
      ),
      body: teams.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24.0),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.groups_outlined,
                        size: 64, color: Colors.grey.shade400),
                    const SizedBox(height: 12),
                    const Text(
                      'まだチームがありません',
                      style:
                          TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      '同じ地域の仲間とチームを作って、\n毎日のウォーキングを楽しく続けましょう！',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 14, color: Colors.black54),
                    ),
                    const SizedBox(height: 20),
                    ElevatedButton.icon(
                      onPressed: widget.onCreateNew,
                      icon: const Icon(Icons.group_add),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppTheme.primaryColor,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 24,
                          vertical: 14,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      label: const Text(
                        '新しいチームを作る',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    OutlinedButton.icon(
                      onPressed: _openTutorial,
                      icon: const Icon(Icons.help_outline),
                      label: const Text('チームの作り方を見る'),
                    ),
                  ],
                ),
              ),
            )
          : ListView.builder(
        padding: const EdgeInsets.all(16.0),
        itemCount: teams.length,
        itemBuilder: (context, index) {
          final team = teams[index];
          final isJoined = WalkLogService.currentTeamId == team.teamId;

          return Card(
            margin: const EdgeInsets.only(bottom: 12.0),
            color: isJoined ? Colors.green.shade50 : Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: isJoined
                  ? const BorderSide(color: AppTheme.primaryColor, width: 2)
                  : BorderSide.none,
            ),
            child: ListTile(
              contentPadding: const EdgeInsets.all(16.0),
              title: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      team.name,
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 18,
                      ),
                    ),
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (isJoined) ...[
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: AppTheme.primaryColor,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Text(
                            '参加中',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                      ],
                      Chip(
                        label: Text(
                          team.district,
                          style: const TextStyle(fontSize: 12),
                        ),
                        visualDensity: VisualDensity.compact,
                      ),
                    ],
                  ),
                ],
              ),
              subtitle: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SizedBox(height: 8),
                  Text(
                    team.description,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 12),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'メンバー: ${team.memberCount}名',
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        '累計歩数: ${team.totalSteps} 歩',
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                          color: Colors.green,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              onTap: () => widget.onSelectTeam(team),
            ),
          );
        },
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: widget.onCreateNew,
        backgroundColor: AppTheme.primaryColor,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.group_add),
        label: const Text(
          '新しいチームを作る',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
      ),
    );
  }
}
