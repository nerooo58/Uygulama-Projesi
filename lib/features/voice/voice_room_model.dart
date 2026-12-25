import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/widgets.dart';

import '../calls/call_model.dart';
import '../profile/profile_image.dart';
import '../profile/profile_model.dart';

abstract final class VoiceRoomLimits {
  static const int maxParticipants = 6;
  static const Duration heartbeatInterval = Duration(seconds: 40);
  static const Duration staleTimeout = Duration(minutes: 2);
  static const Duration speakingPollInterval = Duration(milliseconds: 650);
  static const Duration statsPollInterval = Duration(seconds: 3);
}

enum VoiceRoomPhase { idle, joining, active }

enum VoiceSignalType {
  offer('offer'),
  answer('answer'),
  ice('ice');

  const VoiceSignalType(this.wireValue);

  final String wireValue;

  static VoiceSignalType? fromWire(Object? value) {
    for (final type in VoiceSignalType.values) {
      if (type.wireValue == value) {
        return type;
      }
    }
    return null;
  }
}

class VoiceRoomOperationException implements Exception {
  const VoiceRoomOperationException(this.message, {this.code});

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

class VoiceRoomSessionInfo {
  const VoiceRoomSessionInfo({
    required this.serverId,
    required this.serverName,
    required this.channelId,
    required this.channelName,
  });

  final String serverId;
  final String serverName;
  final String channelId;
  final String channelName;
}

class VoiceParticipantRecord {
  const VoiceParticipantRecord({
    required this.uid,
    required this.displayName,
    this.username,
    this.avatarKey = '',
    this.isMuted = false,
    this.isDeafened = false,
    this.isVideoOn = false,
    this.isScreenSharing = false,
    this.isSpeaking = false,
    this.joinedAt,
    this.lastSeenAt,
  });

  final String uid;
  final String displayName;
  final String? username;
  final String avatarKey;
  final bool isMuted;
  final bool isDeafened;
  final bool isVideoOn;
  final bool isScreenSharing;
  final bool isSpeaking;
  final DateTime? joinedAt;
  final DateTime? lastSeenAt;

  bool get effectiveSpeaking => isSpeaking && !isMuted && !isDeafened;

  bool isStaleAt(
    DateTime now, {
    Duration timeout = VoiceRoomLimits.staleTimeout,
  }) {
    final reference = lastSeenAt ?? joinedAt;
    if (reference == null) {
      // Pending optimistic serverTimestamp() on initial local snapshot.
      return false;
    }
    return now.difference(reference) > timeout;
  }

  VoiceParticipantRecord copyWith({
    String? displayName,
    String? username,
    String? avatarKey,
    bool? isMuted,
    bool? isDeafened,
    bool? isVideoOn,
    bool? isScreenSharing,
    bool? isSpeaking,
    DateTime? joinedAt,
    DateTime? lastSeenAt,
  }) => VoiceParticipantRecord(
    uid: uid,
    displayName: displayName ?? this.displayName,
    username: username ?? this.username,
    avatarKey: avatarKey ?? this.avatarKey,
    isMuted: isMuted ?? this.isMuted,
    isDeafened: isDeafened ?? this.isDeafened,
    isVideoOn: isVideoOn ?? this.isVideoOn,
    isScreenSharing: isScreenSharing ?? this.isScreenSharing,
    isSpeaking: isSpeaking ?? this.isSpeaking,
    joinedAt: joinedAt ?? this.joinedAt,
    lastSeenAt: lastSeenAt ?? this.lastSeenAt,
  );

  static String encodeAvatarKey(ProfileRecord? profile) {
    if (profile == null) {
      return '${ProfileAvatarCatalog.defaultCharacter}|'
          '${ProfileAvatarCatalog.defaultBackground}|'
          '${ProfileAvatarCatalog.defaultPattern}|'
          '${ProfileAvatarCatalog.defaultBadge}';
    }
    return '${profile.avatarCharacter}|'
        '${profile.avatarBackground}|'
        '${profile.avatarPattern}|'
        '${profile.profileBadge}';
  }

  ({String character, String background, String pattern, String badge})
  decodeAvatarVisuals() {
    final parts = avatarKey.split('|');
    if (parts.length >= 4) {
      return (
        character: parts[0].isNotEmpty
            ? parts[0]
            : ProfileAvatarCatalog.defaultCharacter,
        background: parts[1].isNotEmpty
            ? parts[1]
            : ProfileAvatarCatalog.defaultBackground,
        pattern: parts[2].isNotEmpty
            ? parts[2]
            : ProfileAvatarCatalog.defaultPattern,
        badge: parts[3].isNotEmpty
            ? parts[3]
            : ProfileAvatarCatalog.defaultBadge,
      );
    }
    return (
      character: avatarKey.isNotEmpty
          ? avatarKey
          : ProfileAvatarCatalog.defaultCharacter,
      background: ProfileAvatarCatalog.defaultBackground,
      pattern: ProfileAvatarCatalog.defaultPattern,
      badge: ProfileAvatarCatalog.defaultBadge,
    );
  }

  static VoiceParticipantRecord? fromSnapshot(
    DocumentSnapshot<Map<String, dynamic>> snapshot,
  ) {
    final data = snapshot.data();
    if (!snapshot.exists || data == null) {
      return null;
    }
    final uid = data['uid'];
    final displayName = data['displayName'];
    if (uid is! String || uid.isEmpty || displayName is! String) {
      return null;
    }
    final rawUsername = data['username'];
    final rawAvatarKey = data['avatarKey'];
    return VoiceParticipantRecord(
      uid: uid,
      displayName: displayName,
      username: rawUsername is String && rawUsername.trim().isNotEmpty
          ? rawUsername.trim()
          : null,
      avatarKey: rawAvatarKey is String ? rawAvatarKey : '',
      isMuted: data['isMuted'] == true,
      isDeafened: data['isDeafened'] == true,
      isVideoOn: data['isVideoOn'] == true,
      isScreenSharing: data['isScreenSharing'] == true,
      isSpeaking: data['isSpeaking'] == true,
      joinedAt: _toDate(data['joinedAt']),
      lastSeenAt: _toDate(data['lastSeenAt']),
    );
  }
}

class VoiceSignalRecord {
  const VoiceSignalRecord({
    required this.id,
    required this.fromUid,
    required this.toUid,
    required this.type,
    this.sdpDescription,
    this.iceCandidate,
    this.createdAt,
  });

  final String id;
  final String fromUid;
  final String toUid;
  final VoiceSignalType type;
  final CallSessionDescription? sdpDescription;
  final CallIceCandidateData? iceCandidate;
  final DateTime? createdAt;

  static VoiceSignalRecord? fromSnapshot(
    DocumentSnapshot<Map<String, dynamic>> snapshot,
  ) {
    final data = snapshot.data();
    if (!snapshot.exists || data == null) {
      return null;
    }
    final fromUid = data['fromUid'];
    final toUid = data['toUid'];
    final type = VoiceSignalType.fromWire(data['type']);
    final payload = data['payload'];
    if (fromUid is! String ||
        toUid is! String ||
        type == null ||
        payload is! Map) {
      return null;
    }

    CallSessionDescription? sdp;
    CallIceCandidateData? ice;
    switch (type) {
      case VoiceSignalType.offer:
      case VoiceSignalType.answer:
        sdp = CallSessionDescription.fromMap(payload);
        if (sdp == null) {
          return null;
        }
      case VoiceSignalType.ice:
        ice = CallIceCandidateData.fromMap(payload);
        if (ice == null) {
          return null;
        }
    }

    return VoiceSignalRecord(
      id: snapshot.id,
      fromUid: fromUid,
      toUid: toUid,
      type: type,
      sdpDescription: sdp,
      iceCandidate: ice,
      createdAt: _toDate(data['createdAt']),
    );
  }
}

abstract interface class VoiceRoomSignalingDataSource {
  Stream<List<VoiceParticipantRecord>> watchParticipants({
    required String serverId,
    required String channelId,
  });

  Future<List<VoiceParticipantRecord>> getParticipants({
    required String serverId,
    required String channelId,
  });

  Future<void> upsertParticipant({
    required String serverId,
    required String channelId,
    required VoiceParticipantRecord participant,
    required bool isCreate,
  });

  Future<void> removeParticipant({
    required String serverId,
    required String channelId,
    required String uid,
  });

  Future<void> sendSignal({
    required String serverId,
    required String channelId,
    required String fromUid,
    required String toUid,
    required VoiceSignalType type,
    CallSessionDescription? sdp,
    CallIceCandidateData? iceCandidate,
  });

  Stream<List<VoiceSignalRecord>> watchIncomingSignals({
    required String serverId,
    required String channelId,
    required String toUid,
  });

  Future<void> deleteSignal({
    required String serverId,
    required String channelId,
    required String signalId,
  });

  Future<void> cleanupSignalsFromUser({
    required String serverId,
    required String channelId,
    required String uid,
  });
}

abstract interface class VoiceMeshMediaEngine {
  bool get hasLocalVideo;

  Future<void> Function(String toUid, CallSessionDescription offer)?
  onLocalOffer;
  Future<void> Function(String toUid, CallSessionDescription answer)?
  onLocalAnswer;
  Future<void> Function(String toUid, CallIceCandidateData candidate)?
  onLocalIceCandidate;
  ValueChanged<CallConnectionQuality>? onConnectionQualityChanged;
  ValueChanged<bool>? onLocalSpeakingChanged;
  ValueChanged<Set<String>>? onRemoteSpeakingUidsChanged;
  VoidCallback? onMediaChanged;

  Future<void> initialize({required String localUid});

  Future<void> syncPeers(Set<String> activePeerUids);

  Future<void> handleRemoteSignal(VoiceSignalRecord signal);

  Future<void> setMicrophoneMuted(bool muted);

  Future<void> setDeafened(bool deafened);

  Future<void> setSpeakerphoneOn(bool speakerOn);

  Future<bool> setCameraEnabled(bool enabled);

  Future<void> switchCamera();

  Future<void> startScreenShare();

  Future<void> stopScreenShare();

  Future<CallConnectionQuality> sampleConnectionQuality();

  Future<void> sampleAudioLevels();

  Widget? buildLocalVideoView({bool mirror = true});

  Widget? buildRemoteVideoView(String peerUid);

  bool hasRemoteVideoFor(String peerUid);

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
