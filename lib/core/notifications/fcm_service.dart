import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';

class FcmService {
  FcmService({
    FirebaseMessaging? messaging,
    FirebaseAuth? auth,
    FirebaseFirestore? firestore,
  }) : _messaging = messaging ?? FirebaseMessaging.instance,
       _auth = auth ?? FirebaseAuth.instance,
       _firestore = firestore ?? FirebaseFirestore.instance;

  final FirebaseMessaging _messaging;
  final FirebaseAuth _auth;
  final FirebaseFirestore _firestore;
  StreamSubscription<User?>? _authSubscription;
  StreamSubscription<String>? _registrationSubscription;
  Future<void> _operation = Future<void>.value();
  String? _currentUid;
  String? _currentFid;
  bool _initialized = false;

  Future<void> initialize() async {
    if (_initialized) return;
    _initialized = true;

    try {
      final settings = await _messaging.getNotificationSettings();
      if (settings.authorizationStatus == AuthorizationStatus.notDetermined) {
        await _messaging.requestPermission(
          alert: true,
          badge: true,
          sound: true,
          provisional: true,
        );
      }
      await _messaging.setForegroundNotificationPresentationOptions(
        alert: true,
        badge: true,
        sound: true,
      );

      _authSubscription = _auth.authStateChanges().listen(_enqueueAuthChange);
      _registrationSubscription = _messaging.onRegistered.listen(
        _enqueueFidChange,
      );
      await _enqueue(() => _handleAuthChange(_auth.currentUser));
    } catch (error, stackTrace) {
      debugPrint('FCM initialization failed: $error\n$stackTrace');
    }
  }

  Future<void> dispose() async {
    await _authSubscription?.cancel();
    await _registrationSubscription?.cancel();
  }

  void _enqueueAuthChange(User? user) {
    unawaited(_enqueue(() => _handleAuthChange(user)));
  }

  void _enqueueFidChange(String fid) {
    unawaited(_enqueue(() => _handleFidChange(fid)));
  }

  Future<void> _enqueue(Future<void> Function() operation) {
    _operation = _operation.then((_) => operation()).catchError((
      error,
      stackTrace,
    ) {
      debugPrint('FCM operation failed: $error\n$stackTrace');
    });
    return _operation;
  }

  Future<void> _handleAuthChange(User? user) async {
    if (_currentUid != null && _currentUid != user?.uid) {
      await _deleteFid(_currentUid!, _currentFid);
    }
    _currentUid = user?.uid;
    _currentFid = null;
    if (user == null) return;

    await _messaging.register();
  }

  Future<void> _handleFidChange(String fid) async {
    final uid = _currentUid ?? _auth.currentUser?.uid;
    if (uid == null) return;
    await _saveFid(uid, fid);
  }

  Future<void> _saveFid(String uid, String fid) async {
    _currentUid = uid;
    _currentFid = fid;
    final registrations = _firestore
        .collection('users')
        .doc(uid)
        .collection('fcmTokens');
    final existing = await registrations
        .where('fid', isEqualTo: fid)
        .limit(1)
        .get();
    final reference = existing.docs.isEmpty
        ? registrations.doc()
        : existing.docs.first.reference;
    await reference.set({
      'fid': fid,
      'platform': _platform,
      'updatedAt': FieldValue.serverTimestamp(),
      if (existing.docs.isEmpty) 'createdAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  Future<void> _deleteFid(String uid, String? fid) async {
    if (fid == null) return;
    final registrations = _firestore
        .collection('users')
        .doc(uid)
        .collection('fcmTokens');
    final matches = await registrations.where('fid', isEqualTo: fid).get();
    for (final document in matches.docs) {
      await document.reference.delete();
    }
  }

  String get _platform {
    if (kIsWeb) return 'web';
    return defaultTargetPlatform.name;
  }
}
