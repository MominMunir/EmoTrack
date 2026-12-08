import 'package:cloud_firestore/cloud_firestore.dart';

typedef CareAssignment = ({String id, String clinicianUid, String label});
typedef CareSettings = ({
  CareAssignment? assignment,
  bool consentEnabled,
  bool clinician,
  bool canRemove,
});
typedef CareRequest = ({
  String patient,
  DateTime requestedAt,
  bool acknowledged,
});

typedef CareInbox = ({bool online, List<CareRequest> requests});

enum CareDelivery { submitted, alreadyPending, recent, unavailable }

/// A verified assignment and a separate consent document gate every request.
/// The inbox stores only routing fields, a timestamp, and acknowledgment.
class CareFollowUpService {
  CareFollowUpService(this._db, this._uid, this._isActive);

  final FirebaseFirestore _db;
  final String _uid;
  final bool Function() _isActive;
  static const _server = GetOptions(source: Source.server);
  static const _timeout = Duration(seconds: 15);

  DocumentReference<Map<String, dynamic>> get _assignment =>
      _db.collection('careAssignments').doc(_uid);
  DocumentReference<Map<String, dynamic>> get _consent =>
      _db.collection('careConsents').doc(_uid);
  CollectionReference<Map<String, dynamic>> get _requests =>
      _db.collection('careRequests');

  void _checkAccount() {
    if (!_isActive()) throw StateError('The active account changed.');
  }

  static CareAssignment? _readAssignment(Map<String, dynamic>? data) {
    if (data == null || data['active'] != true) return null;
    final id = data['assignmentId'];
    final clinicianUid = data['clinicianUid'];
    final label = data['clinicianLabel'];
    if (id is! String ||
        id.isEmpty ||
        clinicianUid is! String ||
        clinicianUid.isEmpty ||
        label is! String ||
        label.trim().isEmpty) {
      return null;
    }
    return (id: id, clinicianUid: clinicianUid, label: label.trim());
  }

  static bool _matches(Map<String, dynamic>? data, CareAssignment assignment) =>
      data?['assignmentId'] == assignment.id &&
      data?['clinicianUid'] == assignment.clinicianUid;

  Future<CareSettings> settings() async {
    _checkAccount();
    final result = await Future.wait([
      _assignment.get(_server),
      _consent.get(_server),
      _db.collection('careClinicians').doc(_uid).get(_server),
      _requests.doc(_uid).get(_server),
    ]).timeout(_timeout);
    _checkAccount();
    final assignment = _readAssignment(result[0].data());
    return (
      assignment: assignment,
      consentEnabled:
          assignment != null && _matches(result[1].data(), assignment),
      clinician: result[2].data()?['active'] == true,
      canRemove: result[1].exists || result[3].exists,
    );
  }

  Future<void> setConsent(CareAssignment? assignment, bool enabled) async {
    _checkAccount();
    await _db.runTransaction((transaction) async {
      final active = _readAssignment(
        (await transaction.get(_assignment)).data(),
      );
      _checkAccount();
      if (enabled) {
        if (assignment == null || active != assignment) {
          throw StateError('The care assignment changed.');
        }
        transaction.set(_consent, {
          'assignmentId': assignment.id,
          'clinicianUid': assignment.clinicianUid,
          'enabledAt': FieldValue.serverTimestamp(),
        });
      } else {
        transaction.delete(_consent);
        transaction.delete(_requests.doc(_uid));
      }
    }, timeout: _timeout);
  }

  Future<CareDelivery> request(CareAssignment intended) async {
    _checkAccount();
    return _db.runTransaction((transaction) async {
      final assignment = _readAssignment(
        (await transaction.get(_assignment)).data(),
      );
      final consent = (await transaction.get(_consent)).data();
      _checkAccount();
      if (assignment != intended || !_matches(consent, intended)) {
        return CareDelivery.unavailable;
      }
      final reference = _requests.doc(_uid);
      final existing = (await transaction.get(reference)).data();
      _checkAccount();
      if (_matches(existing, intended)) {
        if (existing!['status'] == 'pending') {
          return CareDelivery.alreadyPending;
        }
        final timestamp = existing['requestedAt'];
        if (timestamp is Timestamp &&
            DateTime.now().difference(timestamp.toDate()) <
                const Duration(days: 1)) {
          return CareDelivery.recent;
        }
      }
      transaction.set(reference, {
        'assignmentId': intended.id,
        'clinicianUid': intended.clinicianUid,
        'requestedAt': FieldValue.serverTimestamp(),
        'status': 'pending',
      });
      return CareDelivery.submitted;
    }, timeout: _timeout);
  }

  Stream<CareInbox> inbox() async* {
    _checkAccount();
    final query = _requests
        .where('clinicianUid', isEqualTo: _uid)
        .orderBy('status', descending: true)
        .orderBy('requestedAt', descending: true)
        .limit(40);
    await for (final snapshot in query.snapshots(
      includeMetadataChanges: true,
    )) {
      _checkAccount();
      if (snapshot.metadata.isFromCache) {
        yield (online: false, requests: const []);
        continue;
      }
      yield (
        online: true,
        requests: [
          for (final doc in snapshot.docs)
            if (doc.data()['requestedAt'] case Timestamp timestamp)
              (
                patient: doc.id,
                requestedAt: timestamp.toDate(),
                acknowledged: doc.data()['status'] == 'acknowledged',
              ),
        ],
      );
    }
  }

  Future<void> acknowledge(String patient) async {
    _checkAccount();
    await _db.runTransaction((transaction) async {
      final reference = _requests.doc(patient);
      final current = (await transaction.get(reference)).data();
      _checkAccount();
      if (current?['clinicianUid'] != _uid || current?['status'] != 'pending') {
        return;
      }
      transaction.update(reference, {
        'status': 'acknowledged',
        'acknowledgedAt': FieldValue.serverTimestamp(),
      });
    }, timeout: _timeout);
  }
}
