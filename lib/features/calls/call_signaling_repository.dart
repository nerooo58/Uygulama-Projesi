import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';

import '../../core/firestore/firestore_paths.dart';
import '../../core/notifications/push_notification_service.dart';
import '../profile/profile_model.dart';
import 'call_model.dart';

class CallSignalingRepository implements CallSignalingDataSource {
  CallSignalingRepository({FirebaseFirestore? firestore})
    : _firestore = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _firestore;

  DocumentReference<Map<String, dynamic>> _callRef(String callId) =>
      _firestore.doc(FirestorePaths.callDoc(callId));

  CollectionReference<Map<String, dynamic>> _candidatesCol(
    String callId, {
    required bool isCaller,
  }) => _firestore.collection(
    isCaller
        ? FirestorePaths.callCallerCandidates(callId)
        : FirestorePaths.callCalleeCandidates(callId),
  );

  @override
  Stream<List<CallRecord>> watchIncomingCalls(String uid) {
    if (uid.isEmpty) {
      return Stream<List<CallRecord>>.value(const <CallRecord>[]);
    }
    return _firestore
        .collection(FirestorePaths.calls)
        .where('memberUids', arrayContains: uid)
        .where('status', isEqualTo: CallStatus.ringing.wireValue)
        .orderBy('updatedAt', descending: true)
        .limit(10)
        .snapshots()
        .map(
          (snapshot) => snapshot.docs
              .map(_safeParseCall)
              .whereType<CallRecord>()
              .where((call) => call.calleeUid == uid)
              .toList(growable: false),
        );
  }

  @override
  Stream<CallRecord?> watchCall(String callId) =>
      _callRef(callId).snapshots().map(_safeParseCall);

  @override
  Future<CallRecord> createCall({
    required String callerUid,
    required String calleeUid,
    required CallType callType,
    required CallSessionDescription offer,
  }) async {
    try {
      final pair = FirestorePaths.canonicalPairUids(callerUid, calleeUid);
      final ref = _firestore.collection(FirestorePaths.calls).doc();
      await ref.set(<String, Object?>{
        'memberUids': pair,
        'callerUid': callerUid,
        'calleeUid': calleeUid,
        'callType': callType.wireValue,
        'status': CallStatus.ringing.wireValue,
        'offer': offer.toMap(),
        'offerSeq': 1,
        'offerByUid': callerUid,
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
      unawaited(
        _dispatchIncomingCallPush(
          callId: ref.id,
          callerUid: callerUid,
          calleeUid: calleeUid,
          callType: callType,
        ),
      );
      final created = await ref.get();
      final parsed = _safeParseCall(created);
      if (parsed != null) {
        return parsed;
      }
      return CallRecord(
        id: ref.id,
        memberUids: pair,
        callerUid: callerUid,
        calleeUid: calleeUid,
        callType: callType,
        status: CallStatus.ringing,
        offer: offer,
        offerSeq: 1,
        offerByUid: callerUid,
      );
    } on FirebaseException catch (error) {
      throw CallOperationException(_friendlyError(error), code: error.code);
    }
  }

  @override
  Future<void> updateStatus({
    required String callId,
    required CallStatus status,
    CallSessionDescription? answer,
  }) async {
    try {
      final payload = <String, Object?>{
        'status': status.wireValue,
        'updatedAt': FieldValue.serverTimestamp(),
        if (answer != null) 'answer': answer.toMap(),
        if (answer != null) 'answerSeq': 1,
        if (status.isTerminal) 'endedAt': FieldValue.serverTimestamp(),
      };
      await _callRef(callId).update(payload);
    } on FirebaseException catch (error) {
      throw CallOperationException(_friendlyError(error), code: error.code);
    }
  }

  @override
  Future<void> updateOffer({
    required String callId,
    required CallSessionDescription offer,
  }) async {
    try {
      await _callRef(callId).update(<String, Object?>{
        'offer': offer.toMap(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
    } on FirebaseException catch (error) {
      throw CallOperationException(_friendlyError(error), code: error.code);
    }
  }

  @override
  Future<void> updateRenegotiationOffer({
    required String callId,
    required CallSessionDescription offer,
    required int offerSeq,
    required String offerByUid,
  }) async {
    try {
      await _callRef(callId).update(<String, Object?>{
        'offer': offer.toMap(),
        'offerSeq': offerSeq,
        'offerByUid': offerByUid,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    } on FirebaseException catch (error) {
      throw CallOperationException(_friendlyError(error), code: error.code);
    }
  }

  @override
  Future<void> updateRenegotiationAnswer({
    required String callId,
    required CallSessionDescription answer,
    required int answerSeq,
    required String answerByUid,
  }) async {
    try {
      await _callRef(callId).update(<String, Object?>{
        'answer': answer.toMap(),
        'answerSeq': answerSeq,
        'answerByUid': answerByUid,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    } on FirebaseException catch (error) {
      throw CallOperationException(_friendlyError(error), code: error.code);
    }
  }

  @override
  Future<void> addIceCandidate({
    required String callId,
    required List<String> memberUids,
    required String senderUid,
    required bool isCaller,
    required CallIceCandidateData candidate,
  }) async {
    try {
      await _candidatesCol(callId, isCaller: isCaller).add(<String, Object?>{
        'senderUid': senderUid,
        'memberUids': memberUids,
        'candidate': candidate.candidate,
        if (candidate.sdpMid != null) 'sdpMid': candidate.sdpMid,
        if (candidate.sdpMLineIndex != null)
          'sdpMLineIndex': candidate.sdpMLineIndex,
        'createdAt': FieldValue.serverTimestamp(),
      });
    } on FirebaseException {
      // Candidate trickle errors are non-fatal; keep call session responsive.
    }
  }

  @override
  Stream<List<CallIceCandidateData>> watchIceCandidates({
    required String callId,
    required String currentUid,
    required bool fromCaller,
  }) => _candidatesCol(callId, isCaller: fromCaller)
      .where('memberUids', arrayContains: currentUid)
      .snapshots()
      .map(
        (snapshot) => snapshot.docs
            .map((doc) => CallIceCandidateData.fromMap(doc.data()))
            .whereType<CallIceCandidateData>()
            .toList(growable: false),
      );

  final Map<String, ({ProfileRecord profile, DateTime loadedAt})>
  _profileCache = <String, ({ProfileRecord profile, DateTime loadedAt})>{};

  @override
  Future<ProfileRecord> loadProfile(String uid) async {
    final cleanUid = uid.trim();
    if (cleanUid.isEmpty) {
      return const ProfileRecord(uid: '', displayName: 'Kullanıcı');
    }
    final cached = _profileCache[cleanUid];
    if (cached != null &&
        DateTime.now().difference(cached.loadedAt) <
            const Duration(minutes: 2)) {
      return cached.profile;
    }
    try {
      final snap = await _firestore
          .doc(FirestorePaths.publicProfile(cleanUid))
          .get();
      final parsed = ProfileRecord.fromSnapshot(snap);
      if (parsed != null) {
        _profileCache[cleanUid] = (profile: parsed, loadedAt: DateTime.now());
        return parsed;
      }
    } catch (_) {
      // Fall back to cached or neutral label if profile read fails.
    }
    if (cached != null) {
      return cached.profile;
    }
    return ProfileRecord(uid: cleanUid, displayName: 'Kullanıcı');
  }

  Future<void> _dispatchIncomingCallPush({
    required String callId,
    required String callerUid,
    required String calleeUid,
    required CallType callType,
  }) async {
    if (!PushDispatchService.isEnabled) return;
    try {
      final caller = await loadProfile(callerUid);
      final callerName = PushDispatchService.formatProfileTitle(
        caller.displayName,
        caller.username,
        fallback: 'Gelen Arama',
      );
      final isVideo = callType == CallType.video;
      await PushDispatchService.dispatch(
        recipientUid: calleeUid,
        type: 'call',
        title: callerName,
        body: isVideo ? 'Görüntülü arama' : 'Sesli arama',
        additionalData: <String, dynamic>{
          'type': 'call',
          'callId': callId,
          'callerUid': callerUid,
          'callerName': callerName,
          'isVideo': isVideo,
        },
      );
    } catch (_) {
      // Push dispatch is best-effort and must never block call creation.
    }
  }

  CallRecord? _safeParseCall(DocumentSnapshot<Map<String, dynamic>> snap) {
    try {
      return CallRecord.fromSnapshot(snap);
    } catch (_) {
      return null;
    }
  }

  String _friendlyError(FirebaseException error) {
    final base = switch (error.code) {
      'permission-denied' =>
        'Arama başlatılamadı. Yalnızca engellenmemiş arkadaşlarınızla arama yapabilirsiniz.',
      'failed-precondition' =>
        'Sunucu dizini veya işlem ön koşulu henüz hazır değil.',
      'not-found' => 'Arama kaydı bulunamadı veya sonlandırıldı.',
      'unavailable' ||
      'deadline-exceeded' => 'Bağlantı sorunu oluştu. Lütfen tekrar deneyin.',
      _ => 'Arama işlemi tamamlanamadı. Lütfen tekrar deneyin.',
    };
    return '$base (Kod: ${error.code})';
  }
}
