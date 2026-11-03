import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/constants/app_colors.dart';
import '../../core/constants/app_dimensions.dart';
import '../../core/widgets/gecko_dialog.dart';
import '../../repositories/project_repository.dart';
import '../auth/auth_provider.dart';

String _genCode() {
  const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  final r = Random();
  return List.generate(6, (_) => chars[r.nextInt(chars.length)]).join();
}

/// 시공사: 초대코드 생성 → 고객에게 전달.
Future<void> showInviteCodeDialog(
  BuildContext context,
  String projectId,
) async {
  final code = _genCode();
  await ProjectRepository().createInvite(projectId, code);
  if (!context.mounted) return;
  showGeckoDialog(
    context: context,
    builder:
        (ctx) => GeckoDialog(
          title: '고객 초대',
          icon: Icons.person_add_alt_1_outlined,
          message: '아래 코드를 고객에게 전달하세요. 고객이 "초대코드로 참여"에 입력하면 이 현장을 함께 보게 됩니다.',
          content: Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: GeckoDimensions.md),
            decoration: BoxDecoration(
              color: GeckoColors.surfaceVariant,
              borderRadius: BorderRadius.circular(GeckoDimensions.radiusMd),
              border: Border.all(color: GeckoColors.border),
            ),
            alignment: Alignment.center,
            child: Text(
              code,
              style: const TextStyle(
                fontSize: 28,
                fontWeight: FontWeight.w800,
                letterSpacing: 6,
              ),
            ),
          ),
          actions: [
            TextButton.icon(
              onPressed: () {
                Clipboard.setData(ClipboardData(text: code));
                ScaffoldMessenger.of(
                  ctx,
                ).showSnackBar(const SnackBar(content: Text('코드를 복사했습니다')));
              },
              icon: const Icon(Icons.copy, size: 18),
              label: const Text('복사'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('닫기'),
            ),
          ],
        ),
  );
}

/// 고객: 초대코드 입력 → 프로젝트 참여(members에 추가).
Future<void> showJoinByCodeDialog(BuildContext context) async {
  final ctl = TextEditingController();
  final auth = context.read<AuthProvider>();
  final messenger = ScaffoldMessenger.of(context);
  showGeckoDialog(
    context: context,
    builder:
        (ctx) => GeckoDialog(
          title: '초대코드로 참여',
          icon: Icons.group_add_outlined,
          message: '시공사에게 받은 6자리 코드를 입력하세요.',
          content: TextField(
            controller: ctl,
            autofocus: true,
            textCapitalization: TextCapitalization.characters,
            decoration: const InputDecoration(
              labelText: '초대코드',
              hintText: '예: AB12CD',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('취소'),
            ),
            FilledButton(
              onPressed: () async {
                final code = ctl.text.trim().toUpperCase();
                final uid = auth.uid;
                if (code.isEmpty || uid == null) return;
                try {
                  final pid = await ProjectRepository().redeemInvite(code, uid);
                  if (ctx.mounted) Navigator.pop(ctx);
                  messenger.showSnackBar(
                    SnackBar(
                      content: Text(
                        pid != null
                            ? '현장에 참여했습니다. 목록에서 확인하세요.'
                            : '유효하지 않은 초대코드입니다.',
                      ),
                    ),
                  );
                } catch (e) {
                  if (ctx.mounted) Navigator.pop(ctx);
                  messenger.showSnackBar(SnackBar(content: Text('참여 실패: $e')));
                }
              },
              child: const Text('참여'),
            ),
          ],
        ),
  );
}
