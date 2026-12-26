import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/widgets.dart';

import '../profile/profile_model.dart';

enum CallType {
  audio('audio', 'Sesli Arama'),
  video('video', 'Görüntülü Arama');

  const CallType(this.wireValue, this.label);

  final String wireValue;
  final String label;

  static CallType fromWire(Object? value) =>
      value == 'video' ? CallType.video : CallType.audio;
}

enum CallStatus {
  ringing('ringing'),
  accepted('accepted'),
  declined('declined'),
  ended('ended'),
  missed('missed');

  const CallStatus(this.wireValue);

  final String wireValue;

  bool get isTerminal =>
      this == CallStatus.declined ||
      this == CallStatus.ended ||
      this == CallStatus.missed;

  static CallStatus? fromWire(Object? value) {
    for (final status in CallStatus.values) {
      if (status.wireValue == value) {
        return status;
      }
    }
    return null;
  }
}

enum CallPhase { idle, outgoing, incoming, connecting, active }

enum CallConnectionQuality { unknown, good, fair, poor }

class CallOperationException implements Exception {
  const CallOperationException(this.message, {this.code});

  final String message;
  final String? code;

  String get diagnosticMessage {
    final trimmedCode = code?.trim();
    if (trimmedCode == null || trimmedCode.isEmpty) {
      return message;
    }
    if (message.contains('(Kod:')) {
      return message;
    }
    return '$message (Kod: $trimmedCode)';
  }

  @override
  String toString() => diagnosticMessage;
}

class CallSessionDescription {
  const CallSessionDescription({required this.type, required this.sdp});

  final String type;
  final String sdp;

  Map<String, Object?> toMap() => <String, Object?>{'type': type, 'sdp': sdp};

  static CallSessionDescription? fromMap(Object? raw) {
    if (raw is! Map) {
      return null;
    }
    final type = raw['type'];
    final sdp = raw['sdp'];
    if (type is! String || sdp is! String || sdp.isEmpty) {
      return null;
    }
    return CallSessionDescription(type: type, sdp: sdp);
  }
}

class CallIceCandidateData {
  const CallIceCandidateData({
    required this.candidate,
    this.sdpMid,
    this.sdpMLineIndex,
  });

  final String candidate;
  final String? sdpMid;
  final int? sdpMLineIndex;

  Map<String, Object?> toMap() => <String, Object?>{
    'candidate': candidate,
    if (sdpMid != null) 'sdpMid': sdpMid,
    if (sdpMLineIndex != null) 'sdpMLineIndex': sdpMLineIndex,
  };

  static CallIceCandidateData? fromMap(Object? raw) {
    if (raw is! Map) {
      return null;
    }
    final candidate = raw['candidate'];
    if (candidate is! String || candidate.isEmpty) {
      return null;
    }
    final rawMid = raw['sdpMid'];
    final rawIndex = raw['sdpMLineIndex'];
    return CallIceCandidateData(
      candidate: candidate,
      sdpMid: rawMid is String ? rawMid : null,
      sdpMLineIndex: rawIndex is int ? rawIndex : null,
    );
  }
}

class CallRecord {
  const CallRecord({
    required this.id,
    required this.memberUids,
    required this.callerUid,
    required this.calleeUid,
    required this.callType,
    required this.status,
    this.offer,
    this.offerSeq = 0,
    this.offerByUid,
    this.answer,
    this.answerSeq = 0,
    this.answerByUid,
    this.createdAt,
    this.updatedAt,
    this.endedAt,
  });

  final String id;
  final List<String> memberUids;
  final String callerUid;
  final String calleeUid;
  final CallType callType;
  final CallStatus status;
  final CallSessionDescription? offer;
  final int offerSeq;
  final String? offerByUid;
  final CallSessionDescription? answer;
  final int answerSeq;
  final String? answerByUid;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final DateTime? endedAt;

  String otherUid(String currentUid) =>
      callerUid == currentUid ? calleeUid : callerUid;

  static CallRecord? fromSnapshot(
    DocumentSnapshot<Map<String, dynamic>> snapshot,
  ) {
    final data = snapshot.data();
    if (!snapshot.exists || data == null) {
      return null;
    }
    final rawMembers = data['memberUids'];
    if (rawMembers is! List || rawMembers.length != 2) {
      return null;
    }
    final members = rawMembers.whereType<String>().toList(growable: false);
    if (members.length != 2) {
      return null;
    }
    final callerUid = data['callerUid'];
    final calleeUid = data['calleeUid'];
    final status = CallStatus.fromWire(data['status']);
    if (callerUid is! String || calleeUid is! String || status == null) {
      return null;
    }
    final parsedOffer = CallSessionDescription.fromMap(data['offer']);
    final parsedAnswer = CallSessionDescription.fromMap(data['answer']);
    final rawOfferSeq = data['offerSeq'];
    final rawAnswerSeq = data['answerSeq'];
    final rawOfferBy = data['offerByUid'];
    final rawAnswerBy = data['answerByUid'];
    return CallRecord(
      id: snapshot.id,
      memberUids: members,
      callerUid: callerUid,
      calleeUid: calleeUid,
      callType: CallType.fromWire(data['callType']),
      status: status,
      offer: parsedOffer,
      offerSeq: rawOfferSeq is int ? rawOfferSeq : (parsedOffer != null ? 1 : 0),
      offerByUid: rawOfferBy is String
          ? rawOfferBy
          : (parsedOffer != null ? callerUid : null),
      answer: parsedAnswer,
      answerSeq: rawAnswerSeq is int
          ? rawAnswerSeq
          : (parsedAnswer != null ? 1 : 0),
      answerByUid: rawAnswerBy is String
          ? rawAnswerBy
          : (parsedAnswer != null ? calleeUid : null),
      createdAt: _toDate(data['createdAt']),
      updatedAt: _toDate(data['updatedAt']),
      endedAt: _toDate(data['endedAt']),
    );
  }
}

class CallTurnServerConfig {
  const CallTurnServerConfig({
    required this.urls,
    this.username,
    this.credential,
  });

  final List<String> urls;
  final String? username;
  final String? credential;

  Map<String, Object?> toRtcMap() => <String, Object?>{
    'urls': urls,
    if (username != null && username!.isNotEmpty) 'username': username,
    if (credential != null && credential!.isNotEmpty) 'credential': credential,
  };
}

/// Free Google STUN configuration with an intentionally empty TURN list.
///
/// No paid or fabricated credentials are bundled.
abstract final class CallIceConfig {
  static const List<String> stunUrls = <String>[
    'stun:stun.l.google.com:19302',
    'stun:stun1.l.google.com:19302',
  ];

  static const List<CallTurnServerConfig> turnServers =
      <CallTurnServerConfig>[];

  static Map<String, Object?> buildConfiguration({
    List<CallTurnServerConfig> extraTurnServers = turnServers,
  }) => <String, Object?>{
    'iceServers': <Map<String, Object?>>[
      <String, Object?>{'urls': stunUrls},
      for (final turn in extraTurnServers)
        if (turn.urls.isNotEmpty) turn.toRtcMap(),
    ],
    'sdpSemantics': 'unified-plan',
  };
}

class CallPermissionResult {
  const CallPermissionResult({
    required this.granted,
    this.permanentlyDenied = false,
    this.message,
  });

  const CallPermissionResult.ok()
    : granted = true,
      permanentlyDenied = false,
      message = null;

  final bool granted;
  final bool permanentlyDenied;
  final String? message;
}

String formatCallDuration(Duration elapsed) {
  final safeSeconds = elapsed.isNegative ? 0 : elapsed.inSeconds;
  final hours = safeSeconds ~/ 3600;
  final minutes = (safeSeconds % 3600) ~/ 60;
  final seconds = safeSeconds % 60;
  final mm = minutes.toString().padLeft(2, '0');
  final ss = seconds.toString().padLeft(2, '0');
  if (hours > 0) {
    final hh = hours.toString().padLeft(2, '0');
    return '$hh:$mm:$ss';
  }
  return '$mm:$ss';
}

abstract interface class CallPermissionService {
  Future<CallPermissionResult> ensureMicrophone();
  Future<CallPermissionResult> ensureCamera();
}

abstract interface class CallSignalingDataSource {
  Stream<List<CallRecord>> watchIncomingCalls(String uid);

  Stream<CallRecord?> watchCall(String callId);

  Future<CallRecord> createCall({
    required String callerUid,
    required String calleeUid,
    required CallType callType,
    required CallSessionDescription offer,
  });

  Future<void> updateStatus({
    required String callId,
    required CallStatus status,
    CallSessionDescription? answer,
  });

  Future<void> updateOffer({
    required String callId,
    required CallSessionDescription offer,
  });

  Future<void> updateRenegotiationOffer({
    required String callId,
    required CallSessionDescription offer,
    required int offerSeq,
    required String offerByUid,
  });

  Future<void> updateRenegotiationAnswer({
    required String callId,
    required CallSessionDescription answer,
    required int answerSeq,
    required String answerByUid,
  });

  Future<void> addIceCandidate({
    required String callId,
    required List<String> memberUids,
    required String senderUid,
    required bool isCaller,
    required CallIceCandidateData candidate,
  });

  Stream<List<CallIceCandidateData>> watchIceCandidates({
    required String callId,
    required String currentUid,
    required bool fromCaller,
  });

  Future<ProfileRecord> loadProfile(String uid);
}

abstract interface class CallMediaEngine {
  bool get hasLocalVideo;
  bool get hasRemoteVideo;

  ValueChanged<CallIceCandidateData>? onLocalIceCandidate;
  ValueChanged<CallConnectionQuality>? onConnectionQualityChanged;
  VoidCallback? onConnected;
  VoidCallback? onLocalMediaChanged;
  VoidCallback? onRemoteMediaChanged;
  VoidCallback? onDisconnected;

  Future<void> initialize({required bool enableVideo});

  Future<CallSessionDescription> createOffer();

  Future<CallSessionDescription> acceptOfferAndCreateAnswer(
    CallSessionDescription offer,
  );

  Future<void> applyRemoteAnswer(CallSessionDescription answer);

  Future<void> addRemoteIceCandidate(CallIceCandidateData candidate);

  Future<void> setMicrophoneMuted(bool muted);

  Future<void> setSpeakerphoneOn(bool speakerOn);

  Future<bool> setCameraEnabled(bool enabled);

  Future<void> switchCamera();

  Future<void> startScreenShare();

  Future<void> stopScreenShare();

  Future<CallConnectionQuality> sampleConnectionQuality();

  Widget? buildLocalVideoView({bool mirror = true});

  Widget? buildRemoteVideoView();

  Future<void> dispose();
}

DateTime? _toDate(Object? value) {
  if (value is Timestamp) {
    return value.toDate();
  }
  if (value is DateTime) {
    return value;
  }
  return null;
}
