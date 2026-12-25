import 'package:cloud_firestore/cloud_firestore.dart';

import '../../core/firestore/firestore_paths.dart';
import '../calls/call_model.dart';
import 'voice_room_model.dart';

class VoiceRoomRepository implements VoiceRoomSignalingDataSource {
  VoiceRoomRepository({FirebaseFirestore? firestore})
    : _firestoreOverride = firestore;

  final FirebaseFirestore? _firestoreOverride;

  FirebaseFirestore get _firestore =>
      _firestoreOverride ?? FirebaseFirestore.instance;

  CollectionReference<Map<String, dynamic>> _participantsCol(
    String serverId,
    String channelId,
  ) => _firestore.collection(
    FirestorePaths.serverChannelVoiceParticipants(serverId, channelId),
  );

  DocumentReference<Map<String, dynamic>> _participantDoc(
    String serverId,
    String channelId,
    String uid,
  ) => _firestore.doc(
    FirestorePaths.serverChannelVoiceParticipant(serverId, channelId, uid),
  );

  CollectionReference<Map<String, dynamic>> _signalsCol(
    String serverId,
    String channelId,
  ) => _firestore.collection(
    FirestorePaths.serverChannelVoiceSignals(serverId, channelId),
  );

  @override
  Stream<List<VoiceParticipantRecord>> watchParticipants({
    required String serverId,
    required String channelId,
  }) => _participantsCol(serverId, channelId).snapshots().map(_parseParticipants);

  @override
  Future<List<VoiceParticipantRecord>> getParticipants({
    required String serverId,
    required String channelId,
  }) async {
    try {
      final snap = await _participantsCol(serverId, channelId).get();
      return _parseParticipants(snap);
    } on FirebaseException catch (error) {
      throw VoiceRoomOperationException(
        _friendlyError(error),
        code: error.code,
      );
    }
  }

  List<VoiceParticipantRecord> _parseParticipants(
    QuerySnapshot<Map<String, dynamic>> snapshot,
  ) {
    final list = snapshot.docs
        .map(VoiceParticipantRecord.fromSnapshot)
        .whereType<VoiceParticipantRecord>()
        .toList()
      ..sort((a, b) {
        final aj = a.joinedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
        final bj = b.joinedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
        final dateCmp = aj.compareTo(bj);
        if (dateCmp != 0) return dateCmp;
        return a.uid.compareTo(b.uid);
      });
    return list;
  }

  @override
  Future<void> upsertParticipant({
    required String serverId,
    required String channelId,
    required VoiceParticipantRecord participant,
    required bool isCreate,
  }) async {
    final docRef = _participantDoc(serverId, channelId, participant.uid);
    final payload = <String, Object?>{
      'uid': participant.uid,
      'displayName': participant.displayName.trim().isEmpty
          ? 'Kullanıcı'
          : participant.displayName.trim(),
      if (participant.username != null &&
          participant.username!.trim().isNotEmpty)
        'username': participant.username!.trim(),
      'avatarKey': participant.avatarKey,
      'isMuted': participant.isMuted,
      'isDeafened': participant.isDeafened,
      'isVideoOn': participant.isVideoOn,
      'isScreenSharing': participant.isScreenSharing,
      'isSpeaking': participant.isSpeaking,
      'lastSeenAt': FieldValue.serverTimestamp(),
    };

    try {
      if (isCreate) {
        await docRef.set(<String, Object?>{
          ...payload,
          'joinedAt': FieldValue.serverTimestamp(),
        });
      } else {
        await docRef.update(payload);
      }
    } on FirebaseException catch (error) {
      if (!isCreate && error.code == 'not-found') {
        try {
          await docRef.set(<String, Object?>{
            ...payload,
            'joinedAt': FieldValue.serverTimestamp(),
          });
          return;
        } on FirebaseException catch (retryError) {
          throw VoiceRoomOperationException(
            _friendlyError(retryError),
            code: retryError.code,
          );
        }
      }
      throw VoiceRoomOperationException(
        _friendlyError(error),
        code: error.code,
      );
    }
  }

  @override
  Future<void> removeParticipant({
    required String serverId,
    required String channelId,
    required String uid,
  }) async {
    try {
      await _participantDoc(serverId, channelId, uid).delete();
    } on FirebaseException {
      // Best-effort leave cleanup so UI and local media always tear down cleanly.
    }
  }

  @override
  Future<void> sendSignal({
    required String serverId,
    required String channelId,
    required String fromUid,
    required String toUid,
    required VoiceSignalType type,
    CallSessionDescription? sdp,
    CallIceCandidateData? iceCandidate,
  }) async {
    final Map<String, Object?> payload;
    switch (type) {
      case VoiceSignalType.offer:
      case VoiceSignalType.answer:
        if (sdp == null) return;
        payload = <String, Object?>{'type': type.wireValue, 'sdp': sdp.sdp};
      case VoiceSignalType.ice:
        if (iceCandidate == null) return;
        payload = <String, Object?>{
          'candidate': iceCandidate.candidate,
          if (iceCandidate.sdpMid != null) 'sdpMid': iceCandidate.sdpMid,
          if (iceCandidate.sdpMLineIndex != null)
            'sdpMLineIndex': iceCandidate.sdpMLineIndex,
        };
    }

    try {
      await _signalsCol(serverId, channelId).add(<String, Object?>{
        'fromUid': fromUid,
        'toUid': toUid,
        'type': type.wireValue,
        'payload': payload,
        'createdAt': FieldValue.serverTimestamp(),
      });
    } on FirebaseException {
      // Non-fatal signaling drop keeps mesh resilient for other peers.
    }
  }

  @override
  Stream<List<VoiceSignalRecord>> watchIncomingSignals({
    required String serverId,
    required String channelId,
    required String toUid,
  }) => _signalsCol(serverId, channelId)
      .where('toUid', isEqualTo: toUid)
      .snapshots()
      .map((snapshot) {
        final signals = snapshot.docs
            .map(VoiceSignalRecord.fromSnapshot)
            .whereType<VoiceSignalRecord>()
            .toList()
          ..sort((a, b) {
            final ac = a.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
            final bc = b.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
            return ac.compareTo(bc);
          });
        return signals;
      });

  @override
  Future<void> deleteSignal({
    required String serverId,
    required String channelId,
    required String signalId,
  }) async {
    try {
      await _signalsCol(serverId, channelId).doc(signalId).delete();
    } on FirebaseException {
      // Ignore already-deleted signal cleanup errors.
    }
  }

  @override
  Future<void> cleanupSignalsFromUser({
    required String serverId,
    required String channelId,
    required String uid,
  }) async {
    try {
      final col = _signalsCol(serverId, channelId);
      final sent = await col.where('fromUid', isEqualTo: uid).get();
      final received = await col.where('toUid', isEqualTo: uid).get();
      final docs = <DocumentReference<Map<String, dynamic>>>{
        for (final d in sent.docs) d.reference,
        for (final d in received.docs) d.reference,
      };
      if (docs.isEmpty) return;
      final batch = _firestore.batch();
      for (final ref in docs.take(40)) {
        batch.delete(ref);
      }
      await batch.commit();
    } on FirebaseException {
      // Best-effort cleanup on room exit.
    }
  }

  String _friendlyError(FirebaseException error) {
    final base = switch (error.code) {
      'permission-denied' =>
        'Bu ses kanalına katılma veya yayın izniniz bulunmuyor.',
      'not-found' => 'Ses kanalı bulunamadı veya silinmiş.',
      'unavailable' ||
      'deadline-exceeded' => 'Bağlantı sorunu oluştu. Lütfen tekrar deneyin.',
      _ => 'Ses odası işlemi tamamlanamadı.',
    };
    return '$base (Kod: ${error.code})';
  }
}
