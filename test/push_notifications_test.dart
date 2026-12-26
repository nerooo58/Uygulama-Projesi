import 'package:flutter_test/flutter_test.dart';
import 'package:uygulama_projesi/core/notifications/push_notification_service.dart';

void main() {
  tearDown(() {
    PushDispatchService.testDispatchHook = null;
    PushNotificationService.shared.registerHandlers();
    PushNotificationService.shared.consumePendingNavigationIntent();
  });

  test('PushNotificationIntent parses dm, server_message, and call payloads', () {
    final dm = PushNotificationIntent.fromPayload(<String, Object?>{
      'type': 'dm',
      'peerUid': 'u_alice',
      'peerName': 'Alice',
    });
    expect(dm, isNotNull);
    expect(dm!.type, PushNotificationType.dm);
    expect(dm.peerUid, 'u_alice');
    expect(dm.peerName, 'Alice');

    final srv = PushNotificationIntent.fromPayload(<String, Object?>{
      'type': 'server_message',
      'serverId': 'srv_1',
      'channelId': 'ch_genel',
      'serverName': 'ENANO Dev',
      'channelName': 'genel',
    });
    expect(srv, isNotNull);
    expect(srv!.type, PushNotificationType.serverMessage);
    expect(srv.serverId, 'srv_1');
    expect(srv.channelId, 'ch_genel');
    expect(srv.serverName, 'ENANO Dev');
    expect(srv.channelName, 'genel');

    final call = PushNotificationIntent.fromPayload(<String, Object?>{
      'type': 'call',
      'action': 'accept',
      'callId': 'call_99',
      'callerUid': 'u_bob',
      'callerName': 'Bob',
      'isVideo': true,
    });
    expect(call, isNotNull);
    expect(call!.type, PushNotificationType.call);
    expect(call.callAction, PushCallAction.accept);
    expect(call.callId, 'call_99');
    expect(call.callerUid, 'u_bob');
    expect(call.callerName, 'Bob');
    expect(call.isVideo, isTrue);

    expect(
      PushNotificationIntent.fromPayload(<String, Object?>{'type': 'dm'}),
      isNull,
    );
    expect(
      PushNotificationIntent.fromPayload(<String, Object?>{
        'type': 'server_message',
        'serverId': 'srv_1',
      }),
      isNull,
    );
  });

  test('PushInlineReply parses valid dm and server_message replies', () {
    final dmReply = PushInlineReply.fromMap(<String, Object?>{
      'type': 'dm',
      'text': 'Selam!',
      'peerUid': 'u_alice',
      'peerName': 'Alice',
    });
    expect(dmReply, isNotNull);
    expect(dmReply!.type, PushNotificationType.dm);
    expect(dmReply.text, 'Selam!');
    expect(dmReply.peerUid, 'u_alice');

    final srvReply = PushInlineReply.fromMap(<String, Object?>{
      'type': 'server_message',
      'text': 'Geliyorum',
      'serverId': 'srv_1',
      'channelId': 'genel',
    });
    expect(srvReply, isNotNull);
    expect(srvReply!.type, PushNotificationType.serverMessage);
    expect(srvReply.serverId, 'srv_1');
    expect(srvReply.channelId, 'genel');

    expect(
      PushInlineReply.fromMap(<String, Object?>{
        'type': 'dm',
        'text': '   ',
        'peerUid': 'u_alice',
      }),
      isNull,
    );
  });

  test('PushDispatchService deduplicates recipientUids and preserves payload data', () async {
    Map<String, Object?>? captured;
    PushDispatchService.testDispatchHook = (payload) async {
      captured = payload;
    };

    await PushDispatchService.dispatch(
      recipientUids: <String>['u2', 'u3', 'u2', '  ', 'u4'],
      type: 'server_message',
      title: 'ENANO • #genel',
      body: 'Ali: Merhaba',
      additionalData: <String, Object?>{
        'type': 'server_message',
        'serverId': 'srv_1',
        'channelId': 'genel',
      },
    );

    expect(captured, isNotNull);
    expect(captured!['recipientUids'], <String>['u2', 'u3', 'u4']);
    expect(captured!['recipientUid'], 'u2');
    expect(captured!['type'], 'server_message');
    expect(captured!['title'], 'ENANO • #genel');
    expect(captured!['body'], 'Ali: Merhaba');
  });

  test('PushNotificationService routes deep-link and queues call action until handler attaches', () async {
    PushNotificationService.shared.handleNotificationPayload(<String, Object?>{
      'type': 'dm',
      'peerUid': 'u_peer',
      'peerName': 'Ayşe',
    });
    final nav = PushNotificationService.shared.consumePendingNavigationIntent();
    expect(nav, isNotNull);
    expect(nav!.peerUid, 'u_peer');
    expect(PushNotificationService.shared.consumePendingNavigationIntent(), isNull);

    PushNotificationIntent? deliveredCall;
    PushNotificationService.shared.handleNotificationPayload(<String, Object?>{
      'type': 'call',
      'action': 'decline',
      'callId': 'c_123',
    });
    PushNotificationService.shared.registerHandlers(
      onCallAction: (intent) async {
        deliveredCall = intent;
      },
    );
    await Future<void>.delayed(Duration.zero);
    expect(deliveredCall, isNotNull);
    expect(deliveredCall!.callId, 'c_123');
    expect(deliveredCall!.callAction, PushCallAction.decline);
  });
}
