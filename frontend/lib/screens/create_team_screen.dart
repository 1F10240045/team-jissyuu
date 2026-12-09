import 'package:flutter/material.dart';

import '../services/ranking_service.dart';
import '../services/walk_log_service.dart';
import '../theme/app_theme.dart';
import '../widgets/team_tutorial_dialog.dart';

class CreateTeamScreen extends StatefulWidget {
  final Function(String name, String district, String description) onSubmit;

  const CreateTeamScreen({super.key, required this.onSubmit});

  @override
  State<CreateTeamScreen> createState() => _CreateTeamScreenState();
}

class _CreateTeamScreenState extends State<CreateTeamScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _descriptionController = TextEditingController();
  late String _selectedDistrict;

  @override
  void initState() {
    super.initState();
    // 初期値は現在自分の所属している区（必ず東京都23区内になるように制御）
    _selectedDistrict =
        tokyo23Wards.contains(WalkLogService.currentUserDistrict)
        ? WalkLogService.currentUserDistrict
        : '渋谷区';
  }

  @override
  void dispose() {
    _nameController.dispose();
    _descriptionController.dispose();
    super.dispose();
  }

  void _handleSubmit() {
    if (_formKey.currentState!.validate()) {
      final cleanName = _nameController.text.trim();
      final cleanDesc = _descriptionController.text.trim().isEmpty
          ? '$_selectedDistrictを中心にみんなで楽しく歩くチームです！'
          : _descriptionController.text.trim();

      widget.onSubmit(cleanName, _selectedDistrict, cleanDesc);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('新しいチームを作成'),
        actions: [
          TextButton.icon(
            onPressed: () => TeamTutorialDialog.show(context),
            icon: const Icon(Icons.help_outline, color: Colors.white),
            label: const Text(
              '作り方',
              style: TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16.0),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 地域とのつながりを意識したチーム作りのヒントカード
              Container(
                padding: const EdgeInsets.all(14),
                margin: const EdgeInsets.only(bottom: 18),
                decoration: BoxDecoration(
                  color: Colors.green.shade50,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: AppTheme.primaryColor.withValues(alpha: 0.4),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: const [
                    Row(
                      children: [
                        Icon(
                          Icons.lightbulb_outline,
                          color: AppTheme.primaryColor,
                          size: 20,
                        ),
                        SizedBox(width: 6),
                        Text(
                          '地域の仲間が集まりやすいコツ',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                            color: AppTheme.primaryColor,
                          ),
                        ),
                      ],
                    ),
                    SizedBox(height: 6),
                    Text(
                      '・チーム名に身近な公園・商店街・町名を入れる\n'
                      '・紹介文に「朝ゆっくり歩く」「週3回目標」などペースを書く\n'
                      '※ 作ったチームは同じ地域の仲間に共有され、チャットで応援し合えます！',
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.5,
                        color: Colors.black87,
                      ),
                    ),
                  ],
                ),
              ),
              TextFormField(
                controller: _nameController,
                maxLength: 20,
                decoration: const InputDecoration(
                  labelText: 'チーム名 *（20文字以内）',
                  hintText: '例: 渋谷シニアウォーカーズ',
                  border: OutlineInputBorder(),
                ),
                validator: (value) {
                  final v = (value ?? '').trim();
                  if (v.isEmpty) {
                    return 'チーム名を入力してください';
                  }
                  if (v.length < 2) {
                    return 'チーム名は2文字以上で入力してください';
                  }
                  final duplicate = WalkLogService.sharedTeamsList.any(
                    (t) => t.name.trim().toLowerCase() == v.toLowerCase(),
                  );
                  if (duplicate) {
                    return '⚠️ 同じ名前のチームがすでに存在します';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 16),
              // ★ 自由入力で存在しない地域が入らないよう東京都23区のドロップダウンに限定
              DropdownButtonFormField<String>(
                value: _selectedDistrict,
                decoration: const InputDecoration(
                  labelText: '活動する区（東京都23区） *',
                  border: OutlineInputBorder(),
                ),
                items: tokyo23Wards.map((ward) {
                  return DropdownMenuItem(value: ward, child: Text(ward));
                }).toList(),
                onChanged: (value) {
                  if (value != null) {
                    setState(() {
                      _selectedDistrict = value;
                    });
                  }
                },
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _descriptionController,
                maxLines: 3,
                maxLength: 80,
                decoration: const InputDecoration(
                  labelText: 'チームの紹介・説明（任意）',
                  hintText: '例: 毎朝公園の周りを楽しく歩いています！どなたでも歓迎です。',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 20),
              ElevatedButton.icon(
                onPressed: _handleSubmit,
                icon: const Icon(Icons.group_add),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppTheme.primaryColor,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 16),
                ),
                label: const Text(
                  'チームを作成して参加する',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
