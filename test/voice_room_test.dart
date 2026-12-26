import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:uygulama_projesi/core/theme/premium_theme.dart';
import 'package:uygulama_projesi/features/calls/call_controller.dart';
import 'package:uygulama_projesi/features/calls/call_model.dart';
import 'package:uygulama_projesi/features/calls/call_overlay.dart';
import 'package:uygulama_projesi/features/profile/profile_model.dart';
import 'package:uygulama_projesi/features/voice/voice_room_controller.dart';
import 'package:uygulama_projesi/features/voice/voice_room_model.dart';
import 'package:uygulama_projesi/features/voice/voice_room_overlay.dart';

void main() {
  group('VoiceRoomController', () {
    test('enforces max 6 active participants and excludes 2-min stale peers', () async {
      final now = DateTime(2026, 6, 1, 12, 0);
      final staleTime = now.subtract(const Duration(minutes: 3));
      final repo = _FakeVoiceRepository(
        initialParticipants: [
          for (var i = 1; i <= 6; i++)
            VoiceParticipantRecord(
              uid: 'u$i',
              displayName: 'Oyuncu $i',
              joinedAt: now.subtract(const Duration(minutes: 1)),
              lastSeenAt: now.subtract(const Duration(seconds: 20)),
            ),
        ],
      );
      final engine = _FakeVoiceMeshEngine();
      final controller = VoiceRoomController(
        repository: repo,
        permissions: const _FakeVoicePermissions(),
        mediaEngineFactory: () => engine,
        clock: () => now,
      )..bindUser('alice');
      addTearDown(controller.dispose);
      addTearDown(repo.dispose);

      // Room already has 6 active participants -> 7th join rejected cleanly.
      final denied = await controller.joinRoom(
        serverId: 'srv-1',
        serverName: 'Gece Takımı',
        channelId: 'voice-1',
        channelName: 'Takım Odası 1',
        profile: const ProfileRecord(uid: 'alice', displayName: 'Alice'),
      );
      expect(denied, isFalse);
      expect(controller.isInRoom, isFalse);
      expect(controller.errorMessage, 'Ses odası şu an dolu (6/6).');

      // Replace u6 with a stale >2 minute participant -> join now succeeds.
      repo.setParticipants([
        for (var i = 1; i <= 5; i++)
          VoiceParticipantRecord(
            uid: 'u$i',
            displayName: 'Oyuncu $i',
            joinedAt: now.subtract(const Duration(minutes: 1)),
            lastSeenAt: now.subtract(const Duration(seconds: 20)),
          ),
        VoiceParticipantRecord(
          uid: 'u-stale',
          displayName: 'Eski Oyuncu',
          joinedAt: staleTime,
          lastSeenAt: staleTime,
        ),
      ]);

      final joined = await controller.joinRoom(
        serverId: 'srv-1',
        serverName: 'Gece Takımı',
        channelId: 'voice-1',
        channelName: 'Takım Odası 1',
        profile: const ProfileRecord(uid: 'alice', displayName: 'Alice'),
      );
      expect(joined, isTrue);
      expect(controller.phase, VoiceRoomPhase.active);
      expect(controller.activeParticipants.length, 6);
      expect(
        controller.activeParticipants.any((p) => p.uid == 'u-stale'),
        isFalse,
      );
      expect(engine.syncedPeerUids, {'u1', 'u2', 'u3', 'u4', 'u5'});
    });

    test('mute, deafen, speaker, camera, screen share, resume protection, and cleanup', () async {
      final repo = _FakeVoiceRepository();
      final engine = _FakeVoiceMeshEngine(failScreenShare: true);
      final controller = VoiceRoomController(
        repository: repo,
        permissions: const _FakeVoicePermissions(),
        mediaEngineFactory: () => engine,
      )..bindUser('alice');
      addTearDown(controller.dispose);
      addTearDown(repo.dispose);

      await controller.joinRoom(
        serverId: 'srv-1',
        serverName: 'Gece Takımı',
        channelId: 'voice-1',
        channelName: 'Takım Odası 1',
        profile: const ProfileRecord(uid: 'alice', displayName: 'Alice'),
      );

      // Notification shade / lifecycle transitions never drop the voice room.
      controller.handleLifecycleState(AppLifecycleState.inactive);
      controller.handleLifecycleState(AppLifecycleState.paused);
      controller.handleLifecycleState(AppLifecycleState.resumed);
      expect(controller.isInRoom, isTrue);
      expect(engine.disposed, isFalse);

      // Deafen auto-mutes mic and suppresses speaking indicator.
      engine.onLocalSpeakingChanged?.call(true);
      expect(controller.isSpeaking, isTrue);
      await controller.toggleDeafen();
      expect(controller.isDeafened, isTrue);
      expect(controller.isMuted, isTrue);
      expect(controller.isSpeaking, isFalse);
      expect(engine.lastDeafened, isTrue);
      expect(engine.lastMuted, isTrue);

      // Unmuting exits deafen mode cleanly.
      await controller.toggleMute();
      expect(controller.isMuted, isFalse);
      expect(controller.isDeafened, isFalse);

      await controller.toggleSpeakerphone();
      expect(controller.isSpeakerOn, isFalse);
      await controller.toggleCamera();
      expect(controller.isCameraEnabled, isTrue);

      // Screen share failure surfaces diagnostic message without breaking session.
      await controller.toggleScreenShare();
      expect(controller.isScreenSharing, isFalse);
      expect(controller.errorMessage, contains('Ekran paylaşımı'));

      await controller.unbindUser();
      expect(controller.phase, VoiceRoomPhase.idle);
      expect(engine.disposed, isTrue);
      expect(repo.removedUids, contains('alice'));
    });

    test('blocks simultaneous 1-1 call and voice room at controller level', () async {
      final repo = _FakeVoiceRepository();
      final engine = _FakeVoiceMeshEngine();
      var hasActiveCall = true;
      final voiceController = VoiceRoomController(
        repository: repo,
        permissions: const _FakeVoicePermissions(),
        mediaEngineFactory: () => engine,
        hasExternalActiveCall: () => hasActiveCall,
      )..bindUser('alice');
      addTearDown(voiceController.dispose);
      addTearDown(repo.dispose);

      final joined = await voiceController.joinRoom(
        serverId: 'srv-1',
        serverName: 'Gece Takımı',
        channelId: 'voice-1',
        channelName: 'Takım Odası 1',
        profile: const ProfileRecord(uid: 'alice', displayName: 'Alice'),
      );
      expect(joined, isFalse);
      expect(voiceController.errorMessage, contains('Aktif bir 1-1 aramanız var'));

      hasActiveCall = false;
      expect(
        await voiceController.joinRoom(
          serverId: 'srv-1',
          serverName: 'Gece Takımı',
          channelId: 'voice-1',
          channelName: 'Takım Odası 1',
          profile: const ProfileRecord(uid: 'alice', displayName: 'Alice'),
        ),
        isTrue,
      );

      final callSignaling = _FakeVoiceCallSignaling();
      final callController = CallController(
        signaling: callSignaling,
        permissions: const _FakeVoicePermissions(),
        hasExternalActiveVoice: () => voiceController.isInRoom,
      )..bindUser('alice');
      addTearDown(callController.dispose);
      addTearDown(callSignaling.dispose);

      await callController.startCall(
        peer: const ProfileRecord(uid: 'bob', displayName: 'Bob'),
        type: CallType.audio,
      );
      expect(callController.hasCall, isFalse);
      expect(callController.errorMessage, contains('Aktif bir ses odasındasınız'));
    });
  });

  group('VoiceRoomOverlayHost widget', () {
    testWidgets('renders 6-user grid on 360px phone & 1024px tablet, minimize green bar, and real speaking highlight', (
      tester,
    ) async {
      final now = DateTime(2026, 6, 1, 12, 0);
      final repo = _FakeVoiceRepository(
        initialParticipants: [
          for (var i = 1; i <= 5; i++)
            VoiceParticipantRecord(
              uid: 'u$i',
              displayName: 'Oyuncu $i',
              isMuted: i == 2,
              isSpeaking: i == 1,
              joinedAt: now.subtract(const Duration(minutes: 1)),
              lastSeenAt: now,
            ),
        ],
      );
      final engine = _FakeVoiceMeshEngine();
      final controller = VoiceRoomController(
        repository: repo,
        permissions: const _FakeVoicePermissions(),
        mediaEngineFactory: () => engine,
        clock: () => now,
      )..bindUser('alice');
      addTearDown(controller.dispose);
      addTearDown(repo.dispose);

      // 360x800 Phone layout
      await tester.binding.setSurfaceSize(const Size(360, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        VoiceRoomScope(
          controller: controller,
          child: MaterialApp(
            theme: PremiumTheme.darkTheme,
            home: VoiceRoomOverlayHost(
              controller: controller,
              child: const Scaffold(body: Center(child: Text('Ana Ekran'))),
            ),
          ),
        ),
      );

      await controller.joinRoom(
        serverId: 'srv-1',
        serverName: 'Gece Takımı',
        channelId: 'voice-1',
        channelName: 'Takım Odası 1',
        profile: const ProfileRecord(uid: 'alice', displayName: 'Alice'),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('voice-room-screen')), findsOneWidget);
      expect(find.byType(BackdropFilter), findsNothing);
      expect(find.byType(Opacity), findsNothing);
      expect(find.text('6/6'), findsOneWidget);
      // Only genuinely speaking unmuted participant shows speaking badge.
      expect(find.byKey(const Key('voice-speaking-badge-u1')), findsOneWidget);
      expect(find.byKey(const Key('voice-speaking-badge-u2')), findsNothing);
      expect(find.byKey(const Key('voice-speaking-badge-alice')), findsNothing);
      expect(find.text('Sessiz'), findsOneWidget);
      expect(find.text('Sağır'), findsOneWidget);
      expect(find.text('Kamera'), findsOneWidget);
      expect(find.text('Ekran'), findsOneWidget);
      expect(find.text('Kapat'), findsOneWidget);

      // Minimize -> WhatsApp-style top green bar with channel name + red leave button
      await tester.tap(find.byKey(const Key('voice-minimize-button')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('active-voice-mini-bar')), findsOneWidget);
      expect(find.textContaining('Takım Odası 1 •'), findsOneWidget);

      // Tap mini bar to restore & verify 1024x768 tablet grid fits 6 cards cleanly
      await tester.tap(find.byKey(const Key('mini-voice-restore-area')));
      await tester.pumpAndSettle();
      await tester.binding.setSurfaceSize(const Size(1024, 768));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('voice-participants-grid')), findsOneWidget);
      expect(find.byType(BackdropFilter), findsNothing);

      // End via red mini bar leave button
      await tester.tap(find.byKey(const Key('voice-minimize-button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('mini-voice-leave-button')));
      await tester.pumpAndSettle();
      expect(controller.phase, VoiceRoomPhase.idle);
      expect(find.byKey(const Key('active-voice-mini-bar')), findsNothing);
    });

    testWidgets('IncomingCallScreen asks confirmation to leave active voice room before answering', (
      tester,
    ) async {
      final voiceRepo = _FakeVoiceRepository();
      final voiceEngine = _FakeVoiceMeshEngine();
      final callSignaling = _FakeVoiceCallSignaling();
      final voiceController = VoiceRoomController(
        repository: voiceRepo,
        permissions: const _FakeVoicePermissions(),
        mediaEngineFactory: () => voiceEngine,
      )..bindUser('alice');
      final callController = CallController(
        signaling: callSignaling,
        permissions: const _FakeVoicePermissions(),
      )..bindUser('alice');
      addTearDown(voiceController.dispose);
      addTearDown(callController.dispose);
      addTearDown(voiceRepo.dispose);
      addTearDown(callSignaling.dispose);

      await tester.pumpWidget(
        CallScope(
          controller: callController,
          child: VoiceRoomScope(
            controller: voiceController,
            child: MaterialApp(
              theme: PremiumTheme.darkTheme,
              home: CallOverlayHost(
                controller: callController,
                child: const Scaffold(body: SizedBox.shrink()),
              ),
            ),
          ),
        ),
      );

      await voiceController.joinRoom(
        serverId: 'srv-1',
        serverName: 'Gece Takımı',
        channelId: 'voice-1',
        channelName: 'Takım Odası 1',
        profile: const ProfileRecord(uid: 'alice', displayName: 'Alice'),
      );
      callSignaling.emitIncoming([
        const CallRecord(
          id: 'call-in-1',
          memberUids: ['alice', 'bob'],
          callerUid: 'bob',
          calleeUid: 'alice',
          callType: CallType.audio,
          status: CallStatus.ringing,
          offer: CallSessionDescription(type: 'offer', sdp: 'v=0\r\nfake'),
        ),
      ]);
      await tester.pumpAndSettle();

      // Tap the InkWell surface inside the keyed button Column (its center
      // falls in the gap between circle and label).
      await tester.tap(
        find.descendant(
          of: find.byKey(const Key('incoming-call-accept')),
          matching: find.byType(InkWell),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('call-switch-from-voice-dialog')), findsOneWidget);

      await tester.tap(find.byKey(const Key('call-confirm-switch-button')));
      await tester.pumpAndSettle();
      expect(voiceController.isInRoom, isFalse);
      expect(callController.hasCall, isTrue);
    });
  });
}

class _FakeVoicePermissions implements CallPermissionService {
  const _FakeVoicePermissions();

  @override
  Future<CallPermissionResult> ensureMicrophone() async =>
      const CallPermissionResult.ok();

  @override
  Future<CallPermissionResult> ensureCamera() async =>
      const CallPermissionResult.ok();
}

class _FakeVoiceRepository implements VoiceRoomSignalingDataSource {
  _FakeVoiceRepository({List<VoiceParticipantRecord>? initialParticipants})
    : _participants = List<VoiceParticipantRecord>.of(
        initialParticipants ?? const <VoiceParticipantRecord>[],
      );

  final _participantsController =
      StreamController<List<VoiceParticipantRecord>>.broadcast();
  final _signalsController =
      StreamController<List<VoiceSignalRecord>>.broadcast();
  List<VoiceParticipantRecord> _participants;
  final List<String> removedUids = <String>[];

  void setParticipants(List<VoiceParticipantRecord> next) {
    _participants = List<VoiceParticipantRecord>.of(next);
    if (!_participantsController.isClosed) {
      _participantsController.add(
        List<VoiceParticipantRecord>.unmodifiable(_participants),
      );
    }
  }

  Future<void> dispose() async {
    await _participantsController.close();
    await _signalsController.close();
  }

  @override
  Stream<List<VoiceParticipantRecord>> watchParticipants({
    required String serverId,
    required String channelId,
  }) async* {
    yield List<VoiceParticipantRecord>.unmodifiable(_participants);
    yield* _participantsController.stream;
  }

  @override
  Future<List<VoiceParticipantRecord>> getParticipants({
    required String serverId,
    required String channelId,
  }) async => List<VoiceParticipantRecord>.unmodifiable(_participants);

  @override
  Future<void> upsertParticipant({
    required String serverId,
    required String channelId,
    required VoiceParticipantRecord participant,
    required bool isCreate,
  }) async {
    _participants.removeWhere((p) => p.uid == participant.uid);
    _participants.add(participant);
    if (!_participantsController.isClosed) {
      _participantsController.add(
        List<VoiceParticipantRecord>.unmodifiable(_participants),
      );
    }
  }

  @override
  Future<void> removeParticipant({
    required String serverId,
    required String channelId,
    required String uid,
  }) async {
    removedUids.add(uid);
    _participants.removeWhere((p) => p.uid == uid);
    if (!_participantsController.isClosed) {
      _participantsController.add(
        List<VoiceParticipantRecord>.unmodifiable(_participants),
      );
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
  }) async {}

  @override
  Stream<List<VoiceSignalRecord>> watchIncomingSignals({
    required String serverId,
    required String channelId,
    required String toUid,
  }) => _signalsController.stream;

  @override
  Future<void> deleteSignal({
    required String serverId,
    required String channelId,
    required String signalId,
  }) async {}

  @override
  Future<void> cleanupSignalsFromUser({
    required String serverId,
    required String channelId,
    required String uid,
  }) async {}
}

class _FakeVoiceMeshEngine implements VoiceMeshMediaEngine {
  _FakeVoiceMeshEngine({this.failScreenShare = false});

  final bool failScreenShare;
  Set<String> syncedPeerUids = <String>{};
  bool disposed = false;
  bool lastMuted = false;
  bool lastDeafened = false;

  @override
  bool get hasLocalVideo => false;

  @override
  Future<void> Function(String toUid, CallSessionDescription offer)?
  onLocalOffer;

  @override
  Future<void> Function(String toUid, CallSessionDescription answer)?
  onLocalAnswer;

  @override
  Future<void> Function(String toUid, CallIceCandidateData candidate)?
  onLocalIceCandidate;

  @override
  ValueChanged<CallConnectionQuality>? onConnectionQualityChanged;

  @override
  ValueChanged<bool>? onLocalSpeakingChanged;

  @override
  ValueChanged<Set<String>>? onRemoteSpeakingUidsChanged;

  @override
  VoidCallback? onMediaChanged;

  @override
  Future<void> initialize({required String localUid}) async {}

  @override
  Future<void> syncPeers(Set<String> activePeerUids) async {
    syncedPeerUids = Set<String>.of(activePeerUids);
  }

  @override
  Future<void> handleRemoteSignal(VoiceSignalRecord signal) async {}

  @override
  Future<void> setMicrophoneMuted(bool muted) async {
    lastMuted = muted;
  }

  @override
  Future<void> setDeafened(bool deafened) async {
    lastDeafened = deafened;
  }

  @override
  Future<void> setSpeakerphoneOn(bool speakerOn) async {}

  @override
  Future<bool> setCameraEnabled(bool enabled) async => enabled;

  @override
  Future<void> switchCamera() async {}

  @override
  Future<void> startScreenShare() async {
    if (failScreenShare) {
      throw const VoiceRoomOperationException(
        'Ekran paylaşımı izni reddedildi.',
        code: 'screen-denied',
      );
    }
  }

  @override
  Future<void> stopScreenShare() async {}

  @override
  Future<CallConnectionQuality> sampleConnectionQuality() async =>
      CallConnectionQuality.good;

  @override
  Future<void> sampleAudioLevels() async {}

  @override
  Widget? buildLocalVideoView({bool mirror = true}) => null;

  @override
  Widget? buildRemoteVideoView(String peerUid) => null;

  @override
  bool hasRemoteVideoFor(String peerUid) => false;

  @override
  Future<void> dispose() async {
    disposed = true;
  }
}

class _FakeVoiceCallSignaling implements CallSignalingDataSource {
  final _incomingController = StreamController<List<CallRecord>>.broadcast();
  final _callController = StreamController<CallRecord?>.broadcast();
  final _iceController =
      StreamController<List<CallIceCandidateData>>.broadcast();

  void emitIncoming(List<CallRecord> calls) => _incomingController.add(calls);

  Future<void> dispose() async {
    await _incomingController.close();
    await _callController.close();
    await _iceController.close();
  }

  @override
  Stream<List<CallRecord>> watchIncomingCalls(String uid) =>
      _incomingController.stream;

  @override
  Stream<CallRecord?> watchCall(String callId) => _callController.stream;

  @override
  Future<CallRecord> createCall({
    required String callerUid,
    required String calleeUid,
    required CallType callType,
    required CallSessionDescription offer,
  }) async => CallRecord(
    id: 'call-1',
    memberUids: [callerUid, calleeUid]..sort(),
    callerUid: callerUid,
    calleeUid: calleeUid,
    callType: callType,
    status: CallStatus.ringing,
    offer: offer,
  );

  @override
  Future<void> updateStatus({
    required String callId,
    required CallStatus status,
    CallSessionDescription? answer,
  }) async {}

  @override
  Future<void> updateOffer({
    required String callId,
    required CallSessionDescription offer,
  }) async {}

  @override
  Future<void> updateRenegotiationOffer({
    required String callId,
    required CallSessionDescription offer,
    required int offerSeq,
    required String offerByUid,
  }) async {}

  @override
  Future<void> updateRenegotiationAnswer({
    required String callId,
    required CallSessionDescription answer,
    required int answerSeq,
    required String answerByUid,
  }) async {}

  @override
  Future<void> addIceCandidate({
    required String callId,
    required List<String> memberUids,
    required String senderUid,
    required bool isCaller,
    required CallIceCandidateData candidate,
  }) async {}

  @override
  Stream<List<CallIceCandidateData>> watchIceCandidates({
    required String callId,
    required String currentUid,
    required bool fromCaller,
  }) => _iceController.stream;

  @override
  Future<ProfileRecord> loadProfile(String uid) async =>
      ProfileRecord(uid: uid, displayName: 'Bob Yılmaz', username: 'bob_dev');
}
