import 'package:cloud_firestore/cloud_firestore.dart';
import '../models/team.dart';

class TeamService {
  final FirebaseFirestore _db = FirebaseFirestore.instance;

  CollectionReference<Map<String, dynamic>> get _teamsRef =>
      _db.collection('teams');

  Team _fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data() ?? {};
    return Team(
      teamId: doc.id,
      name: (data['name'] ?? '').toString(),
      district: (data['district'] ?? '').toString(),
      description: (data['description'] ?? '').toString(),
      managerUserId: (data['managerUserId'] ?? '').toString(),
      memberCount: (data['memberCount'] as num?)?.toInt() ?? 0,
      totalSteps: (data['totalSteps'] as num?)?.toInt() ?? 0,
      createdAt: (data['createdAt'] as Timestamp?)?.toDate() ?? DateTime.now(),
      updatedAt: (data['updatedAt'] as Timestamp?)?.toDate() ?? DateTime.now(),
    );
  }

  Future<List<Team>> fetchTeams() async {
    final snapshot = await _teamsRef.orderBy('createdAt', descending: true).get();
    return snapshot.docs.map(_fromDoc).toList();
  }

  /// 全ユーザーのチーム一覧をリアルタイム監視するストリーム
  Stream<List<Team>> watchTeams() {
    return _teamsRef
        .orderBy('createdAt', descending: true)
        .snapshots()
        .map((snapshot) => snapshot.docs.map(_fromDoc).toList());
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
      final currentCount = (data['memberCount'] as num?)?.toInt() ?? 0;
      final currentSteps = (data['totalSteps'] as num?)?.toInt() ?? 0;

      transaction.update(teamRef, {
        'memberCount': currentCount + 1,
        'totalSteps': currentSteps + userSteps,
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
        final currentCount = (data['memberCount'] as num?)?.toInt() ?? 1;
        final currentSteps = (data['totalSteps'] as num?)?.toInt() ?? 0;

        transaction.update(teamRef, {
          'memberCount': (currentCount - 1).clamp(0, 9999),
          'totalSteps': (currentSteps - userSteps).clamp(0, 999999999),
          'updatedAt': FieldValue.serverTimestamp(),
        });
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