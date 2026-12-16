import 'package:cloud_firestore/cloud_firestore.dart';
import '../models/team.dart';

class TeamService {
  final FirebaseFirestore _db = FirebaseFirestore.instance;

  CollectionReference<Map<String, dynamic>> get _teamsRef =>
      _db.collection('teams');

  Team _fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data() ?? {};
    final rawMemberIds = data['memberIds'];
    final memberIds = rawMemberIds is List
        ? rawMemberIds.map((e) => e.toString()).toSet().toList()
        : null;
    final rawCount = (data['memberCount'] as num?)?.toInt() ?? 0;
    return Team(
      teamId: doc.id,
      name: (data['name'] ?? '').toString(),
      district: (data['district'] ?? '').toString(),
      description: (data['description'] ?? '').toString(),
      managerUserId: (data['managerUserId'] ?? '').toString(),
      memberCount: memberIds != null ? memberIds.length : rawCount,
      totalSteps: (data['totalSteps'] as num?)?.toInt() ?? 0,
      createdAt: (data['createdAt'] as Timestamp?)?.toDate() ?? DateTime.now(),
      updatedAt: (data['updatedAt'] as Timestamp?)?.toDate() ?? DateTime.now(),
    );
  }

  List<Team> _filterAndCleanupEmptyTeams(
    QuerySnapshot<Map<String, dynamic>> snapshot,
  ) {
    final activeTeams = <Team>[];
    for (final doc in snapshot.docs) {
      final team = _fromDoc(doc);
      if (team.memberCount <= 0) {
        // メンバー数が0名のチームはFirestoreからも自動削除する
        doc.reference.delete().catchError((_) {});
        continue;
      }
      activeTeams.add(team);
    }
    return activeTeams;
  }

  Future<List<Team>> fetchTeams() async {
    final snapshot = await _teamsRef.orderBy('createdAt', descending: true).get();
    return _filterAndCleanupEmptyTeams(snapshot);
  }

  /// 全ユーザーのチーム一覧をリアルタイム監視するストリーム
  Stream<List<Team>> watchTeams() {
    return _teamsRef
        .orderBy('createdAt', descending: true)
        .snapshots()
        .map(_filterAndCleanupEmptyTeams);
  }

  Future<void> createTeam({
    String? teamId,
    required String name,
    required String district,
    required String description,
    required String managerUserId,
    int initialSteps = 0,
  }) async {
    final id = teamId ?? 'team_${DateTime.now().millisecondsSinceEpoch}';

    await _teamsRef.doc(id).set({
      'teamId': id,
      'name': name,
      'district': district,
      'description': description,
      'managerUserId': managerUserId,
      'memberIds': [managerUserId],
      'memberCount': 1,
      'totalSteps': initialSteps,
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  Future<void> joinTeam({
    required String teamId,
    required String userId,
    int userSteps = 0,
  }) async {
    final teamRef = _teamsRef.doc(teamId);

    await _db.runTransaction((transaction) async {
      final snapshot = await transaction.get(teamRef);
      if (!snapshot.exists) {
        return;
      }

      final data = snapshot.data()!;
      final rawIds = data['memberIds'];
      final memberIds = rawIds is List
          ? rawIds.map((e) => e.toString()).toSet()
          : <String>{};
      final alreadyMember = memberIds.contains(userId);
      memberIds.add(userId);

      final currentSteps = (data['totalSteps'] as num?)?.toInt() ?? 0;

      transaction.update(teamRef, {
        'memberIds': memberIds.toList(),
        'memberCount': memberIds.length,
        'totalSteps': alreadyMember ? currentSteps : currentSteps + userSteps,
        'updatedAt': FieldValue.serverTimestamp(),
      });

      final userRef = _db.collection('users').doc(userId);
      transaction.set(
        userRef,
        {
          'userId': userId,
          'teamId': teamId,
          'updatedAt': FieldValue.serverTimestamp(),
        },
        SetOptions(merge: true),
      );
    });
  }

  Future<void> leaveTeam({
    required String teamId,
    required String userId,
    int userSteps = 0,
  }) async {
    final teamRef = _teamsRef.doc(teamId);

    await _db.runTransaction((transaction) async {
      final snapshot = await transaction.get(teamRef);
      if (snapshot.exists) {
        final data = snapshot.data()!;
        final rawIds = data['memberIds'];
        final memberIds = rawIds is List
            ? rawIds.map((e) => e.toString()).toSet()
            : <String>{};
        final wasMember = memberIds.remove(userId);
        final currentCount = (data['memberCount'] as num?)?.toInt() ?? 0;
        final nextCount =
            rawIds is List ? memberIds.length : (currentCount - 1).clamp(0, 9999);
        final currentSteps = (data['totalSteps'] as num?)?.toInt() ?? 0;

        if (nextCount <= 0) {
          // メンバー数が0名になったらチーム自体を削除する
          transaction.delete(teamRef);
        } else {
          transaction.update(teamRef, {
            'memberIds': memberIds.toList(),
            'memberCount': nextCount,
            'totalSteps': wasMember
                ? (currentSteps - userSteps).clamp(0, 999999999)
                : currentSteps,
            'updatedAt': FieldValue.serverTimestamp(),
          });
        }
      }

      final userRef = _db.collection('users').doc(userId);
      transaction.set(
        userRef,
        {
          'userId': userId,
          'teamId': null,
          'updatedAt': FieldValue.serverTimestamp(),
        },
        SetOptions(merge: true),
      );
    });
  }
}