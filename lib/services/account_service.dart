import 'dart:async';
import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../config/firebase_client_config.dart';
import 'account_local_store.dart';
import 'care_follow_up_service.dart';
import 'emotion_state_service.dart';

class AccountService extends ChangeNotifier {
  AccountService._();
  static final instance = AccountService._();
  AccountLocalStore? _store;
  FirebaseAuth? _auth;
  FirebaseFirestore? _db;
  StreamSubscription<User?>? _authSubscription;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>?
  _profileSubscription;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _recordsSubscription;
  Timer? _timer;
  String _uid = 'guest';
  String get scope => _uid;
  User? user;
  bool ready = false, switching = false, guestMode = false;
  bool _syncing = false, _deleting = false;
  bool _cloudAvailable = false;
  Future<void>? _googleInitialization;
  int _generation = 0;
  String? setupError, syncError;
  Map<String, dynamic> profile = {};
  List<Map<String, dynamic>> _records = const [];
  List<Map<String, dynamic>> get records => _records;
  Map<String, List<Map<String, dynamic>>> _recordsByKind = const {};
  TrustedContact? _trustedContact;
  TrustedContact? get trustedContact => _trustedContact;

  CareFollowUpService? get careFollowUp {
    final db = _db;
    final current = user;
    if (db == null ||
        current == null ||
        !current.emailVerified ||
        switching ||
        _deleting ||
        current.uid != _uid) {
      return null;
    }
    return CareFollowUpService(
      db,
      current.uid,
      () =>
          _uid == current.uid &&
          user?.uid == current.uid &&
          user?.emailVerified == true &&
          !switching &&
          !_deleting,
    );
  }

  int pendingCount = 0;
  final Expando<String> _checkinIds = Expando<String>();
  Future<void> recordCheckin(
    Object result,
    String source,
    String emotion,
    double confidence,
    Map<String, double> scores,
  ) async {
    if (_store == null) return;
    final id = _checkinIds[result] ??= AccountLocalStore.newId();
    try {
      await saveRecord('checkin', {
        'capturedAt': DateTime.now().toUtc().toIso8601String(),
        'source': source,
        'emotion': emotion,
        'confidence': confidence,
        'scores': scores,
      }, id: id);
    } catch (e) {
      syncError = errorMessage(e);
      notifyListeners();
    }
  }

  String get displayName =>
      (profile['name'] as String?)?.trim().isNotEmpty == true
      ? profile['name'] as String
      : user?.displayName ?? 'Guest';
  String get syncLabel => syncError != null
      ? 'Saved locally · sync needs attention'
      : user == null
      ? 'Local only · guest'
      : _syncing
      ? 'Syncing…'
      : pendingCount > 0
      ? 'Saved locally · pending sync'
      : !_cloudAvailable
      ? 'Cached data · waiting for cloud'
      : 'Synced';
  List<Map<String, dynamic>> ofKind(String kind) =>
      _recordsByKind[kind] ?? const [];

  Future<void> saveTrustedContact(
    TrustedContact? contact, {
    required String scope,
  }) async {
    _checkScope(scope);
    await _store!.saveTrustedContact(scope, contact);
    if (_uid == scope && !switching) {
      _reload();
      notifyListeners();
    }
  }

  Future<void> saveReportAudit(
    Map<String, dynamic> audit, {
    required String scope,
  }) {
    _checkScope(scope);
    return _store!.saveReportAudit(scope, audit);
  }

  void _checkScope(String scope) {
    if (_uid != scope || switching || _deleting || _store == null) {
      throw StateError('The account changed. Reopen this action to try again.');
    }
  }

  Future<void> initialize() async {
    if (ready) return;
    _store = AccountLocalStore(await SharedPreferences.getInstance());
    try {
      await Firebase.initializeApp(options: firebaseClientOptions());
      _auth = FirebaseAuth.instance;
      _db = FirebaseFirestore.instance;
      // The explicit local outbox also covers cache eviction and guest use.
      if (!kIsWeb &&
          (defaultTargetPlatform == TargetPlatform.android ||
              defaultTargetPlatform == TargetPlatform.iOS ||
              defaultTargetPlatform == TargetPlatform.macOS)) {
        _db!.settings = const Settings(persistenceEnabled: true);
      }
      await _changeUser(_auth!.currentUser);
      _authSubscription = _auth!.userChanges().listen((u) {
        unawaited(
          _changeUser(u).catchError((Object e) {
            syncError = errorMessage(e);
            switching = false;
            notifyListeners();
          }),
        );
      });
      _timer = Timer.periodic(
        const Duration(seconds: 30),
        (_) => unawaited(sync()),
      );
    } catch (e) {
      setupError =
          'Firebase setup is incomplete. See FIREBASE_SETUP.md. ${errorMessage(e)}';
      _auth = null;
      _db = null;
      await _changeUser(null);
    }
    ready = true;
    notifyListeners();
  }

  Future<void> _changeUser(User? next, {bool force = false}) async {
    final uid = next?.uid ?? 'guest';
    if (!force && uid == _uid && user?.uid == next?.uid && ready) {
      user = next;
      notifyListeners();
      return;
    }
    final generation = ++_generation;
    switching = true;
    notifyListeners();
    await _profileSubscription?.cancel();
    await _recordsSubscription?.cancel();
    if (generation != _generation) return;
    _uid = uid;
    user = next;
    _syncing = false;
    syncError = null;
    _cloudAvailable = false;
    EmotionStateService.instance.clear();
    _reload();
    switching = false;
    notifyListeners();
    if (next == null || _db == null) return;
    final root = _db!.collection('users').doc(uid);
    if (profile.isEmpty) {
      await _store!.mergeProfile(uid, {
        'name': next.displayName ?? next.email?.split('@').first ?? 'User',
        'goals': '',
        'voiceEnabled': true,
        'cameraEnabled': true,
        'remindersEnabled': false,
        'updatedAt': DateTime.now().toUtc().toIso8601String(),
      });
      if (generation != _generation) return;
      _reload();
      notifyListeners();
    }
    _profileSubscription = root
        .snapshots(includeMetadataChanges: true)
        .listen(
          (snapshot) async {
            if (generation != _generation ||
                snapshot.metadata.hasPendingWrites ||
                _deleting) {
              return;
            }
            _cloudAvailable = !snapshot.metadata.isFromCache;
            try {
              if (snapshot.exists) {
                await _store!.mergeProfile(uid, snapshot.data()!);
              } else if (!snapshot.metadata.isFromCache &&
                  !(_store!.read(uid)['pending'] as Map).containsKey(
                    'profile',
                  )) {
                await _store!.profile(
                  uid,
                  Map<String, dynamic>.from(
                    _store!.read(uid)['profile'] as Map,
                  ),
                );
                unawaited(sync());
              }
              if (generation == _generation) {
                _reload();
                notifyListeners();
              }
            } catch (e) {
              if (generation == _generation) {
                syncError = errorMessage(e);
                notifyListeners();
              }
            }
          },
          onError: (Object e) {
            if (generation == _generation) {
              syncError = errorMessage(e);
              notifyListeners();
            }
          },
        );
    _recordsSubscription = root
        .collection('records')
        .snapshots()
        .listen(
          (snapshot) async {
            if (generation != _generation ||
                snapshot.metadata.hasPendingWrites ||
                _deleting) {
              return;
            }
            try {
              await _store!.mergeRecords(
                uid,
                snapshot.docs.map((d) => {...d.data(), 'id': d.id}),
              );
              if (generation == _generation) {
                _reload();
                notifyListeners();
              }
            } catch (e) {
              if (generation == _generation) {
                syncError = errorMessage(e);
                notifyListeners();
              }
            }
          },
          onError: (Object e) {
            if (generation == _generation) {
              syncError = errorMessage(e);
              notifyListeners();
            }
          },
        );
    unawaited(sync());
  }

  void _reload() {
    try {
      final state = _store!.read(_uid);
      profile = Map<String, dynamic>.from(state['profile'] as Map);
      _trustedContact = AccountLocalStore.trustedContactFromState(state);
      final values = (state['records'] as Map).values
          .cast<Map<String, dynamic>>()
          .toList();
      if (!_sameStoredValue(_records, values)) {
        _records = List.unmodifiable(
          values.map((value) => _freeze(value) as Map<String, dynamic>),
        );
        final index = <String, List<Map<String, dynamic>>>{};
        for (final record in _records) {
          final kind = record['kind'];
          final data = record['data'];
          if (kind is String && data is Map<String, dynamic>) {
            index.putIfAbsent(kind, () => []).add(data);
          }
        }
        _recordsByKind = {
          for (final entry in index.entries)
            entry.key: List.unmodifiable(entry.value..sort(_newestFirst)),
        };
      }
      pendingCount = (state['pending'] as Map).length;
    } catch (_) {
      profile = {};
      _records = const [];
      _recordsByKind = const {};
      _trustedContact = null;
      pendingCount = 0;
      syncError =
          'Local history could not be read. The stored copy has been preserved.';
    }
  }

  Future<void> updateProfile(
    Map<String, dynamic> fields, {
    String? expectedScope,
  }) async {
    if (expectedScope != null) _checkScope(expectedScope);
    if (_deleting) throw StateError('Account deletion is in progress.');
    final uid = _uid;
    await _store!.profile(uid, {
      ...fields,
      'updatedAt': DateTime.now().toUtc().toIso8601String(),
    });
    if (_uid == uid) {
      _reload();
      notifyListeners();
      unawaited(sync());
    }
  }

  Future<void> saveRecord(
    String kind,
    Map<String, dynamic> data, {
    String? id,
    String? expectedScope,
  }) async {
    if (expectedScope != null) _checkScope(expectedScope);
    if (_store == null || _deleting) {
      throw StateError('Account storage is not ready.');
    }
    final uid = _uid;
    await _store!.add(uid, kind, data, id: id);
    if (_uid == uid) {
      _reload();
      notifyListeners();
      unawaited(sync());
    }
  }

  Future<void> sync() async {
    if (_syncing || user == null || _db == null || _deleting) return;
    final uid = _uid, generation = _generation;
    _syncing = true;
    syncError = null;
    notifyListeners();
    try {
      final pending = Map<String, dynamic>.from(
        _store!.read(uid)['pending'] as Map,
      );
      for (final entry in pending.entries) {
        if (generation != _generation || _deleting) break;
        final operation = Map<String, dynamic>.from(entry.value as Map);
        final root = _db!.collection('users').doc(uid);
        final ref = entry.key == 'profile'
            ? root
            : root.collection('records').doc(entry.key);
        await ref
            .set(Map<String, dynamic>.from(operation['data'] as Map))
            .timeout(const Duration(seconds: 10));
        await _store!.acknowledge(
          uid,
          entry.key,
          operation['revision'] as String,
        );
      }
    } on TimeoutException {
      /* Kept in outbox, stable IDs make retries safe. */
    } catch (e) {
      if (generation == _generation) syncError = errorMessage(e);
    } finally {
      if (generation == _generation) {
        _syncing = false;
        _reload();
        notifyListeners();
      }
    }
  }

  FirebaseAuth get auth =>
      _auth ??
      (throw StateError('Configure Firebase first. See FIREBASE_SETUP.md.'));
  Future<void> signIn(String email, String password) async {
    final result = await auth.signInWithEmailAndPassword(
      email: email.trim(),
      password: password,
    );
    await _changeUser(result.user);
  }

  Future<void> signUp(String name, String email, String password) async {
    final result = await auth.createUserWithEmailAndPassword(
      email: email.trim(),
      password: password,
    );
    await result.user!.updateDisplayName(name.trim());
    await _changeUser(result.user);
    await updateProfile({'name': name.trim()});
    try {
      await result.user!.sendEmailVerification();
    } catch (_) {
      syncError =
          'Account created. Resend the verification email from Profile.';
      notifyListeners();
    }
  }

  Future<UserCredential> _google({bool reauthenticate = false}) async {
    final firebaseAuth = auth;
    if (kIsWeb) {
      final provider = GoogleAuthProvider();
      return reauthenticate
          ? user!.reauthenticateWithPopup(provider)
          : firebaseAuth.signInWithPopup(provider);
    }
    if (defaultTargetPlatform != TargetPlatform.android &&
        defaultTargetPlatform != TargetPlatform.iOS &&
        defaultTargetPlatform != TargetPlatform.macOS) {
      throw UnsupportedError(
        'Use email/password on this platform. Google sign-in is available on mobile and web.',
      );
    }
    const serverId = String.fromEnvironment('GOOGLE_SERVER_CLIENT_ID');
    const clientId = String.fromEnvironment('GOOGLE_IOS_CLIENT_ID');
    await (_googleInitialization ??= GoogleSignIn.instance.initialize(
      serverClientId: serverId.isEmpty ? null : serverId,
      clientId: clientId.isEmpty ? null : clientId,
    ));
    final googleUser = await GoogleSignIn.instance.authenticate();
    final credential = GoogleAuthProvider.credential(
      idToken: googleUser.authentication.idToken,
    );
    return reauthenticate
        ? user!.reauthenticateWithCredential(credential)
        : firebaseAuth.signInWithCredential(credential);
  }

  Future<void> googleSignIn() async {
    final result = await _google();
    await _changeUser(result.user);
  }

  Future<void> resetPassword(String email) =>
      auth.sendPasswordResetEmail(email: email.trim());
  Future<void> verifyEmail() async {
    await user?.sendEmailVerification();
  }

  Future<void> reloadUser() async {
    await user?.reload();
    user = auth.currentUser;
    notifyListeners();
  }

  Future<void> enterGuest() async {
    guestMode = true;
    _store ??= AccountLocalStore(await SharedPreferences.getInstance());
    if (_auth?.currentUser != null) await _auth!.signOut();
    await _changeUser(null);
    notifyListeners();
  }

  Future<void> signOut() async {
    guestMode = false;
    await _auth?.signOut();
    await _changeUser(null);
    notifyListeners();
  }

  Future<int> importDeviceReports() async {
    if (user == null) {
      throw StateError('Sign in before importing device reports.');
    }
    final prefs = _store!.preferences;
    final uid = _uid;
    final legacy = prefs.getStringList('fusion_reports_v1') ?? [];
    int imported = 0;
    for (var i = 0; i < legacy.length; i++) {
      final existing = _store!.read(uid)['records'] as Map;
      final id = 'legacy_${sha256.convert(utf8.encode(legacy[i]))}';
      if (!existing.containsKey(id)) {
        await _store!.add(
          uid,
          'fusion',
          Map<String, dynamic>.from(jsonDecode(legacy[i]) as Map),
          id: id,
        );
        imported++;
      }
    }
    final guestRecords = (_store!.read('guest')['records'] as Map).values;
    for (final value in guestRecords) {
      final record = Map<String, dynamic>.from(value as Map);
      if (!(_store!.read(uid)['records'] as Map).containsKey(record['id'])) {
        await _store!.add(
          uid,
          record['kind'] as String,
          Map<String, dynamic>.from(record['data'] as Map),
          id: record['id'] as String,
        );
        imported++;
      }
    }
    if (_uid == uid) {
      _reload();
      notifyListeners();
      unawaited(sync());
    }
    return imported;
  }

  Future<void> deleteAccount(String password) async {
    final current = user;
    if (current == null || _db == null) {
      throw StateError('Sign in to delete your account.');
    }
    if (current.providerData.any((p) => p.providerId == 'password')) {
      await current.reauthenticateWithCredential(
        EmailAuthProvider.credential(email: current.email!, password: password),
      );
    } else {
      await _google(reauthenticate: true);
    }
    _deleting = true;
    try {
      while (_syncing) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      await _db!.waitForPendingWrites().timeout(const Duration(seconds: 15));
      await _profileSubscription?.cancel();
      await _recordsSubscription?.cancel();
      final root = _db!.collection('users').doc(current.uid);
      while (true) {
        final page = await root
            .collection('records')
            .limit(400)
            .get(const GetOptions(source: Source.server))
            .timeout(const Duration(seconds: 15));
        if (page.docs.isEmpty) break;
        final batch = _db!.batch();
        for (final doc in page.docs) {
          batch.delete(doc.reference);
        }
        await batch.commit().timeout(const Duration(seconds: 15));
      }
      await _deleteCloudProfile(root);
      await current.delete();
      await _store!.remove(current.uid);
      guestMode = false;
      await _changeUser(null);
    } catch (_) {
      _deleting = false;
      await _changeUser(_auth!.currentUser, force: true);
      rethrow;
    } finally {
      _deleting = false;
      notifyListeners();
    }
  }

  Future<void> _deleteCloudProfile(
    DocumentReference<Map<String, dynamic>> profile,
  ) async {
    final db = _db!;
    const timeout = Duration(seconds: 15);
    final uid = profile.id;
    final consent = db.collection('careConsents').doc(uid);
    final request = db.collection('careRequests').doc(uid);
    try {
      await Future.wait([
        consent.get(const GetOptions(source: Source.server)),
        request.get(const GetOptions(source: Source.server)),
      ]).timeout(timeout);
    } on FirebaseException catch (error) {
      // Older rule deployments have no care collections for mobile clients.
      if (error.code != 'permission-denied') rethrow;
      await profile.delete().timeout(timeout);
      return;
    }
    final batch = db.batch()
      ..delete(profile)
      ..delete(consent)
      ..delete(request);
    await batch.commit().timeout(timeout);
  }

  @override
  void dispose() {
    _timer?.cancel();
    unawaited(_authSubscription?.cancel());
    unawaited(_profileSubscription?.cancel());
    unawaited(_recordsSubscription?.cancel());
    super.dispose();
  }

  @visibleForTesting
  Future<void> useLocalStoreForTesting(SharedPreferences preferences) async {
    _timer?.cancel();
    await _authSubscription?.cancel();
    await _profileSubscription?.cancel();
    await _recordsSubscription?.cancel();
    _auth = null;
    _db = null;
    _store = AccountLocalStore(preferences);
    ready = true;
    guestMode = true;
    setupError = null;
    await _changeUser(null, force: true);
  }

  static String errorMessage(Object error) {
    if (error is GoogleSignInException) {
      return switch (error.code) {
        GoogleSignInExceptionCode.canceled => 'Google sign-in was cancelled.',
        GoogleSignInExceptionCode.clientConfigurationError ||
        GoogleSignInExceptionCode.providerConfigurationError =>
          'Google sign-in setup is incomplete. Check the client IDs and signing fingerprints in FIREBASE_SETUP.md.',
        GoogleSignInExceptionCode.interrupted =>
          'Google sign-in was interrupted. Please retry.',
        _ => 'Google sign-in failed. Please retry or use email and password.',
      };
    }
    if (error is FirebaseAuthException) {
      return switch (error.code) {
        'invalid-credential' ||
        'wrong-password' ||
        'user-not-found' => 'Email or password is incorrect.',
        'email-already-in-use' =>
          'An account already uses this email. Sign in or reset its password.',
        'weak-password' => 'Choose a stronger password.',
        'network-request-failed' =>
          'Internet is required for this account action. Please reconnect.',
        'too-many-requests' => 'Too many attempts. Please wait and retry.',
        'requires-recent-login' =>
          'Sign in again before deleting your account.',
        'operation-not-allowed' =>
          'Enable this sign-in provider in Firebase Authentication.',
        'user-disabled' => 'This account has been disabled.',
        _ => error.message ?? 'The account action failed. Please retry.',
      };
    }
    if (error is FirebaseException && error.code == 'permission-denied') {
      return 'Cloud access denied. Check the deployed Firestore rules.';
    }
    if (error is TimeoutException) {
      return 'The connection timed out. Reconnect and retry.';
    }
    return '$error';
  }
}

int _newestFirst(Map<String, dynamic> a, Map<String, dynamic> b) {
  final first = DateTime.tryParse('${a['capturedAt']}');
  final second = DateTime.tryParse('${b['capturedAt']}');
  if (first == null) return second == null ? 0 : 1;
  return second == null ? -1 : second.compareTo(first);
}

Object? _freeze(Object? value) {
  if (value is Map<String, dynamic>) {
    return Map<String, dynamic>.unmodifiable(
      value.map((key, entry) => MapEntry(key, _freeze(entry))),
    );
  }
  if (value is List) return List<dynamic>.unmodifiable(value.map(_freeze));
  return value;
}

bool _sameStoredValue(Object? a, Object? b) {
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (var index = 0; index < a.length; index++) {
      if (!_sameStoredValue(a[index], b[index])) return false;
    }
    return true;
  }
  if (a is Map && b is Map) {
    return a.length == b.length &&
        a.keys.every(
          (key) => b.containsKey(key) && _sameStoredValue(a[key], b[key]),
        );
  }
  return a == b;
}
