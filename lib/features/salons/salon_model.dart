import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

class SalonOperationException implements Exception {
  const SalonOperationException(this.message, {this.code});

  final String message;
  final String? code;

  String get diagnosticMessage {
    final trimmed = code?.trim();
    if (trimmed == null || trimmed.isEmpty || message.contains('(Kod:')) {
      return message;
    }
    return '$message (Kod: $trimmed)';
  }

  @override
  String toString() => diagnosticMessage;
}

abstract final class SalonLimits {
  static const int maxOccupancy = 5;
  static const int seatCount = 5;
  static const int maxSalonsPerServer = 5;
  static const int minNameLength = 2;
  static const int maxNameLength = 40;
  static const Duration heartbeatInterval = Duration(seconds: 25);
  static const Duration staleMemberTimeout = Duration(seconds: 80);
}

enum SalonVenueType {
  cinema(
    firestoreValue: 'cinema',
    label: 'Sinema Salonu',
    description: 'Dev ekranda arkadaşlarınla senkronize YouTube izle (5 koltuk).',
    icon: Icons.movie_creation_outlined,
  );

  const SalonVenueType({
    required this.firestoreValue,
    required this.label,
    required this.description,
    required this.icon,
  });

  final String firestoreValue;
  final String label;
  final String description;
  final IconData icon;

  static SalonVenueType fromValue(String? raw) {
    for (final venue in values) {
      if (venue.firestoreValue == raw) return venue;
    }
    return SalonVenueType.cinema;
  }
}

class SalonCharacterOption {
  const SalonCharacterOption({
    required this.key,
    required this.label,
    required this.subtitle,
    required this.accentColor,
    required this.icon,
  });

  final String key;
  final String label;
  final String subtitle;
  final Color accentColor;
  final IconData icon;

  String get glbAssetPath => 'assets/salon3d/models/$key.glb';
}

abstract final class SalonCharacterCatalog {
  static const String defaultKey = 'human_1';

  static const List<SalonCharacterOption> options = <SalonCharacterOption>[
    SalonCharacterOption(
      key: 'human_1',
      label: 'Atlas',
      subtitle: 'Neon şeritli spor ceket & koyu saç',
      accentColor: Color(0xFF55E6E0),
      icon: Icons.person_rounded,
    ),
    SalonCharacterOption(
      key: 'human_2',
      label: 'Lina',
      subtitle: 'Pembe-mor ceket, uzun saç & kulaklık',
      accentColor: Color(0xFFFF4FCB),
      icon: Icons.person_2_rounded,
    ),
    SalonCharacterOption(
      key: 'human_3',
      label: 'Ege',
      subtitle: 'Sokak stili bomber mont & gözlük',
      accentColor: Color(0xFFFF9F43),
      icon: Icons.person_3_rounded,
    ),
    SalonCharacterOption(
      key: 'human_4',
      label: 'Mira',
      subtitle: 'Oversize zümrüt kazak & topuz saç',
      accentColor: Color(0xFF34D399),
      icon: Icons.person_4_rounded,
    ),
    SalonCharacterOption(
      key: 'human_5',
      label: 'Kaan',
      subtitle: 'Lacivert trençkot & kumral saç',
      accentColor: Color(0xFF8C7DFF),
      icon: Icons.person_outline_rounded,
    ),
  ];

  static SalonCharacterOption resolve(String? key) {
    for (final option in options) {
      if (option.key == key) return option;
    }
    return options.first;
  }
}

class SalonLightColorOption {
  const SalonLightColorOption({
    required this.hex,
    required this.label,
    required this.color,
  });

  final String hex;
  final String label;
  final Color color;
}

abstract final class SalonLightColorCatalog {
  static const String defaultColorHex = '55e6e0';
  static const double defaultBrightness = 0.85;
  static const double minBrightness = 0.15;
  static const double maxBrightness = 1.0;

  static final RegExp _hexPattern = RegExp(r'^[0-9a-fA-F]{6}$');

  static const List<SalonLightColorOption> options = <SalonLightColorOption>[
    SalonLightColorOption(
      hex: '55e6e0',
      label: 'Buz Camgöbeği',
      color: Color(0xFF55E6E0),
    ),
    SalonLightColorOption(
      hex: 'ff4fcb',
      label: 'Neon Pembe',
      color: Color(0xFFFF4FCB),
    ),
    SalonLightColorOption(
      hex: 'b45dff',
      label: 'Mor',
      color: Color(0xFFB45DFF),
    ),
    SalonLightColorOption(
      hex: 'ffb347',
      label: 'Sıcak Amber',
      color: Color(0xFFFFB347),
    ),
    SalonLightColorOption(
      hex: 'eef2ff',
      label: 'Gün Işığı',
      color: Color(0xFFEEF2FF),
    ),
    SalonLightColorOption(
      hex: '34d399',
      label: 'Zümrüt',
      color: Color(0xFF34D399),
    ),
    SalonLightColorOption(
      hex: 'ff5a79',
      label: 'Kırmızı',
      color: Color(0xFFFF5A79),
    ),
  ];

  static String normalizeHex(String? raw) {
    if (raw == null) return defaultColorHex;
    final clean = raw.trim().replaceFirst('#', '').toLowerCase();
    if (!_hexPattern.hasMatch(clean)) return defaultColorHex;
    return clean;
  }

  static Color resolveColor(String? raw) {
    final hex = normalizeHex(raw);
    final value = int.tryParse('ff$hex', radix: 16);
    return value != null ? Color(value) : const Color(0xFF55E6E0);
  }
}

class SalonRecord {
  const SalonRecord({
    required this.id,
    required this.serverId,
    required this.name,
    required this.venueType,
    required this.ownerUid,
    this.activeUids = const <String>[],
    this.seatOwners = const <String, String>{},
    this.characterOwners = const <String, String>{},
    this.memberHeartbeats = const <String, int>{},
    this.videoId = '',
    this.isPlaying = false,
    this.positionSec = 0.0,
    this.videoSeq = 0,
    this.lightsOn = true,
    this.lightColor = SalonLightColorCatalog.defaultColorHex,
    this.lightBrightness = SalonLightColorCatalog.defaultBrightness,
    this.createdAt,
    this.updatedAt,
  });

  final String id;
  final String serverId;
  final String name;
  final SalonVenueType venueType;
  final String ownerUid;
  final List<String> activeUids;
  final Map<String, String> seatOwners;
  final Map<String, String> characterOwners;
  final Map<String, int> memberHeartbeats;
  final String videoId;
  final bool isPlaying;
  final double positionSec;
  final int videoSeq;
  final bool lightsOn;
  final String lightColor;
  final double lightBrightness;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  int get occupancy => activeUids.length;
  bool get isFull => activeUids.length >= SalonLimits.maxOccupancy;
  bool get hasVideo => videoId.trim().isNotEmpty;

  bool containsUid(String uid) => activeUids.contains(uid);

  String? seatOwner(int seatIndex) {
    final val = seatOwners['$seatIndex']?.trim();
    if (val == null || val.isEmpty) return null;
    return val;
  }

  int? seatIndexForUid(String uid) {
    for (var i = 0; i < SalonLimits.seatCount; i++) {
      if (seatOwner(i) == uid) return i;
    }
    return null;
  }

  String? characterOwner(String characterKey) {
    final val = characterOwners[characterKey]?.trim();
    if (val == null || val.isEmpty) return null;
    return val;
  }

  String? characterKeyForUid(String uid) {
    for (final option in SalonCharacterCatalog.options) {
      if (characterOwner(option.key) == uid) return option.key;
    }
    return null;
  }

  bool isMemberStale(String uid, int nowMs) {
    final beat = memberHeartbeats[uid];
    if (beat == null || beat <= 0) return false;
    return nowMs - beat > SalonLimits.staleMemberTimeout.inMilliseconds;
  }

  List<String> staleUidsAt(int nowMs, {String? excludeUid}) => activeUids
      .where((uid) => uid != excludeUid && isMemberStale(uid, nowMs))
      .toList(growable: false);

  bool isCharacterTakenByOther(String characterKey, String uid) {
    final owner = characterOwner(characterKey);
    return owner != null && owner != uid;
  }

  SalonCharacterOption? firstAvailableCharacterFor(
    String uid, {
    String? preferredKey,
  }) {
    final ownKey = characterKeyForUid(uid);
    if (preferredKey != null &&
        !isCharacterTakenByOther(
          SalonCharacterCatalog.resolve(preferredKey).key,
          uid,
        )) {
      return SalonCharacterCatalog.resolve(preferredKey);
    }
    if (ownKey != null) {
      return SalonCharacterCatalog.resolve(ownKey);
    }
    for (final option in SalonCharacterCatalog.options) {
      if (!isCharacterTakenByOther(option.key, uid)) {
        return option;
      }
    }
    return null;
  }

  static SalonRecord? fromSnapshot(
    DocumentSnapshot<Map<String, dynamic>> snapshot, {
    required String serverId,
  }) {
    final data = snapshot.data();
    if (!snapshot.exists || data == null) return null;
    final name = data['name'];
    final ownerUid = data['ownerUid'];
    if (name is! String || ownerUid is! String) return null;

    final rawActive = data['activeUids'];
    final activeUids = rawActive is List
        ? rawActive
              .whereType<String>()
              .where((u) => u.isNotEmpty)
              .toList(growable: false)
        : const <String>[];

    final rawSeats = data['seatOwners'];
    final seatOwners = <String, String>{};
    if (rawSeats is Map) {
      rawSeats.forEach((key, value) {
        if (key is String && value is String && value.trim().isNotEmpty) {
          seatOwners[key] = value.trim();
        }
      });
    }

    final rawChars = data['characterOwners'];
    final characterOwners = <String, String>{};
    if (rawChars is Map) {
      rawChars.forEach((key, value) {
        if (key is String &&
            value is String &&
            value.trim().isNotEmpty &&
            SalonCharacterCatalog.options.any((opt) => opt.key == key)) {
          characterOwners[key] = value.trim();
        }
      });
    }

    final rawBeats = data['memberHeartbeats'];
    final memberHeartbeats = <String, int>{};
    if (rawBeats is Map) {
      rawBeats.forEach((key, value) {
        if (key is String && value is num && value > 0) {
          memberHeartbeats[key] = value.toInt();
        }
      });
    }

    final rawVideo = data['videoId'];
    final rawPlaying = data['isPlaying'];
    final rawPos = data['positionSec'];
    final rawVideoSeq = data['videoSeq'];
    final rawLightsOn = data['lightsOn'];
    final rawLightColor = data['lightColor'];
    final rawBrightness = data['lightBrightness'];

    return SalonRecord(
      id: snapshot.id,
      serverId: serverId,
      name: name,
      venueType: SalonVenueType.fromValue(
        data['venueType'] is String ? data['venueType'] as String : null,
      ),
      ownerUid: ownerUid,
      activeUids: activeUids,
      seatOwners: Map<String, String>.unmodifiable(seatOwners),
      characterOwners: Map<String, String>.unmodifiable(characterOwners),
      memberHeartbeats: Map<String, int>.unmodifiable(memberHeartbeats),
      videoId: rawVideo is String ? rawVideo.trim() : '',
      isPlaying: rawPlaying is bool ? rawPlaying : false,
      positionSec: rawPos is num ? rawPos.toDouble().clamp(0.0, 86400.0) : 0.0,
      videoSeq: rawVideoSeq is int && rawVideoSeq >= 0 ? rawVideoSeq : 0,
      lightsOn: rawLightsOn is bool ? rawLightsOn : true,
      lightColor: SalonLightColorCatalog.normalizeHex(
        rawLightColor is String ? rawLightColor : null,
      ),
      lightBrightness: rawBrightness is num
          ? rawBrightness.toDouble().clamp(
              SalonLightColorCatalog.minBrightness,
              SalonLightColorCatalog.maxBrightness,
            )
          : SalonLightColorCatalog.defaultBrightness,
      createdAt: _toDate(data['createdAt']),
      updatedAt: _toDate(data['updatedAt']),
    );
  }

  static DateTime? _toDate(Object? value) {
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    return null;
  }
}

class SalonAvatarState {
  const SalonAvatarState({
    required this.uid,
    required this.x,
    required this.z,
    required this.rotY,
    required this.animState,
    required this.characterKey,
    required this.displayName,
    this.seatIndex,
    this.updatedAtMs = 0,
    this.seq = 0,
    this.vx = 0.0,
    this.vz = 0.0,
  });

  final String uid;
  final double x;
  final double z;
  final double rotY;
  final String animState;
  final String characterKey;
  final String displayName;
  final int? seatIndex;
  final int updatedAtMs;
  final int seq;
  final double vx;
  final double vz;

  Map<String, Object?> toJsonForBridge() => <String, Object?>{
    'uid': uid,
    'x': x,
    'z': z,
    'rotY': rotY,
    'animState': animState,
    'characterKey': characterKey,
    'displayName': displayName,
    'seatIndex': seatIndex,
    'seq': seq,
    'vx': vx,
    'vz': vz,
  };

  static SalonAvatarState? fromRtdbMap(String uid, Map<dynamic, dynamic> raw) {
    final rawX = raw['x'];
    final rawZ = raw['z'];
    final rawRotY = raw['rotY'];
    final rawAnim = raw['animState'];
    final rawChar = raw['characterKey'];
    final rawName = raw['displayName'];
    final rawSeat = raw['seatIndex'];
    final rawUpdated = raw['updatedAt'];
    final rawSeq = raw['seq'];
    final rawVx = raw['vx'];
    final rawVz = raw['vz'];
    if (rawX is! num || rawZ is! num || rawRotY is! num) return null;

    final anim =
        rawAnim is String &&
            (rawAnim == 'idle' || rawAnim == 'walk' || rawAnim == 'sit')
        ? rawAnim
        : 'idle';
    final characterKey = SalonCharacterCatalog.resolve(
      rawChar is String ? rawChar : null,
    ).key;
    final displayName = rawName is String && rawName.trim().isNotEmpty
        ? rawName.trim()
        : 'Kullanıcı';
    final seatIndex =
        rawSeat is num && rawSeat.toInt() >= 0 && rawSeat.toInt() < SalonLimits.seatCount
        ? rawSeat.toInt()
        : null;

    var updatedAtMs = 0;
    if (rawUpdated is num) {
      updatedAtMs = rawUpdated.toInt();
    } else if (rawUpdated is Timestamp) {
      updatedAtMs = rawUpdated.millisecondsSinceEpoch;
    }

    final seq = rawSeq is num && rawSeq.toInt() >= 0 ? rawSeq.toInt() : 0;
    final vx = rawVx is num && rawVx.isFinite ? rawVx.toDouble().clamp(-8.0, 8.0) : 0.0;
    final vz = rawVz is num && rawVz.isFinite ? rawVz.toDouble().clamp(-8.0, 8.0) : 0.0;

    return SalonAvatarState(
      uid: uid,
      x: rawX.toDouble(),
      z: rawZ.toDouble(),
      rotY: rawRotY.toDouble(),
      animState: anim,
      characterKey: characterKey,
      displayName: displayName,
      seatIndex: seatIndex,
      updatedAtMs: updatedAtMs,
      seq: seq,
      vx: vx,
      vz: vz,
    );
  }

  static SalonAvatarState? fromFirestoreSnapshot(
    DocumentSnapshot<Map<String, dynamic>> snapshot,
  ) {
    final data = snapshot.data();
    if (!snapshot.exists || data == null) return null;
    return fromRtdbMap(snapshot.id, data);
  }
}

enum SalonLogEventType {
  join('join'),
  leave('leave'),
  seatClaim('seat_claim'),
  seatLeave('seat_leave'),
  videoOpen('video_open'),
  videoPlay('video_play'),
  videoPause('video_pause'),
  videoClear('video_clear'),
  videoForward10('video_forward_10'),
  videoRewind10('video_rewind_10'),
  videoRestart('video_restart'),
  videoSeek('video_seek'),
  lightsOn('lights_on'),
  lightsOff('lights_off'),
  lightsColor('lights_color');

  const SalonLogEventType(this.wireValue);

  final String wireValue;

  static SalonLogEventType fromWire(String? raw) {
    for (final val in values) {
      if (val.wireValue == raw) return val;
    }
    return SalonLogEventType.join;
  }
}

class SalonLogEntry {
  const SalonLogEntry({
    required this.id,
    required this.actorUid,
    required this.actorName,
    required this.eventType,
    required this.message,
    this.createdAt,
  });

  final String id;
  final String actorUid;
  final String actorName;
  final SalonLogEventType eventType;
  final String message;
  final DateTime? createdAt;

  static SalonLogEntry? fromSnapshot(
    DocumentSnapshot<Map<String, dynamic>> snapshot,
  ) {
    final data = snapshot.data();
    if (!snapshot.exists || data == null) return null;
    final actorUid = data['actorUid'];
    final actorName = data['actorName'];
    final eventType = data['eventType'];
    final message = data['message'];
    if (actorUid is! String ||
        actorName is! String ||
        eventType is! String ||
        message is! String ||
        message.trim().isEmpty) {
      return null;
    }
    final rawCreated = data['createdAt'];
    DateTime? createdAt;
    if (rawCreated is Timestamp) {
      createdAt = rawCreated.toDate();
    } else if (rawCreated is DateTime) {
      createdAt = rawCreated;
    }
    return SalonLogEntry(
      id: snapshot.id,
      actorUid: actorUid,
      actorName: actorName.trim(),
      eventType: SalonLogEventType.fromWire(eventType),
      message: message.trim(),
      createdAt: createdAt,
    );
  }
}

final RegExp _ytVideoIdPattern = RegExp(r'^[A-Za-z0-9_-]{11}$');

/// Extracts a valid 11-character YouTube video ID from common YouTube links
/// (`youtube.com/watch?v=`, `youtu.be/`, `youtube.com/shorts/`, `youtube.com/embed/`, `youtube.com/live/`).
/// Returns `null` for invalid or non-YouTube URLs.
String? parseYouTubeVideoId(String rawInput) {
  final trimmed = rawInput.trim();
  if (trimmed.isEmpty) return null;

  final normalizedInput = trimmed.contains('://') ? trimmed : 'https://$trimmed';
  final uri = Uri.tryParse(normalizedInput);
  if (uri == null || !uri.hasAuthority) return null;

  final host = uri.host.toLowerCase().replaceFirst(RegExp(r'^www\.'), '');
  String? candidate;

  if (host == 'youtu.be') {
    if (uri.pathSegments.isNotEmpty) {
      candidate = uri.pathSegments.first;
    }
  } else if (host == 'youtube.com' ||
      host == 'm.youtube.com' ||
      host == 'music.youtube.com' ||
      host == 'youtube-nocookie.com') {
    final segments = uri.pathSegments;
    if (segments.isEmpty || segments.first == 'watch') {
      candidate = uri.queryParameters['v'];
    } else if ((segments.first == 'shorts' ||
            segments.first == 'embed' ||
            segments.first == 'live' ||
            segments.first == 'v') &&
        segments.length >= 2) {
      candidate = segments[1];
    }
  } else {
    return null;
  }

  if (candidate == null) return null;
  final cleanId = candidate.trim();
  if (!_ytVideoIdPattern.hasMatch(cleanId)) return null;
  return cleanId;
}
