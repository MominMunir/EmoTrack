import 'package:flutter/material.dart';
import '../services/account_service.dart';
import 'auth_screen.dart';
import 'main_shell_screen.dart';

class AccountGate extends StatelessWidget {
  const AccountGate({super.key});
  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: AccountService.instance,
    builder: (_, _) {
      final account = AccountService.instance;
      if (account.switching) {
        return const Scaffold(body: Center(child: CircularProgressIndicator()));
      }
      if (account.user != null || account.guestMode) {
        return MainShellScreen(key: ValueKey(account.scope));
      }
      return const AuthScreen();
    },
  );
}
