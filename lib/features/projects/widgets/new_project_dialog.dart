import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_dimensions.dart';
import '../../../core/widgets/gecko_dialog.dart';
import '../project_provider.dart';

/// 새 현장 생성 다이얼로그. 생성 후 상세로 이동.
void showNewProjectDialog(BuildContext context) {
  final nameController = TextEditingController();
  final clientController = TextEditingController();
  showGeckoDialog(
    context: context,
    builder:
        (ctx) => GeckoDialog(
          title: '새 현장',
          icon: Icons.add_home_work_outlined,
          iconColor: GeckoColors.roseGold,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameController,
                autofocus: true,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(
                  labelText: '현장명',
                  hintText: '예: 강남 ㅇㅇ아파트 리모델링',
                ),
              ),
              const SizedBox(height: GeckoDimensions.sm),
              TextField(
                controller: clientController,
                decoration: const InputDecoration(labelText: '고객명 (선택)'),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('취소'),
            ),
            FilledButton(
              onPressed: () async {
                final name = nameController.text.trim();
                if (name.isEmpty) return;
                final client = clientController.text.trim();
                final id = await context.read<ProjectProvider>().createProject(
                  name,
                  clientName: client.isEmpty ? null : client,
                );
                if (ctx.mounted) Navigator.pop(ctx);
                if (context.mounted) context.push('/project/$id');
              },
              child: const Text('만들기'),
            ),
          ],
        ),
  );
}
