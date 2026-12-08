import 'dart:convert';
import 'dart:math';
import 'package:shared_preferences/shared_preferences.dart';

class TrustedContact {
  TrustedContact({required String name, required String phone})
    : name = name.trim(),
      phone = phone.replaceAll(RegExp(r'[ ()-]'), '') {
    if (this.name.isEmpty ||
        this.name.length > 80 ||
        !RegExp(r'^\+?[0-9]{7,15}$').hasMatch(this.phone)) {
      throw const FormatException(
        'Enter a name and a phone number with 7 to 15 digits.',
      );
    }
  }

  final String name;
  final String phone;
}

/// A durable per-user outbox. Writes are serialized to prevent lost updates.
class AccountLocalStore {
  AccountLocalStore(this.preferences);
  final SharedPreferences preferences;
  Future<void> _tail = Future<void>.value();
  static String key(String uid) => 'account_v1_${Uri.encodeComponent(uid)}';
  static String newId() => List.generate(
    20,
    (_) => Random.secure().nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();
  Map<String, dynamic> read(String uid) {
    final raw = preferences.getString(key(uid));
    if (raw == null) {
      return {
        'profile': <String, dynamic>{},
        'records': <String, dynamic>{},
        'pending': <String, dynamic>{},
      };
    }
    // A corrupt store is an error, never silently replaced with an empty one.
    return Map<String, dynamic>.from(jsonDecode(raw) as Map);
  }

  Future<void> mutate(String uid, void Function(Map<String, dynamic>) change) {
    final next = _tail.then((_) async {
      final state = read(uid);
      change(state);
      if (!await preferences.setString(key(uid), jsonEncode(state))) {
        throw StateError('Could not save data on this device.');
      }
    });
    _tail = next.catchError((Object _) {});
    return next;
  }

  TrustedContact? readTrustedContact(String uid) {
    return trustedContactFromState(read(uid));
  }

  static TrustedContact? trustedContactFromState(Map<String, dynamic> state) {
    final value = state['trustedContact'];
    if (value is! Map || value['name'] is! String || value['phone'] is! String) {
      return null;
    }
    try {
      return TrustedContact(
        name: value['name'] as String,
        phone: value['phone'] as String,
      );
    } on FormatException {
      return null;
    }
  }

  Future<void> saveTrustedContact(String uid, TrustedContact? contact) =>
      mutate(uid, (state) {
        if (contact == null) {
          state.remove('trustedContact');
        } else {
          state['trustedContact'] = {
            'name': contact.name,
            'phone': contact.phone,
          };
        }
      });

  Future<void> saveReportAudit(String uid, Map<String, dynamic> audit) =>
      mutate(uid, (state) => state['lastWellnessExport'] = audit);

  Future<void> profile(String uid, Map<String, dynamic> fields) => mutate(uid, (
    s,
  ) {
    final value = {
      ...Map<String, dynamic>.from(s['profile'] as Map),
      ...fields,
    };
    final revision = newId();
    s['profile'] = value;
    (s['pending'] as Map)['profile'] = {'revision': revision, 'data': value};
  });
  Future<String> add(
    String uid,
    String kind,
    Map<String, dynamic> data, {
    String? id,
  }) async {
    final recordId = id ?? newId();
    await mutate(uid, (s) {
      final value = {'id': recordId, 'kind': kind, 'data': data};
      (s['records'] as Map)[recordId] = value;
      (s['pending'] as Map)[recordId] = {'revision': newId(), 'data': value};
    });
    return recordId;
  }

  Future<void> acknowledge(String uid, String id, String revision) =>
      mutate(uid, (s) {
        final pending = s['pending'] as Map;
        if ((pending[id] as Map?)?['revision'] == revision) pending.remove(id);
      });
  Future<void> mergeProfile(String uid, Map<String, dynamic> cloud) =>
      mutate(uid, (s) {
        if (!(s['pending'] as Map).containsKey('profile')) s['profile'] = cloud;
      });
  Future<void> mergeRecords(String uid, Iterable<Map<String, dynamic>> cloud) =>
      mutate(uid, (s) {
        for (final record in cloud) {
          if (!(s['pending'] as Map).containsKey(record['id'])) {
            (s['records'] as Map)[record['id']] = record;
          }
        }
      });
  Future<void> remove(String uid) async {
    await _tail;
    if (!await preferences.remove(key(uid))) {
      throw StateError('Local cleanup failed.');
    }
  }
}
