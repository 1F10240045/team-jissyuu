import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../services/walk_log_service.dart';
import 'team_main_navigation.dart';

class FriendScreen extends StatefulWidget {
  const FriendScreen({super.key});

  @override
  State<FriendScreen> createState() => _FriendScreenState();
}

class _FriendScreenState extends State<FriendScreen> {
  // WalkLogService.sharedFriendsList を参照し、ランキング画面および localStorage と完全連動
  List<Map<String, dynamic>> get _sharedFriendsList =>
      WalkLogService.sharedFriendsList;

  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _reqSub;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _cheerSub;
  List<Map<String, dynamic>> _incomingRequests = [];
  List<Map<String, dynamic>> _outgoingRequests = [];
  List<Map<String, dynamic>> _receivedCheers = [];

  @override
  void initState() {
    super.initState();
    _startListeningFriendRequests();
    _startListeningReceivedCheers();
  }

  @override
  void dispose() {
    _reqSub?.cancel();
    _cheerSub?.cancel();
    super.dispose();
  }

  void _startListeningReceivedCheers() {
    final myId = WalkLogService.currentAccountId;
    _cheerSub = FirebaseFirestore.instance
        .collection('cheers')
        .where('toId', isEqualTo: myId)
        .snapshots()
        .listen(
      (snapshot) {
        final list = snapshot.docs.map((doc) {
          final data = doc.data();
          final ts = data['createdAt'];
          final createdAt = ts is Timestamp ? ts.toDate() : DateTime(2000);
          return <String, dynamic>{
            'docId': doc.id,
            'fromId': (data['fromId'] ?? '').toString(),
            'fromName': (data['fromName'] ?? 'フレンド').toString(),
            'message': (data['message'] ?? '').toString(),
            'createdAt': createdAt,
          };
        }).toList();
        list.sort(
          (a, b) => (b['createdAt'] as DateTime)
              .compareTo(a['createdAt'] as DateTime),
        );
        if (!mounted) return;
        setState(() {
          _receivedCheers = list;
        });
      },
      onError: (_) {},
    );
  }

  void _startListeningFriendRequests() {
    final myId = WalkLogService.currentAccountId;
    _reqSub = FirebaseFirestore.instance
        .collection('friendRequests')
        .where('participants', arrayContains: myId)
        .snapshots()
        .listen(
      (snapshot) async {
        final incoming = <Map<String, dynamic>>[];
        final outgoing = <Map<String, dynamic>>[];
        final acceptedInfos = <Map<String, dynamic>>[];

        for (final doc in snapshot.docs) {
          final data = doc.data();
          final status = (data['status'] ?? '').toString();
          final fromId = (data['fromId'] ?? '').toString();
          final toId = (data['toId'] ?? '').toString();

          if (status == 'pending') {
            if (toId == myId) {
              incoming.add({'docId': doc.id, ...data});
            } else if (fromId == myId) {
              outgoing.add({'docId': doc.id, ...data});
            }
          } else if (status == 'accepted') {
            final isFromMe = fromId == myId;
            final partnerId = isFromMe ? toId : fromId;
            final fallbackName =
                (isFromMe ? data['toName'] : data['fromName'] ?? partnerId)
                    .toString();
            final fallbackDistrict =
                (isFromMe
                        ? data['toDistrict']
                        : data['fromDistrict'] ?? '渋谷区')
                    .toString();
            acceptedInfos.add({
              'id': partnerId,
              'name': fallbackName,
              'district': fallbackDistrict,
            });
          }
        }

        // 成立済みフレンドの最新歩数・名前・区を users コレクションから取得
        final updatedFriends = <Map<String, dynamic>>[];
        for (final info in acceptedInfos) {
          final partnerId = info['id'].toString();
          final existing = _sharedFriendsList.firstWhere(
            (f) => f['id'].toString() == partnerId,
            orElse: () => <String, dynamic>{},
          );
          String name = info['name'].toString();
          String district = info['district'].toString();
          int steps = (existing['steps'] as num?)?.toInt() ?? 0;

          try {
            final userDoc = await FirebaseFirestore.instance
                .collection('users')
                .doc(partnerId)
                .get()
                .timeout(const Duration(seconds: 2));
            if (userDoc.exists && userDoc.data() != null) {
              final u = userDoc.data()!;
              final uName = (u['name'] ?? u['displayName'] ?? '').toString();
              if (uName.isNotEmpty) name = uName;
              final uDistrict = (u['district'] ?? '').toString();
              if (uDistrict.isNotEmpty) district = uDistrict;
              steps = (u['todaySteps'] as num?)?.toInt() ?? steps;
            }
          } catch (_) {}

          updatedFriends.add({
            'id': partnerId,
            'name': name,
            'district': district,
            'steps': steps,
            'isOnline': true,
            'cheered': existing['cheered'] == true,
            'lastMessage': (existing['lastMessage'] ?? '').toString(),
          });
        }

        if (!mounted) return;
        setState(() {
          _incomingRequests = incoming;
          _outgoingRequests = outgoing;
          WalkLogService.sharedFriendsList = updatedFriends;
        });
        WalkLogService.persistToLocalStorage();
      },
      onError: (_) {},
    );
  }

  Future<void> _dismissCheer(String docId) async {
    setState(() {
      _receivedCheers.removeWhere((c) => c['docId'] == docId);
    });
    try {
      await FirebaseFirestore.instance.collection('cheers').doc(docId).delete();
    } catch (_) {}
  }

  Future<void> _dismissAllCheers() async {
    final ids = _receivedCheers.map((c) => c['docId'].toString()).toList();
    setState(() {
      _receivedCheers.clear();
    });
    for (final id in ids) {
      try {
        await FirebaseFirestore.instance.collection('cheers').doc(id).delete();
      } catch (_) {}
    }
  }

  Future<void> _respondToRequest(
    String docId,
    String newStatus,
    String fromName,
  ) async {
    try {
      await FirebaseFirestore.instance
          .collection('friendRequests')
          .doc(docId)
          .update({
            'status': newStatus,
            'updatedAt': FieldValue.serverTimestamp(),
          });
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            newStatus == 'accepted'
                ? '🤝 $fromNameさんのフレンド申請を承認しました！'
                : '申請をお断りしました',
          ),
          backgroundColor:
              newStatus == 'accepted' ? Colors.teal.shade700 : Colors.blueGrey,
        ),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('通信エラーが発生しました。もう一度お試しください。'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  // フレンド追加ダイアログ（実在する登録アカウントのみ追加可能・未登録はエラーで弾く）
  void _showAddFriendDialog() {
    final TextEditingController searchController = TextEditingController();
    String? errorMessage;
    bool isSearching = false;

    // まだフレンドに追加していない登録済み実在アカウント候補を抽出
    List<Map<String, dynamic>> getAvailableCandidates() {
      final currentMyId = WalkLogService.currentAccountId.toLowerCase();
      final existingIds = _sharedFriendsList
          .map((f) => f['id'].toString().toLowerCase())
          .toSet();
      final existingNames = _sharedFriendsList
          .map(
            (f) => f['name']
                .toString()
                .replaceAll(' ', '')
                .replaceAll('　', '')
                .toLowerCase(),
          )
          .toSet();

      return WalkLogService.registeredAccounts.where((acc) {
        final id = acc['accountId'].toString().toLowerCase();
        final name = acc['name']
            .toString()
            .replaceAll(' ', '')
            .replaceAll('　', '')
            .toLowerCase();
        return id != currentMyId &&
            !existingIds.contains(id) &&
            !existingNames.contains(name);
      }).toList();
    }

    showDialog(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            final candidates = getAvailableCandidates();

            Future<void> tryAddByQuery(String rawQuery) async {
              final query = rawQuery.trim();
              if (!RegExp(r'^\d{5}$').hasMatch(query)) {
                setDialogState(() {
                  errorMessage = '⚠️ 5桁の数字のフレンドIDを入力してください';
                });
                return;
              }

              setDialogState(() {
                isSearching = true;
                errorMessage = null;
              });

              final found = await WalkLogService.findRegisteredAccount(query);

              if (found == null) {
                setDialogState(() {
                  isSearching = false;
                  errorMessage =
                      '❌ ID「$query」のユーザーは見つかりませんでした。\n正しい5桁のフレンドIDを入力してください。';
                });
                return;
              }

              final foundId = found['accountId'].toString();
              final foundName = found['name'].toString();

              // 自分自身のチェック
              if (foundId.toLowerCase() ==
                  WalkLogService.currentAccountId.toLowerCase()) {
                setDialogState(() {
                  isSearching = false;
                  errorMessage = '⚠️ あなた自身のアカウントはフレンドに追加できません。';
                });
                return;
              }

              // すでに追加済みかの重複チェック
              final alreadyAdded = _sharedFriendsList.any(
                (f) =>
                    f['id'].toString().toLowerCase() == foundId.toLowerCase() ||
                    f['name']
                            .toString()
                            .replaceAll(' ', '')
                            .replaceAll('　', '') ==
                        foundName.replaceAll(' ', '').replaceAll('　', ''),
              );
              if (alreadyAdded) {
                setDialogState(() {
                  isSearching = false;
                  errorMessage = '⚠️ 「$foundName（ID: $foundId）」さんはすでにフレンド登録済みです。';
                });
                return;
              }

              final myId = WalkLogService.currentAccountId;
              final myName = WalkLogService.currentUserName;
              final myDistrict = WalkLogService.currentUserDistrict;

              // すでに自分が申請中かチェック
              final alreadyOutgoing = _outgoingRequests.any(
                (r) => r['toId'].toString().toLowerCase() == foundId.toLowerCase(),
              );
              if (alreadyOutgoing) {
                setDialogState(() {
                  isSearching = false;
                  errorMessage = '⚠️ 「$foundName（ID: $foundId）」さんへはすでに申請済みです。承認をお待ちください。';
                });
                return;
              }

              // 相手から既に申請が届いていれば即承認する
              final incomingFromTarget = _incomingRequests
                  .where(
                    (r) =>
                        r['fromId'].toString().toLowerCase() ==
                        foundId.toLowerCase(),
                  )
                  .toList();

              final ids = [myId, foundId]..sort();
              final docId = '${ids[0]}_${ids[1]}';

              try {
                if (incomingFromTarget.isNotEmpty) {
                  await FirebaseFirestore.instance
                      .collection('friendRequests')
                      .doc(incomingFromTarget.first['docId'].toString())
                      .update({
                        'status': 'accepted',
                        'updatedAt': FieldValue.serverTimestamp(),
                      })
                      .timeout(const Duration(seconds: 3));
                } else {
                  await FirebaseFirestore.instance
                      .collection('friendRequests')
                      .doc(docId)
                      .set({
                        'fromId': myId,
                        'fromName': myName,
                        'fromDistrict': myDistrict,
                        'toId': foundId,
                        'toName': foundName,
                        'toDistrict': (found['district'] ?? '渋谷区').toString(),
                        'participants': [myId, foundId],
                        'status': 'pending',
                        'createdAt': FieldValue.serverTimestamp(),
                        'updatedAt': FieldValue.serverTimestamp(),
                      })
                      .timeout(const Duration(seconds: 3));
                }
              } catch (_) {
                if (!mounted) return;
                setDialogState(() {
                  isSearching = false;
                  errorMessage = '⚠️ 通信に失敗しました。インターネット接続を確認してください。';
                });
                return;
              }

              if (!mounted) return;
              Navigator.pop(dialogContext);

              ScaffoldMessenger.of(this.context).showSnackBar(
                SnackBar(
                  content: Text(
                    incomingFromTarget.isNotEmpty
                        ? '🤝 「$foundName」さんからの申請を承認し、フレンドになりました！'
                        : '📩 「$foundName（ID: $foundId）」さんにフレンド申請を送りました！相手が承認すると一覧に追加されます。',
                    style: const TextStyle(fontSize: 15),
                  ),
                  backgroundColor: Colors.teal.shade800,
                  duration: const Duration(seconds: 3),
                ),
              );
            }

            return AlertDialog(
              insetPadding:
                  const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              title: const Text(
                'フレンド申請を送る',
                style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold),
              ),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'お友達の5桁の数字IDを入力して申請できます。',
                      style: TextStyle(fontSize: 13, color: Colors.black87),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: searchController,
                      autofocus: true,
                      keyboardType: TextInputType.number,
                      maxLength: 5,
                      style: const TextStyle(fontSize: 18),
                      onChanged: (_) {
                        if (errorMessage != null) {
                          setDialogState(() {
                            errorMessage = null;
                          });
                        }
                      },
                      decoration: const InputDecoration(
                        labelText: 'フレンドID（数字5桁）',
                        hintText: '例: 48291',
                        counterText: '',
                        border: OutlineInputBorder(),
                        prefixIcon: Icon(Icons.dialpad),
                      ),
                    ),
                    if (errorMessage != null) ...[
                      const SizedBox(height: 10),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: Colors.red.shade50,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: Colors.red.shade300),
                        ),
                        child: Text(
                          errorMessage!,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                            color: Colors.red.shade800,
                          ),
                        ),
                      ),
                    ],
                    if (candidates.isNotEmpty) ...[
                      const SizedBox(height: 16),
                      const Text(
                        '📌 登録済みのおすすめユーザー（タップで入力）：',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                          color: Colors.black54,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: candidates.take(5).map((acc) {
                          final id = acc['accountId'].toString();
                          final name = acc['name'].toString();
                          return ActionChip(
                            avatar: const Icon(Icons.person, size: 16),
                            label: Text(
                              '$name ($id)',
                              style: const TextStyle(fontSize: 12),
                            ),
                            onPressed: () {
                              setDialogState(() {
                                searchController.text = id;
                                errorMessage = null;
                              });
                            },
                          );
                        }).toList(),
                      ),
                    ],
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: const Text('キャンセル', style: TextStyle(fontSize: 16)),
                ),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.teal.shade700,
                    foregroundColor: Colors.white,
                  ),
                  icon: isSearching
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.person_add),
                  label: const Text('申請を送る', style: TextStyle(fontSize: 16)),
                  onPressed: isSearching
                      ? null
                      : () => tryAddByQuery(searchController.text),
                ),
              ],
            );
          },
        );
      },
    );
  }

  // 応援スタンプ・メッセージ送信ダイアログ
  void _showCheerMessageDialog(int index) {
    final friend = _sharedFriendsList[index];
    final friendName = friend['name'].toString();
    final TextEditingController customMsgController = TextEditingController();

    final presetMessages = [
      '👏 今日もいいペースですね！ナイスファイト！',
      '🚶 一緒に目標達成して地域を盛り上げましょう！',
      '🍵 無理せず水分補給しながら歩きましょうね！',
    ];

    Future<void> sendCheer(String message) async {
      final friendId = (friend['id'] ?? '').toString();
      setState(() {
        _sharedFriendsList[index]['cheered'] = true;
        _sharedFriendsList[index]['lastMessage'] = message;
      });
      WalkLogService.persistToLocalStorage();

      try {
        await FirebaseFirestore.instance
            .collection('cheers')
            .add({
              'fromId': WalkLogService.currentAccountId,
              'fromName': WalkLogService.currentUserName,
              'toId': friendId,
              'message': message,
              'createdAt': FieldValue.serverTimestamp(),
            })
            .timeout(const Duration(seconds: 3));
      } catch (_) {}

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '$friendNameさんに「$message」と送りました！',
            style: const TextStyle(fontSize: 16),
          ),
          backgroundColor: Colors.teal.shade800,
          duration: const Duration(seconds: 2),
        ),
      );
    }

    showDialog(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          title: Text(
            '$friendNameさんへ応援・メッセージ',
            style: const TextStyle(fontSize: 19, fontWeight: FontWeight.bold),
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'ワンタップで送れる応援メッセージ：',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                    color: Colors.black87,
                  ),
                ),
                const SizedBox(height: 10),
                ...presetMessages.map(
                  (msg) => Padding(
                    padding: const EdgeInsets.only(bottom: 8.0),
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                          vertical: 12,
                          horizontal: 12,
                        ),
                        alignment: Alignment.centerLeft,
                        side: BorderSide(color: Colors.teal.shade400),
                      ),
                      onPressed: () {
                        Navigator.pop(dialogContext);
                        sendCheer(msg);
                      },
                      child: Text(
                        msg,
                        style: const TextStyle(
                          fontSize: 15,
                          color: Colors.black87,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ),
                const Divider(height: 20),
                TextField(
                  controller: customMsgController,
                  style: const TextStyle(fontSize: 16),
                  decoration: const InputDecoration(
                    labelText: '自由メッセージを入力',
                    hintText: '例: 明日は公園を歩きましょう！',
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('閉じる', style: TextStyle(fontSize: 16)),
            ),
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.teal.shade700,
                foregroundColor: Colors.white,
              ),
              icon: const Icon(Icons.send, size: 18),
              label: const Text('送信', style: TextStyle(fontSize: 16)),
              onPressed: () {
                final text = customMsgController.text.trim().isEmpty
                    ? presetMessages[0]
                    : customMsgController.text.trim();
                Navigator.pop(dialogContext);
                sendCheer(text);
              },
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'フレンド一覧',
          style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
        ),
        backgroundColor: Colors.teal.shade700,
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            icon: const Icon(Icons.groups, size: 28),
            tooltip: 'チーム一覧を見る',
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const TeamMainNavigation()),
              );
            },
          ),
          IconButton(
            icon: const Icon(Icons.person_add, size: 28),
            tooltip: 'フレンド追加',
            onPressed: _showAddFriendDialog,
          ),
        ],
      ),
      backgroundColor: const Color(0xFFF4F6F9),
      body: SafeArea(
        child: Column(
          children: [
            Container(
              width: double.infinity,
              margin: const EdgeInsets.fromLTRB(16, 14, 16, 8),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.teal.shade50,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.teal.shade200),
              ),
              child: Row(
                children: [
                  Icon(Icons.badge, color: Colors.teal.shade800, size: 28),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'あなたのフレンドID: ${WalkLogService.currentAccountId}\nお友達の5桁の数字IDを入力して申請できます',
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                        color: Colors.black87,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.groups),
                  label: const Text(
                    '地域のチーム一覧・作成はこちら',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.teal.shade800,
                    side: BorderSide(color: Colors.teal.shade600),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                  onPressed: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => const TeamMainNavigation(),
                      ),
                    );
                  },
                ),
              ),
            ),
            const SizedBox(height: 8),
            // 届いているフレンド申請（承認 / お断り）
            if (_incomingRequests.isNotEmpty) ...[
              Container(
                width: double.infinity,
                margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.orange.shade50,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Colors.orange.shade300, width: 1.5),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '📩 届いているフレンド申請（${_incomingRequests.length}件）',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                        color: Colors.orange.shade900,
                      ),
                    ),
                    const SizedBox(height: 8),
                    for (final req in _incomingRequests)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                '${req['fromName']}（${req['fromDistrict']} / ID: ${req['fromId']}）',
                                style: const TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                            TextButton(
                              onPressed: () => _respondToRequest(
                                req['docId'].toString(),
                                'rejected',
                                req['fromName'].toString(),
                              ),
                              child: const Text(
                                'お断り',
                                style: TextStyle(color: Colors.grey),
                              ),
                            ),
                            const SizedBox(width: 4),
                            ElevatedButton(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: Colors.teal.shade700,
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 6,
                                ),
                              ),
                              onPressed: () => _respondToRequest(
                                req['docId'].toString(),
                                'accepted',
                                req['fromName'].toString(),
                              ),
                              child: const Text('承認'),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ],
            // 承認待ち（自分が送信した申請）
            if (_outgoingRequests.isNotEmpty) ...[
              Container(
                width: double.infinity,
                margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: Colors.blueGrey.shade50,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: Colors.blueGrey.shade200),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final req in _outgoingRequests)
                      Text(
                        '⏳ ${req['toName']}（ID: ${req['toId']}）さんの承認待ちです',
                        style: const TextStyle(
                          fontSize: 13,
                          color: Colors.black87,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                  ],
                ),
              ),
            ],
            // 届いている応援メッセージ（リアルタイム受信・個別削除＆一括削除可能）
            if (_receivedCheers.isNotEmpty) ...[
              Container(
                width: double.infinity,
                margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
                decoration: BoxDecoration(
                  color: Colors.amber.shade50,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Colors.amber.shade300, width: 1.5),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          '📣 届いた応援メッセージ（${_receivedCheers.length}件）',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                            color: Colors.amber.shade900,
                          ),
                        ),
                        TextButton(
                          onPressed: _dismissAllCheers,
                          style: TextButton.styleFrom(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2,
                            ),
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          child: const Text(
                            'すべて消す',
                            style: TextStyle(fontSize: 12, color: Colors.grey),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    for (final c in _receivedCheers.take(3))
                      Padding(
                        padding: const EdgeInsets.only(bottom: 2),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                '・${c['fromName']}さん: 「${c['message']}」',
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.black87,
                                ),
                              ),
                            ),
                            IconButton(
                              icon: const Icon(
                                Icons.close,
                                size: 18,
                                color: Colors.grey,
                              ),
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(
                                minWidth: 28,
                                minHeight: 28,
                              ),
                              tooltip: '消す',
                              onPressed: () =>
                                  _dismissCheer(c['docId'].toString()),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ],
            Expanded(
              child: _sharedFriendsList.isEmpty
                  ? _buildEmptyState()
                  : ListView.builder(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 80),
                      itemCount: _sharedFriendsList.length,
                      itemBuilder: (context, index) {
                        return _buildFriendCard(index);
                      },
                    ),
            ),
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _showAddFriendDialog,
        backgroundColor: Colors.teal.shade700,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.person_add, size: 28),
        label: const Text(
          '友達を追加',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
        ),
      ),
    );
  }

  Widget _buildFriendCard(int index) {
    final friend = _sharedFriendsList[index];
    final bool cheered = friend['cheered'] == true;
    final String lastMessage = (friend['lastMessage'] ?? '').toString();
    final String district = (friend['district'] ?? '世田谷区').toString();
    final String friendId = (friend['id'] ?? '').toString();

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      elevation: 1,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      color: Colors.white,
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 26,
                  backgroundColor: Colors.teal.shade100,
                  child: Icon(
                    Icons.person,
                    size: 32,
                    color: Colors.teal.shade800,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              friend['name'].toString(),
                              style: const TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.bold,
                                color: Colors.black87,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.grey.shade200,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              district,
                              style: const TextStyle(
                                fontSize: 12,
                                color: Colors.black87,
                              ),
                            ),
                          ),
                        ],
                      ),
                      Text(
                        'ID: $friendId',
                        style: const TextStyle(
                          fontSize: 12,
                          color: Colors.grey,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Row(
                        children: [
                          Icon(
                            Icons.directions_walk,
                            size: 18,
                            color: Colors.teal.shade700,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            '本日 ${friend['steps']} 歩',
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.bold,
                              color: Colors.teal.shade800,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: cheered
                        ? Colors.orange.shade600
                        : Colors.teal.shade700,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(20),
                    ),
                  ),
                  icon: Icon(
                    cheered ? Icons.check_circle : Icons.chat_bubble_outline,
                    size: 18,
                  ),
                  label: Text(
                    cheered ? '応援済' : 'メッセージ',
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  onPressed: () => _showCheerMessageDialog(index),
                ),
              ],
            ),
            if (lastMessage.isNotEmpty) ...[
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: Colors.orange.shade50,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: Colors.orange.shade200),
                ),
                child: Text(
                  '送信済み: 「$lastMessage」',
                  style: TextStyle(
                    fontSize: 13,
                    color: Colors.orange.shade900,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyState() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.group_off, size: 64, color: Colors.grey.shade400),
          const SizedBox(height: 16),
          const Text(
            'まだフレンドが登録されていません',
            style: TextStyle(
              fontSize: 18,
              color: Colors.grey,
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }
}
