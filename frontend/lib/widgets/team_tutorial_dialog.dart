import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// チームの作り方と地域での継続を案内する3ステップのチュートリアルダイアログ
class TeamTutorialDialog extends StatefulWidget {
  final VoidCallback? onStartCreate;

  const TeamTutorialDialog({super.key, this.onStartCreate});

  /// チュートリアルダイアログを表示するヘルパーメソッド
  static Future<void> show(
    BuildContext context, {
    VoidCallback? onStartCreate,
  }) {
    return showDialog<void>(
      context: context,
      builder: (ctx) => TeamTutorialDialog(onStartCreate: onStartCreate),
    );
  }

  @override
  State<TeamTutorialDialog> createState() => _TeamTutorialDialogState();
}

class _TeamTutorialDialogState extends State<TeamTutorialDialog> {
  int _step = 0;

  static const List<_TutorialStepData> _steps = [
    _TutorialStepData(
      icon: Icons.groups,
      iconColor: AppTheme.primaryColor,
      badgeText: 'ステップ 1 / 3',
      title: '地域の仲間と\nチームを作ろう！',
      body:
          '同じ区やご近所の仲間とチームを組むと、みんなの歩数を合わせて応援し合えます。\n\n「ひとりだと続かない…」というときも、地域の仲間と一緒なら楽しく続けられます！',
      highlight: '💡 既存のチームに参加しても、自分で新しく作ってもOKです。',
    ),
    _TutorialStepData(
      icon: Icons.edit_note,
      iconColor: Color(0xFF1565C0),
      badgeText: 'ステップ 2 / 3',
      title: '入力はたったの3つ！\nかんたん作成',
      body:
          '画面右下の「新しいチームを作る」ボタンを押したら、次の3つを入れるだけです。\n\n'
          '① チーム名（例：〇〇公園さんぽ会）\n'
          '② 活動する区（23区から選ぶ）\n'
          '③ 紹介文（歩くペースや集合場所など）',
      highlight: '💡 身近な公園名や時間帯を入れると、同じ地域の人が見つけやすくなります。',
    ),
    _TutorialStepData(
      icon: Icons.forum,
      iconColor: Color(0xFFE65100),
      badgeText: 'ステップ 3 / 3',
      title: 'チャットで声をかけて\n楽しく続けよう！',
      body:
          'チームを作ると他の人にも一覧で表示され、ご近所の人が参加できるようになります。\n\n'
          'チーム画面のチャットで「今日も歩きました！」とあいさつして、無理なく毎日続けましょう！',
      highlight: '🎉 さっそく下のボタンからチームを作ってみましょう！',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final current = _steps[_step];
    final isLast = _step == _steps.length - 1;

    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      contentPadding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // ステップ番号バッジ
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              decoration: BoxDecoration(
                color: current.iconColor.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                current.badgeText,
                style: TextStyle(
                  color: current.iconColor,
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                ),
              ),
            ),
            const SizedBox(height: 14),

            // アイコン
            CircleAvatar(
              radius: 34,
              backgroundColor: current.iconColor.withValues(alpha: 0.12),
              child: Icon(current.icon, size: 38, color: current.iconColor),
            ),
            const SizedBox(height: 14),

            // タイトル
            Text(
              current.title,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
                height: 1.3,
              ),
            ),
            const SizedBox(height: 12),

            // 本文
            Text(
              current.body,
              style: const TextStyle(
                fontSize: 15,
                height: 1.55,
                color: Colors.black87,
              ),
            ),
            const SizedBox(height: 12),

            // ヒントボックス
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.amber.shade50,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.amber.shade300),
              ),
              child: Text(
                current.highlight,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  height: 1.4,
                  color: Colors.black87,
                ),
              ),
            ),
            const SizedBox(height: 14),

            // ページインジケータ
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: List.generate(_steps.length, (i) {
                final active = i == _step;
                return AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  margin: const EdgeInsets.symmetric(horizontal: 4),
                  width: active ? 22 : 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: active ? current.iconColor : Colors.grey.shade300,
                    borderRadius: BorderRadius.circular(4),
                  ),
                );
              }),
            ),
          ],
        ),
      ),
      actionsPadding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      actions: [
        Row(
          children: [
            if (_step > 0)
              TextButton(
                onPressed: () {
                  setState(() {
                    _step--;
                  });
                },
                child: const Text('もどる', style: TextStyle(fontSize: 15)),
              )
            else
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('閉じる', style: TextStyle(fontSize: 15)),
              ),
            const Spacer(),
            if (!isLast)
              ElevatedButton(
                onPressed: () {
                  setState(() {
                    _step++;
                  });
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppTheme.primaryColor,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 12,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: const Text(
                  'つぎへ →',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                ),
              )
            else
              ElevatedButton.icon(
                onPressed: () {
                  Navigator.of(context).pop();
                  widget.onStartCreate?.call();
                },
                icon: const Icon(Icons.group_add, size: 20),
                label: Text(
                  widget.onStartCreate != null ? 'チームを作ってみる' : 'わかった！',
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppTheme.primaryColor,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 12,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _TutorialStepData {
  final IconData icon;
  final Color iconColor;
  final String badgeText;
  final String title;
  final String body;
  final String highlight;

  const _TutorialStepData({
    required this.icon,
    required this.iconColor,
    required this.badgeText,
    required this.title,
    required this.body,
    required this.highlight,
  });
}
