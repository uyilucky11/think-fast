import 'package:cloud_firestore/cloud_firestore.dart';

/// Where a player's records are backed up online.
abstract interface class CloudProgressStore {
  /// The records saved for [uid], or null if there are none yet.
  Future<Map<String, Object>?> fetch(String uid);

  Future<void> save(String uid, Map<String, Object> records);
}

/// Stores records in `users/{uid}` (`records` map). Security rules only let
/// a player read and write their own document.
class FirestoreProgressStore implements CloudProgressStore {
  FirestoreProgressStore(this._firestore);

  static const String collection = 'users';
  static const int schemaVersion = 1;

  final FirebaseFirestore _firestore;

  DocumentReference<Map<String, dynamic>> _doc(String uid) =>
      _firestore.collection(collection).doc(uid);

  @override
  Future<Map<String, Object>?> fetch(String uid) async {
    final snapshot = await _doc(uid).get();
    final records = snapshot.data()?['records'];
    if (records is! Map) return null;
    return {
      for (final MapEntry(:key, :value) in records.entries)
        if (key is String && (value is int || value is String))
          key: value as Object,
    };
  }

  @override
  Future<void> save(String uid, Map<String, Object> records) => _doc(uid).set({
    'records': records,
    'schema': schemaVersion,
    'updatedAt': FieldValue.serverTimestamp(),
  });
}
