import 'package:flutter/material.dart';

import '../services/account_local_store.dart';
import '../services/account_service.dart';

Future<void> editTrustedContact(BuildContext context) => showDialog<void>(
  context: context,
  builder: (_) => const _TrustedContactDialog(),
);

class _TrustedContactDialog extends StatefulWidget {
  const _TrustedContactDialog();

  @override
  State<_TrustedContactDialog> createState() => _TrustedContactDialogState();
}

class _TrustedContactDialogState extends State<_TrustedContactDialog> {
  final _account = AccountService.instance;
  late final String _scope;
  late final TextEditingController _name, _phone;
  bool _saving = false, _hasContact = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _scope = _account.scope;
    final contact = _account.trustedContact;
    _hasContact = contact != null;
    _name = TextEditingController(text: contact?.name);
    _phone = TextEditingController(text: contact?.phone);
  }

  Future<void> _save({bool remove = false}) async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await _account.saveTrustedContact(
        remove ? null : TrustedContact(name: _name.text, phone: _phone.text),
        scope: _scope,
      );
      if (mounted) Navigator.of(context).pop();
    } catch (error) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = error is FormatException
              ? error.message
              : AccountService.errorMessage(error);
        });
      }
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Trusted contact'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text('Stored on this device for your account.'),
          TextField(
            controller: _name,
            maxLength: 80,
            decoration: const InputDecoration(labelText: 'Name'),
          ),
          TextField(
            controller: _phone,
            keyboardType: TextInputType.phone,
            maxLength: 30,
            decoration: const InputDecoration(labelText: 'Phone number'),
          ),
          if (_error != null) Text(_error!),
        ],
      ),
    ),
    actions: [
      if (_hasContact)
        TextButton(
          onPressed: _saving ? null : () => _save(remove: true),
          child: const Text('Remove'),
        ),
      TextButton(
        onPressed: _saving ? null : () => Navigator.of(context).pop(),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: _saving ? null : _save,
        child: const Text('Save contact'),
      ),
    ],
  );
}
