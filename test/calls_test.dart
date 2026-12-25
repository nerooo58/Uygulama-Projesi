import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:uygulama_projesi/features/calls/call_controller.dart';
import 'package:uygulama_projesi/features/calls/call_model.dart';
import 'package:uygulama_projesi/features/calls/call_overlay.dart';
import 'package:uygulama_projesi/features/profile/profile_model.dart';

void main() {
  const bob = ProfileRecord(
    uid: 'bob',
    displayName: 'Bob Yılmaz',
    username: 'bob_dev',
  );

  test('formatCallDuration formats mm:ss, hh:mm:ss, and clamps negative values', () {
    expect(formatCallDuration(const Duration(seconds: -5)), '00:00');
    expect(formatCallDuration(const Duration(seconds: 7)), '00:07');
    expect(formatCallDuration(const Duration(minutes: 4, seconds: 25)), '04:25');
    expect(
      formatCallDuration(const Duration(hours: 1, minutes: 2, seconds: 3)),
      '01:02:03',
    );
  });

  test('CallIceConfig uses free Google STUN only with empty TURN list', () {
    expect(CallIceConfig.turnServers, isEmpty);
    expect(
      CallIceConfig.stunUrls,
      contains('stun:stun.l.google.com:19302'),
    );
    final config = CallIceConfig.buildConfiguration();
    final iceServers = config['iceServers'] as List<Map<String, Object?>>;
    expect(iceServers.length, 1);
    expect(iceServers.first['urls'], CallIceConfig.stunUrls);
  });

  test('Outgoing call connects on accepted answer, ticks duration, and ends cleanly', () async {
    var now = DateTime(2026, 6, 1, 12, 0, 0);
    final signaling = _FakeCallSignaling();
    _FakeCallEngine? createdEngine;
    final controller = CallController(
      signaling: signaling,
      permissions: const _FakeCallPermissions(),
      mediaEngineFactory: () {
        final engine = _FakeCallEngine();
        createdEngine = engine;
        return engine;
      },
      clock: () => now,
      statsPollInterval: const Duration(seconds: 10),
    )..bindUser('alice');
    addTearDown(controller.dispose);
    addTearDown(signaling.dispose);

    await controller.startCall(peer: bob, type: CallType.audio);
    expect(controller.phase, CallPhase.outgoing);
    expect(controller.activeCall?.callerUid, 'alice');
    expect(controller.activeCall?.calleeUid, 'bob');

    final call = controller.activeCall!;
    signaling.emitCall(
      CallRecord(
        id: call.id,
        memberUids: call.memberUids,
        callerUid: call.callerUid,
        calleeUid: call.calleeUid,
        callType: call.callType,
        status: CallStatus.accepted,
        offer: call.offer,
        answer: const CallSessionDescription(type: 'answer', sdp: 'v=0\r\nans'),
      ),
    );
    await Future<void>.delayed(Duration.zero);

    expect(controller.phase, CallPhase.active);
    expect(createdEngine?.appliedAnswer?.sdp, 'v=0\r\nans');

    // App resumed lifecycle must never drop or minimize an active call.
    controller.handleLifecycleState(AppLifecycleState.paused);
    controller.handleLifecycleState(AppLifecycleState.resumed);
    expect(controller.phase, CallPhase.active);
    expect(controller.isMinimized, isFalse);

    now = now.add(const Duration(seconds: 3));
    await Future<void>.delayed(const Duration(milliseconds: 1100));
    expect(controller.elapsed.inSeconds, greaterThanOrEqualTo(3));

    await controller.endCall();
    expect(controller.phase, CallPhase.idle);
    expect(signaling.statusUpdates.last, (call.id, CallStatus.ended));
    expect(createdEngine?.disposed, isTrue);
  });

  test('Incoming call accept and decline transitions work properly', () async {
    final signaling = _FakeCallSignaling();
    final engine = _FakeCallEngine();
    final controller = CallController(
      signaling: signaling,
      permissions: const _FakeCallPermissions(),
      mediaEngineFactory: () => engine,
    )..bindUser('alice');
    addTearDown(controller.dispose);
    addTearDown(signaling.dispose);

    signaling.emitIncoming([
      const CallRecord(
        id: 'call-in-1',
        memberUids: ['alice', 'bob'],
        callerUid: 'bob',
        calleeUid: 'alice',
        callType: CallType.video,
        status: CallStatus.ringing,
        offer: CallSessionDescription(type: 'offer', sdp: 'v=0\r\noffer'),
      ),
    ]);
    await Future<void>.delayed(Duration.zero);
    expect(controller.phase, CallPhase.incoming);
    expect(controller.shouldShowIncomingScreen, isTrue);

    await controller.acceptIncomingCall();
    expect(controller.phase, CallPhase.active);
    expect(signaling.statusUpdates.last, ('call-in-1', CallStatus.accepted));
    await controller.endCall();
    expect(controller.phase, CallPhase.idle);

    signaling.emitIncoming([
      const CallRecord(
        id: 'call-in-2',
        memberUids: ['alice', 'bob'],
        callerUid: 'bob',
        calleeUid: 'alice',
        callType: CallType.audio,
        status: CallStatus.ringing,
        offer: CallSessionDescription(type: 'offer', sdp: 'v=0\r\noffer2'),
      ),
    ]);
    await Future<void>.delayed(Duration.zero);
    expect(controller.phase, CallPhase.incoming);

    await controller.declineIncomingCall();
    expect(controller.phase, CallPhase.idle);
    expect(signaling.statusUpdates.last, ('call-in-2', CallStatus.declined));
  });

  test('Unanswered call times out to missed status', () async {
    final signaling = _FakeCallSignaling();
    final controller = CallController(
      signaling: signaling,
      permissions: const _FakeCallPermissions(),
      mediaEngineFactory: _FakeCallEngine.new,
      unansweredTimeout: const Duration(milliseconds: 60),
    )..bindUser('alice');
    addTearDown(controller.dispose);
    addTearDown(signaling.dispose);

    await controller.startCall(peer: bob, type: CallType.audio);
    final callId = controller.activeCall!.id;
    await Future<void>.delayed(const Duration(milliseconds: 120));

    expect(controller.phase, CallPhase.idle);
    expect(signaling.statusUpdates.last, (callId, CallStatus.missed));
    expect(controller.noticeMessage, 'Arama cevaplanmadı.');
  });

  test('unbindUser cleans up and disposes active engine on signOut', () async {
    final signaling = _FakeCallSignaling();
    final engine = _FakeCallEngine();
    final controller = CallController(
      signaling: signaling,
      permissions: const _FakeCallPermissions(),
      mediaEngineFactory: () => engine,
    )..bindUser('alice');
    addTearDown(controller.dispose);
    addTearDown(signaling.dispose);

    await controller.startCall(peer: bob, type: CallType.audio);
    expect(controller.phase, CallPhase.outgoing);

    await controller.unbindUser();
    expect(controller.currentUid, isNull);
    expect(controller.phase, CallPhase.idle);
    expect(engine.disposed, isTrue);
  });

  test('Permission denied blocks call creation and screen share error preserves call', () async {
    final signaling = _FakeCallSignaling();
    final deniedController = CallController(
      signaling: signaling,
      permissions: const _FakeCallPermissions(micGranted: false),
      mediaEngineFactory: _FakeCallEngine.new,
    )..bindUser('alice');
    addTearDown(deniedController.dispose);
    addTearDown(signaling.dispose);

    await deniedController.startCall(peer: bob, type: CallType.audio);
    expect(deniedController.phase, CallPhase.idle);
    expect(signaling.createdCount, 0);
    expect(
      deniedController.errorMessage,
      contains('Mikrofon izni'),
    );

    final cameraDeniedController = CallController(
      signaling: signaling,
      permissions: const _FakeCallPermissions(camGranted: false),
      mediaEngineFactory: _FakeCallEngine.new,
    )..bindUser('alice');
    addTearDown(cameraDeniedController.dispose);

    await cameraDeniedController.startCall(peer: bob, type: CallType.video);
    expect(cameraDeniedController.phase, CallPhase.idle);
    expect(signaling.createdCount, 0);
    expect(cameraDeniedController.errorMessage, 'Kamera izni reddedildi.');

    final engine = _FakeCallEngine(failScreenShare: true);
    final activeController = CallController(
      signaling: signaling,
      permissions: const _FakeCallPermissions(),
      mediaEngineFactory: () => engine,
    )..bindUser('alice');
    addTearDown(activeController.dispose);

    await activeController.startCall(peer: bob, type: CallType.video);
    expect(activeController.phase, CallPhase.outgoing);
    await activeController.toggleScreenShare();
    expect(activeController.phase, CallPhase.outgoing);
    expect(activeController.isScreenSharing, isFalse);
    expect(activeController.errorMessage, contains('Ekran paylaşımı'));
  });

  testWidgets('CallOverlayHost phone 360x800 fits 5 buttons, minimizes to green top bar, restores, and ends', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final signaling = _FakeCallSignaling();
    final controller = CallController(
      signaling: signaling,
      permissions: const _FakeCallPermissions(),
      mediaEngineFactory: _FakeCallEngine.new,
    )..bindUser('alice');
    addTearDown(controller.dispose);
    addTearDown(signaling.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: CallOverlayHost(
          controller: controller,
          child: const Scaffold(body: Center(child: Text('Ana Ekran'))),
        ),
      ),
    );
    await controller.startCall(peer: bob, type: CallType.video);
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.byType(BackdropFilter), findsNothing);
    expect(find.byType(Opacity), findsNothing);
    expect(find.text('Sessiz'), findsOneWidget);
    expect(find.text('Hoparlör'), findsOneWidget);
    expect(find.text('Kamera'), findsOneWidget);
    expect(find.text('Ekran'), findsOneWidget);
    expect(find.text('Kapat'), findsOneWidget);

    await tester.tap(find.byKey(const Key('call-minimize-button')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('active-call-mini-bar')), findsOneWidget);
    expect(
      find.textContaining('Görüşme devam ediyor • Bob Yılmaz'),
      findsOneWidget,
    );
    expect(find.text('Ana Ekran'), findsOneWidget);

    await tester.tap(find.byKey(const Key('mini-call-restore-area')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('active-call-screen')), findsOneWidget);

    await tester.tap(find.byKey(const Key('call-minimize-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('mini-call-end-button')));
    await tester.pumpAndSettle();
    expect(controller.phase, CallPhase.idle);
    expect(find.byKey(const Key('active-call-mini-bar')), findsNothing);
  });

  testWidgets('CallOverlayHost tablet 1024x768 renders 2 participant cards and incoming screen fits cleanly', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1024, 768);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final signaling = _FakeCallSignaling();
    final controller = CallController(
      signaling: signaling,
      permissions: const _FakeCallPermissions(),
      mediaEngineFactory: _FakeCallEngine.new,
    )..bindUser('alice');
    addTearDown(controller.dispose);
    addTearDown(signaling.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: CallOverlayHost(
          controller: controller,
          child: const Scaffold(body: SizedBox.shrink()),
        ),
      ),
    );

    signaling.emitIncoming([
      const CallRecord(
        id: 'call-tablet-1',
        memberUids: ['alice', 'bob'],
        callerUid: 'bob',
        calleeUid: 'alice',
        callType: CallType.video,
        status: CallStatus.ringing,
        offer: CallSessionDescription(type: 'offer', sdp: 'v=0\r\noffer'),
      ),
    ]);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('incoming-call-screen')), findsOneWidget);
    expect(find.text('Cevapla'), findsOneWidget);
    expect(find.text('Reddet'), findsOneWidget);

    await tester.tap(find.byKey(const Key('incoming-call-accept')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('call-tablet-peer-card')), findsOneWidget);
    expect(find.byKey(const Key('call-tablet-local-card')), findsOneWidget);
    expect(find.byType(BackdropFilter), findsNothing);
    expect(find.byType(Opacity), findsNothing);

    await tester.tap(find.byKey(const Key('call-end-button')));
    await tester.pumpAndSettle();
    expect(controller.phase, CallPhase.idle);
  });
}

class _FakeCallPermissions implements CallPermissionService {
  const _FakeCallPermissions({
    this.micGranted = true,
    this.camGranted = true,
  });

  final bool micGranted;
  final bool camGranted;

  @override
  Future<CallPermissionResult> ensureMicrophone() async => micGranted
      ? const CallPermissionResult.ok()
      : const CallPermissionResult(
          granted: false,
          message: 'Mikrofon izni reddedildi.',
        );

  @override
  Future<CallPermissionResult> ensureCamera() async => camGranted
      ? const CallPermissionResult.ok()
      : const CallPermissionResult(
          granted: false,
          message: 'Kamera izni reddedildi.',
        );
}

class _FakeCallSignaling implements CallSignalingDataSource {
  final _incomingController = StreamController<List<CallRecord>>.broadcast();
  final _callController = StreamController<CallRecord?>.broadcast();
  final _iceController =
      StreamController<List<CallIceCandidateData>>.broadcast();
  final List<(String, CallStatus)> statusUpdates = <(String, CallStatus)>[];
  int createdCount = 0;

  void emitIncoming(List<CallRecord> calls) => _incomingController.add(calls);

  void emitCall(CallRecord call) => _callController.add(call);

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
  }) async {
    createdCount += 1;
    final members = <String>[callerUid, calleeUid]..sort();
    return CallRecord(
      id: 'call-$createdCount',
      memberUids: members,
      callerUid: callerUid,
      calleeUid: calleeUid,
      callType: callType,
      status: CallStatus.ringing,
      offer: offer,
    );
  }

  @override
  Future<void> updateStatus({
    required String callId,
    required CallStatus status,
    CallSessionDescription? answer,
  }) async {
    statusUpdates.add((callId, status));
  }

  @override
  Future<void> updateOffer({
    required String callId,
    required CallSessionDescription offer,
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

class _FakeCallEngine implements CallMediaEngine {
  _FakeCallEngine({this.failScreenShare = false});

  final bool failScreenShare;
  bool disposed = false;
  CallSessionDescription? appliedAnswer;

  @override
  bool get hasLocalVideo => false;

  @override
  bool get hasRemoteVideo => false;

  @override
  ValueChanged<CallIceCandidateData>? onLocalIceCandidate;

  @override
  ValueChanged<CallConnectionQuality>? onConnectionQualityChanged;

  @override
  VoidCallback? onConnected;

  @override
  VoidCallback? onRemoteMediaChanged;

  @override
  VoidCallback? onDisconnected;

  @override
  Future<void> initialize({required bool enableVideo}) async {}

  @override
  Future<CallSessionDescription> createOffer() async =>
      const CallSessionDescription(type: 'offer', sdp: 'v=0\r\nfake-offer');

  @override
  Future<CallSessionDescription> acceptOfferAndCreateAnswer(
    CallSessionDescription offer,
  ) async =>
      const CallSessionDescription(type: 'answer', sdp: 'v=0\r\nfake-answer');

  @override
  Future<void> applyRemoteAnswer(CallSessionDescription answer) async {
    appliedAnswer = answer;
  }

  @override
  Future<void> addRemoteIceCandidate(CallIceCandidateData candidate) async {}

  @override
  Future<void> setMicrophoneMuted(bool muted) async {}

  @override
  Future<void> setSpeakerphoneOn(bool speakerOn) async {}

  @override
  Future<bool> setCameraEnabled(bool enabled) async => enabled;

  @override
  Future<void> switchCamera() async {}

  @override
  Future<void> startScreenShare() async {
    if (failScreenShare) {
      throw const CallOperationException(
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
  Widget? buildLocalVideoView({bool mirror = true}) => null;

  @override
  Widget? buildRemoteVideoView() => null;

  @override
  Future<void> dispose() async {
    disposed = true;
  }
}
