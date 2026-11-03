import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../core/constants/app_dimensions.dart';
import '../../core/widgets/gecko_app_bar.dart';
import '../../core/widgets/gecko_button.dart';
import '../../core/widgets/glass_card.dart';
import 'auth_provider.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _email = TextEditingController();
  final _pw = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _pw.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final err = await context.read<AuthProvider>().logIn(
      _email.text.trim(),
      _pw.text,
    );
    if (!mounted) return;
    if (err == null) {
      context.go('/shell');
    } else {
      setState(() => _error = err);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: const GeckoAppBar(title: '로그인'),
      body: SafeArea(top: false, child: GeckoBackdrop(
        child: ListView(
          padding: const EdgeInsets.all(GeckoDimensions.lg),
          children: [
            const SizedBox(height: GeckoDimensions.md),
            Text(
              '시공 관리 서비스에 접속하세요',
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
            if (_error != null) ...[
              const SizedBox(height: GeckoDimensions.sm),
              Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
            const SizedBox(height: GeckoDimensions.lg),
            GeckoPrimaryButton(text: '로그인', onPressed: _submit),
            const SizedBox(height: GeckoDimensions.sm),
            TextButton(
              onPressed: () => context.push('/auth/signup'),
              child: const Text('계정이 없으신가요? 회원가입'),
            ),
          ],
        ),
      )),
    );
  }
}
