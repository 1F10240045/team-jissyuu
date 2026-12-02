import 'package:flutter/material.dart';

import '../services/walk_log_service.dart';

class TeamScreen extends StatelessWidget {
  const TeamScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final teams = WalkLogService.sharedTeamsList;
    return Scaffold(
      appBar: AppBar(
        title: const Text('チーム一覧'),
        backgroundColor: Colors.green,
        foregroundColor: Colors.white,
      ),
      body: teams.isEmpty
          ? const Center(
              child: Text(
                'まだチームがありません',
                style: TextStyle(fontSize: 16, color: Colors.black54),
              ),
            )
          : Padding(
              padding: const EdgeInsets.all(16.0),
              child: ListView.separated(
                itemCount: teams.length,
                separatorBuilder: (_, _) => const SizedBox(height: 16),
                itemBuilder: (context, index) {
                  final team = teams[index];
                  return _buildTeamCard(
                    teamName: team.name,
                    description: team.description,
                    members: 'メンバー: ${team.memberCount}名',
                    steps: '累計歩数: ${team.totalSteps} 歩',
                  );
                },
              ),
            ),
    );
  }

  Widget _buildTeamCard({
    required String teamName,
    required String description,
    required String members,
    required String steps,
  }) {
    return Card(
      color: const Color(0xFFF4F6EE),
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              teamName,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            Text(description, style: const TextStyle(color: Colors.black87)),
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(members, style: const TextStyle(color: Colors.grey)),
                Text(
                  steps,
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    color: Colors.black87,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
