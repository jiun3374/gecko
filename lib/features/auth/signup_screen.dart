import 'package:firebase_auth/firebase_auth.dart' show FirebaseAuthException;
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../core/constants/app_dimensions.dart';
import '../../core/widgets/gecko_app_bar.dart';
import '../../core/widgets/gecko_button.dart';
import '../../core/widgets/glass_card.dart';
import '../../models/user_role.dart';
import 'auth_provider.dart';

class SignupScreen extends StatefulWidget {
  const SignupScreen({super.key});
  @override
  State<SignupScreen> createState() => _SignupScreenState();
}

class _SignupScreenState extends State<SignupScreen> {
  final _email = TextEditingController();
  final _pw = TextEditingController();
  final _name = TextEditingController();
  final _company = TextEditingController();
  UserRole _role = UserRole.contractor;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _pw.dispose();
    _name.dispose();
    _company.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_name.text.trim().isEmpty || _email.text.trim().isEmpty) return;
    if (_pw.text.length < 6) {
      setState(() => _error = '비밀번호는 6자 이상이어야 합니다.');
      return;
    }
    try {
      await context.read<AuthProvider>().signUp(
        name: _name.text.trim(),
        email: _email.text.trim(),
        password: _pw.text,
        company:
            _role == UserRole.contractor && _company.text.trim().isNotEmpty
                ? _company.text.trim()
                : null,
        role: _role,
      );
      if (mounted) context.go('/shell');
    } on FirebaseAuthException catch (e) {
      if (!mounted) return;
      setState(
        () =>
            _error = switch (e.code) {
              'email-already-in-use' => '이미 가입된 이메일입니다.',
              'invalid-email' => '이메일 형식이 올바르지 않습니다.',
              'weak-password' => '비밀번호가 너무 약합니다.',
              _ => '회원가입에 실패했습니다 (${e.code}).',
            },
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: const GeckoAppBar(title: '회원가입'),
      body: SafeArea(top: false, child: GeckoBackdrop(
        child: ListView(
          padding: const EdgeInsets.all(GeckoDimensions.lg),
          children: [
            const SizedBox(height: GeckoDimensions.sm),
            Text(
              '새 계정을 만들어 시공 관리를 시작하세요',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: GeckoDimensions.lg),
            TextField(
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(labelText: '이메일'),
            ),
            const SizedBox(height: GeckoDimensions.sm),
            TextField(
              controller: _pw,
              obscureText: true,
              decoration: const InputDecoration(labelText: '비밀번호'),
            ),
            const SizedBox(height: GeckoDimensions.sm),
            TextField(
              controller: _name,
              decoration: const InputDecoration(labelText: '이름'),
            ),
            const SizedBox(height: GeckoDimensions.sm),
            TextField(
              controller: _company,
              decoration: const InputDecoration(labelText: '회사명 (시공사)'),
            ),
            const SizedBox(height: GeckoDimensions.md),
            Text('담당 역할', style: Theme.of(context).textTheme.labelLarge),
            const SizedBox(height: GeckoDimensions.xs),
            SegmentedButton<UserRole>(
              segments: const [
                ButtonSegment(value: UserRole.contractor, label: Text('시공사')),
                ButtonSegment(value: UserRole.client, label: Text('고객')),
              ],
              selected: {_role},
              onSelectionChanged: (s) => setState(() => _role = s.first),
            ),
            if (_error != null) ...[
              const SizedBox(height: GeckoDimensions.sm),
              Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
            const SizedBox(height: GeckoDimensions.lg),
            GeckoPrimaryButton(text: '회원가입', onPressed: _submit),
          ],
        ),
      )),
    );
  }
}
