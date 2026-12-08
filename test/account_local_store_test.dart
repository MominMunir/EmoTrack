import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:EmoTrack/services/account_local_store.dart';

void main() {
  late AccountLocalStore store;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    store = AccountLocalStore(await SharedPreferences.getInstance());
  });
  test('user records and profile never cross account scopes', () async {
    await store.profile('alice', {'name': 'Alice'});
    await store.add('alice', 'fusion', {'emotion': 'happy'}, id: 'report1');
    expect(store.read('bob')['profile'], isEmpty);
    expect(store.read('bob')['records'], isEmpty);
    expect((store.read('alice')['records'] as Map).length, 1);
  });
  test('concurrent saves survive restart without losing records', () async {
    await Future.wait(
      List.generate(
        30,
        (i) => store.add('alice', 'checkin', {'index': i}, id: 'record_$i'),
      ),
    );
    final reopened = AccountLocalStore(await SharedPreferences.getInstance());
    expect((reopened.read('alice')['records'] as Map).length, 30);
    expect((reopened.read('alice')['pending'] as Map).length, 30);
  });
  test(
    'retry IDs are idempotent and old sync acknowledgment cannot erase a new edit',
    () async {
      await store.add('alice', 'fusion', {'value': 1}, id: 'stable');
      final oldRevision =
          ((store.read('alice')['pending'] as Map)['stable'] as Map)['revision']
              as String;
      await store.add('alice', 'fusion', {'value': 2}, id: 'stable');
      await store.acknowledge('alice', 'stable', oldRevision);
      expect((store.read('alice')['records'] as Map).length, 1);
      expect(
        (store.read('alice')['pending'] as Map).containsKey('stable'),
        true,
      );
      final currentRevision =
          ((store.read('alice')['pending'] as Map)['stable'] as Map)['revision']
              as String;
      await store.acknowledge('alice', 'stable', currentRevision);
      expect(store.read('alice')['pending'], isEmpty);
    },
  );
  test(
    'cloud snapshots cannot overwrite pending local profile changes',
    () async {
      await store.profile('alice', {'name': 'Local'});
      await store.mergeProfile('alice', {'name': 'Remote'});
      expect((store.read('alice')['profile'] as Map)['name'], 'Local');
      final revision =
          ((store.read('alice')['pending'] as Map)['profile']
                  as Map)['revision']
              as String;
      await store.acknowledge('alice', 'profile', revision);
      await store.mergeProfile('alice', {'name': 'Remote'});
      expect((store.read('alice')['profile'] as Map)['name'], 'Remote');
    },
  );
  test('removing one account preserves another account', () async {
    await store.profile('alice', {'name': 'Alice'});
    await store.profile('bob', {'name': 'Bob'});
    await store.remove('alice');
    expect(store.read('alice')['profile'], isEmpty);
    expect((store.read('bob')['profile'] as Map)['name'], 'Bob');
  });
}
