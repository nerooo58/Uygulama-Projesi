import 'package:flutter_test/flutter_test.dart';

import 'package:uygulama_projesi/core/firestore/firestore_paths.dart';
import 'package:uygulama_projesi/features/salons/salon_model.dart';

void main() {
  group('YouTube URL parser', () {
    test('extracts valid IDs from watch, youtu.be, shorts, embed, and live URLs', () {
      expect(
        parseYouTubeVideoId('https://www.youtube.com/watch?v=dQw4w9WgXcQ'),
        'dQw4w9WgXcQ',
      );
      expect(
        parseYouTubeVideoId('https://m.youtube.com/watch?v=dQw4w9WgXcQ&t=42s'),
        'dQw4w9WgXcQ',
      );
      expect(
        parseYouTubeVideoId('https://youtu.be/dQw4w9WgXcQ?si=abc123'),
        'dQw4w9WgXcQ',
      );
      expect(
        parseYouTubeVideoId('https://youtube.com/shorts/dQw4w9WgXcQ'),
        'dQw4w9WgXcQ',
      );
      expect(
        parseYouTubeVideoId('https://www.youtube.com/embed/dQw4w9WgXcQ'),
        'dQw4w9WgXcQ',
      );
      expect(
        parseYouTubeVideoId('https://www.youtube.com/live/dQw4w9WgXcQ?feature=share'),
        'dQw4w9WgXcQ',
      );
    });

    test('rejects invalid URLs, wrong hosts, and malformed video IDs', () {
      expect(parseYouTubeVideoId(''), isNull);
      expect(parseYouTubeVideoId('   '), isNull);
      expect(parseYouTubeVideoId('https://vimeo.com/123456789'), isNull);
      expect(parseYouTubeVideoId('https://evil-youtube.com/watch?v=dQw4w9WgXcQ'), isNull);
      expect(parseYouTubeVideoId('https://youtu.be/short'), isNull);
      expect(parseYouTubeVideoId('not a url'), isNull);
    });
  });

  group('SalonRecord & SalonCharacterCatalog', () {
    test('capacity and seat lookup enforce 5-person max and seat ownership', () {
      const salon = SalonRecord(
        id: 'sal-1',
        serverId: 'srv-1',
        name: 'Gece Sineması',
        venueType: SalonVenueType.cinema,
        ownerUid: 'alice',
        activeUids: <String>['alice', 'bob', 'cara', 'dave', 'eva'],
        seatOwners: <String, String>{'0': 'alice', '2': 'bob'},
        videoId: 'dQw4w9WgXcQ',
        isPlaying: true,
        positionSec: 15.5,
      );

      expect(salon.occupancy, 5);
      expect(salon.isFull, isTrue);
      expect(salon.hasVideo, isTrue);
      expect(salon.seatOwner(0), 'alice');
      expect(salon.seatOwner(1), isNull);
      expect(salon.seatIndexForUid('bob'), 2);
      expect(salon.seatIndexForUid('cara'), isNull);
    });

    test('character ownership blocks duplicate picks and picks first free human', () {
      const salon = SalonRecord(
        id: 'sal-2',
        serverId: 'srv-1',
        name: 'Oyun Sineması',
        venueType: SalonVenueType.cinema,
        ownerUid: 'alice',
        activeUids: <String>['alice', 'bob'],
        characterOwners: <String, String>{
          'human_1': 'alice',
          'human_2': 'bob',
        },
      );

      expect(salon.characterOwner('human_1'), 'alice');
      expect(salon.characterKeyForUid('bob'), 'human_2');
      expect(salon.isCharacterTakenByOther('human_1', 'bob'), isTrue);
      expect(salon.isCharacterTakenByOther('human_1', 'alice'), isFalse);
      expect(
        salon.firstAvailableCharacterFor('cara', preferredKey: 'human_1')?.key,
        'human_3',
      );
      expect(
        salon.firstAvailableCharacterFor('alice', preferredKey: 'human_1')?.key,
        'human_1',
      );
    });

    test('character catalog defines 5 human models and maps custom GLB paths', () {
      expect(SalonCharacterCatalog.options.length, 5);
      for (var i = 1; i <= 5; i++) {
        final key = 'human_$i';
        expect(
          SalonCharacterCatalog.resolve(key).glbAssetPath,
          'assets/salon3d/models/$key.glb',
        );
      }
      expect(SalonCharacterCatalog.resolve('unknown').key, 'human_1');
      expect(SalonCharacterCatalog.resolve('astronaut').key, 'human_1');
    });

    test('SalonAvatarState parses RTDB map safely', () {
      final parsed = SalonAvatarState.fromRtdbMap('bob', <String, Object?>{
        'x': 1.25,
        'z': -2.5,
        'rotY': 3.14,
        'animState': 'sit',
        'characterKey': 'human_3',
        'seatIndex': 2,
        'displayName': 'Bob',
        'updatedAt': 1700000000000,
      });

      expect(parsed, isNotNull);
      expect(parsed!.uid, 'bob');
      expect(parsed.animState, 'sit');
      expect(parsed.characterKey, 'human_3');
      expect(parsed.seatIndex, 2);
      expect(parsed.displayName, 'Bob');
    });

    test('FirestorePaths defines serverSalons and serverSalon paths', () {
      expect(FirestorePaths.serverSalons('s1'), 'servers/s1/salons');
      expect(FirestorePaths.serverSalon('s1', 'sal1'), 'servers/s1/salons/sal1');
    });

    test('heartbeat staleness detects ghost members without touching active or legacy entries', () {
      const nowMs = 1700000200000;
      final salon = SalonRecord(
        id: 'sal-hb',
        serverId: 'srv-1',
        name: 'Heartbeat Test',
        venueType: SalonVenueType.cinema,
        ownerUid: 'alice',
        activeUids: const <String>['alice', 'ghost', 'legacy', 'self'],
        memberHeartbeats: <String, int>{
          'alice': nowMs - 20000,
          'ghost': nowMs - (SalonLimits.staleMemberTimeout.inMilliseconds + 5000),
          'self': nowMs - 120000,
        },
      );

      expect(salon.isMemberStale('alice', nowMs), isFalse);
      expect(salon.isMemberStale('ghost', nowMs), isTrue);
      expect(salon.isMemberStale('legacy', nowMs), isFalse);
      expect(salon.staleUidsAt(nowMs, excludeUid: 'self'), <String>['ghost']);
    });

    test('SalonLightColorCatalog normalizes hex colors and SalonRecord exposes lighting/videoSeq', () {
      expect(SalonLightColorCatalog.normalizeHex('#FF4FCB'), 'ff4fcb');
      expect(SalonLightColorCatalog.normalizeHex('invalid'), SalonLightColorCatalog.defaultColorHex);
      expect(SalonLightColorCatalog.options.length, greaterThanOrEqualTo(5));

      const salon = SalonRecord(
        id: 'sal-light',
        serverId: 'srv-1',
        name: 'Işıklı Salon',
        venueType: SalonVenueType.cinema,
        ownerUid: 'alice',
        videoSeq: 4,
        lightsOn: false,
        lightColor: 'b45dff',
        lightBrightness: 0.45,
      );

      expect(salon.videoSeq, 4);
      expect(salon.lightsOn, isFalse);
      expect(salon.lightColor, 'b45dff');
      expect(salon.lightBrightness, 0.45);
    });
  });
}
